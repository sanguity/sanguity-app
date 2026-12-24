package com.sanguity.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Woken by a reminder's alarm, and by Android where that has forgotten the alarms or has another clock. No other app can:
 * it isn't exported, and Android itself needs no leave.
 */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        val changed = action == Intent.ACTION_TIME_CHANGED || action == Intent.ACTION_TIMEZONE_CHANGED
        val forgotten = changed || action == Intent.ACTION_BOOT_COMPLETED || action == Intent.ACTION_MY_PACKAGE_REPLACED
        val done = goAsync()
        PhoneReminders.thread.execute {
            // An error's words may hold a name, so they go nowhere
            runCatching { PhoneReminders(context.applicationContext).woken(forgotten) }
            done.finish()
        }
        if (changed) PhoneReminders.tell?.invoke("clock")
    }
}
