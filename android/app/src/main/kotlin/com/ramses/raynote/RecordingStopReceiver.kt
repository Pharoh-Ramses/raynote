package com.ramses.raynote

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Notification Stop action. The recording process is already alive. */
class RecordingStopReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != ACTION_STOP) return
        RecordingBridge.onStopRequested()
    }

    companion object {
        const val ACTION_STOP = "com.ramses.raynote.action.STOP_RECORDING"
    }
}
