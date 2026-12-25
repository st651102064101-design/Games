package design.st651102064101.games.popback;

import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.util.TypedValue;
import android.view.Gravity;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.VideoView;

// Local silent movie. The tutorial does not request camera or network access.
final class Tutorial extends FrameLayout {
    private final VideoView movie;
    private final Button pause;
    private boolean paused, background, stopped;
    private int position;

    Tutorial(Context owner, Runnable done) {
        super(owner);
        setBackgroundColor(0xff06161e);
        movie = new VideoView(owner);
        movie.setAudioFocusRequest(android.media.AudioManager.AUDIOFOCUS_NONE);
        movie.setContentDescription("ใช้ Wi-Fi เดียวกัน สแกนเข้าห้อง เลือกอาวุธ กดพร้อม รอห้าวินาที ยกมือถือ เล็งผ่านศูนย์ปืน แตะยิงได้พร้อมกัน กดค้างแล้วลากเพื่อย้ายปุ่ม ดูกระสุนที่ท้ายปืน กระสุนหมดเติมเอง ก้มเครื่องค้างครึ่งวินาทีเพื่อพัก ยกเครื่องขึ้นเพื่อเล่นต่อ");
        addView(movie,new LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.MATCH_PARENT,Gravity.CENTER));
        pause = control("Ⅱ", "หยุดชั่วคราว", 52, Gravity.START);
        pause.setOnClickListener(v -> {
            paused = !paused;
            if (paused) movie.pause();
            else movie.start();
            pause.setText(paused ? "▶" : "Ⅱ");
            pause.setContentDescription(paused ? "เล่นต่อ" : "หยุดชั่วคราว");
        });
        control("ข้าม  ›", "ข้าม", 88, Gravity.END).setOnClickListener(v -> done.run());
        movie.setOnPreparedListener(player -> {
            player.setVolume(0,0);
            if (position > 0) movie.seekTo(position);
            if (!stopped && !background && !paused) movie.start();
        });
        movie.setOnCompletionListener(player -> { if (!stopped) done.run(); });
        movie.setOnErrorListener((player,what,extra) -> {
            if (!stopped) done.run();
            return true;
        });
        movie.setVideoURI(Uri.parse("android.resource://" + owner.getPackageName() + "/" + R.raw.tutorial));
    }

    private int dp(int size) { return Math.round(size*getResources().getDisplayMetrics().density); }

    private Button control(String text, String description, int width, int side) {
        Button button = new Button(getContext());
        button.setContentDescription(description);
        button.setText(text);
        button.setTextSize(TypedValue.COMPLEX_UNIT_DIP,17);
        button.setTypeface(Typeface.DEFAULT_BOLD);
        button.setPadding(0,0,0,0);
        button.setTextColor(0xffffffff);
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(0xea020d12);
        shape.setCornerRadius(dp(24));
        button.setBackground(shape);
        LayoutParams bounds = new LayoutParams(dp(width),dp(46),side | Gravity.BOTTOM);
        bounds.setMargins(dp(25),0,dp(25),dp(11));
        addView(button,bounds);
        return button;
    }

    void suspendMovie() {
        background = true;
        position = movie.getCurrentPosition();
        movie.pause();
    }

    void resumeMovie() {
        background = false;
        if (!paused && !stopped) movie.start();
    }

    void stop() {
        stopped = true;
        movie.stopPlayback();
    }
}
