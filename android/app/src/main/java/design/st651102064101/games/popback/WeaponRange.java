package design.st651102064101.games.popback;

import android.animation.ValueAnimator;
import android.app.Dialog;
import android.content.res.ColorStateList;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Build;
import android.os.Bundle;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.TextView;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import java.io.IOException;
import static android.view.ViewGroup.LayoutParams.MATCH_PARENT;
import static android.view.ViewGroup.LayoutParams.WRAP_CONTENT;

// A self-contained, offline magazine. Reuse the live trigger, renderer and
// sound bank, without starting a camera session or sending a move to a peer.
final class WeaponRange extends Dialog {
    private static final int ICE=0xff59ffed, WHITE=0xffffffff, INK=0xff040e14, TINT=0xb0000000;
    private final MainActivity owner;
    private final Game.Weapon item;
    private final Blaster rig;
    private final float unit;
    private FrameLayout root, controls;
    private Target target;
    private TextView refillNotice,walk,inspect;
    private Button aim,fire,refill;
    private boolean walking,aimed,focused;
    private int ammo;
    private double refillAt;

    WeaponRange(MainActivity owner,Game.Weapon item) {
        super(owner,android.R.style.Theme_Material_NoActionBar_Fullscreen);
        setOwnerActivity(owner);
        this.owner=owner;
        this.item=item;
        ammo=item.capacity;
        rig=new Blaster(owner.getResources());
        var display=owner.getResources().getDisplayMetrics();
        unit=Math.min(display.density*1.28f,Math.min(display.widthPixels/660f,display.heightPixels/374f));
    }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        Window window=getWindow();
        if (window==null) return;
        WindowCompat.setDecorFitsSystemWindows(window,false);
        var bars=WindowCompat.getInsetsController(window,window.getDecorView());
        bars.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        bars.hide(WindowInsetsCompat.Type.systemBars());
        setTitle("ลองยิง "+item.title);
        root=new FrameLayout(owner);
        target=new Target();
        root.addView(target);
        rig.mount(root);
        rig.select(item);
        rig.visible(true);
        controls=new FrameLayout(owner);
        root.addView(controls);
        ViewCompat.setOnApplyWindowInsetsListener(controls,(v,insets)->{
            var safe=insets.getInsets(WindowInsetsCompat.Type.displayCutout() | WindowInsetsCompat.Type.systemBars());
            var lp=(FrameLayout.LayoutParams)v.getLayoutParams();
            lp.setMargins(safe.left,safe.top,safe.right,safe.bottom);
            v.setLayoutParams(lp);
            return insets;
        });
        setContentView(root);
        window.setLayout(MATCH_PARENT,MATCH_PARENT);
        TextView close=badge("×",44,12,Gravity.START);
        close.setContentDescription("ปิดการลองยิง");
        close.setTextSize(TypedValue.COMPLEX_UNIT_PX,px(28));
        close.setOnClickListener(v->dismiss());
        TextView title=badge("ลองยิง   "+item.title,0,66,Gravity.START);
        title.setPadding(px(16),0,px(16),0);
        title.setTextColor(ICE);
        walk=badge("เดิน",102,12,Gravity.END);
        if (item==Game.Weapon.MINI && ValueAnimator.areAnimatorsEnabled()) {
            inspect=badge("ดูปืน",88,124,Gravity.END);
            inspect.setOnClickListener(v->{
                walking=rig.sprint=false;
                if (aimed) zoom();
                walk.setText("เดิน");
                walk.setBackground(pill(TINT,0));
                walk.setTextColor(WHITE);
                rig.inspect++;
            });
        }
        walk.setOnClickListener(v->{
            if (inspect!=null && walking && !rig.sprint) rig.sprint=true;
            else { walking=!walking; rig.sprint=false; }
            if (walking && aimed) zoom();
            walk.setText(!walking ? "เดิน":rig.sprint ? "หยุดวิ่ง":inspect!=null ? "วิ่ง":"หยุดเดิน");
            walk.setTextColor(walking ? INK:WHITE);
            walk.setBackground(pill(walking ? ICE:TINT,0));
        });
        refillNotice=badge("กำลังเติม",112,0,Gravity.CENTER_HORIZONTAL);
        var p=(FrameLayout.LayoutParams)refillNotice.getLayoutParams();
        p.gravity=Gravity.BOTTOM|Gravity.CENTER_HORIZONTAL;
        p.bottomMargin=px(32);
        aim=control("เล็ง",76,81,Gravity.START,17,false,this::zoom);
        aim.setContentDescription("เล็งขยาย 1.5 เท่า");
        refill=control("↻",52,88,Gravity.END,25,false,this::reload);
        var reloadPosition=(FrameLayout.LayoutParams)refill.getLayoutParams();
        reloadPosition.bottomMargin+=px(79);
        refill.setLayoutParams(reloadPosition);
        refill.setContentDescription("รีโหลด");
        fire=control(item.lob() ? "ปา":"ยิง",90,88,Gravity.END,22,true,this::shoot);
        update();
    }

    private int px(int dp) { return Math.round(dp*unit); }

    private RippleDrawable pill(int color,int stroke) {
        var shape=new GradientDrawable();
        shape.setCornerRadius(px(60));
        shape.setColor(color);
        if (stroke>0) shape.setStroke(px(stroke),0xeaffffff);
        return new RippleDrawable(ColorStateList.valueOf(0x558acaff),shape,null);
    }

    private void style(TextView view,String label,int size) {
        view.setAllCaps(false);
        view.setSingleLine();
        view.setText(label);
        view.setTypeface(Typeface.DEFAULT_BOLD);
        view.setTextSize(TypedValue.COMPLEX_UNIT_PX,px(size));
        view.setTextColor(WHITE);
        view.setGravity(Gravity.CENTER);
        view.setPadding(0,0,0,0);
    }

    private TextView badge(String text,int width,int margin,int side) {
        TextView view=new TextView(owner);
        style(view,text,16);
        view.setBackground(pill(TINT,0));
        var p=new FrameLayout.LayoutParams(width==0 ? WRAP_CONTENT:px(width),px(44),Gravity.TOP|side);
        p.setMargins(px(margin),px(12),px(margin),0);
        view.setAlpha(.5f);
        controls.addView(view,p);
        return view;
    }

    private Button control(String text,int size,int center,int side,int font,boolean repeat,Runnable click) {
        var button=new PlayButton(owner,repeat,()->repeat ? item.intervalMS():0,
                ()->unit);
        style(button,text,font);
        button.setContentDescription(text);
        button.setStateListAnimator(null);
        if (repeat) button.setSoundEffectsEnabled(false);
        button.setElevation(0);
        button.setBackground(pill(0x59000000,2));
        button.setOnClickListener(v->click.run());
        var p=new FrameLayout.LayoutParams(px(size),px(size),Gravity.BOTTOM|side);
        p.setMargins(px(center-size/2),0,px(center-size/2),px(108-size/2));
        controls.addView(button,p);
        return button;
    }

    private void zoom() {
        aimed=!aimed;
        float scale=aimed ? 1.5f:1;
        target.animate().scaleX(scale).scaleY(scale).setDuration(160).start();
        aim.setContentDescription(aimed ? "กลับมุมปกติ":"เล็งขยาย 1.5 เท่า");
        aim.setText(aimed ? "1.5×":"เล็ง");
        aim.setTextColor(aimed ? INK:WHITE);
        aim.setBackground(pill(aimed ? ICE:0x59000000,2));
    }

    private void shoot() {
        if (!focused || ammo<=0 || refillAt!=0) return;
        double now=Game.clock();
        --ammo;
        rig.animate(ammo==0,true,now);
        target.hit(now);
        owner.playWeapon(item,false,.62f);
        if (ammo==0) startRefill(now);
        update();
    }

    private void reload() {
        if (!focused || ammo==item.capacity || refillAt!=0) return;
        double now=Game.clock();
        rig.animate(true,false,now);
        startRefill(now);
        update();
    }

    private void startRefill(double now) {
        refillAt=now+item.reload;
        owner.playWeapon(item,true,.62f);
    }

    private void update() {
        boolean ready=refillAt==0;
        fire.setEnabled(ready);
        if (inspect!=null) inspect.setEnabled(ready);
        refill.setEnabled(ready && ammo<item.capacity);
        refillNotice.setVisibility(ready || item.lob() ? View.GONE:View.VISIBLE);
        fire.setAlpha(ready ? .25f:.16f);
        aim.setAlpha(.25f);
        refill.setAlpha(refill.isEnabled() ? .25f:.16f);
        fire.setTag(ammo);
        if (Build.VERSION.SDK_INT>=30) fire.setStateDescription(ammo+(item.lob() ? " ลูก":" นัด"));
    }

    private final Runnable frame=new Runnable() {
        @Override public void run() {
            if (!focused || !isShowing()) return;
            double now=Game.clock();
            if (refillAt>0 && now>=refillAt) {
                ammo=item.capacity;
                refillAt=0;
                update();
            }
            if (root.getWidth()>0 && root.getHeight()>0)
                rig.draw(root.getWidth()/unit,root.getHeight()/unit,now,aimed,ammo,walking);
            root.postOnAnimation(this);
        }
    };

    @Override public void onWindowFocusChanged(boolean active) {
        super.onWindowFocusChanged(active);
        if (root==null) return;
        focused=active;
        root.removeCallbacks(frame);
        if (active) root.postOnAnimation(frame);
        else owner.stopWeaponAudio();
    }

    @Override protected void onStop() {
        focused=false;
        if (root!=null) root.removeCallbacks(frame);
        rig.close();
        owner.stopWeaponAudio();
        super.onStop();
    }

    // Draw in the same coordinate space as the photo so zoom never moves
    // the holes relative to the paper, even on wider screens.
    private final class Target extends ImageView {
        private final Paint pen=new Paint(Paint.ANTI_ALIAS_FLAG);
        private final CombatField field=new CombatField();
        private int shots;
        private double lastShot;

        Target() {
            super(owner);
            setScaleType(ScaleType.CENTER_CROP);
            try (var stream=owner.getAssets().open("Sidearm/range.jpg")) {
                setImageBitmap(BitmapFactory.decodeStream(stream));
            } catch (IOException ex) { android.util.Log.e("Range","Gallery missing",ex); }
        }

        void hit(double now) { lastShot=now; field.record(item,now,false,true,null,1); shots++; invalidate(); }

        @Override protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            if (shots==0) return;
            float span=Math.max(getWidth()*.6f,getHeight());
            float cx=getWidth()*.5f,cy=getHeight()*.5f;
            if(item.group>=6) {
                double now=Game.clock();
                field.draw(getContext(),canvas,getWidth(),getHeight(),now,0,null);
                if(now-lastShot<1.5) postInvalidateOnAnimation();
                return;
            }
            float radius=Math.max(1,span*.0022f);
            for (int i=Math.max(0,shots-18);i<shots;i++) {
                float r=span*.004f*(i%7);
                float x=cx+r*(float)Math.cos(i*2.4), y=cy+r*(float)Math.sin(i*2.4);
                pen.setStyle(Paint.Style.FILL);
                pen.setColor(0xe9000000);
                canvas.drawCircle(x,y,radius,pen);
                pen.setStyle(Paint.Style.STROKE);
                pen.setStrokeWidth(.7f*unit);
                pen.setColor(0xabffffff);
                canvas.drawCircle(x,y,radius,pen);
            }
            float t=(float)((Game.clock()-lastShot)/.19);
            if (t<1 && ValueAnimator.areAnimatorsEnabled()) {
                pen.setColor(0x00ffffff|Math.round(255*(1-t))<<24);
                pen.setStrokeWidth(2.4f*unit);
                canvas.drawCircle(cx,cy,span*(.014f+t*.064f),pen);
                postInvalidateOnAnimation();
            }
        }
    }
}
