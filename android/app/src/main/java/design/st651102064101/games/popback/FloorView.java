package design.st651102064101.games.popback;

import android.opengl.GLES11Ext;
import android.opengl.GLES20;
import android.opengl.GLSurfaceView;
import android.opengl.Matrix;
import android.view.Surface;
import com.google.ar.core.Anchor;
import com.google.ar.core.Camera;
import com.google.ar.core.Config;
import com.google.ar.core.Coordinates2d;
import com.google.ar.core.Frame;
import com.google.ar.core.HitResult;
import com.google.ar.core.Plane;
import com.google.ar.core.Session;
import com.google.ar.core.TrackingState;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

// The background stays on the GPU. Only copy a local frame if no native depth is available.
final class FloorView extends GLSurfaceView implements GLSurfaceView.Renderer {
    private static final float[] QUAD = {-1,-1,1,-1,-1,1,1,1};
    private static final int EXTERNAL = GLES11Ext.GL_TEXTURE_EXTERNAL_OES;
    private final FloatBuffer vertices = buffer(), uv = buffer();
    private final float[] tex = new float[8];
    private final Session session;
    private final MainActivity owner;
    private final Lens duel;
    private final boolean depthMode;
    private final CoverStream visualCover;
    private int cameraAngle = 90;
    private long exposure;
    private double lastLight=-1;
    private final Sight.LowLight dim=new Sight.LowLight();
    private int program, texture, xy, st, width, height;
    private volatile boolean closed;
    private Anchor anchor;
    volatile Sample latest;
    volatile float zoom = 1;
    private int zoomUniform;
    record Sample(double at, boolean tracked, float[] eye, float[] matrix, float[] base,
                  boolean anchored, float obstacle, SurfaceMarks.Surface surface,CoverDepth cover) {
        Sample(double at,boolean tracked,float[] eye,float[] matrix,float[] base,boolean anchored,
               float obstacle,SurfaceMarks.Surface surface) {
            this(at,tracked,eye,matrix,base,anchored,obstacle,surface,null);
        }
    }

    FloorView(MainActivity owner, Session session) { this(owner,session,null); }

    FloorView(MainActivity owner, Session session,Lens duel) {
        super(owner);
        this.duel = duel;
        visualCover=duel==null ? new CoverStream(owner.getAssets()) : null;
        depthMode = session.isDepthModeSupported(Config.DepthMode.AUTOMATIC);
        try {
            var cameras=owner.getSystemService(android.hardware.camera2.CameraManager.class);
            Integer angle=cameras.getCameraCharacteristics(session.getCameraConfig().getCameraId())
                    .get(android.hardware.camera2.CameraCharacteristics.SENSOR_ORIENTATION);
            if (angle!=null) cameraAngle=angle;
        } catch (Exception ignored) { }
        this.owner = owner;
        this.session = session;
        Config config = session.getConfig();
        if (depthMode) config.setDepthMode(Config.DepthMode.AUTOMATIC);
        config.setPlaneFindingMode(Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL);
        config.setFocusMode(Config.FocusMode.AUTO);
        session.configure(config);
        setEGLContextClientVersion(2);
        setPreserveEGLContextOnPause(true);
        setRenderer(this);
    }

    // Sample the luma channel even while tracking is unavailable. The AR light
    // estimate alone may keep its previous value when a lens is covered.
    private void checkLight(Frame frame) {
        double now=Game.clock();
        if (now-lastLight<.1) return;
        lastLight=now;
        double light;
        try (var image=frame.acquireCameraImage()) {
            var plane=image.getPlanes()[0];
            ByteBuffer y=plane.getBuffer();
            int sum=0;
            for (int row=1;row<=6;row++) for(int x=1;x<=8;x++)
                sum+=y.get(y.position()+(row*image.getHeight()/7)*plane.getRowStride()+
                        (x*image.getWidth()/9)*plane.getPixelStride())&255;
            light=sum/(48.*255);
        } catch (com.google.ar.core.exceptions.NotYetAvailableException | RuntimeException unavailable) {
            if(frame.getLightEstimate().getState()!=com.google.ar.core.LightEstimate.State.VALID) return;
            light=frame.getLightEstimate().getPixelIntensity();
        }
        if (!closed) owner.dark=dim.sample(light,now);
    }

    // Discard the old world point on the render thread before asking the
    // HUD to wait for the next camera pose, including when the player turned.
    void recenter(Runnable ready) {
        queueEvent(() -> {
            if (closed) return;
            if (anchor!=null) anchor.detach();
            anchor=null;
            if(visualCover!=null) visualCover.reset();
            latest=null;
            post(() -> { if (!closed) ready.run(); });
        });
    }

