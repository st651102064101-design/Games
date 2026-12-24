package design.st651102064101.games.popback;

import android.graphics.Canvas;
import android.graphics.Bitmap;
import android.graphics.RectF;
import android.graphics.Outline;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.widget.ImageView;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.RadialGradient;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.content.res.ColorStateList;
import android.util.TypedValue;
import android.view.Gravity;
import android.widget.Button;
import android.widget.FrameLayout;
import java.util.Objects;

final class Hud extends FrameLayout {
    enum Screen { HOME, CREDITS, SCAN, CONNECT, ARENA, PRACTICE, ERROR }
    static final int MINT = 0xff64ffe3, ORANGE = 0xffff824d;
    private static final int INK = 0xff06151c, WHITE = Color.WHITE, PALE = 0xffb7d0d2, GLASS = 0xc008151e;
    private final Typeface heavy = Typeface.create("sans-serif-black", Typeface.NORMAL);
    private final Typeface title = Typeface.create("sans-serif-black", Typeface.ITALIC);
    private final Typeface regular = Typeface.create("sans-serif", Typeface.NORMAL);
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final MainActivity owner;
    private final Blaster blaster;
    private final Button primary, close, mute, fire, refill, guide, credits, rescan, training;
    private Practice practice;
    private final ImageView portrait;
    private float w, h, unit;
    private Shader glow, shade;
    private String message;
    private boolean settings, muted, retryTraining;
    private double offset, flashAt = -10;
    private Game.Effect flash;
    private double hurtAt = -10;
    Bitmap badge;
    Screen screen = Screen.HOME;
    Game game;
    Sight sight = Sight.EMPTY;
    boolean cameraReady;

