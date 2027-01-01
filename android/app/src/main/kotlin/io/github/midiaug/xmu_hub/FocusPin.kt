package io.github.midiaug.xmu_hub

import android.app.Activity
import android.app.ActivityManager
import android.app.admin.DevicePolicyManager
import android.app.KeyguardManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Only user-confirmed screen pinning. Never enter or stop managed kiosk mode. */
internal class FocusPin(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val handler = Handler(Looper.getMainLooper())
    private val watchdog = Runnable { refresh() }
    private val mode get() = activity.getSystemService(ActivityManager::class.java).lockTaskModeState
    private var end = 0L
    private var requestedAt = 0L
    private var expiresAt = 0L
    private var requested = false
    private var state = "unavailable"

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val deadline = (call.arguments as? Number)?.toLong() ?: 0L
        when (call.method) {
            "request" -> request(deadline)
            "status" -> if (deadline == end) refresh()
            "release" -> if (deadline == end) release()
            else -> return result.notImplemented()
        }
        result.success(if (deadline == end) state else "unavailable")
    }

    private fun request(deadline: Long) {
        refresh()
        if (requested) return
        val remaining = deadline - System.currentTimeMillis()
        if (remaining !in 1L..7_200_000L) return
        try {
            if (!activity.hasWindowFocus() || activity.isFinishing ||
                activity.isInMultiWindowMode ||
                mode != ActivityManager.LOCK_TASK_MODE_NONE ||
                activity.getSystemService(KeyguardManager::class.java).isKeyguardLocked ||
                activity.getSystemService(DevicePolicyManager::class.java)
                    .isLockTaskPermitted(activity.packageName)) return

            end = deadline
            requestedAt = SystemClock.elapsedRealtime()
            expiresAt = requestedAt + remaining
            activity.startLockTask()
            // The API returns before the user confirms the Android dialog.
            requested = true
            state = "pending"
            refresh()
        } catch (_: RuntimeException) {
            state = "unavailable"
        }
    }

    // Independent of Flutter frames and reminders. elapsedRealtime includes sleep.
    fun refresh() {
        handler.removeCallbacks(watchdog)
        if (!requested) return
        val now = SystemClock.elapsedRealtime()
        if (now >= expiresAt || System.currentTimeMillis() >= end) {
            release()
            if (state != "failed") state = "expired"
            return
        }
        val pinned = runCatching { mode == ActivityManager.LOCK_TASK_MODE_PINNED }.getOrNull()
        when {
            pinned == true -> state = "pinned"
            pinned == false && state == "pinned" -> {
                // Never re-pin after the system escape gesture.
                requested = false
                state = "interrupted"
                return
            }
            pinned == false && now - requestedAt >= 12_000L && activity.hasWindowFocus() -> {
                // The dialog has returned without a pin. Do not claim a future,
                // unrelated screen pin as ours.
                requested = false
                state = "unavailable"
                return
            }
        }
        handler.postDelayed(watchdog, minOf(1000L, expiresAt - now))
    }

    fun release() {
        handler.removeCallbacks(watchdog)
        if (requested) {
            requested = false
            state = runCatching {
                if (mode == ActivityManager.LOCK_TASK_MODE_PINNED) activity.stopLockTask()
                "unavailable"
            }.getOrDefault("failed")
        }
    }
}
