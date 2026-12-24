package design.st651102064101.games.popback;

import android.content.res.Resources;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;

// SceneKit keyframes shared with the iOS model.
final class Blaster {
    private static final int W = 608, H = 416;
    private final Bitmap sheet;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final Rect source = new Rect();
    private final RectF frame = new RectF(0, 0, W, H);
    private double kick = -10, reload = -10;

    Blaster(Resources res) {
        sheet = BitmapFactory.decodeResource(res, R.drawable.blaster);
    }

    void animate(boolean charging, double now) {
        if (charging) reload = now;
        else kick = now;
    }

    void draw(Canvas c, float x, float bottom, float scale, double now) {
        int n = 0;
        if (now - kick < .27) n = Math.min(8, 1 + (int)((now - kick)*30));
        if (now - reload < .90) n = Math.min(35, 9 + (int)((now - reload)*30));
        int left = (n % 6) * W, top = (n / 6) * H;
        source.set(left, top, left + W, top + H);
        c.save();
        c.translate(x, bottom - H * scale);
        c.scale(scale, scale);
        c.drawBitmap(sheet, source, frame, paint);
        c.restore();
    }
}
