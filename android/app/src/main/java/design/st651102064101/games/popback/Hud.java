package design.st651102064101.games.popback;

import android.graphics.Canvas;
import android.graphics.Bitmap;
import android.graphics.RectF;
import android.graphics.Outline;
import android.view.View;
import android.view.MotionEvent;
import android.view.ViewConfiguration;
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
    enum Screen { HOME, HOST, SOLO, CREDITS, SCAN, CONNECT, ARENA, PRACTICE, ERROR }
    static final int MINT = 0xff64ffe3, ORANGE = 0xffff824d;
    private static final int INK = 0xff06151c, WHITE = Color.WHITE, PALE = 0xffb7d0d2, GLASS = 0xc008151e;
    private final Typeface heavy = Typeface.create("sans-serif-black", Typeface.NORMAL);
    private final Typeface title = Typeface.create("sans-serif-black", Typeface.ITALIC);
    private final Typeface regular = Typeface.create("sans-serif", Typeface.NORMAL);
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF roomFrame = new RectF();
    private final MainActivity owner;
    final Blaster blaster;
    private final Button primary, close, mute, fire, refill, guide, credits, training;
    private final View clockTouch;
    private final Button create, torch, resume, quit, aim, loadout, soundNotes;
    private float zoom = 1;
    private final CombatOverlay overlay = new CombatOverlay();
    boolean lit, recovering;
    Practice practice;
    private FloorView trainingCamera;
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
    final Sight.Warmup warmup = new Sight.Warmup();
    boolean syncingAim() { return game!=null && !game.drill && warmup.waiting(); }

    boolean canFire() {
        return game!=null && game.trigger()!=null && cameraReady && !recovering &&
                game.active && (game.drill || !warmup.blocksFire());
    }

    Hud(MainActivity activity) {
        super(activity);
        setWillNotDraw(false);
        owner = activity;
        blaster = new Blaster(getResources());
        primary = button("สแกนเข้าห้อง", () -> {
            if (practice != null) trainingCamera.recenter(practice::replay);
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
        fire = movable("ยิง", () -> {
            if (practice != null) practice.trigger(false);
            else if (game != null) owner.submit(game.trigger());
        });
        fire.setSoundEffectsEnabled(false);
        aim = movable("เล็ง",() -> setZoom(zoom == 1 ? 1.5f : 1));
        refill = movable("เติมกระสุน", () -> {
            if (practice != null) practice.trigger(true);
            else if (game != null && game.canReload()) owner.submit(Game.Action.RELOAD);
        });
        create = button("สร้างห้อง",owner::chooseRoom);
        loadout = button("เลือกอาวุธ", () ->
                new Armory(owner,game==null ? owner.weapon : game.me.weapon(),!muted).show());
        training = button("เล่นคนเดียว", () -> {
            if (screen == Screen.HOME) show(Screen.SOLO); else owner.train();
        });
        clockTouch=new View(owner);
        clockTouch.setContentDescription("เวลาเกม กดค้างเพื่อพัก");
        clockTouch.setOnLongClickListener(v -> {
            if (!canPause()) return false;
            requestPause();
            return true;
        });
        addView(clockTouch);
        torch = button("เปิดไฟฉาย",() -> owner.torch(!lit));
        resume = button("เล่นต่อ",this::togglePause);
        quit = button("ออกจากเกม",owner::back);
        guide = button("วิธีเล่น", owner::showGuide);
        credits = button("ผู้สร้าง", () -> show(Screen.CREDITS));
        soundNotes=button("เครดิตเสียง",()->{
            try(var stream=owner.getAssets().open("Sidearm/SOUND_CREDITS.txt");
                var reader=new java.io.BufferedReader(new java.io.InputStreamReader(stream,java.nio.charset.StandardCharsets.UTF_8))) {
                var notes=new StringBuilder();
                for(String row;(row=reader.readLine())!=null;) notes.append(row).append('\n');
                var scroll=new android.widget.ScrollView(owner);
                var label=new android.widget.TextView(owner);
                label.setTypeface(Typeface.MONOSPACE);
                label.setTextIsSelectable(true);
                label.setPadding(32,12,32,24);
                label.setText(notes);
                scroll.addView(label);
                new android.app.AlertDialog.Builder(owner).setTitle("เครดิตเสียงและสิทธิ์การใช้งาน")
                    .setView(scroll).setPositiveButton("ปิด",null).show();
            } catch(java.io.IOException e) { android.util.Log.e("Popback","Sound credits",e); }
        });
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

    private Game.Weapon plateItem;
    private int plateSize;
    void refreshWeapon() {
        Game.Weapon item=game==null ? owner.weapon : game.me.weapon();
        style(loadout,item.title+"   "+item.capacity+(item.lob()?" ลูก":" นัด")+"  ›",GLASS,WHITE,game==null || !game.me.ready());
        int size=Math.round(32*unit);
        if (size>0 && (plateItem!=item || plateSize!=size)) {
            plateItem=item;
            plateSize=size;
            android.graphics.drawable.BitmapDrawable image=new android.graphics.drawable.BitmapDrawable(
                    getResources(),Armory.plate(owner,item,false));
            image.setBounds(0,0,Math.round(67*unit),size);
            loadout.setCompoundDrawables(image,null,null,null);
            loadout.setCompoundDrawablePadding(Math.round(unit*4));
            loadout.setPadding(Math.round(unit*11),0,Math.round(unit*7),0);
            loadout.setContentDescription("เลือกอาวุธ "+item.title);
        }
    }

    private void setZoom(float value) {
        if (value == zoom) return;
        zoom = value;
        owner.zoom(value);
        if (practice != null) practice.zoom = value;
        aim.setContentDescription(value == 1 ? "เล็งขยาย 1.5 เท่า" : "กลับมุมปกติ");
        invalidate();
    }

    void resetAim() { setZoom(1); }

    void pauseTraining() {
        if (practice != null && practice.playing() && !practice.counting()) practice.paused = true;
    }

    void connection(boolean reconnecting) {
        if (reconnecting == recovering) return;
        recovering = reconnecting;
        position();
        invalidate();
    }

    boolean canPause() {
        if (practice!=null) return practice.playing() && !practice.counting() && !practice.paused;
        return game!=null && !game.drill && !recovering && cameraReady &&
                game.phase==Game.Phase.LIVE && !game.scanning() && !game.paused;
    }

    void requestPause() {
        if (canPause()) togglePause();
    }

    void pauseFromTilt() {
        owner.torch(false);
        if (practice!=null) practice.paused=true;
        else owner.submit(Game.Action.PAUSE);
    }

    void resumeFromTilt() {
        if (practice!=null) practice.paused=false;
        else owner.submit(Game.Action.RESUME);
    }

    private void togglePause() {
        owner.resetTilt();
        owner.torch(false);
        if (practice != null) practice.paused = !practice.paused;
        else if (game != null) owner.submit(game.paused ? Game.Action.RESUME : Game.Action.PAUSE);
    }

    private void updateMuteLabel() {
        mute.setContentDescription(muted ? "เปิดเสียง" : "ปิดเสียง");
    }

    // Raw screen deltas keep the finger attached as the view moves. An
    // interrupted drag must not fire, including a pause while dragging.
    private final class PlayButton extends Button {
        private final int slop;
        private float rawX,rawY,initialX,initialY;
        private float savedX=Float.NaN,savedY;
        private boolean down,moved,tappable,repeated;
        private int interval;
        private long nextShot;
        private final Runnable repeat = new Runnable() {
            @Override public void run() {
                if (!down || moved || !tappable || !isEnabled() || !isShown() || !hasWindowFocus()) return;
                repeated=true;
                performClick();
                if (!down || !tappable || !isEnabled()) return;
                long now=android.os.SystemClock.uptimeMillis();
                nextShot=Math.max(nextShot+interval,now+Math.round(.95f*interval));
                postDelayed(this,nextShot-now);
            }
        };

        private void stopRepeating() {
            tappable=false;
            removeCallbacks(repeat);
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

        PlayButton(MainActivity context) {
            super(context);
            slop=ViewConfiguration.get(context).getScaledTouchSlop();
        }

        private void moveTo(float x,float y) {
            setX(Math.max(6*unit,Math.min(w*unit-getWidth()-6*unit,x)));
            setY(Math.max(61*unit,Math.min(h*unit-getHeight()-6*unit,y)));
        }

        @Override protected void onLayout(boolean changed,int left,int top,int right,int bottom) {
            super.onLayout(changed,left,top,right,bottom);
            if (changed && !down && !Float.isNaN(savedX))
                moveTo(savedX*w*unit-getWidth()/2f,savedY*h*unit-getHeight()/2f);
        }

        private boolean overlaps(Button other) {
            if (this==other) return false;
            float x=getX()+getWidth()/2f-other.getX()-other.getWidth()/2f;
            float y=getY()+getHeight()/2f-other.getY()-other.getHeight()/2f;
            return Math.hypot(x,y)<(getWidth()+other.getWidth())/2f+4*unit;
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
                interval=owner.weapon.intervalMS();
                removeCallbacks(repeat);
                if (this==fire && tappable && interval>0) {
                    nextShot=android.os.SystemClock.uptimeMillis()+145;
                    postDelayed(repeat,145);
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
                if (tappable) stopRepeating();
                moveTo(initialX+dx,initialY+dy);
            }
            if (action==MotionEvent.ACTION_UP) {
                if (moved && (overlaps(aim) || overlaps(fire) || overlaps(refill))) {
                    cancel();
                    return true;
                }
                removeCallbacks(repeat);
                down=false;
                setPressed(false);
                if (moved) {
                    savedX=(getX()+getWidth()/2f)/(w*unit);
                    savedY=(getY()+getHeight()/2f)/(h*unit);
                } else if (!repeated && tappable && isEnabled() && event.getEventTime()-event.getDownTime()<400) {
                    performClick();
                }
            }
            return true;
        }

        @Override public boolean performClick() { return super.performClick(); }
    }

    private Button movable(String label,Runnable action) {
        return setup(new PlayButton(owner),label,action);
    }

    private Button button(String label, Runnable action) {
        return setup(new Button(owner),label,action);
    }

    private Button setup(Button button,String label,Runnable action) {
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
        shape.setCornerRadius((button == primary || button == create || button == training || button == resume || button == mute ? 15 : 60) * unit);
        shape.setColor(fill);
        shape.setStroke(Math.round((button == fire ? 2.5f : 1)*unit),
                button == fire || button == torch || button == aim || button == refill ? color : 0x44ffffff);
        button.setBackground(new RippleDrawable(ColorStateList.valueOf(0x558acaff), shape, null));
        button.setText(label);
        if (button == primary || button == fire || button == training || button == mute) button.setContentDescription(label);
        button.setTextColor(color);
        button.setEnabled(enabled);
        boolean control=button==aim || button==fire || button==torch || button==refill;
        button.setAlpha((control?.5f:1f)*(enabled?1f:.66f));
    }

    void practice(FloorView floor) {
        trainingCamera=floor;
        practice = new Practice(owner,() -> floor.latest,blaster);
        show(Screen.PRACTICE);
    }

    void show(Screen next) {
        screen = next;
        if (next != Screen.ARENA && next != Screen.PRACTICE) resetAim();
        if (next == Screen.HOME) {
            overlay.clear();
            hurtAt = -10;
            practice = null;
            trainingCamera=null;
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
        boolean transition = game == null || screen != Screen.ARENA || game.phase != next.phase || game.scanning() != next.scanning() || recovering;
        if (game == null || game.round != next.round) {
            overlay.clear();
            hurtAt = -10;
            blaster.select(next.me.weapon());
        } else {
            for (int j=game.hits.length; j<next.hits.length; j++) overlay.hit(next.hits[j],receivedAt,.5f,.5f);
        }
        if (game != null && game.me.hp() > next.me.hp()) hurtAt = receivedAt;
        if (game!=null && next.me.weapon()!=game.me.weapon()) blaster.select(next.me.weapon());
        game = next;
        refreshWeapon();
        if (game.teams()) transition |= screen!=Screen.ARENA || (badge!=null && game.phase==Game.Phase.LOBBY);
        if (next.active) warmup.activated();
        if (next.effect != null && next.effect.mine()) {
            flashAt = Game.clock();
            flash = next.effect;
            blaster.animate(flash.type().equals("reload") || game.me.ammo() == 0, flash.type().equals("fire"), flashAt);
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
        boolean solo = screen == Screen.SOLO;
        float column = w*.747f;
        create.setVisibility(home ? VISIBLE : GONE);
        place(create,column,h/2-64,240,51,17);
        style(create,"สร้างห้อง",MINT,INK,true);
        training.setVisibility(home || solo ? VISIBLE : GONE);
        place(training,solo ? w/2 : column,h/2+(solo ? -25 : 64),240,51,17);
        style(training,solo ? "ฝึกยิงโดรน" : "เล่นคนเดียว",solo ? MINT : ORANGE,INK,true);
        guide.setVisibility(solo ? VISIBLE : GONE);
        credits.setVisibility(solo ? VISIBLE : GONE);
        soundNotes.setVisibility(about ? VISIBLE:GONE);
        place(soundNotes,w/2-180,h/2+125,142,40,14);
        style(soundNotes,"เครดิตเสียง",GLASS,MINT,true);
        portrait.setVisibility(about ? VISIBLE : GONE);
        int size = Math.round(unit * (about ? 171 : 31));
        LayoutParams photo = new LayoutParams(size, about ? Math.round(size * 1.07f) : size);
        photo.leftMargin = Math.round((about ? w/2-266 : w*.07f+132)*unit);
        photo.topMargin = Math.round(h*unit/2-photo.height/2f + (about ? 0 : 117*unit));
        portrait.setLayoutParams(photo);
        portrait.invalidateOutline();
        place(guide,w/2-62,h/2+109,110,45,16);
        place(credits,w/2+62,h/2+109,110,45,16);
        style(guide,"▶  วิธีเล่น",0xff0a383c,MINT,true);
        style(credits,"ผู้สร้าง",GLASS,WHITE,true);
        credits.setPadding(0,0,0,0);
        close.setContentDescription(about ? "ปิดเครดิต" : "ออกจากห้อง");
        boolean arena = screen == Screen.ARENA;
        boolean live = arena && !game.drill && !game.scanning() && game.phase == Game.Phase.LIVE && !game.paused && !recovering;
        boolean card = arena && !game.drill && !game.scanning() && (game.phase == Game.Phase.LOBBY || game.phase == Game.Phase.FINISHED);
        loadout.setVisibility(solo || card ? VISIBLE:GONE);
        boolean team=card && game.teams();
        place(loadout,team?w/2+117:w/2,h/2+(solo?-74:18),216,40,15);
        refreshWeapon();
        primary.setVisibility(home || solo || screen == Screen.ERROR || card ? VISIBLE : GONE);
        close.setVisibility(screen == Screen.HOME ? GONE : VISIBLE);
        for (Button b : new Button[]{torch,resume,quit,mute}) b.setVisibility(GONE);
        clockTouch.setVisibility(GONE);
        LayoutParams clockBounds=new LayoutParams(Math.round(78*unit),Math.round(55*unit));
        clockBounds.leftMargin=Math.round(10*unit);
        clockBounds.topMargin=Math.round(6*unit);
        clockTouch.setLayoutParams(clockBounds);
        place(torch,w-36,34,45,45,22);
        float row=menuTop()+67;
        place(resume,w/2-101,row,144,46,17);
        place(mute,w/2+20,row,86,46,14);
        place(quit,w/2+122,row,100,46,15);
        aim.setVisibility(live ? VISIBLE : GONE);
        fire.setVisibility(live ? VISIBLE : GONE);
        refill.setVisibility(live ? VISIBLE : GONE);
        place(primary, home ? column : team ? w/2+117 : w/2, h/2+(home ? 0 : solo ? 37 : 83), 240, 51, 17);
        place(close, 36, 34, 48, 48, 27);

        place(fire, w-94, h-71, 88, 88, 22);
        place(aim, 86, h-71, 76, 76, 20);
        place(refill, 163, h-71, 52, 52, 24);
        style(close, "×", GLASS, WHITE, true);
    }

    private float menuTop() { return Math.max(8,h*.45f-124); }

    @Override protected void onDraw(Canvas c) {
        if (unit == 0) return;
        c.save();
        c.scale(unit, unit);
        double now = Game.clock();
        boolean camera = screen == Screen.ARENA || screen == Screen.SCAN || practice != null;
        if (camera) owner.marks.draw(c,owner.frame(),w,h,zoom,now);
        p.setShader(camera ? shade : glow);
        p.setStyle(Paint.Style.FILL);
        p.setAlpha(255);
        c.drawRect(0,0,w,h,p);
        p.setShader(null);
        switch (screen) {
            case HOME -> home(c);
            case SOLO -> {
                label(c,"เล่นคนเดียว",w/2,h/2-126,26,WHITE);
                style(primary,"ฝึกหลบ • สแกน iPhone",ORANGE,INK,true);
            }
            case HOST -> {
                float x = w/2-155,y=h/2,r=Math.min(111,h*.31f);
                roomFrame.set(x-r,y-r,x+r,y+r);
                if (badge != null) c.drawBitmap(badge,null,roomFrame,null);
                label(c,"รอเพื่อนเข้าห้อง",w/2+126,y-37,25,WHITE);
                label(c,"เลือก สแกนเข้าห้อง แล้วส่องรหัสนี้",w/2+126,y+7,16,MINT);
                label(c,"ใช้ Wi-Fi เดียวกัน",w/2+126,y+44,15,PALE);
            }
            case CREDITS -> credits(c);
            case SCAN -> scan(c, now);
            case ERROR, CONNECT -> status(c, now);
            case ARENA -> arena(c, now);
            case PRACTICE -> {
                practice.draw(c,w,h,now);
                boolean playing = practice.playing();
                if (!playing && !practice.preparing() && lit) owner.torch(false);
                primary.setVisibility(playing || practice.round==null ? GONE : VISIBLE);

                if (playing) {
                    style(fire,owner.weapon.lob()?"ปา":"ยิง",0x50000000,MINT,practice.canFire());
                    style(refill,"↻",0x60000000,WHITE,practice.canFire() && practice.round.ammo < owner.weapon.capacity);
                } else {
                    style(primary,"เล่นอีก",MINT,INK,true);
                }
            }
        }
        boolean solo = practice != null;
        boolean live = solo ? practice.playing() && !practice.counting() :
                game != null && game.phase == Game.Phase.LIVE && !game.scanning();
        boolean paused = live && (solo ? practice.paused : game.paused);
        boolean drill = !solo && game != null && game.drill;
        boolean play = live && !paused && !recovering && !drill;
        blaster.visible(play || (paused && !drill && !recovering));
        clockTouch.setVisibility(play ? VISIBLE:GONE);
        if (!play) resetAim();
        aim.setVisibility(play ? VISIBLE : GONE);
        if ((live && !drill) || recovering || solo) {
            boolean preparing=solo && practice.preparing();
            close.setVisibility(recovering || (solo && !live) ? VISIBLE : GONE);
            fire.setVisibility(play ? VISIBLE : GONE);
            refill.setVisibility(play ? VISIBLE : GONE);
            torch.setVisibility(play || preparing ? VISIBLE : GONE);
            if (play) style(aim,zoom > 1 ? "1.5×" : "เล็ง",zoom > 1 ? MINT : 0x55000000,zoom > 1 ? INK : WHITE,true);
            if (play || preparing) {
                style(torch,"",0x55000000,lit ? MINT : WHITE,owner.hasTorch());
                torch.setContentDescription(lit ? "ปิดไฟฉาย" : "เปิดไฟฉาย");
                flashlight(c,w-36,34,lit ? MINT : WHITE);
            }
            if (recovering) primary.setVisibility(GONE);
            boolean menu = paused && !recovering && !drill;
            resume.setVisibility(menu ? VISIBLE : GONE);
            quit.setVisibility(menu ? VISIBLE : GONE);
            mute.setVisibility(menu ? VISIBLE : GONE);
            if (recovering || menu) {
                if (recovering) {
                    c.drawColor(0xcc02090f);
                    label(c,"กำลังเชื่อมต่ออีกครั้ง",w/2,h/2,25,WHITE);
                } else {
                    float x=w/2, top=menuTop();
                    c.drawColor(0x5202090f);
                    rect(c,x-188,top,376,104,17,0xf006151c);
                    ink(0xa664ffe3,1.2f);
                    c.drawRoundRect(x-188,top,x+188,top+104,17,17,p);
                    ink(MINT,2);
                    c.drawLine(x,top+104,x,top+120,p);
                    ink(MINT,0);
                    c.drawCircle(x,top+121,3,p);
                    label(c,"พักเกม",x-144,top+30,19,WHITE);
                    label(c,owner.weapon.title,x+133,top+28,14,MINT);
                }
                style(resume,"เล่นต่อ",MINT,INK,solo || cameraReady);
                style(mute,muted ? "เปิดเสียง" : "ปิดเสียง",WHITE,INK,true);
                style(quit,"ออกจากเกม",GLASS,ORANGE,true);
            }
        }
        if (!paused && !recovering && ((solo && (practice.preparing() || live)) || (game!=null && screen==Screen.ARENA &&
                (game.phase==Game.Phase.COUNTDOWN || game.phase==Game.Phase.LIVE)))) {
            var sample=owner.frame();
            boolean limited=solo ? practice.needsTracking() : sample!=null && !sample.tracked();
            if(owner.dark || limited) {
                float half=owner.dark?160:227;
                rect(c,w/2-half,63,half*2,35,16,owner.dark?0xffffd751:0xe606151c);
                label(c,owner.dark?"มืดเกินไป • เปิดไฟหรือย้ายไปที่สว่าง":
                        "↔  หาพื้นผิวที่มีลวดลาย แล้วขยับโทรศัพท์ช้า ๆ ไปทางซ้ายและขวา",
                        w/2,86,14,owner.dark?INK:WHITE);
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

    private void flashlight(Canvas c,float x,float y,int color) {
        ink(color,0);
        c.drawRoundRect(x-7,y-10,x+7,y-7,1,1,p);
        c.drawRoundRect(x-7,y-5,x+7,y-1,1,1,p);
        c.drawRoundRect(x-4,y-2,x+4,y+11,2,2,p);
        ink(INK,0);
        c.drawCircle(x,y+3,1.7f,p);
    }

    private void home(Canvas c) {
        float x=w*.09f,y=h/2;
        reticle(c,x+10,y-61,8,MINT);
        text(c,"LASER TAG   /   AR",x+31,y-57,13,MINT,heavy,false);
        float size=Math.min(w*.078f,61);
        text(c,"POP",x,y+12,size,MINT,title,false);
        float offset=p.measureText("POP");
        text(c,"BACK",x+offset,y+12,size,WHITE,title,false);
        text(c,"ต่อ Wi-Fi เดียวกันเพื่อเล่นกับเพื่อน",x,y+53,15,PALE,regular,false);
        style(primary,"สแกนเข้าห้อง",WHITE,INK,true);
    }

    private void credits(Canvas c) {
        float x=w/2-65, y=h/2;
        text(c,"POPBACK",x,y-75,14,MINT,heavy,false);
        text(c,"ผู้สร้างและพัฒนาเกม",x,y-39,16,WHITE,regular,false);
        text(c,"Kriangkrai Khongmueang",x,y,26,WHITE,Typeface.DEFAULT_BOLD,false);
        text(c,"Game Creator & Developer",x,y+30,17,MINT,Typeface.DEFAULT_BOLD,false);
        rect(c,x,y+50,330,1,0,0x4085dbdd);
        text(c,"© 2026 Kriangkrai Khongmueang. All rights reserved.",x,y+79,12,PALE,regular,false);
        text(c,"AnimatedPistol · JUST (Sketchfab) · ดัดแปลงสำหรับเกม",x,y+102,12,MINT,regular,false);
        text(c,"CC BY 4.0 · creativecommons.org/licenses/by/4.0/",x,y+120,12,PALE,regular,false);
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
        label(c,"ส่อง QR จากเครื่องที่สร้างห้อง",x,y-136,20,WHITE);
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
            label(c,"เปิดหน้าห้องบนเครื่องเจ้าห้องค้างไว้",x,y+61,15,PALE);
        }
    }

    private void arena(Canvas c, double now) {
        float x = w/2, y = h/2;
        double time = now+offset;

        if (game.phase == Game.Phase.LIVE) {
            combat(c,now);
        } else if (game.phase == Game.Phase.COUNTDOWN) {
            overlay.count(c,x,y,game.beginAt-time);
        } else if (game.drill) {
            rect(c,x-184,y-62,368,124,26,GLASS);
            label(c,"ฝึกหลบ • ยิงอัตโนมัติ",x,y-10,23,MINT);
            label(c,game.phase == Game.Phase.FINISHED ? "จบรอบ • เริ่มใหม่จาก iPhone" : "พร้อมแล้ว • เริ่มจาก iPhone",x,y+24,17,WHITE);
        } else {
            boolean ended = game.phase == Game.Phase.FINISHED;
            boolean team=game.teams(), full=!team || game.connected==(1<<game.roster.length)-1;
            float mid=team?x+117:x, half=team?268:160;
            rect(c,x-half,y-128,half*2,256,26,0xf006151c);
            if(team) {
                label(c,"ล็อบบี้  •  "+game.roster.length+" คน",x-140,y-88,21,MINT);
                int[] colors={0xffff655e,0xff59aaff,0xffffd34e,0xff61f19a};
                for(int j=0;j<game.roster.length;j++) {
                    float top=y-47+j*35;
                    String mark=(game.connected&(1<<j))==0?"…":game.roster[j].ready()?"✓":"•";
                    label(c,(j%2==0?"A":"B")+"  เสื้อ"+Squad.COLORS[j]+(j==game.seat?" (คุณ)":"")+"  "+mark,x-140,top,17,colors[j]);
                }
                label(c,"สวมเสื้อสีตามที่นั่ง",x-140,y+101,14,PALE);
            }
            primary.setVisibility(full?VISIBLE:GONE);
            loadout.setVisibility(full?VISIBLE:GONE);
            if(!full) {
                if(badge!=null) {
                    roomFrame.set(mid-80,y-103,mid+80,y+57);
                    c.drawBitmap(badge,null,roomFrame,null);
                } else label(c,"รอเพื่อน",mid,y,24,MINT);
                label(c,"สแกนทีละเครื่อง",mid,y+91,17,WHITE);
                return;
            }
            label(c,ended?(game.draw?"เสมอ":game.won?"ชนะ":"แพ้"):"พร้อมเล่น",mid,y-79,25,MINT);
            label(c,"03:00  •  ก้มเครื่องเพื่อพัก",mid,y-43,15,PALE);
            style(primary,!cameraReady?"เปิดกล้อง…":game.me.ready()?"รอเพื่อน":ended?"เล่นอีก":"พร้อม",
                    MINT,INK,cameraReady && !game.me.ready());
        }
    }

    private void combat(Canvas c, double now) {
        float x=w/2, y=h/2;
        boolean locked = game.active && !syncingAim() && sight.damageZone(now) != Game.Zone.MISS;
        boolean busy = game.me.reloading();
        int accent = locked ? MINT : WHITE;
        blaster.paused=game.paused;
        if (!game.drill) blaster.draw(w,h,now,zoom>1 || game.paused,game.me.ammo());
        if (game.paused && !game.drill) return;
        overlay.effects(c,w,h,now,hurtAt,zoom,game.me.hp());
        if (!game.drill) overlay.clock(c,
                (int)Math.max(0,Math.ceil(Game.DURATION-(now+offset-game.beginAt))),-1,game.me.weapon());
        if (game.drill) {
            String status = game.paused ? "พักการฝึก" : owner.dark ? "มืดเกินไป • เปิดไฟเพิ่ม" :
                    sight.crowded() ? "ให้มีคนเดียวในภาพ" : !game.active ? "ยกเครื่องขึ้นทั้งคู่" :
                    locked ? "อยู่ในเป้า" : sight.fresh(now) ? "ขยับเข้ากลางภาพ" : "ถอยให้เห็นตั้งแต่หัวถึงเข่า";
            rect(c,x-132,h-62,264,38,19,GLASS);
            label(c,status,x,h-38,16,locked ? ORANGE : WHITE);
            return;
        }

        if (busy) {
            rect(c,x-60,h-62,120,35,18,GLASS);
            label(c,"กำลังเติม",x,h-39,16,MINT);
        } else if (syncingAim()) {
            rect(c,x-70,h-62,140,35,18,GLASS);
            label(c,"กล้องกำลังพร้อม",x,h-39,16,WHITE);
        } else if (!game.active) {
            rect(c,x-116,h-62,232,35,18,GLASS);
            label(c,game.me.hp()==0 ? "รอจบรอบ":"ยกเครื่องขึ้นทั้งคู่",x,h-39,16,WHITE);
        }
        style(refill,"↻",0x60000000,WHITE,game.canReload());
        style(fire,owner.weapon.lob()?"ปา":"ยิง",0x50000000,accent,canFire());
    }
}
