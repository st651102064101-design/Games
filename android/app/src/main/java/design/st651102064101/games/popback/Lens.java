package design.st651102064101.games.popback;

import android.graphics.Bitmap;
import android.hardware.display.DisplayManager;
import android.os.Handler;
import android.os.Looper;
import android.util.Size;
import android.view.Display;
import androidx.activity.ComponentActivity;
import androidx.camera.core.Camera;
import androidx.camera.core.CameraSelector;
import androidx.camera.core.ImageAnalysis;
import androidx.camera.core.ImageProxy;
import androidx.camera.core.Preview;
import androidx.camera.core.resolutionselector.ResolutionSelector;
import androidx.camera.core.resolutionselector.ResolutionStrategy;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.camera.view.PreviewView;
import com.google.common.util.concurrent.ListenableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

// One back camera stream. All image processing and detector lifetime stay on one worker.
final class Lens implements AutoCloseable, DisplayManager.DisplayListener {
    interface Listener {
        void scanned(Room room);
        void sample(Sight sight);
        void failed(String message);
        default void torchFailed() {}
        default void cameraInterrupted() {}
    }

    private final ComponentActivity owner;
    private final PreviewView view;
    private final Listener listener;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final DisplayManager displays;
    private final Scanner scanner = new Scanner();
    private ProcessCameraProvider provider;
    private ImageAnalysis analysis;
    private Preview preview;
    private Camera camera;
    private Sight.Detector detector;
    private volatile boolean aiming, closed, processing;
    private volatile boolean fallback;
    private volatile double lastAnalyzed = -1;
    boolean analyzed() { return Game.clock()-lastAnalyzed < .75; }
    private int[] colors;

    private boolean found, drill;
    private boolean pairing;
    private int generation;
    private int active;

    void resumeTracking() {
        worker.execute(() -> { if (detector != null) detector.resume(); });
    }

    void identify(boolean drill) {
        int id = ++generation;
        worker.execute(() -> {
            pairing = true;
            this.drill = drill;
            if (detector != null) detector.reset();
            active = id;
        });
    }

    Lens(ComponentActivity owner, PreviewView view, Listener listener) {
        this.owner = owner;
        this.view = view;
        this.listener = listener;
        displays = owner.getSystemService(DisplayManager.class);
    }

