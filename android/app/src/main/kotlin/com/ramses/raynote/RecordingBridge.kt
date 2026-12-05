package com.ramses.raynote

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Lets the notification Stop action reach the Flutter recording session, and
 * lets Dart add that action to the DAT foreground-service notification.
 */
object RecordingBridge {
    const val CHANNEL = "com.ramses.raynote/recording"

    private val mainHandler = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null
    private var appContext: Context? = null

    fun attach(context: Context, messenger: BinaryMessenger) {
        appContext = context.applicationContext
        channel?.setMethodCallHandler(null)
        val next = MethodChannel(messenger, CHANNEL)
        next.setMethodCallHandler { call, result ->
            when (call.method) {
                "attachStopAction" -> {
                    val args = call.arguments as? Map<*, *>
                    RecordingNotifications.attach(context.applicationContext, args)
                    result.success(null)
                }
                "clearStopAction" -> {
                    RecordingNotifications.clear()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        channel = next
    }

    fun onStopRequested() {
        mainHandler.post {
            channel?.invokeMethod("stop", null)
        }
    }
}
