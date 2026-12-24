package design.st651102064101.games.popback;

import android.content.res.Resources;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import org.json.JSONArray;
import org.json.JSONException;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

// Frames from the iOS SceneKit rig, with a live seven-segment display projected into each frame.
final class Blaster {
    private static final int W = 608, H = 416;
    private static final int[] BITS = {63, 6, 91, 79, 102, 109, 125};
    private static final int[] DX = {0, 1, 1, 0, -1, -1, 0}, DY = {-2, -1, 1, 2, 1, -1, 0};
    private final Bitmap sheet;
    private final Matrix[] panel = new Matrix[36];
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final Rect source = new Rect();
    private final RectF frame = new RectF(0, 0, W, H);
    private double kick = -10, reload = -10;

    Blaster(Resources res) {
        sheet = BitmapFactory.decodeResource(res, R.drawable.blaster);
        float[] display = {0, 0, 160, 0, 160, 123, 0, 123};
        try (InputStream stream = res.openRawResource(R.raw.display)) {
            byte[] data = new byte[stream.available()];
            new java.io.DataInputStream(stream).readFully(data);
            JSONArray points = new JSONArray(new String(data, StandardCharsets.UTF_8));
            for (int n = 0; n < panel.length; n++) {
                JSONArray p = points.getJSONArray(n);
                float[] corners = new float[8];
                for (int j = 0; j < 8; j++) corners[j] = p.getInt(j);
                panel[n] = new Matrix();
                panel[n].setPolyToPoly(display, 0, corners, 0, 4);
            }
        } catch (IOException | JSONException e) {
            throw new IllegalStateException(e);
        }
    }

    void animate(boolean charging, double now) {
        if (charging) reload = now;
        else kick = now;
    }

    void draw(Canvas c, float x, float bottom, float scale, int ammo, double now) {
        int n = 0;
        if (now - kick < .27) n = Math.min(8, 1 + (int)((now - kick)*30));
        if (now - reload < .90) n = Math.min(35, 9 + (int)((now - reload)*30));
        int left = (n % 6) * W, top = (n / 6) * H;
        source.set(left, top, left + W, top + H);
        c.save();
        c.translate(x, bottom - H * scale);
        c.scale(scale, scale);
        c.drawBitmap(sheet, source, frame, paint);
        c.concat(panel[n]);
        paint.setColor(ammo == 0 ? Hud.ORANGE : Hud.MINT);
        for (int digit = 0; digit < 2; digit++) {
            int bits = BITS[digit == 0 ? 0 : ammo];
            for (int i = 0; i < 7; i++) {
                if ((bits & 1 << i) == 0) continue;
                float cx = 50 + 60*digit + 20*DX[i], cy = 47 + 18*DY[i];
                float w = DX[i] == 0 ? 17 : 4, h = DX[i] == 0 ? 4 : 15;
                c.drawRoundRect(cx-w, cy-h, cx+w, cy+h, 2, 2, paint);
            }
        }
        for (int i = 0; i < ammo; i++) c.drawRoundRect(3 + i*27, 104, 23 + i*27, 115, 3, 3, paint);
        c.restore();
    }
}
