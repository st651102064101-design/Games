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
    private static final int W = 672, H = 336;
    private final Resources resources;
    private Bitmap sheet;
    private boolean rifle,aiming;
    private double transition=-1;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final Rect source = new Rect();
    private final RectF frame = new RectF(0, 0, W, H);
    private double kick = -10, reload = -10;

    Blaster(Resources res) {
        resources = res;
    }

    void select(boolean carbine) {
        if (sheet != null && rifle == carbine) return;
        rifle = carbine;
        aiming=false;
        transition=-1;
        kick = reload = -10;
        sheet = BitmapFactory.decodeResource(resources,carbine ? R.drawable.carbine : R.drawable.blaster);
    }

    void animate(boolean charging, double now) {
        if (charging) reload = now;
        else kick = now;
    }

    void draw(Canvas c, float x, float bottom, float scale, double now, boolean aimed) {
        if (sheet == null) select(false);
        int n = 0;
        if (now - kick < .27) n = Math.min(8, 1 + (int)((now - kick)*30));
        if (now - reload < .90) n = Math.min(35, 9 + (int)((now - reload)*30));
        if (aiming!=aimed) { aiming=aimed; transition=now; }
        if (n<9) {
            if (n==0 && now-transition<.12) {
                int step=Math.min(2,(int)((now-transition)*25));
                n=aiming ? 45+step : 47-step;
            } else if (aiming) n+=36;
        }
        int left = (n % 6) * W, top = (n / 6) * H;
        source.set(left, top, left + W, top + H);
        c.save();
        c.translate(x - 224*scale, bottom - H * scale);
        c.scale(scale, scale);
        c.drawBitmap(sheet, source, frame, paint);
        c.restore();
    }
}