    void start() {
        displays.registerDisplayListener(this, main);
        ListenableFuture<ProcessCameraProvider> future = ProcessCameraProvider.getInstance(owner);
        future.addListener(() -> {
            if (closed) return;
            try {
                provider = future.get();
                // Limit exposure delay on dark scenes, including a phone resting on a table.
                preview = new Preview.Builder().setTargetFrameRate(new android.util.Range<>(30,30)).build();
                preview.setSurfaceProvider(view.getSurfaceProvider());
                analysis = new ImageAnalysis.Builder()
                        .setResolutionSelector(new ResolutionSelector.Builder().setResolutionStrategy(
                                new ResolutionStrategy(new Size(960, 720),
                                        ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)).build())
                        .setOutputImageRotationEnabled(true)
                        .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .build();
                updateRotation();
                analysis.setAnalyzer(worker, this::analyze);
                camera = provider.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis);
                camera.getCameraInfo().getCameraState().observe(owner, state -> {
                    if (closed || state.getError() == null) return;
                    if (state.getError().getType() == androidx.camera.core.CameraState.ErrorType.RECOVERABLE) {
                        listener.cameraInterrupted();
                    } else {
                        main.post(() -> {
                            if (!closed) listener.failed("เปิดกล้องไม่ได้ ลองปิดแอปอื่นที่ใช้กล้อง");
                        });
                    }
                });
            } catch (Exception e) {
                listener.failed("เปิดกล้องหลังไม่ได้ ลองปิดแอปอื่นที่ใช้กล้อง");
            }
        }, owner.getMainExecutor());
    }

    void aim() { aiming = true; fallback = true; }
    boolean available() { return !closed && !processing && !fallback; }

    static float depth(android.media.Image map,double x,double y) {
        if (map==null) return 0;
        var plane=map.getPlanes()[0];
        var bytes=plane.getBuffer().order(java.nio.ByteOrder.nativeOrder());
        int u=(int)(x*map.getWidth()), v=(int)(y*map.getHeight());
        if (u<1 || v<1 || u+1>=map.getWidth() || v+1>=map.getHeight()) return 0;
        int[] values=new int[9];
        int n=0;
        for (int i=v-1;i<=v+1;i++) for (int j=u-1;j<=u+1;j++) {
            int z=bytes.getShort(i*plane.getRowStride()+j*plane.getPixelStride())&65535;
            if (z>50 && z<12000) values[n++]=z;
        }
        java.util.Arrays.sort(values,0,n);
        return n>=5 ? values[n/2]*.001f : 0;
    }

    // Only one analysis buffer can be outstanding. Copy YUV before ARCore releases
    // the image. Respect padded rows, pixel strides and both landscape orientations.
    void world(android.media.Image image,android.media.Image depth,int rotation,double captured,
               RoomSpace.Frame pose,MainActivity activity) {
        int w=image.getWidth(), h=image.getHeight();
        int step=w>1200 ? 2 : 1;
        w/=step; h/=step;
        int width=rotation%180==0 ? w:h, height=rotation%180==0 ? h:w;
        if (colors==null || colors.length!=w*h) colors=new int[w*h];
        var planes=image.getPlanes();
        var luma=planes[0].getBuffer();
        var u=planes[1].getBuffer();
        var v=planes[2].getBuffer();
        int ys=planes[0].getRowStride(), cs=planes[1].getRowStride(), ps=planes[1].getPixelStride();
        for (int row=0;row<h;row++) for (int col=0;col<w;col++) {
            int a=row*step, b=col*step, index=(a/2)*cs+(b/2)*ps;
            int l=298*((luma.get(a*ys+b)&255)-16)+128;
            int cb=(u.get(index)&255)-128, cr=(v.get(index)&255)-128;
            int r=Math.min(255,Math.max(0,(l+409*cr)>>8));
            int g=Math.min(255,Math.max(0,(l-100*cb-208*cr)>>8));
            int blue=Math.min(255,Math.max(0,(l+516*cb)>>8));
            int out=switch (rotation) {
                case 90 -> col*h+h-row-1;
                case 180 -> w*h-1-row*w-col;
                case 270 -> (w-col-1)*h+row;
                default -> row*w+col;
            };
            colors[out]=0xff000000|(r<<16)|(g<<8)|blue;
        }
        // MPImage owns and recycles the source bitmap on close.
        Bitmap cameraFrame=Bitmap.createBitmap(colors,width,height,Bitmap.Config.ARGB_8888);
        // Snapshot depth locally. The worker samples the shoulder in this exact exposure.
        final int dw=depth==null?0:depth.getWidth(), dh=depth==null?0:depth.getHeight();
        short[] mm=new short[dw*dh];
        if (depth!=null) {
            var plane=depth.getPlanes()[0];
            var bytes=plane.getBuffer().order(java.nio.ByteOrder.nativeOrder());
            for(int row=0;row<dh;row++) for(int col=0;col<dw;col++)
                mm[row*dw+col]=bytes.getShort(row*plane.getRowStride()+col*plane.getPixelStride());
        }
        processing=true;
        worker.execute(() -> {
            try {
                if (closed || fallback) return;
                if (detector==null) detector=new Sight.Detector(owner.getApplicationContext());
                int id=active;
                Sight sight=detector.detect(cameraFrame,captured,pairing,false);
                lastAnalyzed=captured;
                if (sight.verified()) pairing=false;
                double torso=0;
                if (sight.shoulder()!=null && dw>0) {
                    double x=sight.shoulder().x, y=sight.shoulder().y+sight.span()*sight.aspect()*.18;
                    int ix=(int)(dw*switch(rotation) {case 90-> y; case 180->1-x; case 270->1-y; default->x;});
                    int iy=(int)(dh*switch(rotation) {case 90-> 1-x; case 180->1-y; case 270->x; default->y;});
                    if (ix>0 && ix<dw-1 && iy>0 && iy<dh-1) {
                        int[] values=new int[9];
                        int count=0;
                        for (int v0=iy-1; v0<=iy+1; v0++) for (int u0=ix-1; u0<=ix+1; u0++) {
                            int z=mm[v0*dw+u0]&65535;
                            if (z>50 && z<12000) values[count++]=z;
                        }
                        if (count>=5) {
                            java.util.Arrays.sort(values,0,count);
                            torso=values[count/2]*.001;
                        }
                    }
                }
                var geometry=new RoomSpace.Frame(pose.x(),pose.y(),pose.z(),pose.yaw(),pose.focal(),
                        pose.north(),pose.front(),torso,pose.tracked());
                main.post(() -> { if (!closed && !fallback && generation==id) activity.worldSample(sight,geometry); });
            } catch (RuntimeException | LinkageError error) {
                main.post(() -> { if (!closed) listener.failed("กล้องวิเคราะห์ภาพไม่ได้"); });
            } finally { processing=false; }
        });
    }

    boolean hasTorch() { return camera != null && camera.getCameraInfo().hasFlashUnit(); }

    boolean torchOn() {
        return camera != null && Integer.valueOf(androidx.camera.core.TorchState.ON)
                .equals(camera.getCameraInfo().getTorchState().getValue());
    }

    void torch(boolean enable) {
        if (!hasTorch()) return;
        var request = camera.getCameraControl().enableTorch(enable);
        request.addListener(() -> {
            try { request.get(); }
            catch (Exception failed) { if (!closed && enable) listener.torchFailed(); }
        },owner.getMainExecutor());
    }

    private void analyze(ImageProxy proxy) {
        try {
            if (closed || (found && !aiming)) return;
            // CameraX timestamps use either elapsed realtime or a monotonic camera clock.
            double now = Game.clock();
            double stamp = proxy.getImageInfo().getTimestamp()/1e9;
            double age = stamp > System.nanoTime()/1e9 ? now-stamp : System.nanoTime()/1e9-stamp;
            double captured = now - Math.max(0,age);
            Bitmap frame = proxy.toBitmap();
            try {
                if (!aiming) {
                    Room room = scanner.scan(frame);
                    if (room != null) {
                        found = true;
                        main.post(() -> { if (!closed) listener.scanned(room); });
                    }
                } else {
                    if (detector == null) detector = new Sight.Detector(owner.getApplicationContext());
                    int id = active;
                    Sight sight = detector.detect(frame,captured,pairing,drill);
                    lastAnalyzed=captured;
                    if (sight.verified()) pairing = false;
                    main.post(() -> { if (!closed && generation == id) listener.sample(sight); });
                }
            } finally {
                frame.recycle();
            }
        } catch (RuntimeException | LinkageError e) {
            main.post(() -> { if (!closed) listener.failed("ประมวลผลภาพไม่ได้ กรุณาลองเปิดกล้องใหม่"); });
        } finally {
            proxy.close();
        }
    }

    private void updateRotation() {
        Display display = view.getDisplay();
        if (display == null || analysis == null) return;
        analysis.setTargetRotation(display.getRotation());
        preview.setTargetRotation(display.getRotation());
    }

    @Override public void onDisplayChanged(int displayId) { updateRotation(); }
    @Override public void onDisplayAdded(int id) {}
    @Override public void onDisplayRemoved(int id) {}

    @Override public void close() {
        if (closed) return;
        closed = true;
        displays.unregisterDisplayListener(this);
        if (camera != null) camera.getCameraInfo().getCameraState().removeObservers(owner);
        if (analysis != null) analysis.clearAnalyzer();
        if (provider != null && analysis != null) provider.unbind(preview, analysis);
        worker.execute(() -> { if (detector != null) detector.close(); });
        worker.shutdown();
    }
}
