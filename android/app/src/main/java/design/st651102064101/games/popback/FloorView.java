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

// Keep camera pixels on the external texture. Only poses and projection data go to the HUD.
final class FloorView extends GLSurfaceView implements GLSurfaceView.Renderer {
    private static final float[] QUAD = {-1,-1,1,-1,-1,1,1,1};
    private static final int EXTERNAL = GLES11Ext.GL_TEXTURE_EXTERNAL_OES;
    private final FloatBuffer vertices = buffer(), uv = buffer();
    private final float[] tex = new float[8];
    private final Session session;
    private final MainActivity owner;
    private final Lens duel;
    private final boolean depthMode;
    private int cameraAngle = 90;
    private long exposure;
    private double dimSince=-1;
    private int program, texture, xy, st, width, height;
    private volatile boolean closed, place;
    private Anchor anchor;
    volatile Sample latest;
    volatile float zoom = 1;
    private int zoomUniform;
    record Sample(double at, boolean tracked, float[] eye, float[] matrix, float[] base,
                  float range, boolean anchored, float obstacle, SurfaceMarks.Surface surface) {}

    FloorView(MainActivity owner, Session session) { this(owner,session,null); }

    FloorView(MainActivity owner, Session session,Lens duel) {
        super(owner);
        this.duel = duel;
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

    void place() { place = true; }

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
            if(duel==null && frame.getLightEstimate().getState()==com.google.ar.core.LightEstimate.State.VALID) {
                float light=frame.getLightEstimate().getPixelIntensity();
                double now=Game.clock();
                if(light<.15) {
                    if(dimSince<0) dimSince=now;
                    if(now-dimSince>.55) owner.dark=true;
                } else if(light>.22) { dimSince=-1;owner.dark=false; }
            }
            if (frame.getTimestamp() == 0) return;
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
            if (duel!=null && (exposure==frame.getTimestamp() || !duel.available())) return;
            try (android.media.Image depth = acquireDepth(frame)) {
                float surface=Lens.depth(depth,.5,.5);
                latest = sample(frame,surface);
                if (duel != null) {
                    exposure=frame.getTimestamp();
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

    private Sample sample(Frame frame,float surface) {
        Camera camera = frame.getCamera();
        float[] eye = camera.getPose().getTranslation();
        float[] view = new float[16], projection = new float[16], matrix = new float[16];
        camera.getViewMatrix(view,0);
        camera.getProjectionMatrix(projection,0,.05f,50f);
        Matrix.multiplyMM(matrix,0,projection,0,view,0);
        boolean tracked = camera.getTrackingState() == TrackingState.TRACKING;
        float range = 0, obstacle = Float.POSITIVE_INFINITY;
        float[] base = null;
        SurfaceMarks.Surface mark=null;
        if (tracked) {
            for (HitResult hit : frame.hitTest(width*.5f,height*.5f)) {
                if (!(hit.getTrackable() instanceof Plane plane) || !plane.isPoseInPolygon(hit.getHitPose())) continue;
                obstacle = hit.getDistance();
                var pose=hit.getHitPose();
                if (obstacle>=.22f && obstacle<=12)
                    mark=new SurfaceMarks.Surface(pose.getTranslation(),pose.getXAxis(),pose.getZAxis());
                if (anchor == null && plane.getType() == Plane.Type.HORIZONTAL_UPWARD_FACING) {
                    float[] pos = hit.getHitPose().getTranslation();
                    float distance = (float)Math.hypot(eye[0]-pos[0],eye[2]-pos[2]);
                    if (distance >= 1 && distance <= 4.5 && eye[1]-pos[1] > .4) {
                        range = distance;
                        base = pos;
                        if (place) anchor = hit.createAnchor();
                    }
                }
                break;
            }
        }
        place = false;
        if (anchor != null) {
            tracked &= anchor.getTrackingState() == TrackingState.TRACKING;
            base = anchor.getPose().getTranslation();
        }
        if (surface>0 && tracked) {
            if (surface>=.22f && surface<=12 && surface+.06f<obstacle) {
                var pose=camera.getDisplayOrientedPose();
                float[] point=pose.transformPoint(new float[]{0,0,-surface});
                mark=new SurfaceMarks.Surface(point,pose.getXAxis(),pose.getYAxis());
            }
            obstacle=Math.min(surface,obstacle);
        }
        return new Sample(Game.clock(),tracked,eye,matrix,base,range,anchor!=null,obstacle,mark);
    }
}
