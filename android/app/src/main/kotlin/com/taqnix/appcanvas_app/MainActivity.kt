package com.taqnix.appcanvas_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Push notifications (FCM) are delivered on this channel (SPEC §6.1: Android channel id `appcanvas_default`).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            if (manager?.getNotificationChannel("appcanvas_default") == null) {
                manager?.createNotificationChannel(
                    NotificationChannel("appcanvas_default", "Notifications", NotificationManager.IMPORTANCE_HIGH)
                )
            }
        }
    }
}
