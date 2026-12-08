package hu.gsub.tv;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** A tévé bekapcsolásakor magától elindul, így nem kell minden alkalommal megnyitni. */
public final class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) OverlayService.start(context);
    }
}
