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
        default void light(boolean dim) {}
        default void cameraInterrupted() {}
        default void analysisFailed() {}
    }

    private final ComponentActivity owner;
    private final PreviewView view;
    private final Listener listener;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService worker = Executors.newSingleThreadExecutor(task ->
        new Thread(() -> {
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_FOREGROUND);
            task.run();
        },"PopbackSight"));
    private final DisplayManager displays;
    private final Scanner scanner = new Scanner();
    private ProcessCameraProvider provider;
    private ImageAnalysis analysis;
    private Preview preview;
    private Camera camera;
    private Sight.Detector detector;
    private final CoverStream cover;
    private double retryAfter;
    private volatile int analysisEdge=480;
    private int pressure;
    private double reducedUntil;
    private int stepFor(int w,int h) {
        int edge=analysisEdge, size=Math.max(w,h);
        int step=sampleStep(w,h);
        // Never lower the short edge below 224 pixels.
        return edge<480 && Math.min(w,h)/(step+1)>=224 && size/step>edge ? step+1:step;
    }
    // Keep a transient model failure out of the shot queue. Reopen the
    // detector on the same worker without tearing down the room or camera.
    private Sight detect(Bitmap input,double captured,boolean training,int id) {
        if (Game.clock()<retryAfter) return null;
        try {
            if (detector==null) detector=new Sight.Detector(owner.getApplicationContext());
            Sight result=detector.detect(input,captured,training);
            lastAnalyzed=captured;
            double age=Game.clock()-captured;
            pressure=Math.max(0,Math.min(30,pressure+(age>.17 ? 4:age<.10 ? -1:0)));
            // A resize resets the model tracker. Avoid oscillating under sustained load.
            if(pressure>=24) {
                analysisEdge=360;
                reducedUntil=captured+15;
            } else if(pressure==0 && captured>=reducedUntil) analysisEdge=480;
            return result;
        } catch (RuntimeException | LinkageError failure) {
            if (detector!=null) {
                try { detector.close(); } catch (RuntimeException | LinkageError ignored) { }
                detector=null;
            }
            retryAfter=Game.clock()+.55;
            main.post(() -> { if (!closed && generation==id) listener.analysisFailed(); });
            return null;
        }
    }
    private volatile boolean aiming, closed, processing;
    private volatile boolean fallback;
    private volatile double lastAnalyzed = -1;
    boolean analyzed() { return Game.clock()-lastAnalyzed < .75; }
    private int[] colors;
    private final Sight.LowLight light=new Sight.LowLight();
    private void checkLight(Bitmap frame,double now) {
        int sum=0;
        for(int y=1;y<=6;y++) for(int x=1;x<=8;x++) {
            int rgb=frame.getPixel(x*frame.getWidth()/9,y*frame.getHeight()/7);
            sum+=3*((rgb>>16)&255)+6*((rgb>>8)&255)+(rgb&255);
        }
        if (!closed) listener.light(light.sample(sum/(255.0*480),now));
    }
    private short[] depthSamples = new short[0];
    private final PlaneCopy[] yuv = {new PlaneCopy(), new PlaneCopy(), new PlaneCopy()};

    // Copy the planes in bulk on the render thread before ARCore closes the image.
    // Only one image is in flight. The worker alone reads the buffers until processing clears.
    static final class PlaneCopy {
        byte[] data = new byte[0];
        int row, pixel;
        void copy(android.media.Image.Plane plane) {
            var bytes=plane.getBuffer().duplicate();
            row=plane.getRowStride();
            pixel=plane.getPixelStride();
            int size=bytes.remaining();
            if (data.length<size) data=new byte[size];
            bytes.get(data,0,size);
        }
    }

    // The preview, QR scanner and world coordinates retain their native resolution.
    static int sampleStep(int width,int height) {
        return Math.max(1,(Math.max(width,height)+479)/480);
    }

    static int colorAt(PlaneCopy[] yuv,int b,int a) {
        PlaneCopy y=yuv[0], u=yuv[1], v=yuv[2];
        int l=298*((y.data[a*y.row+b*y.pixel]&255)-16)+128;
        int cb=(u.data[(a/2)*u.row+(b/2)*u.pixel]&255)-128;
        int cr=(v.data[(a/2)*v.row+(b/2)*v.pixel]&255)-128;
        int r=Math.min(255,Math.max(0,(l+409*cr)>>8));
        int g=Math.min(255,Math.max(0,(l-100*cb-208*cr)>>8));
        int blue=Math.min(255,Math.max(0,(l+516*cb)>>8));
        return 0xff000000|(r<<16)|(g<<8)|blue;
    }

    private Bitmap rgb(int w,int h,int step,int rotation) {
        int width=rotation%180==0 ? w:h, height=rotation%180==0 ? h:w;
        if (colors==null || colors.length!=w*h) colors=new int[w*h];
        for (int row=0;row<h;row++) for (int col=0;col<w;col++) {
            int a=row*step, b=col*step;
            int out=switch (rotation) {
                case 90 -> col*h+h-row-1;
                case 180 -> w*h-1-row*w-col;
                case 270 -> (w-col-1)*h+row;
                default -> row*w+col;
            };
            colors[out]=colorAt(yuv,b,a);
        }
        return Bitmap.createBitmap(colors,width,height,Bitmap.Config.ARGB_8888);
    }

    private boolean found, drill;
    private int generation;
    private int active;
    private double acceptAfter = Double.NEGATIVE_INFINITY;

    void resumeTracking() {
        int id = ++generation;
        double start = Game.clock();
        worker.execute(() -> {
            cover.reset();
            active = id;
            acceptAfter = start;
        });
    }

    Lens(ComponentActivity owner, PreviewView view, Listener listener) {
        this.owner = owner;
        cover=new CoverStream(owner);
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

    void aim() { aim(false); }
    void aim(boolean drill) { this.drill=drill; aiming = true; fallback = true; }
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
        int step=stepFor(image.getWidth(),image.getHeight());
        int w=image.getWidth()/step, h=image.getHeight()/step;
        var planes=image.getPlanes();
        for(int i=0;i<3;i++) yuv[i].copy(planes[i]);
        // Snapshot depth locally. The worker samples the shoulder in this exact exposure.
        final int dw=depth==null?0:depth.getWidth(), dh=depth==null?0:depth.getHeight();
        if (depthSamples.length<dw*dh) depthSamples=new short[dw*dh];
        short[] mm=depthSamples;
        if (depth!=null) {
            var plane=depth.getPlanes()[0];
            var bytes=plane.getBuffer().duplicate().order(java.nio.ByteOrder.nativeOrder());
            if (plane.getPixelStride()==2) {
                var samples=bytes.asShortBuffer();
                for(int row=0;row<dh;row++) {
                    samples.position(row*(plane.getRowStride()/2));
                    samples.get(mm,row*dw,dw);
                }
            } else {
                for(int row=0;row<dh;row++) for(int col=0;col<dw;col++)
                    mm[row*dw+col]=bytes.getShort(row*plane.getRowStride()+col*plane.getPixelStride());
            }
        }
        processing=true;
        worker.execute(() -> {
            try {
                if (closed || fallback || captured<=acceptAfter) return;
                int id=active;
                Bitmap cameraFrame=rgb(w,h,step,rotation);
                checkLight(cameraFrame,captured);
                Sight sight;
                try {
                    boolean infer=dw==0 && pose.tracked();
                    int[] signature=infer ? cover.capture(cameraFrame,captured) : null;
                    Sight result=detect(cameraFrame,captured,false,id);
                    sight=infer ? cover.check(signature,result) : result;
                    if(!infer) cover.reset();
                }
                finally { if (!cameraFrame.isRecycled()) cameraFrame.recycle(); }
                if (sight==null) return;
                double torso=0;
                if (sight.shoulder()!=null && dw>0) {
                    torso=CoverDepth.chest(mm,dw,dh,rotation,sight.shoulder().x,sight.shoulder().y,
                            sight.span(),sight.aspect());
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
            if (aiming && (captured<=acceptAfter || now-captured>Sight.FRAME_LIMIT)) return;
            Bitmap frame = proxy.toBitmap();
            try {
                if (!aiming) {
                    Room room = scanner.scan(frame);
                    if (room != null) {
                        found = true;
                        main.post(() -> { if (!closed) listener.scanned(room); });
                    }
                } else {
                    int id = active;
                    int step=stepFor(frame.getWidth(),frame.getHeight());
                    Bitmap input=step==1 ? frame : Bitmap.createScaledBitmap(frame,
                            frame.getWidth()/step,frame.getHeight()/step,true);
                    checkLight(input,captured);
                    Sight sight;
                    try {
                        int[] signature=drill ? null : cover.capture(input,captured);
                        Sight result=detect(input,captured,drill,id);
                        sight=drill ? result : cover.check(signature,result);
                    }
                    finally { if (input!=frame && !input.isRecycled()) input.recycle(); }
                    if (sight==null) return;
                    main.post(() -> { if (!closed && generation == id) listener.sample(sight); });
                }
            } finally {
                if (!frame.isRecycled()) frame.recycle();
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
        worker.execute(() -> { cover.close(); if (detector != null) detector.close(); });
        worker.shutdown();
    }
}
