package com.opd2407.pps;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
            return;
        }
        final PendingResult pending = goAsync();
        new Thread(() -> {
            try {
                // If KSU module daemon is active, service.sh already handles boot without touching su
                if (RootShell.isDaemonReachable()) {
                    return;
                }
                // Otherwise run standalone boot_run if Root is available
                String cmd =
                        "if [ -x '" + RootShell.KSU_MOD_DIR + "/ctl.sh' ] && [ ! -f '" + RootShell.KSU_MOD_DIR + "/disable' ] && [ ! -f '" + RootShell.KSU_MOD_DIR + "/remove' ]; then " +
                        "  exit 0; " +
                        "elif [ -f '" + RootShell.WORK_DIR + "/ctl.sh' ]; then " +
                        "  /system/bin/sh '" + RootShell.WORK_DIR + "/ctl.sh' boot_run >/dev/null 2>&1 & " +
                        "fi";
                RootShell.execSu(cmd, 8000);
            } finally {
                pending.finish();
            }
        }).start();
    }
}
