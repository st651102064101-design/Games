package design.st651102064101.games.popback;

import android.Manifest;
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

public final class MainActivity extends ComponentActivity implements RoomLink.Listener, Lens.Listener {
    private PreviewView preview;
    private Hud hud;
    private FrameLayout layout;
    private Tutorial tutorial;
    private Lens lens;
    private RoomLink room;
    private SoundPool audio;
    private int pulse, charge;
    private boolean muted;
    private AlertDialog confirm;
    private final ActivityResultLauncher<String> permission = registerForActivityResult(
            new ActivityResultContracts.RequestPermission(), granted -> {
                if (granted) scan();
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
        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override public void handleOnBackPressed() {
                if (tutorial != null) dismissGuide();
                else if (hud.screen == Hud.Screen.HOME) finish();
                else back();
            }
        });
        if (!getPreferences(MODE_PRIVATE).getBoolean("seenDuelGuide",false)) showGuide();
    }

    void showGuide() {
        if (tutorial != null || hud.screen != Hud.Screen.HOME) return;
        hud.setVisibility(View.INVISIBLE);
        tutorial = new Tutorial(this, this::dismissGuide);
        layout.addView(tutorial);
    }

    private void dismissGuide() {
        if (tutorial == null) return;
        getPreferences(MODE_PRIVATE).edit().putBoolean("seenDuelGuide", true).apply();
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

    void scan() {
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            permission.launch(Manifest.permission.CAMERA);
            return;
        }
        leave();
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_SECURE);
        preview.setVisibility(View.VISIBLE);
        hud.show(Hud.Screen.SCAN);
        lens = new Lens(this, preview, this);
        lens.start();
    }

    void openSettings() {
        startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName())));
    }

    @Override public void scanned(Room code) {
        if (hud.screen != Hud.Screen.SCAN) return;
        hud.show(Hud.Screen.CONNECT);
        room = new RoomLink(this, code, this);
        room.join();
    }

    @Override public void update(Game state, double receivedAt) {
        if (hud.screen == Hud.Screen.CONNECT) lens.aim();
        hud.install(state, receivedAt);
        Game.Effect effect = state.effect;
        if (effect == null) return;
        boolean reload = effect.type().equals("reload");
        if (reload && !effect.mine()) return;
        boolean hit = effect.type().equals("impact");
        if (!muted && !hit) {
            float volume = effect.mine() ? .82f : .4f;
            audio.play(reload ? charge : pulse, volume, volume, 1, 0, 1);
        }
        if (!reload) {
            Vibrator motor = getSystemService(Vibrator.class);
            if (motor != null && motor.hasVibrator()) {
                boolean hurt = hit ? effect.mine() : effect.type().equals("reflect") && !effect.mine();
                motor.vibrate(VibrationEffect.createOneShot(hurt ? 85 : 24, hurt ? 220 : 105));
            }
        }
    }

    @Override public void sample(Sight sight) {
        hud.sight = sight;
        hud.cameraReady = true;
    }

    void submit(Game.Action action) {
        if (room != null && hud.game != null && hud.cameraReady)
            room.send(hud.game, action, hud.sight.valid(Game.clock()));
    }

    boolean toggleMute() { return muted = !muted; }

    void back() {
        if (hud.game == null || hud.game.phase != Game.Phase.LIVE) {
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

    private void leave() {
        if (confirm != null) confirm.dismiss();
        if (room != null) room.close();
        if (lens != null) lens.close();
        lens = null;
        room = null;
        preview.setVisibility(View.INVISIBLE);
        hud.show(Hud.Screen.HOME);
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_SECURE);
    }

    @Override protected void onStop() {
        if (lens != null) leave();
        super.onStop();
    }

    @Override protected void onDestroy() {
        if (lens != null) leave();
        if (tutorial != null) tutorial.stop();
        audio.release();
        super.onDestroy();
    }
}
