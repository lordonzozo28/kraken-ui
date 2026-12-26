package com.rubymatrix.xionanything;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;
import android.util.Log;

/* The game stays connected while the screen is off (the Thor closed) or another app is in front, as
 * iOS's lock stay (host/lockstay_ios.m) does: a foreground service holds the CPU (a partial wake lock)
 * and the Wi-Fi awake, and SDL's thread keeps running in the background (android_main.c:
 * SDL_HINT_ANDROID_BLOCK_ON_PAUSE 0), drawing nothing. Started with the game, stopped when it ends. */
public final class KeepAlive extends Service {
    private static final String CHANNEL = "xi_keepalive";
    private PowerManager.WakeLock cpu;
    private WifiManager.WifiLock wifi;

    static void start(Context c) {
        try {
            Intent i = new Intent(c, KeepAlive.class);
            if (Build.VERSION.SDK_INT >= 26)
                c.startForegroundService(i);
            else
                c.startService(i);
        } catch (RuntimeException e) {
            Log.w("xi", "no keepalive: " + e);
        }
    }

    static void stop(Context c) {
        c.stopService(new Intent(c, KeepAlive.class));
    }

    @Override
    public void onCreate() {
        super.onCreate();
        NotificationManager nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        Notification.Builder b;
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                    new NotificationChannel(CHANNEL, "Staying connected", NotificationManager.IMPORTANCE_LOW));
            b = new Notification.Builder(this, CHANNEL);
        } else {
            b = new Notification.Builder(this);
        }
        Intent back = new Intent(this, GameActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        b.setContentTitle("FINAL FANTASY XI")
                .setContentText("Staying connected to the game")
                .setSmallIcon(android.R.drawable.stat_notify_sync_noanim)
                .setOngoing(true)
                .setContentIntent(PendingIntent.getActivity(this, 0, back, PendingIntent.FLAG_IMMUTABLE));
        if (Build.VERSION.SDK_INT >= 29)
            startForeground(1, b.build(), Build.VERSION.SDK_INT >= 34
                    ? ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE : 0);
        else
            startForeground(1, b.build());
        PowerManager pm = (PowerManager) getSystemService(Context.POWER_SERVICE);
        cpu = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "xi:game");
        cpu.setReferenceCounted(false);
        cpu.acquire();
        WifiManager wm = (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
        if (wm != null) {
            wifi = wm.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "xi:game");
            wifi.setReferenceCounted(false);
            wifi.acquire();
        }
        Log.i("xi", "keepalive: on");
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        return START_NOT_STICKY;
    }

    @Override
    public void onDestroy() {
        if (cpu != null && cpu.isHeld())
            cpu.release();
        if (wifi != null && wifi.isHeld())
            wifi.release();
        Log.i("xi", "keepalive: off");
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