    void torch(boolean enabled) {
        queueEvent(() -> {
            if (closed) return;
            try {
                Config config = session.getConfig();
                config.setFlashMode(enabled ? Config.FlashMode.TORCH : Config.FlashMode.OFF);
                session.configure(config);
            } catch (RuntimeException unavailable) {
                post(() -> { if (!closed) owner.torchFailed(); });
            }
        });
    }

    void close() {
        closed = true;
        onPause();
        if(visualCover!=null) visualCover.close();
        if (anchor != null) anchor.detach();
        session.pause();
        session.close();
    }

    private static FloatBuffer buffer() {
        return ByteBuffer.allocateDirect(32).order(ByteOrder.nativeOrder()).asFloatBuffer();
    }

    private static int shader(int type, String src) {
        int shader = GLES20.glCreateShader(type);
        GLES20.glShaderSource(shader, src);
        GLES20.glCompileShader(shader);
        return shader;
    }

    @Override public void onSurfaceCreated(GL10 gl, EGLConfig config) {
        if (closed) return;
        int[] textures = new int[1];
        GLES20.glGenTextures(1,textures,0);
        texture = textures[0];
        GLES20.glBindTexture(EXTERNAL,texture);
        GLES20.glTexParameteri(EXTERNAL,GLES20.GL_TEXTURE_MIN_FILTER,GLES20.GL_LINEAR);
        GLES20.glTexParameteri(EXTERNAL,GLES20.GL_TEXTURE_MAG_FILTER,GLES20.GL_LINEAR);
        GLES20.glTexParameteri(EXTERNAL,GLES20.GL_TEXTURE_WRAP_S,GLES20.GL_CLAMP_TO_EDGE);
        GLES20.glTexParameteri(EXTERNAL,GLES20.GL_TEXTURE_WRAP_T,GLES20.GL_CLAMP_TO_EDGE);
        session.setCameraTextureName(textures[0]);
        int vertex = shader(GLES20.GL_VERTEX_SHADER,
                "attribute vec2 xy, st; uniform float zoom; varying vec2 uv; void main(){ uv=st; gl_Position=vec4(xy*zoom,0.,1.); }");
        int fragment = shader(GLES20.GL_FRAGMENT_SHADER,
                "#extension GL_OES_EGL_image_external : require\nprecision mediump float; " +
                "uniform samplerExternalOES camera; varying vec2 uv; void main(){gl_FragColor=texture2D(camera,uv);}");
        program = GLES20.glCreateProgram();
        GLES20.glAttachShader(program,vertex);
        GLES20.glAttachShader(program,fragment);
        GLES20.glLinkProgram(program);
        GLES20.glDeleteShader(vertex);
        GLES20.glDeleteShader(fragment);
        zoomUniform = GLES20.glGetUniformLocation(program,"zoom");
        xy = GLES20.glGetAttribLocation(program,"xy");
        st = GLES20.glGetAttribLocation(program,"st");
        GLES20.glUseProgram(program);
        GLES20.glUniform1i(GLES20.glGetUniformLocation(program,"camera"),0);
        vertices.put(QUAD).position(0);
    }

    @Override public void onSurfaceChanged(GL10 gl,int w,int h) {
        width = w;
        height = h;
        GLES20.glViewport(0,0,w,h);
    }

