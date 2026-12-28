package design.st651102064101.games.popback;

import android.content.res.Resources;
import android.graphics.SurfaceTexture;
import android.os.Handler;
import android.os.HandlerThread;
import android.view.TextureView;
import android.view.View;
import android.widget.FrameLayout;
import static android.opengl.EGL14.*;
import android.opengl.EGLConfig;
import android.opengl.EGLContext;
import android.opengl.EGLDisplay;
import android.opengl.EGLSurface;

// The CameraX preview itself may be a TextureView. Composite the transparent rig
// above it but below the regular Android HUD. Never wait on GL from the camera.
final class Blaster implements TextureView.SurfaceTextureListener {
    private final Resources resources;
    private TextureView layer;
    private Handler worker;
    private EGLDisplay display;
    private EGLSurface surface;
    private EGLContext context;
    private ModelRenderer renderer;
    private Game.Weapon weapon=Game.Weapon.P17;
    private double kick=-10, reload=-10, last;
    private float aim;
    private int generation;
    final Sight.Gait gait=new Sight.Gait();
    boolean paused,sprint;
    int inspect;
    static final int DRONE_ANGLES = TrainingRound.SLOTS*3, DRONE_DEPTH = TrainingRound.SLOTS*5;
    static final int DRONE_ZOOM = TrainingRound.SLOTS*6;
    private final float[] bots=new float[DRONE_ZOOM+1];
    CoverDepth cover;
    private boolean queued;
    private int slowFrames;
    private double lastDraw;
    private boolean reducedResolution;
    private volatile boolean gpuBusy;
    private int slowRenders;
    private FrameLayout host;
    private final View.OnLayoutChangeListener resize=(view,l,t,r,b,oldL,oldT,oldR,oldB)->{
        if (reducedResolution && (r-l!=oldR-oldL || b-t!=oldB-oldT)) fitSurface(r-l,b-t);
    };
    private Frame newest;
    private double bank = 0, bankSample = Double.NEGATIVE_INFINITY;

    void sampleBank(double right,double up,double stamp) {
        if (stamp <= bankSample || !Double.isFinite(right) || !Double.isFinite(up)) return;
        double dt=Math.min(.1,stamp-bankSample);
        bankSample=stamp;
        double strength=Math.max(0,Math.min(1,(Math.hypot(right,up)-.22)/.33));
        double lean=Math.max(-.48,Math.min(.48,-Math.atan2(right,Math.max(.12,up))*.75));
        bank+=(lean*strength-bank)*(1-Math.exp(-dt*13));
    }

    float bankAt(double stamp) {
        return stamp-bankSample<.28 ? (float)bank : 0;
    }
    record Frame(Game.Weapon weapon, int ammo, double now, double kick, double reload, float aim,
                 float width, float height, float[] bots, CoverDepth cover, int pixelsX, int pixelsY,
                 int generation, boolean walking, boolean aimed, boolean paused, boolean reduced, int inspect, boolean sprint, float deviceRoll) {
        float bank() { return paused || reduced ? 0 : deviceRoll*(aimed ? .55f : 1); }
    }

    Blaster(Resources res) { resources=res; }

    void mount(FrameLayout parent) {
        layer=new TextureView(parent.getContext());
        layer.setOpaque(false);
        layer.setVisibility(View.GONE);
        layer.setSurfaceTextureListener(this);
        parent.addView(layer);
        host=parent;
        parent.addOnLayoutChangeListener(resize);
    }

    // Continuous slow frames mean input is competing with the 3D layer.
    // Resize just this surface once per session, keeping the camera, touch
    // targets and HUD at native size and preserving the projection aspect.
    private void fitSurface(int width,int height) {
        if (width<=0 || height<=0) return;
        float ratio=Math.min(1f,(gpuBusy ? 480f:640f)/Math.min(width,height));
        int w=Math.round(width*ratio), h=Math.round(height*ratio);
        layer.setPivotX(0);
        layer.setPivotY(0);
        layer.setScaleX(width/(float)w);
        layer.setScaleY(height/(float)h);
        if (w!=layer.getLayoutParams().width || h!=layer.getLayoutParams().height)
            layer.setLayoutParams(new FrameLayout.LayoutParams(w,h));
    }

    private void checkFrameBudget(double now) {
        if (host==null || !layer.isShown()) return;
        double dt=now-lastDraw;
        lastDraw=now;
        if (dt<=0 || dt>.35 || paused) { slowFrames=0; return; }
        slowFrames=dt>.042 ? slowFrames+1 : Math.max(0,slowFrames-1);
        if (!reducedResolution && (gpuBusy || slowFrames>=10) && Math.min(host.getWidth(),host.getHeight())>480) {
            reducedResolution=true;
            // draw() can run during onDraw. Layout belongs to the next traversal.
            layer.post(()->{ if (host!=null) fitSurface(host.getWidth(),host.getHeight()); });
        }
    }