    Hud(MainActivity activity) {
        super(activity);
        setWillNotDraw(false);
        owner = activity;
        blaster = new Blaster(getResources());
        primary = button("สแกนเข้าห้อง", () -> {
            if (practice != null) practice.place();
            else if (screen == Screen.ARENA) owner.submit(Game.Action.READY);
            else if (screen == Screen.ERROR && settings) owner.openSettings();
            else if (screen == Screen.ERROR && retryTraining) owner.train();
            else owner.scan();
        });
        close = button("ออกจากห้อง", owner::back);
        mute = button("ปิดเสียง", () -> {
            muted = owner.toggleMute();
            updateMuteLabel();
        });
        fire = button("ยิง", () -> {
            if (practice != null) practice.trigger(false);
            else if (game != null) owner.submit(game.trigger());
        });
        refill = button("เติมกระสุน", () -> {
            if (practice != null) practice.trigger(true);
            else if (game != null && game.canReload()) owner.submit(Game.Action.RELOAD);
        });
        rescan = button("สแกนเพื่อนใหม่", () -> owner.submit(Game.Action.RESCAN));
        training = button("ฝึกเดี่ยว AR", owner::train);
        guide = button("วิธีเล่น", owner::showGuide);
        credits = button("ผู้สร้าง", () -> show(Screen.CREDITS));
        portrait = new ImageView(owner);
        portrait.setScaleType(ImageView.ScaleType.CENTER_CROP);
        int image = getResources().getIdentifier("creator", "drawable", owner.getPackageName());
        portrait.setImageResource(image == 0 ? R.drawable.popback : image);
        portrait.setClipToOutline(true);
        portrait.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View view, Outline outline) {
                outline.setRoundRect(0, 0, view.getWidth(), view.getHeight(), view.getWidth() * .14f);
            }
        });
        portrait.setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        addView(portrait);
        show(Screen.HOME);
    }

    private void updateMuteLabel() {
        mute.setContentDescription(muted ? "เปิดเสียง" : "ปิดเสียง");
    }

    private Button button(String label, Runnable action) {
        Button button = new Button(owner);
        button.setAllCaps(false);
        button.setContentDescription(label);
        button.setSingleLine();
        button.setPadding(0, 0, 0, 0);
        button.setTypeface(Typeface.DEFAULT_BOLD);
        button.setStateListAnimator(null);
        button.setElevation(0);
        button.setGravity(Gravity.CENTER);
        button.setOnClickListener(v -> action.run());
        addView(button);
        return button;
    }

    private void place(Button button, float center, float y, float width, float height, float text) {
        LayoutParams lp = new LayoutParams(Math.round(width*unit), Math.round(height*unit));
        lp.leftMargin = Math.round((center - width/2) * unit);
        lp.topMargin = Math.round((y - height/2) * unit);
        button.setLayoutParams(lp);
        button.setTextSize(TypedValue.COMPLEX_UNIT_PX, text*unit);
        button.setTag(null);
    }

    private void style(Button button, String label, int fill, int color, boolean enabled) {
        int key = Objects.hash(label, fill, color, enabled);
        if (Integer.valueOf(key).equals(button.getTag())) return;
        button.setTag(key);
        GradientDrawable shape = new GradientDrawable();
        shape.setCornerRadius((button == primary ? 15 : 60) * unit);
        shape.setColor(fill);
        shape.setStroke(Math.round((button == fire ? 2.5f : 1)*unit),
                button == fire ? (fill == MINT ? WHITE : color) : 0x44ffffff);
        button.setBackground(new RippleDrawable(ColorStateList.valueOf(0x558acaff), shape, null));
        button.setText(label);
        if (button == primary || button == fire) button.setContentDescription(label);
        button.setTextColor(color);
        button.setEnabled(enabled);
        button.setAlpha(enabled ? 1 : .66f);
    }

    void practice(FloorView floor) {
        practice = new Practice(owner,() -> floor.latest,floor::place,blaster);
        show(Screen.PRACTICE);
    }

    void show(Screen next) {
        screen = next;
        if (next == Screen.HOME) {
            practice = null;
            retryTraining = false;
            offset = Double.NEGATIVE_INFINITY;
            sight = Sight.EMPTY;
            game = null;
            cameraReady = false;
            flash = null;
        }
        position();
        invalidate();
    }

    void trainingError(String reason) {
        retryTraining = true;
        error(reason,false);
    }

    void error(String reason, boolean toSettings) {
        message = reason;
        settings = toSettings;
        show(Screen.ERROR);
    }

    void install(Game next, double receivedAt) {
        offset = Math.max(offset, next.time - receivedAt);
        if (game == null || game.round != next.round || !next.active) flash = null;
        boolean transition = game == null || game.phase != next.phase || game.scanning() != next.scanning();
        if (game != null && game.me.hp() > next.me.hp()) hurtAt = receivedAt;
        game = next;
        if (next.effect != null && next.effect.mine()) {
            flashAt = Game.clock();
            flash = next.effect;
            blaster.animate(flash.type().equals("reload") || game.me.ammo() == 0, flashAt);
        }
        if (transition) show(Screen.ARENA);
    }

    // Set the button bounds before FrameLayout measures its children on the first frame.
    @Override protected void onMeasure(int widthSpec, int heightSpec) {
        int width = MeasureSpec.getSize(widthSpec), height = MeasureSpec.getSize(heightSpec);
        if (width > 0 && height > 0 && (width != Math.round(w*unit) || height != Math.round(h*unit))) {
            resize(width, height);
        }
        super.onMeasure(widthSpec, heightSpec);
    }

    private void resize(int width, int height) {
        unit = Math.min(width/640f, height/360f);
        w = width/unit;
        h = height/unit;
        glow = new RadialGradient(w*.746f, h*.52f, w*.64f,
                new int[]{0xff126566,0xff073235,0xff061318}, new float[]{0,.46f,1}, Shader.TileMode.CLAMP);
        shade = new LinearGradient(0,0,0,h,new int[]{0xb000090f,0,0,0xb000090f},
                new float[]{0,.32f,.63f,1},Shader.TileMode.CLAMP);
        position();
    }

    private void position() {
        if (unit == 0) return;
        boolean home = screen == Screen.HOME;
        boolean about = screen == Screen.CREDITS;
        training.setVisibility(home ? VISIBLE : GONE);
        place(training,w*.07f+121,h/2+68,242,44,17);
        style(training,"ฝึกเดี่ยว AR",0xffb6dbff,INK,true);
        guide.setVisibility(home ? VISIBLE : GONE);
        credits.setVisibility(home ? VISIBLE : GONE);
        portrait.setVisibility(home || about ? VISIBLE : GONE);
        int size = Math.round(unit * (about ? 171 : 31));
        LayoutParams photo = new LayoutParams(size, about ? Math.round(size * 1.07f) : size);
        photo.leftMargin = Math.round((about ? w/2-266 : w*.07f+132)*unit);
        photo.topMargin = Math.round(h*unit/2-photo.height/2f + (about ? 0 : 117*unit));
        portrait.setLayoutParams(photo);
        portrait.invalidateOutline();
        place(guide,w*.07f+54,h/2+117,108,45,16);
        place(credits,w*.07f+182,h/2+117,120,45,16);
        style(guide,"▶  วิธีเล่น",0xff0a383c,MINT,true);
        style(credits,"ผู้สร้าง",GLASS,WHITE,true);
        credits.setPadding(Math.round(34*unit),0,0,0);
        close.setContentDescription(about ? "ปิดเครดิต" : "ออกจากห้อง");
        boolean arena = screen == Screen.ARENA;
        boolean live = arena && !game.drill && !game.scanning() && game.phase == Game.Phase.LIVE;
        boolean card = arena && !game.drill && !game.scanning() && (game.phase == Game.Phase.LOBBY || game.phase == Game.Phase.FINISHED);
        primary.setVisibility(screen == Screen.HOME || screen == Screen.ERROR || card ? VISIBLE : GONE);
        close.setVisibility(screen == Screen.HOME ? GONE : VISIBLE);
        mute.setVisibility(arena || practice != null ? VISIBLE : GONE);
        fire.setVisibility(live ? VISIBLE : GONE);
        refill.setVisibility(live ? VISIBLE : GONE);
        place(primary, screen == Screen.HOME ? w*.07f+121 : w/2, h/2+(home ? 18 : 83), 242, home ? 45 : 55, 18);
        place(close, 36, 34, 48, 48, 27);
        place(mute, w-36, 34, 48, 48, 14);
        rescan.setVisibility(GONE);
        place(rescan,w/2,h-45,184,48,16);
        style(rescan,"สแกนเพื่อนใหม่",GLASS,WHITE,true);
        place(fire, w-75, h-72, 100, 100, 24);
        place(refill, 60, h-56, 68, 68, 17);
        style(close, "×", GLASS, WHITE, true);
    }

    @Override protected void onDraw(Canvas c) {
        if (unit == 0) return;
        c.save();
        c.scale(unit, unit);
        double now = Game.clock();
        boolean camera = screen == Screen.ARENA || screen == Screen.SCAN || practice != null;
        p.setShader(camera ? shade : glow);
        p.setStyle(Paint.Style.FILL);
        p.setAlpha(255);
        c.drawRect(0,0,w,h,p);
        p.setShader(null);
        switch (screen) {
            case HOME -> home(c);
            case CREDITS -> credits(c);
            case SCAN -> scan(c, now);
            case ERROR, CONNECT -> status(c, now);
            case ARENA -> arena(c, now);
            case PRACTICE -> {
                practice.draw(c,w,h,now);
                boolean playing = practice.playing();
                fire.setVisibility(playing ? VISIBLE : GONE);
                refill.setVisibility(playing ? VISIBLE : GONE);
                primary.setVisibility(playing ? GONE : VISIBLE);
                style(mute,muted ? "เงียบ" : "เสียง",GLASS,muted ? PALE : MINT,true);
                if (playing) {
                    style(fire,"ยิง",GLASS,MINT,practice.canFire());
                    style(refill,"เติม",GLASS,WHITE,practice.canFire() && practice.round.ammo < 6);
                } else {
                    style(primary,practice.round == null ? "วางเป้า" : "เล่นอีก",MINT,INK,practice.ready());
                }
            }
        }
        c.restore();
        if (screen != Screen.HOME && screen != Screen.CREDITS && screen != Screen.ERROR) postInvalidateOnAnimation();
    }

    private void ink(int color, float stroke) {
        p.setColor(color);
        p.setStyle(stroke > 0 ? Paint.Style.STROKE : Paint.Style.FILL);
        p.setStrokeWidth(stroke);
        p.setStrokeCap(Paint.Cap.ROUND);
    }

    private void rect(Canvas c, float x, float y, float width, float height, float corner, int color) {
        ink(color,0);
        c.drawRoundRect(x,y,x+width,y+height,corner,corner,p);
    }

    private void text(Canvas c, String s, float x, float y, float size, int color, Typeface face, boolean center) {
        ink(color,0);
        p.setTextSize(size);
        p.setTypeface(face);
        p.setTextAlign(center ? Paint.Align.CENTER : Paint.Align.LEFT);
        c.drawText(s,x,y,p);
    }

    private void label(Canvas c, String s, float x, float y, float size, int color) {
        text(c,s,x,y,size,color,Typeface.DEFAULT_BOLD,true);
    }

    private void reticle(Canvas c, float x, float y, float r, int color) {
        ink(color, 2);
        c.drawCircle(x,y,r,p);
        for (int i=0; i<4; i++) {
            c.drawLine(x+r*.7f,y,x+r*1.3f,y,p);
            c.rotate(90,x,y);
        }
        ink(color, 0);
        c.drawCircle(x,y,r*.13f,p);
    }

    private void home(Canvas c) {
        float x = w*.07f, mid = h/2, dial = w*.754f;
        ink(0x2761e9d4, 1);
        c.drawCircle(dial,mid,132,p);
        c.drawCircle(dial,mid,109,p);
        for (int i=0; i<72; i++) {
            ink(i%6 == 0 ? 0xa564ffe3 : 0x4664ffe3, i%6 == 0 ? 2 : 1);
            c.drawLine(dial,mid-127,dial,mid-(i%6 == 0 ? 118 : 123),p);
            c.rotate(5,dial,mid);
        }
        reticle(c, x+11, mid-144, 8, MINT);
        text(c, "LASER TAG    /    1 V 1", x+34, mid-139, 14, WHITE, heavy,false);
        text(c,"POP",x-3,mid-71,63,MINT,title,false);
        float pop = p.measureText("POP");
        text(c,"BACK",x-3+pop,mid-71,63,WHITE,title,false);
        text(c,"แตะยิงได้พร้อมกัน  •  กระสุนเติมเอง",x,mid-36,19,WHITE,Typeface.DEFAULT_BOLD,false);
        text(c,"ให้เพื่อนสร้างห้องบน iPhone แล้วต่อ Wi-Fi เดียวกัน",x,mid-13,14,PALE,regular,false);
        style(primary,"สแกนเข้าห้อง",MINT,INK,true);
        text(c,"เล่นในที่โล่ง ยืนอยู่กับที่ ไม่ต้องวิ่ง",x,mid+161,13,PALE,regular,false);
        blaster.draw(c, dial-184, mid+173,.78f,Game.clock());
        rect(c,dial-67,mid-145,134,24,12,0xff0a292c);
        text(c,"  PB–06    /    COMPACT  ",dial,mid-129,11,MINT,heavy,true);
    }

    private void credits(Canvas c) {
        float x=w/2-65, y=h/2;
        text(c,"POPBACK",x,y-75,14,MINT,heavy,false);
        text(c,"ผู้สร้างและพัฒนาเกม",x,y-39,16,WHITE,regular,false);
        text(c,"Kriangkrai Khongmueang",x,y,26,WHITE,Typeface.DEFAULT_BOLD,false);
        text(c,"Game Creator & Developer",x,y+30,17,MINT,Typeface.DEFAULT_BOLD,false);
        rect(c,x,y+50,330,1,0,0x4085dbdd);
        text(c,"© 2026 Kriangkrai Khongmueang. All rights reserved.",x,y+79,12,PALE,regular,false);
    }

    private void scan(Canvas c, double now) {
        float x = w/2, y = h/2, r = 112;
        int tint = 0x82010b10;
        rect(c,0,0,w,y-r,0,tint);
        rect(c,0,y+r,w,y-r,0,tint);
        rect(c,0,y-r,x-r,2*r,0,tint);
        rect(c,x+r,y-r,x-r,2*r,0,tint);
        ink(MINT,4);
        for (int i=0; i<4; i++) {
            c.drawLine(x-r,y-r,x-r+32,y-r,p);
            c.drawLine(x-r,y-r,x-r,y-r+32,p);
            c.rotate(90,x,y);
        }
        float line = y + (float)Math.sin(now*2.7)*102;
        ink(0x9c64ffe3,1.6f);
        c.drawLine(x-r+5,line,x+r-5,line,p);
        label(c,"ส่อง QR จากหน้าจอ iPhone",x,y-136,20,WHITE);
        label(c,"ให้รหัสอยู่ในกรอบ",x,y+150,16,WHITE);
    }

    private void status(Canvas c, double now) {
        float x=w/2, y=h/2;
        if (screen == Screen.ERROR) {
            label(c,"ลองอีกครั้ง",x,y-44,26,ORANGE);
            label(c,message,x,y,17,WHITE);
            style(primary,settings ? "เปิดการตั้งค่า" : retryTraining ? "ลองฝึกอีกครั้ง" : "สแกนใหม่",MINT,INK,true);
        } else {
            ink(MINT,4);
            c.drawArc(x-27,y-80,x+27,y-26,(float)(now*250%360),245,false,p);
            label(c,"กำลังเชื่อมต่อกับเพื่อน",x,y+28,23,WHITE);
            label(c,"เปิดหน้าห้องบน iPhone ค้างไว้",x,y+61,15,PALE);
        }
    }

    private void arena(Canvas c, double now) {
        float x = w/2, y = h/2;
        double time = now+offset;
        style(mute, muted ? "เงียบ" : "เสียง", GLASS, muted ? PALE : MINT, true);
        if (game.scanning()) {
            if (game.myScan()) {
                rect(c,x-205,20,410,42,18,GLASS);
                label(c,game.drill ? "ถือ QR ระดับอก ให้เห็นหัวถึงสะโพก" : "ให้เห็น QR และเพื่อนตั้งแต่หัวถึงสะโพก",x,48,18,WHITE);
                ink(MINT,2);
                c.drawRoundRect(x-114,y-88,x+114,y+88,28,28,p);
                label(c,"ขยับเข้าใกล้จนอ่านรหัสได้",x,h-34,17,WHITE);
            } else {
                c.drawColor(INK);
                float r = Math.min(h/2-20, w*.23f);
                if (badge != null) c.drawBitmap(badge,null,new RectF(x-98-r,y-r,x-98+r,y+r),null);
                label(c,"หันจอให้เพื่อน",x+166,y-24,24,MINT);
                label(c,"ถือไว้ระดับอก",x+166,y+10,18,WHITE);
                label(c,"จนรหัสหายไป",x+166,y+36,18,WHITE);
            }
        } else if (game.phase == Game.Phase.LIVE) {
            combat(c,now);
        } else if (game.phase == Game.Phase.COUNTDOWN) {
            ink(GLASS,0);
            c.drawCircle(x,y,74,p);
            label(c,""+Math.max(1,(int)Math.ceil(game.beginAt-time)),x,y+30,86,MINT);
        } else if (game.drill) {
            rect(c,x-184,y-62,368,124,26,GLASS);
            label(c,"ฝึกหลบ • ยิงอัตโนมัติ",x,y-10,23,MINT);
            label(c,game.phase == Game.Phase.FINISHED ? "จบรอบ • เริ่มใหม่จาก iPhone" : "จับคู่แล้ว • เริ่มจาก iPhone",x,y+24,17,WHITE);
        } else {
            boolean ended = game.phase == Game.Phase.FINISHED;
            rect(c,x-191,y-137,382,274,26,0xee04131a);
            label(c,ended ? (game.draw ? "เสมอ!" : game.won ? "คุณชนะ!" : "เพื่อนชนะ") : "พร้อมดวลไหม?",x,y-85,28,MINT);
            if (ended) {
                label(c,game.me.hp()+"    –    "+game.friend.hp(),x,y-35,32,WHITE);
            } else {
                label(c,"หันกล้องหาเพื่อน • แตะหนึ่งครั้งยิงหนึ่งนัด",x,y-44,16,WHITE);
                label(c,"หัว 50     ตัว 25     แขน 15     ขา 12",x,y-18,16,WHITE);
            }
            boolean ready = game.friend.ready();
            label(c,ready ? "เพื่อนพร้อมแล้ว" : "กำลังรอเพื่อน",x,y+26,15,ready ? MINT : PALE);
            style(primary,!cameraReady ? "เปิดกล้อง…" : game.me.ready() ? "รออีกเครื่อง" : ended ? "เล่นอีก" : "พร้อม",
                    MINT,INK,cameraReady && !game.me.ready());
        }
    }

    private void combat(Canvas c, double now) {
        float x=w/2, y=h/2;
        boolean locked = game.active && sight.damageZone(now) != Game.Zone.MISS;
        boolean busy = game.me.reloading();
        int accent = locked ? MINT : WHITE;
        blaster.draw(c,x,h,Math.min(h/640f,(w/2-103)/428f),now);
        if (now-hurtAt < .65) {
            c.drawColor(Color.argb((int)(80*(1-(now-hurtAt)/.65)),255,65,30));
            rect(c,x-44,y+43,88,36,18,GLASS);
            label(c,"♥ "+game.me.hp()+"%",x,y+68,18,WHITE);
        }
        if (game.active && sight.fresh(now)) {
            float height = Math.max(h,w/sight.aspect());
            float left = x+(sight.label().x-.5f)*height*sight.aspect();
            float top = y+(sight.label().y-.5f)*height;
            if (left >= 0 && left <= w && top <= h) {
                left = Math.max(76,Math.min(w-76,left));
                top = Math.max(23,top-15);
                int hp = game.friend.hp();
                rect(c,left-73,top-14,146,28,14,GLASS);
                rect(c,left-63,top-4,80,8,4,0x55ffffff);
                rect(c,left-63,top-4,.8f*hp,8,4,hp>25 ? MINT : ORANGE);
                label(c,hp+"%",left+42,top+5,14,WHITE);
            }
        }
        if (flash != null && flash.type().equals("fire") && now-flashAt < .46) {
            float age = (float)(now-flashAt);
            if (age < .12) {
                ink(MINT,5);
                c.drawLine(x+43,y+38,x,y,p);
                ink(WHITE,2);
                c.drawLine(x+43,y+38,x,y,p);
            } else if (game.active && age >= .14 && flash.zone() != Game.Zone.MISS) {
                rect(c,x+31,y-age*65-18,90,30,15,GLASS);
                label(c,flash.zone().title+" −"+flash.zone().damage,x+76,y-age*65+3,17,MINT);
            }
        }
        p.setShadowLayer(3,0,1,Color.BLACK);
        reticle(c,x,y,locked ? 14 : 18,accent);
        p.clearShadowLayer();
        if (game.drill) {
            String status = game.paused ? "พักการฝึก" : !game.active ? "ตั้งเครื่องขึ้นทั้งคู่" :
                    sight.crowded() ? "มีหลายคนในภาพ" : locked ? "อยู่ในเป้า" :
                    sight.fresh(now) ? "หลบพ้นแล้ว" : "กำลังหาผู้เล่น";
            rect(c,x-121,h-62,242,38,19,GLASS);
            label(c,"อัตโนมัติ  •  "+status,x,h-38,16,locked ? ORANGE : WHITE);
            rect(c,24,h-62,76,38,19,GLASS);
            label(c,game.me.ammo()+" / 6",62,h-38,17,WHITE);
            return;
        }
        rescan.setVisibility(game.active && !busy && !sight.fresh(now) ? VISIBLE : GONE);
        if (busy) {
            rect(c,x-60,h-62,120,35,18,GLASS);
            label(c,"กำลังเติม",x,h-39,16,MINT);
        } else if (!game.active) {
            rect(c,x-116,h-62,232,35,18,GLASS);
            label(c,"ยกมือถือขึ้นทั้งสองเครื่อง",x,h-39,16,WHITE);
        }
        rect(c,22,h-133,76,32,14,GLASS);
        label(c,game.me.ammo()+" / 6",60,h-111,18,WHITE);
        style(refill,busy ? "…" : "เติม",GLASS,WHITE,game.canReload());
        style(fire,"ยิง",GLASS,accent,game.trigger() != null && cameraReady);
    }
}
