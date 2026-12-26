package com.fasosoft.burkibuy

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Catégorie visible dans les réglages du téléphone ; importance haute : son et bandeau en haut de l'écran.
        val channel = NotificationChannel(
            "burkibuy",
            "Commandes et messages",
            NotificationManager.IMPORTANCE_HIGH,
        )
        getSystemService(NotificationManager::class.java)?.createNotificationChannel(channel)
    }
}
