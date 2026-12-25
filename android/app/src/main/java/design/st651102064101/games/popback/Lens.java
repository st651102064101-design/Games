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
    private volatile boolean aiming, closed;
    private boolean found, drill;
    private String expected;
    private int generation;
    private int active;

    void resumeTracking() {
        worker.execute(() -> { if (detector != null) detector.resume(); });
    }

    void identify(String code, boolean drill) {
        int id = ++generation;
        worker.execute(() -> {
            expected = code;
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

    void aim() { aiming = true; }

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
                    Sight sight = detector.detect(frame, captured,
                            expected == null ? null : scanner.find(frame,expected),drill);
                    if (sight.verified()) expected = null;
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
