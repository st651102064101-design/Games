package design.st651102064101.games.popback;

import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.widget.Button;
import java.util.function.IntSupplier;
import java.util.function.Supplier;

// Raw screen deltas keep the finger attached as the view moves. An
// interrupted drag must not fire, including a pause while dragging.
final class PlayButton extends Button {
    private final boolean trigger;
    private final IntSupplier cadence;
    private final MainActivity owner;
    private final Supplier<Float> scale;
    // Run on the UI thread but do not let a slow GL traversal fence
    // postpone every trigger tick. Use uptime just like MotionEvent.
    private final Handler timer=Handler.createAsync(Looper.getMainLooper());
    private final int slop;
    private float rawX,rawY,initialX,initialY;
    private boolean down,moved,tappable,repeated;
    private int interval;
    private long nextShot;
    private final Runnable repeat = new Runnable() {
        @Override public void run() {
            if (!down || (moved && !trigger) || !tappable || !isEnabled() || !isShown() || !hasWindowFocus()) return;
            long now=SystemClock.uptimeMillis();
            repeated=true;
            performClick();
            if (!down || !tappable || !isEnabled()) return;
            // Retain the phase after a small scheduling delay, but never
            // compress multiple missed shots into the next render frame.
            nextShot=Math.max(nextShot+interval,now+Math.round(.85f*interval));
            timer.postAtTime(this,nextShot);
        }
    };

    private void stopRepeating() {
        if (tappable && repeated && interval>0) owner.releaseTrigger();
        tappable=false;
        timer.removeCallbacks(repeat);
    }

    @Override public void setEnabled(boolean enabled) {
        if (!enabled && down) stopRepeating();
        super.setEnabled(enabled);
    }

    @Override protected void onDetachedFromWindow() {
        cancel();
        super.onDetachedFromWindow();
    }

    @Override public void onWindowFocusChanged(boolean focused) {
        if (!focused) cancel();
        super.onWindowFocusChanged(focused);
    }

    PlayButton(MainActivity context,boolean trigger,IntSupplier cadence,Supplier<Float> scale) {
        super(context);
        this.owner=context;
        this.trigger=trigger;
        this.cadence=cadence;
        this.scale=scale;
        slop=ViewConfiguration.get(context).getScaledTouchSlop();
    }

    private void moveTo(float x,float y) {
        float unit=scale.get();
        setX(Math.max(6*unit,Math.min(((View)getParent()).getWidth()-getWidth()-6*unit,x)));
        setY(Math.max(61*unit,Math.min(((View)getParent()).getHeight()-getHeight()-6*unit,y)));
    }

    private void cancel() {
        if (!down) return;
        stopRepeating();
        down=false;
        setPressed(false);
        setX(initialX);
        setY(initialY);
    }

    @Override protected void onVisibilityChanged(View changed,int visibility) {
        super.onVisibilityChanged(changed,visibility);
        if (visibility!=VISIBLE) cancel();
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        int action=event.getActionMasked();
        if (action==MotionEvent.ACTION_DOWN) {
            down=true;
            moved=false;
            tappable=isEnabled();
            repeated=false;
            interval=cadence.getAsInt();
            timer.removeCallbacks(repeat);
            if (tappable && interval>0) {
                // Dispatch before the next expensive render traversal. An
                // immediate pause/cancel can still remove this callback.
                nextShot=SystemClock.uptimeMillis();
                timer.postAtFrontOfQueue(repeat);
            }
            rawX=event.getRawX();
            rawY=event.getRawY();
            initialX=getX();
            initialY=getY();
            setPressed(true);
            return true;
        }
        if (!down) return false;
        if (action==MotionEvent.ACTION_CANCEL || action==MotionEvent.ACTION_POINTER_DOWN) {
            cancel();
            return true;
        }
        float dx=event.getRawX()-rawX, dy=event.getRawY()-rawY;
        moved |= Math.hypot(dx,dy)>=slop;
        if (moved) {
            if (tappable && !trigger) stopRepeating();
            moveTo(initialX+dx,initialY+dy);
        }
        if (action==MotionEvent.ACTION_UP) {
            if (moved) {
                cancel();
                return true;
            }
            timer.removeCallbacks(repeat);
            if (repeated && tappable) stopRepeating();
            down=false;
            setPressed(false);
            if (!repeated && tappable && isEnabled() && event.getEventTime()-event.getDownTime()<400) {
                performClick();
            }
        }
        return true;
    }

    @Override public boolean performClick() { return super.performClick(); }
}
