package hu.gsub.tv;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.MediaPlayer;
import android.os.Handler;
import android.os.Looper;
import android.util.Base64;

import java.io.File;
import java.io.FileOutputStream;

/** A telefonról küldött magyar felolvasás lejátszása a tévén. Ha épp szól, csak a legújabb mondat vár a sorára. */
final class VoicePlayer {
    private final Context context;
    private final Handler main = new Handler(Looper.getMainLooper());
    private MediaPlayer player;
    private File pending;
    private int counter;

    VoicePlayer(Context context) { this.context = context.getApplicationContext(); }

    /** Bármelyik szálról hívható. */
    void play(String base64) {
        File file;
        try {
            byte[] data = Base64.decode(base64, Base64.DEFAULT);
            file = new File(context.getCacheDir(), "hang" + (counter++ % 4) + ".mp3");
            try (FileOutputStream out = new FileOutputStream(file)) { out.write(data); }
        } catch (Exception e) { return; }
        main.post(() -> {
            if (player != null && player.isPlaying()) { pending = file; return; }
            start(file);
        });
    }

    private void start(File file) {
        release();
        try {
            MediaPlayer p = new MediaPlayer();
            p.setAudioAttributes(new AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build());
            p.setDataSource(file.getAbsolutePath());
            p.setOnCompletionListener(mp -> {
                File next = pending;
                pending = null;
                if (next != null) start(next); else release();
            });
            p.prepare();
            p.start();
            player = p;
        } catch (Exception e) { release(); }
    }

    void stop() {
        main.post(() -> { pending = null; release(); });
    }

    private void release() {
        if (player != null) { try { player.release(); } catch (Exception ignored) { } player = null; }
    }
}