    @Override public void onDrawFrame(GL10 gl) {
        if (closed || width == 0 || height == 0) return;
        try {
            int rotation = getDisplay() == null ? Surface.ROTATION_90 : getDisplay().getRotation();
            session.setDisplayGeometry(rotation,width,height);
            Frame frame = session.update();
            if (frame.getTimestamp() == 0) return;
            if (duel==null && exposure!=frame.getTimestamp()) checkLight(frame);
            frame.transformCoordinates2d(Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES,
                    QUAD,Coordinates2d.TEXTURE_NORMALIZED,tex);
            uv.put(tex).position(0);
            GLES20.glUseProgram(program);
            GLES20.glUniform1f(zoomUniform,zoom);
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0);
            GLES20.glBindTexture(EXTERNAL,texture);
            GLES20.glVertexAttribPointer(xy,2,GLES20.GL_FLOAT,false,0,vertices);
            GLES20.glVertexAttribPointer(st,2,GLES20.GL_FLOAT,false,0,uv);
            GLES20.glEnableVertexAttribArray(xy);
            GLES20.glEnableVertexAttribArray(st);
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP,0,4);
            // Rendering is independent of inference. Skip depth acquisition, plane raycasts
            // and matrix allocation for frames the duel detector cannot consume.
            if (exposure==frame.getTimestamp() || (duel!=null && !duel.available())) return;
            exposure=frame.getTimestamp();
            try (android.media.Image depth = acquireDepth(frame)) {
                float surface=duel!=null ? Lens.depth(depth,.5,.5) : 0;
                CoverDepth cover=null;
                if (visualCover!=null && depth==null && !owner.dark) {
                    cover=visualCover.practice(frame,(cameraAngle+360-rotation*90)%360,QUAD);
                    if(cover!=null) surface=cover.metres(0,0);
                } else if(visualCover!=null) visualCover.reset();
                if (duel==null && depth!=null) {
                    var plane=depth.getPlanes()[0];
                    cover=CoverDepth.copy(depth.getWidth(),depth.getHeight(),plane.getBuffer(),
                            plane.getRowStride(),plane.getPixelStride(),tex);
                    // Same nearest texel under the reticle as the fragment shader, even
                    // with a cropped or rotated camera preview.
                    surface=cover.metres(0,0);
                }
                latest = sample(frame,surface,cover);
                if (duel != null) {
                    try (android.media.Image image=frame.acquireCameraImage()) {
                        Camera camera=frame.getCamera();
                        float[] back=camera.getPose().getZAxis();
                        int orientation = (cameraAngle+360-rotation*90)%360;
                        float[] focal=camera.getImageIntrinsics().getFocalLength();
                        float ratio=orientation%180==0 ? focal[0]/image.getWidth() : focal[1]/image.getHeight();
                        double capture=Game.clock()-Math.max(0,(System.nanoTime()-frame.getTimestamp())/1e9);
                        // ARCore may use a different monotonic time base. Reject delayed results on receipt as well.
                        float[] eye=latest.eye();
                        RoomSpace.Frame pose = new RoomSpace.Frame(eye[0],eye[1],eye[2],Math.atan2(-back[0],back[2]),
                                ratio,owner.north(),latest.obstacle(),0,latest.tracked());
                        duel.world(image,depth,orientation,capture,pose,owner);
                    } catch (com.google.ar.core.exceptions.NotYetAvailableException wait) { }
                }
            }
        } catch (Exception e) {
            if (!closed) {
                closed = true;
                post(() -> owner.trainingFailed(this));
            }
        }
    }

    private android.media.Image acquireDepth(Frame frame) {
        if (depthMode && frame.getCamera().getTrackingState()==TrackingState.TRACKING) {
            try { return frame.acquireDepthImage16Bits(); }
            catch (com.google.ar.core.exceptions.NotYetAvailableException ignored) { }
        }
        return null;
    }

    boolean recentAnalysis() { return duel!=null && duel.analyzed(); }
    boolean depthEnabled() { return depthMode; }

    static float[] origin(float[] eye,float[] back) {
        if(Math.hypot(back[0],back[2])<=.35) return null;
        return new float[]{eye[0]-2*back[0],eye[1]-2*back[1]-.95f,eye[2]-2*back[2]};
    }

    private Sample sample(Frame frame,float surface,CoverDepth cover) {
        Camera camera = frame.getCamera();
        float[] eye = camera.getPose().getTranslation();
        float[] view = new float[16], projection = new float[16], matrix = new float[16];
        camera.getViewMatrix(view,0);
        camera.getProjectionMatrix(projection,0,.05f,50f);
        Matrix.multiplyMM(matrix,0,projection,0,view,0);
        boolean tracked = camera.getTrackingState() == TrackingState.TRACKING;
        float obstacle = Float.POSITIVE_INFINITY;
        float[] base = null;
        SurfaceMarks.Surface mark=null;
        if (tracked) {
            for (HitResult hit : frame.hitTest(width*.5f,height*.5f)) {
                if (!(hit.getTrackable() instanceof Plane plane) || !plane.isPoseInPolygon(hit.getHitPose())) continue;
                obstacle = hit.getDistance();
                var pose=hit.getHitPose();
                if (obstacle>=.22f && obstacle<=12)
                    mark=new SurfaceMarks.Surface(pose.getTranslation(),pose.getXAxis(),pose.getZAxis());
                break;
            }
        }
        // No floor hit or placement tap required. Retain hit tests above for decals.
        if (duel==null && tracked && anchor==null && !owner.dark) {
            float[] point=origin(eye,camera.getPose().getZAxis());
            if (point!=null) {
                try { anchor=session.createAnchor(com.google.ar.core.Pose.makeTranslation(point)); }
                catch (com.google.ar.core.exceptions.NotTrackingException wait) { tracked=false; }
            }
        }
        if (anchor != null) {
            tracked &= anchor.getTrackingState() == TrackingState.TRACKING;
            base = anchor.getPose().getTranslation();
        }
        if (surface>0 && tracked) {
            if (duel!=null && surface>=.22f && surface<=12 && surface+.06f<obstacle) {
                var pose=camera.getDisplayOrientedPose();
                float[] point=pose.transformPoint(new float[]{0,0,-surface});
                mark=new SurfaceMarks.Surface(point,pose.getXAxis(),pose.getYAxis());
            }
            obstacle=Math.min(surface,obstacle);
        }
        return new Sample(Game.clock(),tracked,eye,matrix,base,anchor!=null,obstacle,mark,cover);
    }
}