    void visible(boolean active) {
        if (layer!=null) layer.setVisibility(active ? View.VISIBLE:View.GONE);
    }

    void select(Game.Weapon next) {
        generation++;
        weapon=next;
        aim=0;
        kick=reload=-10;
    }

    void animate(boolean charging, boolean fired, double now) {
        if (fired) kick=now;
        if (charging && !weapon.lob()) reload=now;
    }

    void droneRange(int index,float depth,float zoom) {
        bots[DRONE_DEPTH+index]=depth;
        bots[DRONE_ZOOM]=zoom;
    }

    void drone(int index, float x, float y, float scale) {
        drone(index,x,y,scale,.43f,0);
    }

    void drone(int index,float x,float y,float scale,float heading,float elevation) {
        bots[DRONE_ANGLES+2*index]=heading;
        bots[DRONE_ANGLES+2*index+1]=elevation;
        bots[3*index]=x;
        bots[3*index+1]=y;
        bots[3*index+2]=scale;
    }

    // Keep only the latest pose if the GPU falls behind.
    void draw(float w,float h,double now,boolean aimed,int ammo) {
        draw(w,h,now,aimed,ammo,gait.moving(now));
    }

    synchronized void draw(float w,float h,double now,boolean aimed,int ammo,boolean walking) {
        float step=(float)Math.min(1,Math.max(0,(now-last)*7));
        aim=aimed ? Math.min(1,aim+step):Math.max(0,aim-step);
        last=now;
        if (worker!=null && layer.isAvailable()) {
            checkFrameBudget(now);
            newest=new Frame(weapon,ammo,now,now-kick,now-reload,aim,w,h,bots.clone(),cover,layer.getWidth(),layer.getHeight(),
                    generation,walking,aimed,paused,!android.animation.ValueAnimator.areAnimatorsEnabled(),inspect,sprint,
                    bankAt(android.os.SystemClock.elapsedRealtimeNanos()/1e9));
            if (!queued) {
                queued=true;
                worker.post(this::render);
            }
        }
        cover=null;
        java.util.Arrays.fill(bots,0);
    }

    // Fence the last submitted frame without blocking the UI thread.
    void afterRender(Runnable callback) {
        if (worker!=null) worker.post(callback);
    }

    private void render() {
        Frame frame;
        synchronized(this) { queued=false; frame=newest; }
        if (renderer==null || frame==null) return;
        long start=System.nanoTime();
        renderer.draw(frame);
        eglSwapBuffers(display,surface);
        slowRenders=System.nanoTime()-start>33_333_333L ? slowRenders+1 : Math.max(0,slowRenders-1);
        if (!gpuBusy && slowRenders>=8) {
            gpuBusy=true;
            layer.post(()->{ if(host!=null && reducedResolution) fitSurface(host.getWidth(),host.getHeight()); });
        }
    }

    private void open(SurfaceTexture target) {
        display=eglGetDisplay(EGL_DEFAULT_DISPLAY);
        int[] count=new int[1];
        int[] attrs={EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,EGL_SURFACE_TYPE,EGL_WINDOW_BIT,
                EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,EGL_DEPTH_SIZE,16,EGL_NONE};
        EGLConfig[] configs=new EGLConfig[1];
        if (!eglInitialize(display,null,0,null,0) ||
                !eglChooseConfig(display,attrs,0,configs,0,1,count,0) || count[0]==0) return;
        context=eglCreateContext(display,configs[0],EGL_NO_CONTEXT,new int[]{EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE},0);
        surface=eglCreateWindowSurface(display,configs[0],target,new int[]{EGL_NONE},0);
        if (eglMakeCurrent(display,surface,surface,context)) renderer=new ModelRenderer(resources.getAssets());
    }

    @Override public void onSurfaceTextureAvailable(SurfaceTexture target, int w, int h) {
        if (worker==null) {
            HandlerThread thread=new HandlerThread("Popback models");
            thread.start();
            worker=new Handler(thread.getLooper());
        }
        worker.post(() -> open(target));
    }

    @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture target) {
        // Dispose on the same GL queue, even during fast background/foreground changes.
        Handler old=worker;
        // Retain one queue for both window teardown and the next surface.
        old.post(() -> {
            renderer=null;
            eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
            if (surface!=null) eglDestroySurface(display,surface);
            if (context!=null) eglDestroyContext(display,context);
            eglTerminate(display);
            eglReleaseThread();
            target.release();
        });
        return false;
    }
    void close() {
        if (layer==null) return;
        if (host!=null) host.removeOnLayoutChangeListener(resize);
        host=null;
        if (layer.getParent() instanceof FrameLayout parent) parent.removeView(layer);
        if (worker!=null) worker.getLooper().quitSafely();
    }
    @Override public void onSurfaceTextureSizeChanged(SurfaceTexture target,int w,int h) {}
    @Override public void onSurfaceTextureUpdated(SurfaceTexture target) {}
}
