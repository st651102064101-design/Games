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
    private boolean practiceRequested, hostRequested;
    private RoomLink room;
    private Room pairing;
    private boolean verifying, held;
    private SensorManager sensors;
    private Sight.Grip grip = new Sight.Grip();
    private final DodgeDrill drill = new DodgeDrill();
    private final Sight.ShotQueue shots = new Sight.ShotQueue();
    private double lastSent;
    private final Runnable checkGrip = new Runnable() {
        @Override public void run() {
            if (room == null) return;
            room.tick();
            updateGrip();
            if (hud.game != null && hud.game.drill && drill.expired(Game.clock())) {
                updateDrill(Sight.EMPTY);
            }
            resolveShots();
            hud.postDelayed(this, 40);
        }
    };
    private SoundPool audio;
    private int pulse, charge, tag, hurtSound, carbine, bolt;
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
        layout.addView(hud);
        setContentView(layout);
        AudioAttributes effect = new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build();
        audio = new SoundPool.Builder().setMaxStreams(4).setAudioAttributes(effect).build();
        pulse = audio.load(this, R.raw.pulse, 1);
        charge = audio.load(this, R.raw.charge, 1);
        tag = audio.load(this,R.raw.tag,1);
        hurtSound = audio.load(this,R.raw.hurt,1);
        carbine = audio.load(this,R.raw.carbine,1);
        bolt = audio.load(this,R.raw.bolt,1);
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
        if (tutorial != null) tutorial.resumeMovie();
    }

    @Override protected void onPause() {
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
        } catch (Exception | LinkageError unavailable) {
            if (floor == null && session != null) session.close();
            trainingFailed(floor);
        }
    }

    void trainingFailed(FloorView source) {
        if (source != floor) return;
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
        leave();
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_SECURE);
        preview.setVisibility(View.VISIBLE);
        lens = new Lens(this,preview,this);
        if (host) {
            pairing = Room.create();
            room = new RoomLink(this,pairing,this);
            hud.badge = Scanner.badge(pairing.code());
            hud.show(Hud.Screen.HOST);
            room.host();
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
        hud.badge = Scanner.badge(code.badge(false));
        room = new RoomLink(this, code, this);
        room.join();
    }

    @Override public void update(Game state, double receivedAt) {
        if (room == null || pairing == null) return;
        if (state.drill != pairing.drill) {
            failed("โหมดไม่ตรงกัน กรุณาสแกนห้องใหม่");
            return;
        }
        if (hud.screen == Hud.Screen.CONNECT || hud.screen == Hud.Screen.HOST) {
            if (state.host) {
                hud.badge = Scanner.badge(pairing.badge(true));
                lens.start();
            }
            lens.aim();
            sensors = getSystemService(SensorManager.class);
            if (sensors != null) {
                sensors.registerListener(this,sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER),50_000);
            }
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
        if (state.myScan() && (previous == null || !previous.myScan())) {
            hud.sight = Sight.EMPTY;
            verifying = false;
            lens.identify(pairing.badge(!state.host),state.drill);
        }
        if (previous != null && ((!state.scanning() && previous.scanning() && !previous.myScan()) ||
                (state.phase == Game.Phase.LIVE && previous.phase == Game.Phase.COUNTDOWN) ||
                (previous.paused && !state.paused))) {
            hud.sight = Sight.EMPTY;
            lens.resumeTracking();
        }
        boolean hurt = previous != null && state.me.hp() < previous.me.hp();
        boolean refill = previous != null && state.me.ammo() == 0 && previous.me.ammo() > 0;
        if (state.paused || state.phase == Game.Phase.FINISHED) torch(false);
        if (previous != null && previous.round == state.round && previous.hits.length < state.hits.length) confirmed();
        hud.install(state, receivedAt);
        Game.Effect effect = state.effect;
        boolean shot = effect != null && effect.type().equals("fire");
        feedback(hurt,shot,refill || (effect != null && effect.mine() && !shot),effect != null && effect.mine());
    }

    void confirmed() {
        if (!muted) audio.play(tag,.68f,.68f,1,0,1);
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
        if (hud.recovering && !recovering && hud.game != null && hud.game.myScan()) {
            verifying = false;
            lens.identify(pairing.badge(!hud.game.host),hud.game.drill);
        }
        hud.connection(recovering);
        if (recovering) {
            torch(false);
            shots.clear();
            held = false;
            drill.reset();
        }
    }

    void feedback(boolean hurt, boolean shot, boolean chargeNeeded, boolean mine) {
        if (!muted) {
            if (hurt) audio.play(hurtSound,.93f,.93f,1,0,1);
            if (chargeNeeded)
                audio.play(floor != null ? bolt : charge, .82f, .82f, 1, 0, 1);
            if (shot) {
                float volume = mine ? .82f : .4f;
                audio.play(floor != null ? carbine : pulse, volume, volume, 1, 0, 1);
            }
        }
        if (hurt || shot) {
            Vibrator motor = getSystemService(Vibrator.class);
            if (motor != null && motor.hasVibrator())
                motor.vibrate(VibrationEffect.createOneShot(hurt ? 85 : 24, hurt ? 220 : 105));
        }
    }

    @Override public void cameraInterrupted() {
        torch(false);
        if (hud.game != null && !hud.game.drill) submit(Game.Action.PAUSE);
        shots.clear();
        drill.reset();
        held = false;
        hud.resetAim();
        hud.sight = Sight.EMPTY;
        hud.cameraReady = false;
    }

    @Override public void sample(Sight sight) {
        hud.sight = sight;
        hud.cameraReady = true;
        updateDrill(sight);
        resolveShots();
        if (!hud.recovering && sight.verified() && hud.game != null && hud.game.myScan() && !verifying) {
            verifying = true;
            submit(Game.Action.VERIFIED);
        }
    }

    private void updateDrill(Sight sight) {
        if (room == null || hud.game == null || !hud.game.drill || !hud.game.active) return;
        double now = Game.clock();
        Game.Action before = drill.status();
        boolean fire = drill.sample(hud.game,sight,grip.held(now),now);
        if (drill.status() != before) submit(drill.status());
        if (drill.status() != Game.Action.LOCKED) shots.clear();
        if (fire) submit(Game.Action.FIRE);
    }

    @Override public void onSensorChanged(SensorEvent event) {
        if (sensors == null) return;
        float g = SensorManager.GRAVITY_EARTH;
        grip.sample(event.values[0]/g,event.values[1]/g,event.values[2]/g,event.timestamp/1e9);
        updateGrip();
    }

    @Override public void onAccuracyChanged(Sensor sensor, int accuracy) {}

    private void updateGrip() {
        if (room == null || hud.game == null || !hud.cameraReady ||
                hud.game.phase != Game.Phase.LIVE || hud.game.scanning() || hud.game.paused) return;
        double now = Game.clock();
        boolean up = grip.held(now);
        if (up != held || (up && now-lastSent >= .16)) {
            held = up;
            lastSent = now;
            submit(up ? Game.Action.HELD : Game.Action.FLAT);
        }
    }

    void submit(Game.Action action) {
        if (room == null || hud.game == null || !hud.cameraReady || action == null) return;
        if (action != Game.Action.FIRE) {
            room.send(hud.game, action, Game.Zone.MISS);
            return;
        }
        double now = Game.clock();
        shots.tap(hud.game.active && grip.held(now) ? hud.sight.damageZone(now) : Game.Zone.MISS, now);
        resolveShots();
    }

    private void resolveShots() {
        if (room == null || hud.game == null) return;
        double now = Game.clock();
        Game.Zone zone;
        while ((zone = shots.poll(hud.sight,hud.game.active && grip.held(now),now)) != null)
            if (!hud.game.drill || zone != Game.Zone.MISS)
                room.send(hud.game,Game.Action.FIRE,zone);
    }

    boolean toggleMute() { return muted = !muted; }

    void back() {
        if (hud.screen == Hud.Screen.SOLO || hud.screen == Hud.Screen.CREDITS) { hud.show(Hud.Screen.HOME); return; }
        if (hud.recovering) { leave(); return; }
        if (hud.game == null || hud.game.drill || hud.game.phase != Game.Phase.LIVE) {
            leave();
            return;
        }
        if (confirm != null && confirm.isShowing()) return;
        confirm = new AlertDialog.Builder(this).setMessage("ออกจากห้องทั้งสองเครื่อง?")
                .setPositiveButton("ออกจากห้อง", (dialog, id) -> leave())
                .setNegativeButton("เล่นต่อ", null).show();
    }

    @Override public void failed(String reason) {
        leave();
        hud.error(reason, false);
    }

    void leave() {
        torch(false);
        hud.recovering = false;
        hud.removeCallbacks(checkGrip);
        drill.reset();
        if (sensors != null) sensors.unregisterListener(this);
        sensors = null;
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
        room = null;
        pairing = null;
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
        audio.release();
        super.onDestroy();
    }
}
