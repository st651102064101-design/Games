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
    boolean paused;
    private final float[] bots=new float[9];
    private boolean queued;
    private Frame newest;
    record Frame(Game.Weapon weapon, int ammo, double now, double kick, double reload, float aim,
                 float width, float height, float[] bots, int pixelsX, int pixelsY,
                 int generation, boolean walking, boolean aimed, boolean paused, boolean reduced) {}

    Blaster(Resources res) { resources=res; }

    void mount(FrameLayout parent) {
        layer=new TextureView(parent.getContext());
        layer.setOpaque(false);
        layer.setVisibility(View.GONE);
        layer.setSurfaceTextureListener(this);
        parent.addView(layer);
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

    void drone(int index, float x, float y, float scale) {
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
            newest=new Frame(weapon,ammo,now,now-kick,now-reload,aim,w,h,bots.clone(),layer.getWidth(),layer.getHeight(),
                    generation,walking,aimed,paused,!android.animation.ValueAnimator.areAnimatorsEnabled());
            if (!queued) {
                queued=true;
                worker.post(this::render);
            }
        }
        java.util.Arrays.fill(bots,0);
    }

    private void render() {
        Frame frame;
        synchronized(this) { queued=false; frame=newest; }
        if (renderer==null || frame==null) return;
        renderer.draw(frame);
        eglSwapBuffers(display,surface);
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
        if (layer.getParent() instanceof FrameLayout parent) parent.removeView(layer);
        if (worker!=null) worker.getLooper().quitSafely();
    }
    @Override public void onSurfaceTextureSizeChanged(SurfaceTexture target,int w,int h) {}
    @Override public void onSurfaceTextureUpdated(SurfaceTexture target) {}
}
