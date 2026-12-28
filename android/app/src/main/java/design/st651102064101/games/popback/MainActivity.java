package design.st651102064101.games.popback;

import android.Manifest;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.media.AudioAttributes;
import android.media.SoundPool;
import android.net.Uri;
import android.os.Bundle;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.provider.Settings;
import android.view.View;
import android.view.WindowManager;
import android.widget.FrameLayout;
import androidx.activity.ComponentActivity;
import androidx.activity.OnBackPressedCallback;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.camera.view.PreviewView;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;

public final class MainActivity extends ComponentActivity implements RoomLink.Listener, Lens.Listener, SensorEventListener {
    private PreviewView preview;
    private Hud hud;
    private FrameLayout layout;
    private Tutorial tutorial;
    private Lens lens;
    private FloorView floor;
    final SurfaceMarks marks=new SurfaceMarks();
    FloorView.Sample frame() { return floor==null ? null:floor.latest; }
    private boolean practiceRequested, hostRequested;
    private RoomLink room;
    private Room pairing;
    volatile boolean dark;
    @Override public void light(boolean dim) { dark=dim; }
    private int roomSize=2;
    Game.Weapon weapon=Game.Weapon.P17;
    void chooseRoom() {
        new AlertDialog.Builder(this).setTitle("จำนวนผู้เล่น")
            .setItems(new String[]{"2 คน  •  ดวล","3 คน  •  2 ต่อ 1","4 คน  •  2 ต่อ 2"},(dialog,i)->{
                roomSize=i+2; host();
            }).show();
    }
    @Override public void invite(Room code,int seat) {
        hud.badge=code==null?null:Scanner.badge(code.code());
    }
    void chooseWeapon(Game.Weapon choice) {
        if(hud.game!=null && room!=null) room.send(hud.game,Game.Action.EQUIP,Game.Zone.MISS,choice.ordinal());
        else { weapon=choice; hud.refreshWeapon(); }
    }
    private boolean held;
    private Sight.History history=new Sight.History();
    private RoomSpace space = new RoomSpace();
    double bearing(double now) { return space.bearing(now); }
    private Double declination;
    private volatile int bearing = -1;
    private volatile double bearingTime;
    private android.os.CancellationSignal locationRequest;
    private void useLocalFix(android.location.Location point) {
        if (point!=null && Game.clock()-point.getElapsedRealtimeNanos()/1e9 < 86400) {
            declination=(double)new android.hardware.GeomagneticField((float)point.getLatitude(),
                    (float)point.getLongitude(),0,System.currentTimeMillis()).getDeclination();
        }
    }

    private final ActivityResultLauncher<String> approximate = registerForActivityResult(
            new ActivityResultContracts.RequestPermission(), granted -> prepare(hostRequested));

