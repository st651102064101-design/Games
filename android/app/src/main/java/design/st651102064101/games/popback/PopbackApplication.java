package design.st651102064101.games.popback;

import android.app.Application;
import androidx.camera.camera2.Camera2Config;
import androidx.camera.core.CameraSelector;
import androidx.camera.core.CameraXConfig;

/** QR scanning, the multiplayer preview and practice all use the rear camera.
 * Skip validation and opening of unrelated cameras. On a rear-only device
 * claiming front-camera support CameraX otherwise spends seconds retrying.
 */
public final class PopbackApplication extends Application implements CameraXConfig.Provider {
    @Override public CameraXConfig getCameraXConfig() {
        return CameraXConfig.Builder.fromConfig(Camera2Config.defaultConfig())
                .setAvailableCamerasLimiter(CameraSelector.DEFAULT_BACK_CAMERA)
                .build();
    }
}
