package hu.gsub.tv;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** A tévén megjelenő beállító képernyő: cím, párosító kód, engedély és állapot. */
public final class MainActivity extends Activity {
    private TextView status;
    private Button permissionButton;

    private final BroadcastReceiver statusReceiver = new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent i) { runOnUiThread(MainActivity.this::refresh); }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER);
        root.setPadding(60, 30, 60, 30);
        root.setBackgroundColor(Color.rgb(27, 16, 53));

        root.addView(text("G-Sub TV", 34, true));
        root.addView(text("Magyar felirat a PS5 képe fölött", 18, false));
        root.addView(text("", 12, false));
        root.addView(text("A tévé címe: " + addresses(), 20, true));
        root.addView(text("Párosító kód: " + OverlayService.pairingCode(this), 26, true));
        root.addView(text("Az iPhone-on: G-Sub › Tévé. Ha a tévé nem jelenik meg magától, írd be a címét és a kódot.", 15, false));
        root.addView(text("", 12, false));

        status = text("", 16, false);
        root.addView(status);

        permissionButton = button("Engedély: megjelenítés más alkalmazások fölött", () -> {
            try {
                startActivity(new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + getPackageName())));
            } catch (Exception e) {
                try { startActivity(new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION)); }
                catch (Exception e2) { status.setText(adbHint()); }
            }
        });
        root.addView(permissionButton);
        root.addView(button("Próbafelirat 1 percre", this::showTest));
        root.addView(text("A G-Sub TV a háttérben fut, és a tévé bekapcsolásakor magától elindul. Most átválthatsz a PS5 bemenetére.", 14, false));
        root.addView(text("Szabad szoftver (AGPL-3.0) · forráskód: github.com/snorbertsipos83-ux/G-Sub-app", 12, false));

        // Görgethető, hogy kisebb felbontáson se lógjon ki semmi a képernyőről.
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(Color.rgb(27, 16, 53));
        scroll.addView(root);
        setContentView(scroll);
        OverlayService.start(this);
    }

    @Override
    protected void onResume() {
        super.onResume();
        IntentFilter filter = new IntentFilter("hu.gsub.tv.STATUS");
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(statusReceiver, filter, Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(statusReceiver, filter);
        OverlayService.start(this);
        refresh();
    }

    @Override
    protected void onPause() {
        super.onPause();
        try { unregisterReceiver(statusReceiver); } catch (Exception ignored) { }
    }

    private void refresh() {
        boolean allowed = Settings.canDrawOverlays(this);
        permissionButton.setVisibility(allowed ? Button.GONE : Button.VISIBLE);
        String client = OverlayService.connectedClient;
        StringBuilder sb = new StringBuilder();
        sb.append(allowed ? "✓ Megjelenítés engedélyezve" : "✗ Még nincs engedély a felirat megjelenítéséhez. " + adbHint());
        sb.append("\n");
        sb.append(client != null ? "✓ Telefon csatlakozva (" + client + ")" : "Várakozás a telefonra…");
        status.setText(sb.toString());
    }

    private String adbHint() {
        return "Ha a gomb nem nyit meg semmit, a PC-ről: adb shell appops set " + getPackageName() + " SYSTEM_ALERT_WINDOW allow";
    }

    private void showTest() {
        OverlayService.start(this);
        SubtitleState s = new SubtitleState();
        SubtitleState.Item a = new SubtitleState.Item();
        a.text = "Lucia: Na, gyere már, nincs egész napunk!";
        a.zx = 0.15f; a.zy = 0.7f; a.zw = 0.7f; a.zh = 0.2f; a.speakerColor = 0xfff2c84b;
        s.items.add(a);
        SubtitleState.Item b = new SubtitleState.Item();
        b.text = "Menj az őrrel az ajtóhoz.";
        b.kind = "objective";
        b.color = 0xffffd60a;
        b.zx = 0.2f; b.zy = 0.94f; b.zw = 0.6f; b.zh = 0.055f;
        s.items.add(b);
        TestBus.post(s);
        status.postDelayed(() -> TestBus.post(new SubtitleState()), 60000);
    }

    private TextView text(String value, float size, boolean bold) {
        TextView t = new TextView(this);
        t.setText(value);
        t.setTextSize(size);
        t.setTextColor(Color.WHITE);
        t.setGravity(Gravity.CENTER);
        t.setMaxWidth(1400);
        t.setPadding(0, 6, 0, 6);
        if (bold) t.setTypeface(t.getTypeface(), android.graphics.Typeface.BOLD);
        return t;
    }

    private Button button(String label, Runnable action) {
        Button b = new Button(this);
        b.setText(label);
        b.setTextSize(16);
        b.setAllCaps(false);
        b.setOnClickListener(v -> action.run());
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = 16;
        b.setLayoutParams(lp);
        return b;
    }

    private static String addresses() {
        List<String> list = new ArrayList<>();
        try {
            for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
                if (!ni.isUp() || ni.isLoopback()) continue;
                for (InetAddress a : Collections.list(ni.getInetAddresses())) {
                    if (a instanceof Inet4Address && !a.isLoopbackAddress()) list.add(a.getHostAddress());
                }
            }
        } catch (Exception ignored) { }
        return list.isEmpty() ? "nincs hálózat" : String.join(", ", list);
    }
}