    // Approximate, foreground-only. Derive magnetic declination locally, discard the fix.
    private void calibrateCompass() {
        if (!getPreferences(MODE_PRIVATE).getBoolean("roomCompass",false) ||
                checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) return;
        try {
            var manager = getSystemService(android.location.LocationManager.class);
            var point = manager.getLastKnownLocation(android.location.LocationManager.NETWORK_PROVIDER);
            useLocalFix(point);
            if (declination==null && android.os.Build.VERSION.SDK_INT>=30) {
                android.os.CancellationSignal request=new android.os.CancellationSignal();
                locationRequest=request;
                manager.getCurrentLocation(android.location.LocationManager.NETWORK_PROVIDER,request,getMainExecutor(),fix -> {
                    if (request!=locationRequest || request.isCanceled()) return;
                    useLocalFix(fix);
                    if (sensors!=null && declination!=null)
                        sensors.registerListener(this,sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR),75_000);
                    locationRequest=null;
                });
                hud.postDelayed(request::cancel,8000);
            }
        } catch (SecurityException | IllegalArgumentException unavailable) { declination=null; }
    }

    int north() { return Game.clock()-bearingTime<.45 ? bearing : -1; }
    @Override public void position(RoomSpace.Point point,double at) {
        if (room!=null && hud.game!=null && !hud.game.drill && !hud.recovering) space.receive(point,at);
    }

    void worldSample(Sight sight,RoomSpace.Frame frame) {
        if (room==null || hud.game==null || hud.recovering) return;
        if (!hud.game.paused && hud.game.phase!=Game.Phase.FINISHED) {
            if(hud.game.teams()) {
                if(RoomSpace.blocked(frame.front(),frame.torso())) sight=sight.miss();
                sample(sight);
                return;
            }
            RoomSpace.Result result=space.check(sight,frame,Game.clock());
            if (result.publish()!=null) room.position(result.publish());
            sight=result.sight();
        }
        sample(sight);
    }
    private SensorManager sensors;
    private Sight.TiltPause tilt=new Sight.TiltPause();

    private void startMotion() {
        sensors=getSystemService(SensorManager.class);
        if (sensors!=null) {
            sensors.registerListener(this,sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER),50_000);
            if (declination!=null)
                sensors.registerListener(this,sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR),75_000);
        }
    }
    private Sight.Grip grip = new Sight.Grip();
    private final DodgeDrill drill = new DodgeDrill();
    private final Sight.ShotQueue shots = new Sight.ShotQueue();
    private double lastSent;
    private final Runnable checkGrip = new Runnable() {
        @Override public void run() {
            if (room == null) return;
            room.tick();
            updateGrip();
            if(hud.game!=null && hud.game.reserve==null && hud.field.hits==3) exchange(hud.field.selected(hud.game.drops));
            flushSwap();
            if (hud.game != null && hud.game.drill && drill.expired(Game.clock())) {
                updateDrill(Sight.EMPTY);
            }
            resolveShots();
            hud.postDelayed(this, 40);
        }
    };
    private SoundPool audio;
    private SurroundAudio surround;
    private DroneAudio drones;
    private boolean resumed;
    private int tag, hurtSound;
    private final java.util.Map<String,Integer> cues=new java.util.HashMap<>();
    private final java.util.Set<String> alternate=new java.util.HashSet<>();
    private final int[] playing=new int[12];
    private int voice;

    private void loadCue(String key) { loadCue(key,"Sounds"); }
    private void loadCue(String key,String folder) {
        if (cues.containsKey(key)) return;
        try (var fd=getAssets().openFd("Sidearm/"+folder+"/"+key+".wav")) {
            int sample=audio.load(fd,1);
            cues.put(key,sample);
            surround.load(sample,getAssets().open("Sidearm/"+folder+"/"+key+".wav"));
        } catch (java.io.IOException e) {
            android.util.Log.e("Popback","Cannot load "+key,e);
        }
    }

    private int playAudio(int sample,float volume,double bearing,int priority,boolean loop) {
        int stream=surround.play(sample,bearing,volume,loop,1);
        if(stream!=0) return stream;
        return audio.play(sample,channel(volume,bearing,false),channel(volume,bearing,true),priority,loop?-1:0,1);
    }

    private void stopAudio(int stream) {
        if(stream<0) surround.stop(stream);
        else if(stream>0) audio.stop(stream);
    }

    private void positionAudio(int stream,float volume,double bearing) {
        if(stream<0) surround.update(stream,bearing,volume,1);
        else if(stream>0) audio.setVolume(stream,channel(volume,bearing,false),channel(volume,bearing,true));
    }

    // One attack, one loop and a brake per shooter. The watchdog also
    // covers release events that never arrive from the remote controller.
    private final android.os.Handler motorTimer=android.os.Handler.createAsync(android.os.Looper.getMainLooper());
    private final Motor[] motors={new Motor(),new Motor()};
    private final class Motor {
        private int attack,stream,brake;
        private float level;
        private double direction;
        private boolean live;
        private final Runnable stop=this::release;
        private final Runnable begin=()->{
            if (!live || stream!=0) return;
            int sample=cues.getOrDefault("burst",0);
            if (sample!=0) stream=playAudio(sample,level,direction,2,true);
        };

        void shot(float level,boolean preview,double bearing) {
            this.level=level;
            direction=bearing;
            if (stream<0 && !surround.available()) stream=0;
            positionAudio(stream,level,bearing);
            positionAudio(attack,level,bearing);
            if (!live) {
                if (brake!=0) stopAudio(brake);
                live=true;
                attack=playAudio(cues.getOrDefault("spin",0),level,direction,2,false);
                if (preview) motorTimer.postDelayed(begin,92);
            } else if (stream==0) begin.run();
            motorTimer.removeCallbacks(stop);
            motorTimer.postDelayed(stop,preview ? 870:130);
        }

        void release() {
            live=false;
            motorTimer.removeCallbacks(stop);
            motorTimer.removeCallbacks(begin);
            if (stream==0) return;
            stopAudio(stream);
            stream=0;
            brake=playAudio(cues.getOrDefault("brake",0),level,direction,2,false);
        }

        void silence() {
            motorTimer.removeCallbacks(stop);
            motorTimer.removeCallbacks(begin);
            if (stream!=0) stopAudio(stream);
            if (brake!=0) stopAudio(brake);
            if (attack!=0) stopAudio(attack);
            stream=attack=brake=0;
            live=false;
        }
    }
    void releaseTrigger() { motors[0].release(); }
    void listen(Game.Weapon item) {
        if (muted) return;
        motors[0].silence();
        if (item==Game.Weapon.MINI) motors[0].shot(.62f,true,Double.NaN);
        else playWeapon(item,false,.62f);
    }
    void playWeapon(Game.Weapon item,boolean reload,float volume) {
        playWeapon(item,reload,volume,false,Double.NaN);
    }

    private void playWeapon(Game.Weapon item,boolean reload,float volume,boolean remote,double bearing) {
        if (muted || (item.lob() && reload)) return;
        Motor motor=motors[remote ? 1:0];
        if (item==Game.Weapon.MINI && !reload && cues.containsKey("burst")) {
            motor.shot(volume,false,bearing);
            return;
        }
        motor.release();
        String key;
        if (reload) key="load_"+item.handling;
        else {
            key=item.report+(alternate.add(item.report)?"0":"1");
            if (key.endsWith("1")) alternate.remove(item.report);
        }
        int sample=cues.getOrDefault(key,0);
        if (sample==0) return;
        int slot=reload ? playing.length-1 : voice;
        if (playing[slot]!=0) stopAudio(playing[slot]);
        playing[slot]=playAudio(sample,volume,bearing,reload?2:1,false);
        if (!reload) voice=(voice+1)%(playing.length-1);
    }

    void stopWeaponAudio() {
        if (drones != null) drones.stop();
        stopShots();
        if (surround!=null) surround.drop();
    }

    void stopFlight() {
        if (drones != null) drones.stopLoops();
    }

    void droneDestroyed(int i) {
        if (!muted && resumed) drones.destroyed(i);
    }

    void flightSound(DroneAudio.Mix[] cues, boolean takeoff, double now) {
        if (!muted && resumed) drones.update(cues, takeoff, now);
    }

    void stopShots() {
        for (Motor motor:motors) motor.silence();
        for (int stream:playing) if (stream!=0) stopAudio(stream);
        java.util.Arrays.fill(playing,0);
    }
    private boolean muted;
    private AlertDialog confirm;
    private final ActivityResultLauncher<String> permission = registerForActivityResult(
            new ActivityResultContracts.RequestPermission(), granted -> {
                if (granted) {
                    if (practiceRequested) train(); else if (hostRequested) host(); else scan();
                }
                else hud.error("อนุญาตให้ Popback ใช้กล้องเพื่อสแกนและเล็ง", !shouldShowRequestPermissionRationale(Manifest.permission.CAMERA));
            });

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        layout = new FrameLayout(this);
        preview = new PreviewView(this);
        preview.setImplementationMode(PreviewView.ImplementationMode.COMPATIBLE);
        preview.setScaleType(PreviewView.ScaleType.FILL_CENTER);
        preview.setVisibility(View.INVISIBLE);
        hud = new Hud(this);
        layout.addView(preview);
        hud.blaster.mount(layout);
        layout.addView(hud);
        setContentView(layout);
        AudioAttributes effect = new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build();
        surround = new SurroundAudio(this,effect);
        audio = new SoundPool.Builder().setMaxStreams(28).setAudioAttributes(effect).build();
        for (String key:new String[]{"liftoff","spindown","rotor0","rotor1","rotor2"}) loadCue(key);
        drones = new DroneAudio(audio,cues,surround);
        for (String key:new String[]{"spin","burst","brake"}) loadCue(key,"Minigun");
        tag = audio.load(this,R.raw.tag,1);
        hurtSound = audio.load(this,R.raw.hurt,1);
        try {
            surround.load(tag,getResources().openRawResource(R.raw.tag));
            surround.load(hurtSound,getResources().openRawResource(R.raw.hurt));
        } catch(java.io.IOException e) {
            android.util.Log.w("Popback","Surround impact cue unavailable",e);
        }
        for (var item:Game.Weapon.values()) {
            loadCue(item.report+"0");
            loadCue(item.report+"1");
            if (!item.lob()) loadCue("load_"+item.handling);
        }
        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override public void handleOnBackPressed() {
                if (tutorial != null) dismissGuide();
                else if (hud.screen == Hud.Screen.HOME) finish();
                else back();
            }
        });
        if (!getPreferences(MODE_PRIVATE).getBoolean("seenDuelGuideV2",false)) showGuide();
    }

    void showGuide() {
        if (tutorial != null || (hud.screen != Hud.Screen.HOME && hud.screen != Hud.Screen.SOLO)) return;
        hud.setVisibility(View.INVISIBLE);
        tutorial = new Tutorial(this, this::dismissGuide);
        layout.addView(tutorial);
    }

    private void dismissGuide() {
        if (tutorial == null) return;
        getPreferences(MODE_PRIVATE).edit().putBoolean("seenDuelGuideV2", true).apply();
        Tutorial old = tutorial;
        tutorial = null;
        old.stop();
        layout.removeView(old);
        hud.setVisibility(View.VISIBLE);
    }

    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        if (tutorial != null) tutorial.resumeMovie();
    }

    void resetTilt() { tilt=new Sight.TiltPause(); }
    @Override protected void onPause() {
        resumed = false;
        if(room!=null) room.keepPaused();
        resetTilt();
        stopWeaponAudio();
        if (tutorial != null) tutorial.suspendMovie();
        torch(false);
        hud.pauseTraining();
        if (hud.game != null && !hud.game.drill) submit(Game.Action.PAUSE);
        if (hud.game != null && hud.game.drill) leave();
        super.onPause();
    }

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) {
            WindowInsetsControllerCompat bars = WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView());
            bars.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            bars.hide(WindowInsetsCompat.Type.systemBars());
        }
    }

    void train() {
        practiceRequested = true;
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            permission.launch(Manifest.permission.CAMERA);
            return;
        }
        leave();
        com.google.ar.core.Session session = null;
        try {
            session = new com.google.ar.core.Session(this);
            floor = new FloorView(this,session);
            session.resume();
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_SECURE);
            layout.addView(floor,0);
            floor.onResume();
            hud.practice(floor);
            startMotion();
        } catch (Exception | LinkageError unavailable) {
            if (floor == null && session != null) session.close();
            trainingFailed(floor);
        }
    }

    void trainingFailed(FloorView source) {
        if (source != floor) return;
        if (room != null && lens != null) {
            floor.close();
            layout.removeView(floor);
            floor=null;
            space=new RoomSpace();
            cameraInterrupted();
            preview.setVisibility(View.VISIBLE);
            lens.aim();
            lens.start();
            return;
        }
        leave();
        hud.trainingError("เปิด AR ไม่ได้ ตรวจ Google Play Services for AR และสิทธิ์กล้อง");
    }

    void host() { prepare(true); }
    void scan() { prepare(false); }

    private void prepare(boolean host) {
        practiceRequested = false;
        hostRequested = host;
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            permission.launch(Manifest.permission.CAMERA);
            return;
        }
        if (!getPreferences(MODE_PRIVATE).contains("roomCompass") && hud.screen!=Hud.Screen.SOLO) {
            new AlertDialog.Builder(this).setTitle("ช่วยเทียบทิศกล้อง")
                    .setMessage("ใช้ตำแหน่งช่วยเทียบทิศกับเพื่อน ส่งเฉพาะข้อมูลเกมและการเคลื่อนที่ในห้อง ภาพและวิดีโออยู่ในเครื่อง ไม่ส่งพิกัด GPS")
                    .setPositiveButton("ใช้ตำแหน่งโดยประมาณ",(dialog,id) -> {
                        getPreferences(MODE_PRIVATE).edit().putBoolean("roomCompass",true).apply();
                        approximate.launch(Manifest.permission.ACCESS_COARSE_LOCATION);
                    }).setNegativeButton("เล่นโดยไม่ใช้ตำแหน่ง",(dialog,id) -> {
                        getPreferences(MODE_PRIVATE).edit().putBoolean("roomCompass",false).apply();
                        prepare(host);
                    }).show();
            return;
        }
        leave();
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_SECURE);
        preview.setVisibility(View.VISIBLE);
        lens = new Lens(this,preview,this);
        if (host) {
            pairing = Room.create();
            room = new RoomLink(this,pairing,this);
            hud.badge = Scanner.badge(pairing.code());
            hud.show(Hud.Screen.HOST);
            if(roomSize>2) room.hostTeam(roomSize); else room.host();
        } else {
            hud.show(Hud.Screen.SCAN);
            lens.start();
        }
    }

    void openSettings() {
        startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName())));
    }

    @Override public void scanned(Room code) {
        if (hud.screen != Hud.Screen.SCAN) return;
        hud.show(Hud.Screen.CONNECT);
        pairing = code;
        hud.badge = null;
        room = new RoomLink(this, code, this);
        room.join();
    }

    // Never open CameraX and ARCore together. CameraX still works on non-AR phones.
    boolean fallbackActive() { return lens!=null && lens.analyzed(); }
    void duelCamera() {
        if (lens!=null) lens.close();
        lens=new Lens(this,preview,this);
        preview.setVisibility(View.INVISIBLE);
        com.google.ar.core.Session session=null;
        try {
            session=new com.google.ar.core.Session(this);
            floor=new FloorView(this,session,lens);
            session.resume();
            layout.addView(floor,0);
            floor.onResume();
        } catch (Exception | LinkageError unavailable) {
            if (session!=null) session.close();
            floor=null;
            preview.setVisibility(View.VISIBLE);
            lens.aim();
            lens.start();
        }
    }

    @Override public void update(Game state, double receivedAt) {
        if (room == null || pairing == null) return;
        if (state.drill != pairing.drill) {
            failed("โหมดไม่ตรงกัน กรุณาสแกนห้องใหม่");
            return;
        }
        if (hud.screen == Hud.Screen.CONNECT || hud.screen == Hud.Screen.HOST) {
            if(!state.teams()) hud.badge=null;
            if (state.drill) lens.aim(true);
            else { calibrateCompass(); duelCamera(); }
            startMotion();
            hud.post(checkGrip);
        }
        if (state.drill && !state.active) {
            drill.reset();
            shots.clear();
        }
        if (state.scanning() || state.phase != Game.Phase.LIVE || state.paused) {
            shots.clear();
            held = false;
        }
        Game previous = hud.game;
        boolean resumed=previous!=null && previous.paused && !state.paused;
        boolean started=previous!=null && state.phase==Game.Phase.LIVE && previous.phase==Game.Phase.COUNTDOWN;
        boolean reset=previous==null || previous.round!=state.round || resumed;
        if (reset) resetTilt();
        if (reset || started) { space=new RoomSpace(); history=new Sight.History(); }
        if(reset || state.paused || state.phase!=Game.Phase.LIVE) {
            pendingSwap=null;
            peerLoadUntil=0;
        } else if(previous.friend.weapon()!=state.friend.weapon()) {
            // Both players may pick up the same kind of supply on the same frame.
            peerLoadUntil=Game.clock()+8;
            if(pendingSwap!=null) expiry=peerLoadUntil;
        }
        if (started || resumed) {
            hud.sight = Sight.EMPTY;
            shots.clear();
            if (!state.drill && state.phase==Game.Phase.LIVE) {
                hud.warmup.restart(Game.clock());
                held=false;
            }
            lens.resumeTracking();
        }
        boolean hurt = previous != null && state.me.hp() < previous.me.hp();
        boolean refill = previous != null && state.me.ammo() == 0 && previous.me.ammo() > 0;
        if (state.paused || state.phase == Game.Phase.FINISHED) torch(false);
        if (state.paused && previous!=null && !previous.paused) stopWeaponAudio();
        if (previous != null && previous.round == state.round) {
            for (int j=previous.hits.length;j<state.hits.length;j++) confirmed();
        }
        if(weapon!=state.me.weapon()) { pendingSwap=null; hud.field.lastSwap=Game.clock(); shots.clear(); marks.clear(); stopWeaponAudio(); }
        weapon=state.me.weapon();
        hud.install(state, receivedAt);
        Game.Effect effect = state.effect;
        boolean shot = effect != null && effect.type().equals("fire");
        if (previous==null || previous.round!=state.round || state.paused) marks.clear();
        if (shot && effect.mine()) marks.confirm(effect.zone()==Game.Zone.MISS && !hud.field.confirmStrike(receivedAt,state.inputSerial) && clearSurface(receivedAt),weapon,receivedAt);
        feedback(hurt,shot,refill || (effect != null && effect.mine() && !shot),effect != null && effect.mine(),remoteBearing(state));
    }

    void confirmed() { confirmed(Double.NaN); }

    void confirmed(double bearing) {
        if (!muted) playAudio(tag,.78f,bearing,3,false);
    }

    void zoom(float factor) {
        // Magnify the displayed image only. The analysis frame stays uncropped.
        preview.setScaleX(factor);
        preview.setScaleY(factor);
        if (floor != null) floor.zoom = factor;
    }

    boolean hasTorch() {
        return floor != null ? getPackageManager().hasSystemFeature(PackageManager.FEATURE_CAMERA_FLASH)
                : lens != null && lens.hasTorch();
    }

    void torch(boolean enabled) {
        if (hud == null || hud.lit == enabled) return;
        hud.lit = enabled && hasTorch();
        if (floor != null) floor.torch(hud.lit);
        else if (lens != null) lens.torch(hud.lit);
    }

    @Override public void torchFailed() { hud.lit = false; }

    @Override public void connection(boolean recovering) {
        hud.connection(recovering);
        if (recovering) {
            history=new Sight.History(); space=new RoomSpace(); pendingSwap=null;
            resetTilt();
            hud.sight=Sight.EMPTY;
            torch(false);
            shots.clear();
            held = false;
            drill.reset();
        }
    }

    private double remoteBearing(Game state) {
        if (state.drill) return Double.NaN;
        double now=Game.clock();
        double bearing=state.teams() ? Double.NaN : space.bearing(now);
        if (Double.isFinite(bearing)) return bearing;
        Sight sight=hud.sight;
        if (!sight.fresh(now) || sight.crowded() || sight.shoulder()==null ||
                (state.teams() && (state.sourceSeat<0 || state.sourceSeat!=sight.color()))) return Double.NaN;
        return Math.max(-65,Math.min(65,(sight.shoulder().x-.5)*130));
    }

    static float channel(float volume,double bearing,boolean right) {
        if (!Double.isFinite(bearing)) return volume;
        double radians=Math.toRadians(bearing);
        double pan=Math.max(-.92,Math.min(.92,1.28*Math.sin(radians)));
        double gain=1-.4*Math.max(0,-Math.cos(radians));
        double angle=(1+pan)*Math.PI/4;
        return (float)(volume*gain*(right ? Math.sin(angle) : Math.cos(angle)));
    }

    void droneFire(double bearing) { playWeapon(Game.Weapon.M16,false,.34f,true,bearing); }

    void feedback(boolean hurt, boolean shot, boolean chargeNeeded, boolean mine) {
        feedback(hurt,shot,chargeNeeded,mine,Double.NaN);
    }

    void feedback(boolean hurt, boolean shot, boolean chargeNeeded, boolean mine, double bearing) {
        if (!muted) {
            if (hurt) playAudio(hurtSound,.93f,bearing,4,false);
            if (shot) {
                Game.Weapon gun=mine || hud.game==null ? weapon : hud.game.sourceWeapon;
                playWeapon(gun,false,mine ? .72f : .34f,!mine,mine ? Double.NaN : bearing);
            }
            if (chargeNeeded) playWeapon(weapon,true,.76f);
        }
        if (hurt || shot) {
            Vibrator motor = getSystemService(Vibrator.class);
            if (motor != null && motor.hasVibrator())
                motor.vibrate(VibrationEffect.createOneShot(hurt ? 85 : 24, hurt ? 220 : 105));
        }
    }

    @Override public void cameraInterrupted() {
        if(room!=null) room.keepPaused();
        resetTilt();
        torch(false);
        if (hud.game != null && !hud.game.drill) submit(Game.Action.PAUSE);
        shots.clear();
        drill.reset();
        held = false;
        hud.resetAim();
        hud.sight = Sight.EMPTY;
        hud.cameraReady = false;
    }

    @Override public void analysisFailed() {
        hud.analysisFailed(Game.clock());
        shots.clear();
        updateDrill(Sight.EMPTY);
    }

    @Override public void sample(Sight sight) {
        hud.analysisFailedAt=Double.NaN;
        hud.cameraReady = true;
        if (hud.recovering) return;
        if (hud.game!=null && !hud.game.paused && hud.game.phase==Game.Phase.LIVE)
            hud.warmup.observe(sight,Game.clock());
        if(hud.game!=null && hud.game.teams() && !hud.game.enemy(sight.color()))
            sight=new Sight(Game.Zone.MISS,null,1,false,sight.crowded() || sight.verified(),sight.capturedAt());
        if(sight.personObserved()) {
            lastPerson=Game.clock();
            marks.clear();
        }
        if(hud.game!=null && !hud.game.drill && !hud.game.paused && hud.game.phase==Game.Phase.LIVE)
            sight=history.filter(sight,hud.game.teams(),Game.clock());
        hud.sight = sight;
        updateDrill(sight);
        resolveShots();
    }

    private void updateDrill(Sight sight) {
        if (room == null || hud.game == null || !hud.game.drill || !hud.game.active) return;
        double now = Game.clock();
        Game.Action before = drill.status();
        boolean fire = drill.sample(hud.game,sight,grip.held(now) && !dark,now);
        if (drill.status() != before) submit(drill.status());
        if (drill.status() != Game.Action.LOCKED) shots.clear();
        if (fire) submit(Game.Action.FIRE);
    }

    @Override public void onSensorChanged(SensorEvent event) {
        if (sensors == null) return;
        if (event.sensor.getType()==Sensor.TYPE_ROTATION_VECTOR) {
            float[] r = new float[9];
            SensorManager.getRotationMatrixFromVector(r,event.values);
            if (declination!=null && event.accuracy>=SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM && Math.hypot(r[2],r[5])>.5) {
                bearing=((int)Math.round(Math.toDegrees(Math.atan2(-r[2],-r[5]))+declination)+360)%360;
                bearingTime=Game.clock();
            } else bearing=-1;
            return;
        }
        float g = SensorManager.GRAVITY_EARTH;
        double x=event.values[0]/g, y=event.values[1]/g, z=event.values[2]/g;
        double stamp=event.timestamp/1e9;
        boolean fresh=(android.os.SystemClock.elapsedRealtimeNanos()-event.timestamp)<250_000_000L;
        hud.blaster.gait.sample(x,y,z,stamp,fresh && hud.canPause());
        if (fresh) {
            // Android reports upward acceleration. Convert it to downward/right
            // and upward components in the current landscape orientation.
            int rotation=getWindowManager().getDefaultDisplay().getRotation();
            switch (rotation) {
                case android.view.Surface.ROTATION_90 -> hud.blaster.sampleBank(-y,-x,stamp);
                case android.view.Surface.ROTATION_180 -> hud.blaster.sampleBank(x,-y,stamp);
                case android.view.Surface.ROTATION_270 -> hud.blaster.sampleBank(y,x,stamp);
                default -> hud.blaster.sampleBank(-x,y,stamp);
            }
            if(hud.practice!=null) hud.practice.field.lower(z);
            else hud.field.lower(z);
            boolean paused=hud.practice!=null ? hud.practice.paused : hud.game!=null && hud.game.paused;
            boolean enabled=hasWindowFocus() && !hud.recovering &&
                    (hud.practice!=null ? hud.practice.playing() && !hud.practice.counting() :
                    room!=null && hud.game!=null && !hud.game.drill && hud.cameraReady &&
                            hud.game.phase==Game.Phase.LIVE && !hud.game.scanning());
            if (tilt.lift(x,y,z,stamp,paused,enabled)) hud.resumeFromTilt();
            else if (enabled && !paused && tilt.sample(x,y,z,stamp,true)) hud.pauseFromTilt();
        }
        if (hud.practice!=null) return;
        grip.sample(x,y,z,stamp);
        updateGrip();
    }

    @Override public void onAccuracyChanged(Sensor sensor, int accuracy) {}

    private void updateGrip() {
        if (room == null || hud.game == null || !hud.cameraReady || hud.recovering || hud.syncingAim() ||
                hud.game.phase != Game.Phase.LIVE || hud.game.scanning() || hud.game.paused) return;
        double now = Game.clock();
        boolean up = grip.held(now) && !hud.analysisUnavailable(now);
        if(!up && !grip.flatSample(now)) { held=false; lastSent=Double.NEGATIVE_INFINITY; return; }
        if (up != held || now-lastSent >= .16) {
            held = up;
            lastSent = now;
            submit(up ? Game.Action.HELD : Game.Action.FLAT);
        }
    }

    private double lastPerson=-10;
    private boolean clearSurface(double now) {
        return now-lastPerson>.45 && !hud.sight.verified() && !hud.sight.crowded() &&
                now>=hud.sight.capturedAt() && now-hud.sight.capturedAt()<.25;
    }
    private Game.Weapon pendingSwap;
    private double expiry,retry,peerLoadUntil;
    private boolean canSwap() {
        return room!=null && hud.game!=null && !hud.game.drill && !hud.recovering && hud.cameraReady
            && hud.game.trigger()!=null && hud.supplyAge()>=8;
    }
    boolean pickupReady() {
        return canSwap() && hud.game.reserve==null && hud.field.centered(hud.supplyAge());
    }
    private void flushSwap() {
        if(pendingSwap==null) return;
        double now=Game.clock();
        if(!canSwap() || grip.flatSample(now) || now>expiry || weapon==pendingSwap) { pendingSwap=null; return; }
        if(!hud.game.active || !grip.held(now) || now<retry) return;
        retry=now+.25;
        chooseWeapon(pendingSwap);
    }
    void exchange(Game.Weapon next) {
        double now=Game.clock();
        if(!canSwap() || pendingSwap!=null || now-hud.field.lastSwap<.45 ||
            (hud.game.reserve==null && hud.field.hits!=3)) return;
        pendingSwap=next;
        expiry=Math.max(now+1.5,peerLoadUntil);
        retry=now;
        shots.clear();
        releaseTrigger();
        flushSwap();
    }
    void submit(Game.Action action) {
        if (room == null || hud.game == null || hud.recovering || !hud.cameraReady || action == null) return;
        if (action != Game.Action.FIRE) {
            room.send(hud.game, action, Game.Zone.MISS);
            return;
        }
        if(pickupReady()) {
            double now=Game.clock();
            if(hud.game.active && grip.held(now) && hud.field.requestStrike(now,hud.game.teams()?-1:room.nextInputSerial())) {
                shots.clear();
                room.send(hud.game,hud.game.teams()?Game.Action.TAG:Game.Action.FIRE,Game.Zone.MISS,-1);
            }
            return;
        }
        if (pendingSwap!=null || !hud.canFire()) return;
        double now = Game.clock();
        if (!grip.held(now)) return;

        marks.aim(frame(),clearSurface(now),
                hud.game.me.ammo(),now);
        shots.tap(hud.sight,now,hud.game.teams());
        resolveShots();
    }

    private void resolveShots() {
        if (room == null || hud.game == null) return;
        double now = Game.clock();
        Game.Zone zone;
        while ((zone = shots.poll(hud.sight,hud.game.active && grip.held(now),now)) != null)
            if (!hud.game.drill || zone != Game.Zone.MISS)
                room.send(hud.game,hud.game.teams()?Game.Action.TAG:Game.Action.FIRE,zone,hud.sight.color());
    }

    boolean toggleMute() {
        muted=!muted;
        if (muted) stopWeaponAudio();
        return muted;
    }

    void back() {
        if (hud.screen == Hud.Screen.SOLO || hud.screen == Hud.Screen.CREDITS) { hud.show(Hud.Screen.HOME); return; }
        if (hud.recovering) { leave(); return; }
        if (hud.game == null || hud.game.drill || hud.game.phase != Game.Phase.LIVE) {
            leave();
            return;
        }
        if (confirm != null && confirm.isShowing()) return;
        confirm = new AlertDialog.Builder(this).setMessage("ออกจากห้อง?")
                .setPositiveButton("ออกจากห้อง", (dialog, id) -> leave())
                .setNegativeButton("เล่นต่อ", null).show();
    }

    @Override public void failed(String reason) {
        leave();
        hud.error(reason, false);
    }

    void leave() {
        stopWeaponAudio();
        marks.clear();
        torch(false);
        dark=false;
        hud.recovering = false;
        hud.removeCallbacks(checkGrip);
        drill.reset();
        if (sensors != null) sensors.unregisterListener(this);
        sensors = null;
        tilt=new Sight.TiltPause();
        shots.clear();
        held = false;
        grip = new Sight.Grip();
        if (confirm != null) confirm.dismiss();
        if (room != null) room.close();
        if (lens != null) lens.close();
        if (floor != null) {
            floor.close();
            layout.removeView(floor);
            floor = null;
        }
        lens = null;
        pendingSwap=null; history=new Sight.History();
        room = null;
        pairing = null;
        space=new RoomSpace();
        bearing=-1;
        declination=null;
        if (locationRequest!=null) locationRequest.cancel();
        locationRequest=null;
        hud.badge = null;
        preview.setVisibility(View.INVISIBLE);
        hud.show(Hud.Screen.HOME);
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_SECURE);
    }

    @Override protected void onStop() {
        if (lens != null || floor != null || room != null) leave();
        super.onStop();
    }

    @Override protected void onDestroy() {
        if (lens != null || floor != null || room != null) leave();
        if (tutorial != null) tutorial.stop();
        hud.blaster.close();
        stopWeaponAudio();
        surround.drop();
        audio.release();
        super.onDestroy();
    }
}
