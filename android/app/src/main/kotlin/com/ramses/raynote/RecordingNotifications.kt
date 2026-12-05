package com.ramses.raynote

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper

/**
 * Adds a Stop action to the Meta DAT foreground-service notification.
 *
 * The service and its partial wake lock live in flutter_meta_wearables_dat
 * (`BackgroundStreamingService`). Its notification id is `0x4D574441`
 * ("MWDA"). Updating that id keeps a single ongoing notification. The service
 * posts once from `onStartCommand`, which can race the first update, so the
 * action is applied again shortly after.
 */
object RecordingNotifications {
    const val DAT_NOTIFICATION_ID = 0x4D574441
    private const val REAPPLY_DELAY_MS = 500L

    private val handler = Handler(Looper.getMainLooper())
    private var generation = 0

    fun attach(context: Context, args: Map<*, *>?) {
        val app = context.applicationContext
        val token = ++generation
        val notification = build(app, args)
        post(app, notification)
        // onStartCommand can replace the notification after the first update.
        for (delay in longArrayOf(REAPPLY_DELAY_MS, REAPPLY_DELAY_MS * 3)) {
            handler.postDelayed({
                if (token != generation) return@postDelayed
                post(app, notification)
            }, delay)
        }
    }

    fun clear() {
        generation++
    }

    private fun post(context: Context, notification: Notification) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.notify(DAT_NOTIFICATION_ID, notification)
    }

    private fun build(context: Context, args: Map<*, *>?): Notification {
        val title = args.string("title") ?: "RayNote is recording"
        val text = args.string("text") ?: "Glasses audio continues while the phone is locked."
        val channelId = args.string("channelId") ?: "com.ramses.raynote.recording"
        val channelName = args.string("channelName") ?: "Recording"
        val iconName = args.string("iconResourceName")
        ensureChannel(context, channelId, channelName)

        val open = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val content = PendingIntent.getActivity(
            context,
            1,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = Intent(context, RecordingStopReceiver::class.java).apply {
            action = RecordingStopReceiver.ACTION_STOP
            setPackage(context.packageName)
        }
        val stopPending = PendingIntent.getBroadcast(
            context,
            2,
            stop,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stopAction = Notification.Action.Builder(
            Icon.createWithResource(context, android.R.drawable.ic_media_pause),
            "Stop",
            stopPending,
        ).build()

        return Notification.Builder(context, channelId)
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(resolveIcon(context, iconName))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setShowWhen(false)
            .setContentIntent(content)
            .addAction(stopAction)
            .build()
    }

    private fun ensureChannel(context: Context, channelId: String, channelName: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(channelId) != null) return
        val channel = NotificationChannel(
            channelId,
            channelName,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Shown while RayNote is recording from Ray-Ban Meta glasses."
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun resolveIcon(context: Context, iconResourceName: String?): Int {
        if (!iconResourceName.isNullOrBlank()) {
            val drawable = context.resources.getIdentifier(
                iconResourceName,
                "drawable",
                context.packageName,
            )
            if (drawable != 0) return drawable
            val mipmap = context.resources.getIdentifier(
                iconResourceName,
                "mipmap",
                context.packageName,
            )
            if (mipmap != 0) return mipmap
        }
        val appIcon = context.applicationInfo.icon
        if (appIcon != 0) return appIcon
        return android.R.drawable.ic_btn_speak_now
    }

    private fun Map<*, *>?.string(key: String): String? {
        val value = this?.get(key) as? String
        return value?.takeIf { it.isNotBlank() }
    }
}
