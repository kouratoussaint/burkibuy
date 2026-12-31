package com.fasosoft.burkibuy

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private val manager get() = getSystemService(NotificationManager::class.java)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Catégories visibles dans les réglages du téléphone ; importance haute : bandeau en haut de l'écran.
        manager?.createNotificationChannel(
            NotificationChannel(MAIN, "Commandes et messages", NotificationManager.IMPORTANCE_HIGH),
        )
        // Application ouverte : l'application joue elle-même ses sons, selon le réglage de la personne.
        manager?.createNotificationChannel(
            NotificationChannel(OPEN, "Quand BurkiBuy est ouvert", NotificationManager.IMPORTANCE_HIGH)
                .apply { setSound(null, null) },
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "burkibuy/notifications").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "allowed" -> result.success(allowed(MAIN))
                    "openSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
                        )
                        result.success(null)
                    }
                    "show" -> result.success(
                        show(call.argument("id") ?: 0, call.argument("title"), call.argument("body"), call.argument("route")),
                    )
                    "initialRoute" -> {
                        result.success(intent?.getStringExtra(ROUTE))
                        intent?.removeExtra(ROUTE)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(ROUTE)?.let { channel?.invokeMethod("open", it) }
    }

    private fun allowed(id: String): Boolean {
        val m = manager ?: return true
        val c = m.getNotificationChannel(id)
        return m.areNotificationsEnabled() && (c == null || c.importance != NotificationManager.IMPORTANCE_NONE)
    }

    /** Faux si le téléphone ne la montrera pas : l'application affiche alors son propre message. */
    private fun show(id: Int, title: String?, body: String?, route: String?): Boolean {
        if (!allowed(OPEN)) return false
        val open = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (route != null) open.putExtra(ROUTE, route)
        val tap = PendingIntent.getActivity(
            this, id, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        manager?.notify(
            id,
            Notification.Builder(this, OPEN)
                .setSmallIcon(R.drawable.ic_notification)
                .setColor(getColor(R.color.notification))
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setContentIntent(tap)
                .setAutoCancel(true)
                .build(),
        )
        return true
    }

    private companion object {
        const val MAIN = "burkibuy"
        const val OPEN = "burkibuy_ouverte"
        const val ROUTE = "burkibuy_route"
    }
}
