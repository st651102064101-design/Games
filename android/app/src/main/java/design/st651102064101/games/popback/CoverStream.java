package design.st651102064101.games.popback;

import android.content.res.AssetManager;
import android.graphics.Bitmap;
import android.media.Image;
import com.google.ar.core.Coordinates2d;
import com.google.ar.core.Frame;
import com.google.ar.core.TrackingState;
import java.nio.channels.FileChannel;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import static design.st651102064101.games.popback.MonocularCover.*;

// One owner (GL for practice, Lens.worker for multiplayer) and one bounded
// inference worker. Do not queue images or retain ARCore frames past capture.
final class CoverStream implements AutoCloseable {
    private final AssetManager assets;
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final Lens.PlaneCopy[] planes={new Lens.PlaneCopy(), new Lens.PlaneCopy(), new Lens.PlaneCopy()};
    private final int[] rgb=new int[N];
    private volatile boolean busy,failed;
    private volatile Result result;
    private int generation;
    private boolean personVisible;
    private double next;
    private MonocularCover model;
    private record Result(int generation,double at,int rotation,float[] eye,float[] quaternion,
                          int[] signature,Estimate estimate) {}

    private final android.os.PowerManager power;
    private int frames;
    private double window,interval=.11;
    CoverStream(android.content.Context context) {
        assets=context.getAssets();
        power=context.getSystemService(android.os.PowerManager.class);
    }

    private void budget(double now) {
        frames++;
        double elapsed=now-window;
        if(elapsed<1) return;
        boolean hot=android.os.Build.VERSION.SDK_INT>=29 && power!=null &&
            power.getCurrentThermalStatus()>=android.os.PowerManager.THERMAL_STATUS_SEVERE;
        double fps=frames/elapsed;
        if(hot || (elapsed<2 && fps<20)) interval=.18;
        else if(fps>25 || elapsed>=2) interval=.11;
        window=now;
        frames=0;
    }

    static MonocularCover open(AssetManager assets) throws Exception {
        try(var file=assets.openFd("cover.onnx"); var stream=file.createInputStream()) {
            var bytes=stream.getChannel().map(FileChannel.MapMode.READ_ONLY,file.getStartOffset(),file.getLength());
            return new MonocularCover(bytes);
        }
    }

    void reset() {
        generation++;
        personVisible=false;
        next=0;
        result=null;
    }

    private void schedule(double at,int rotation,float[] eye,float[] quaternion,int[] signature,
                          float[] uv,float[] features,Runnable prepare) {
        int token=generation;
        busy=true;
        next=at+interval;
        worker.execute(() -> {
            try {
                if(model==null) model=open(assets);
                if(Game.clock()-at>.22) return;
                prepare.run();
                var estimate=model.predict(rgb,uv,features);
                var old=result;
                if(eye!=null && old!=null && old.eye!=null && old.generation==token &&
                        old.rotation==rotation && aligned(at-old.at,eye,quaternion,old.eye,old.quaternion))
                    stabilize(estimate,old.estimate);
                result=estimate==null ? null : new Result(token,at,rotation,eye,quaternion,signature,estimate);
            } catch(Exception | LinkageError unavailable) {
                failed=true;
                result=null;
                android.util.Log.w("Popback","AI cover unavailable, retaining native checks",unavailable);
            } finally { busy=false; }
        });
    }

    // Cover coordinates are in the uncropped UPRIGHT image. Use the camera's
    // image-coordinate transform, not the GPU texture UVs or display aspect.
    CoverDepth practice(Frame frame,int rotation,float[] corners) {
        var camera=frame.getCamera();
        if(failed || camera.getTrackingState()!=TrackingState.TRACKING) {
            reset();
            return null;
        }
        double now=Game.clock();
        budget(now);
        double age=Math.max(0,(System.nanoTime()-frame.getTimestamp())/1e9);
        // Some camera clocks use elapsedRealtime throughout suspend. Check both.
        if(age>.22 && Math.abs(now-frame.getTimestamp()/1e9)<.22) age=now-frame.getTimestamp()/1e9;
        if(age>.22) {
            reset();
            return null;
        }
        var pose=camera.getPose();
        float[] eye=pose.getTranslation(), q=pose.getRotationQuaternion();
        if(!busy && now>=next) {
            try(Image image=frame.acquireCameraImage()) {
                int w=image.getWidth(), h=image.getHeight();
                var src=image.getPlanes();
                for(int i=0;i<3;i++) planes[i].copy(src[i]);
                float[] uv=new float[8];
                frame.transformCoordinates2d(Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES,
                        corners,Coordinates2d.IMAGE_NORMALIZED,uv);
                for(int i=0;i<8;i+=2) rotate(uv,i,rotation);
                float[] features=features(frame,rotation,w,h);
                schedule(now-age,rotation,eye,q,null,uv,features,()->resize(w,h,rotation));
            } catch (com.google.ar.core.exceptions.NotYetAvailableException | RuntimeException unavailable) {
                next=now+.08;
            }
        }
        var last=result;
        if(last==null || last.generation!=generation || last.rotation!=rotation ||
                !aligned(now-last.at,eye,q,last.eye,last.quaternion)) return null;
        return last.estimate.depth();
    }

