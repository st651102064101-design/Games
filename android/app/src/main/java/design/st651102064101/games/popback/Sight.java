package design.st651102064101.games.popback;

import android.content.Context;
import android.graphics.Bitmap;
import com.google.mediapipe.framework.image.BitmapImageBuilder;
import com.google.mediapipe.framework.image.MPImage;
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark;
import com.google.mediapipe.tasks.core.BaseOptions;
import com.google.mediapipe.tasks.vision.core.RunningMode;
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker;
import java.util.List;

record Sight(boolean locked, boolean crowded, double capturedAt) {
    static final Sight EMPTY = new Sight(false, false, Double.NEGATIVE_INFINITY);

    boolean valid(double now) {
        return locked && !crowded && now >= capturedAt && now - capturedAt <= .28;
    }

    // Same tapered torso as Target.swift, with the image origin at the top left.
    static boolean centered(float lx, float ly, float rx, float ry, float hx, float hy, float aspect) {
        float width = Math.abs(lx - rx), x = (lx + rx) / 2, y = (ly + ry) / 2;
        if (width <= .045f || Math.abs(ly - ry) >= width * aspect * .8f) return false;
        if (Float.isNaN(hy)) {
            hx = x;
            hy = y + width * aspect * 1.18f;
        }
        if (hy - y <= .05f) return false;
        float f = (.5f - y) / (hy - y);
        return f >= 0 && f <= 1 && Math.abs(.5f - (x + f * (hx - x))) <= width * (.53f - .09f * f);
    }

    static final class Detector implements AutoCloseable {
        private final PoseLandmarker model;
        private long lastTime;

        Detector(Context context) {
            BaseOptions base = BaseOptions.builder().setModelAssetPath("pose.task").build();
            model = PoseLandmarker.createFromOptions(context, PoseLandmarker.PoseLandmarkerOptions.builder()
                    .setBaseOptions(base).setNumPoses(2).setRunningMode(RunningMode.VIDEO).build());
        }

        private static boolean visible(NormalizedLandmark p) {
            return p.visibility().orElse(0f) >= .32f && p.presence().orElse(0f) >= .32f;
        }

        Sight detect(Bitmap frame, double capturedAt) {
            lastTime = Math.max(lastTime + 1, (long)(capturedAt * 1000));
            try (MPImage image = new BitmapImageBuilder(frame).build()) {
                List<List<NormalizedLandmark>> people = model.detectForVideo(image, lastTime).landmarks();
                if (people.size() != 1) return new Sight(false, people.size() > 1, capturedAt);
                List<NormalizedLandmark> points = people.get(0);
                NormalizedLandmark a = points.get(11), b = points.get(12);
                if (!visible(a) || !visible(b)) return EMPTY;
                NormalizedLandmark left = points.get(23), right = points.get(24);
                boolean hips = visible(left) && visible(right);
                boolean hit = centered(a.x(), a.y(), b.x(), b.y(), (left.x() + right.x()) / 2,
                        hips ? (left.y() + right.y()) / 2 : Float.NaN, (float) frame.getWidth() / frame.getHeight());
                return new Sight(hit, false, capturedAt);
            }
        }

        @Override public void close() { model.close(); }
    }
}
