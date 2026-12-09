package hu.gsub.tv;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ServiceInfo;
import android.graphics.PixelFormat;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.provider.Settings;
import android.view.Gravity;
import android.view.WindowManager;

import java.util.Random;

/** A háttérben futó rész: fogadja a feliratokat, és egy átlátszó, érintést át nem vevő rétegen kirajzolja. */
public final class OverlayService extends Service implements SubtitleServer.Listener {
    static volatile String connectedClient;
    static volatile boolean running;

    private final Handler main = new Handler(Looper.getMainLooper());
    private OverlayView overlay;
    private SubtitleServer server;
    private NsdManager nsd;
    private NsdManager.RegistrationListener nsdListener;

    static String pairingCode(Context context) {
        SharedPreferences prefs = context.getSharedPreferences("gsub", MODE_PRIVATE);
        String code = prefs.getString("code", null);
        if (code == null) {
            code = String.format("%04d", new Random().nextInt(10000));
            prefs.edit().putString("code", code).apply();
        }
        return code;
    }

    static void start(Context context) {
        Intent intent = new Intent(context, OverlayService.class);
        if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent);
        else context.startService(intent);
    }

    @Override
    public void onCreate() {
        super.onCreate();
        running = true;
        startAsForeground();
        if (Settings.canDrawOverlays(this)) addOverlay();
        server = new SubtitleServer(pairingCode(this), this);
        server.start();
        TestBus.target = this;
        advertise();
    }

    private void startAsForeground() {
        NotificationManager nm = getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("gsub", "G-Sub", NotificationManager.IMPORTANCE_LOW));
        Notification n = new Notification.Builder(this, "gsub")
                .setContentTitle("G-Sub TV")
                .setContentText("Magyar feliratok fogadása")
                .setSmallIcon(android.R.drawable.ic_menu_info_details)
                .build();
        if (Build.VERSION.SDK_INT >= 34) startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
        else startForeground(1, n);
    }

    private void addOverlay() {
        WindowManager wm = (WindowManager) getSystemService(WINDOW_SERVICE);
        overlay = new OverlayView(this);
        WindowManager.LayoutParams lp = new WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                        | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
                        | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN
                        | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                PixelFormat.TRANSLUCENT);
        lp.gravity = Gravity.TOP | Gravity.START;
        wm.addView(overlay, lp);
    }

    /** A telefon magától megtalálja a tévét a helyi hálózaton (Bonjour/mDNS: _gsub._tcp). */
    private void advertise() {
        try {
            nsd = (NsdManager) getSystemService(Context.NSD_SERVICE);
            NsdServiceInfo info = new NsdServiceInfo();
            info.setServiceName("G-Sub TV (" + Build.MODEL + ")");
            info.setServiceType("_gsub._tcp");
            info.setPort(SubtitleServer.PORT);
            nsdListener = new NsdManager.RegistrationListener() {
                @Override public void onRegistrationFailed(NsdServiceInfo s, int e) { }
                @Override public void onUnregistrationFailed(NsdServiceInfo s, int e) { }
                @Override public void onServiceRegistered(NsdServiceInfo s) { }
                @Override public void onServiceUnregistered(NsdServiceInfo s) { }
            };
            nsd.registerService(info, NsdManager.PROTOCOL_DNS_SD, nsdListener);
        } catch (Exception ignored) { }
    }

    @Override
    public void onState(SubtitleState state) {
        main.post(() -> {
            if (overlay == null && Settings.canDrawOverlays(this)) addOverlay();
            if (overlay != null) overlay.setState(state);
        });
    }

    private VoicePlayer voice;

    @Override
    public synchronized void onAudio(String base64) {
        if (base64 == null || base64.isEmpty()) return;
        if (voice == null) voice = new VoicePlayer(this);
        voice.play(base64);
    }

    @Override
    public void onClientChanged(String client) {
        if (client == null && voice != null) voice.stop();
        connectedClient = client;
        sendBroadcast(new Intent("hu.gsub.tv.STATUS").setPackage(getPackageName()));
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (overlay == null && Settings.canDrawOverlays(this)) main.post(this::addOverlay);
        return START_STICKY;
    }

    @Override
    public void onDestroy() {
        running = false;
        TestBus.target = null;
        if (server != null) server.stop();
        try { if (nsd != null && nsdListener != null) nsd.unregisterService(nsdListener); } catch (Exception ignored) { }
        if (overlay != null) {
            ((WindowManager) getSystemService(WINDOW_SERVICE)).removeView(overlay);
            overlay = null;
        }
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }
}