    static boolean aligned(double age,float[] eye,float[] q,float[] previous,float[] previousQ) {
        float distance=0, dot=0;
        for(int i=0;i<3;i++) distance+=(eye[i]-previous[i])*(eye[i]-previous[i]);
        for(int i=0;i<4;i++) dot+=q[i]*previousQ[i];
        return age>=0 && age<=.22 && distance<.035f*.035f && Math.abs(dot)>.9998f;
    }

    static void rotate(float[] values,int i,int rotation) {
        float x=values[i],y=values[i+1];
        switch(rotation) {
            case 90 -> { values[i]=1-y; values[i+1]=x; }
            case 180 -> { values[i]=1-x; values[i+1]=1-y; }
            case 270 -> { values[i]=y; values[i+1]=1-x; }
        }
    }

    private void resize(int w,int h,int rotation) {
        for(int y=0;y<H;y++) for(int x=0;x<W;x++) {
            int col=(rotation==0 ? x : rotation==180 ? W-1-x : rotation==90 ? y : H-1-y);
            int row=(rotation==0 ? y : rotation==180 ? H-1-y : rotation==90 ? W-1-x : x);
            int a=(2*col+1)*w/(2*(rotation%180==0 ? W : H));
            int b=(2*row+1)*h/(2*(rotation%180==0 ? H : W));
            rgb[y*W+x]=Lens.colorAt(planes,a,b);
        }
    }

    private static float[] features(Frame frame,int rotation,int w,int h) {
        try(var cloud=frame.acquirePointCloud()) {
            var camera=frame.getCamera();
            var intrinsics=camera.getImageIntrinsics();
            var focal=intrinsics.getFocalLength();
            var center=intrinsics.getPrincipalPoint();
            var inverse=camera.getPose().inverse();
            var points=cloud.getPoints();
            float[] data=new float[384],in=new float[3],out=new float[3];
            int n=0;
            while(points.remaining()>=4 && n<data.length) {
                points.get(in);
                if(points.get()<.55f) continue;
                inverse.transformPoint(in,0,out,0);
                float z=-out[2];
                if(!(z>.2f && z<10f)) continue;
                data[n]=(center[0]+focal[0]*out[0]/z)/w;
                data[n+1]=(center[1]-focal[1]*out[1]/z)/h;
                rotate(data,n,rotation);
                if(data[n]>0 && data[n]<1 && data[n+1]>0 && data[n+1]<1) {
                    data[n+2]=z;
                    n+=3;
                }
            }
            return Arrays.copyOf(data,n);
        } catch(RuntimeException unavailable) { return null; }
    }

    // Multiplayer only vetoes an otherwise confirmed hit. Check a thumbnail
    // of the current exposure to reject stale cover after a hand moves away.
    // MediaPipe takes ownership of the Bitmap and can recycle it during
    // detection. Save a small input before handing the frame to MediaPipe.
    int[] capture(Bitmap input,double at) {
        if(failed || !personVisible) return null;
        int[] signature=new int[25];
        for(int i=0;i<signature.length;i++) {
            int c=input.getPixel((i%5+6)*input.getWidth()/16,(i/5+6)*input.getHeight()/16);
            signature[i]=((c>>16&255)+2*(c>>8&255)+(c&255))/4;
        }
        if(!busy && at>=next) {
            Bitmap small=Bitmap.createScaledBitmap(input,W,H,true);
            small.getPixels(rgb,0,W,0,0,W,H);
            if(small!=input) small.recycle();
            schedule(at,0,null,null,signature,new float[]{0,1,1,1,0,0,1,0},null,()->{});
        }
        return signature;
    }

    Sight check(int[] signature,Sight sight) {
        personVisible=sight!=null && sight.shoulder()!=null && sight.fresh(Game.clock()) && sight.span()>=.09f;
        if(!personVisible || signature==null || sight.zone()!=Game.Zone.TORSO) return sight;
        double at=sight.capturedAt();
        var last=result;
        if(last==null || last.generation!=generation || last.at>at || Game.clock()-last.at>.20) return sight;
        int delta=0;
        for(int i=0;i<signature.length;i++) delta+=Math.abs(last.signature[i]-signature[i]);
        if(delta>signature.length*15 || Math.abs(signature[12]-last.signature[12])>22) return sight;
        return last.estimate.coversPlayer(sight.shoulder().x,sight.shoulder().y,sight.span(),sight.aspect())
                ? sight.miss() : sight;
    }

    @Override public void close() {
        worker.execute(()->{
            try { if(model!=null) model.close(); }
            catch(Exception ignored) { }
            result=null;
        });
        worker.shutdown();
    }
}
