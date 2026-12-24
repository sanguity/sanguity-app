package com.sanguity.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.TimeZone

/**
 * Woken by a reminder's alarm, by a swipe that takes one away, and by Android where that has forgotten the alarms or has
 * another clock. No other app can: it isn't exported, and Android itself needs no leave.
 */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        val changed = action == Intent.ACTION_TIME_CHANGED || action == Intent.ACTION_TIMEZONE_CHANGED
        val emptied = action == Intent.ACTION_BOOT_COMPLETED || action == Intent.ACTION_MY_PACKAGE_REPLACED
        // This process may not have heard of it yet. First: the reminders are set by it, and the app asks at once which it is
        if (action == Intent.ACTION_TIMEZONE_CHANGED) TimeZone.setDefault(null)
        val done = goAsync()
        PhoneReminders.thread.execute {
            // An error's words may hold a name, so they go nowhere
            runCatching {
                val reminders = PhoneReminders(context.applicationContext)
                if (action.startsWith(PhoneReminders.SWIPED)) reminders.swiped(action.removePrefix(PhoneReminders.SWIPED))
                else reminders.woken(changed || emptied, emptied)
            }
            done.finish()
        }
        if (changed) PhoneReminders.tell?.invoke("clock")
    }
}
