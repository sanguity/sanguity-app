package com.sanguity.app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * One of the engine's reminders. [profile] is the number of whose dose it is, null for a backup's. [shown]: when its
 * notification was put up, 0 before.
 */
data class Reminder(val id: String, val at: Long, val said: String, val profile: Long?, val shown: Long = 0)

/**
 * What the engine says of the reminders whose moment has come: the ids in [due] still stand, as a dose of that moment isn't
 * logged. Of the profiles in [unsure] it can't tell, so theirs stay.
 */
class Still(private val due: Set<String>, private val unsure: Set<Long>) {
    fun has(one: Reminder) = one.id in due || one.profile in unsure
}

/** What's kept, as text, and what becomes of it: the part that needs no phone. */
object ReminderList {
    private const val MOST = 64
    private const val SAID_MOST = 200

    /** One that came later than this isn't shown any more: by then it's another day's, and "due" is wrong. */
    private const val LATEST = 12 * 60 * 60_000L

    fun write(all: List<Reminder>) = JSONArray(
        all.map {
            JSONObject().put("id", it.id).put("at", it.at).put("said", it.said).putOpt("profile", it.profile).put("shown", it.shown)
        },
    ).toString()

    /** Whatever can't be read is left out: all of it, if the text is cut short. */
    fun read(text: String): List<Reminder> {
        val all = try {
            JSONArray(text)
        } catch (e: JSONException) {
            return emptyList()
        }
        return (0 until all.length()).mapNotNull { n ->
            val it = all.optJSONObject(n) ?: return@mapNotNull null
            val at = it.opt("at") as? Number
            val profile = it.opt("profile")
            if (profile != null && profile !is Number) null
            else sound(it.opt("id"), at, it.opt("said"), profile, (it.opt("shown") as? Number)?.toLong() ?: 0)
        }.distinctBy { it.id }
    }

    /** From what the app sends, or null. */
    fun sound(id: Any?, at: Any?, said: Any?, profile: Any?, shown: Long = 0): Reminder? {
        if (id !is String || id.isEmpty() || id.length > 64 || at !is Number || said !is String || said.isEmpty()) return null
        return Reminder(id, at.toLong(), said.take(SAID_MOST), (profile as? Number)?.toLong(), shown)
    }

    /**
     * What's kept once the engine has answered with [new]. One that's still ahead and isn't in it goes. One whose moment has
     * come stays as it was, brought or not, exactly while it [still] stands.
     */
    fun next(old: List<Reminder>, new: List<Reminder>, still: Still, now: Long): List<Reminder> {
        val before = old.associateBy { it.id }
        val fresh = new.take(MOST).map {
            val same = before[it.id]
            // It came while the engine was answering
            if (same != null && it.at <= now) it.copy(shown = same.shown) else it
        }
        val ids = fresh.map { it.id }.toSet()
        return old.filter { it.id !in ids && it.at <= now && !tooLate(it, now) && still.has(it) } + fresh
    }

    /** By a clock that may have been put back: what was brought is to come again where its moment is ahead once more. */
    fun byClock(all: List<Reminder>, now: Long) = all.map { if (it.at > now) it.copy(shown = 0) else it }

    /** What was brought and stands, but isn't among those that [show]: Android takes them away at an update and a restart. */
    fun lost(all: List<Reminder>, show: Set<String>, now: Long) =
        all.filter { it.shown != 0L && it.at <= now && !tooLate(it, now) && it.id !in show }

    fun isDue(one: Reminder, now: Long) = one.shown == 0L && one.at <= now && !tooLate(one, now)

    private fun tooLate(one: Reminder, now: Long) = now - one.at > LATEST
}

/** Whose reminder was tapped: null for a backup's. */
class Tap(val profile: Long?)

/**
 * The reminders the phone brings by itself, with the app closed: the phone's side of lib/reminders.dart. They're in a small
 * file, as Android forgets its alarms at a restart, an update and a stop. It has names, so it's in the folder Android
 * leaves out of its backups; there is nothing of a medication in it. Nothing here opens the records.
 *
 * Only on [thread], so that no two change the file at once.
 */
class PhoneReminders(private val context: Context) {
    private val file = File(context.noBackupFilesDir, "reminders.json")
    private val askedFile = File(context.noBackupFilesDir, "reminders-asked")
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)

    /** Takes the place of all that's set. */
    fun set(new: List<Reminder>, still: Still) {
        val old = read()
        val all = ReminderList.next(old, new, still, System.currentTimeMillis())
        keep(all) // first: an alarm that has no line in the file shows nothing
        val ids = all.map { it.id }.toSet()
        old.filter { it.id !in ids }.forEach(::disarm)
        tidy(all)
        arm(all)
        showDue()
    }

    /**
     * An alarm; or, with [forgotten], Android's word that the phone was started, that the app was updated, or that the clock or
     * zone is another. [emptied]: it was one of the first two, which take the notifications away too.
     */
    fun woken(forgotten: Boolean, emptied: Boolean) {
        val old = read()
        val all = ReminderList.byClock(old, System.currentTimeMillis())
        if (all != old) {
            keep(all)
            tidy(all)
        }
        if (forgotten) arm(all)
        if (emptied && mayShow()) ReminderList.lost(all, inShade(), System.currentTimeMillis()).forEach { show(it, quietly = true) }
        showDue()
    }

    /** Without the person's leave nothing counts as brought: it comes once they've given it, if it isn't too late by then. */
    private fun showDue() {
        val all = read()
        val now = System.currentTimeMillis()
        val due = all.filter { ReminderList.isDue(it, now) }
        if (due.isEmpty() || !mayShow()) return
        val there = inShade() // of a time when the phone was too full to note it
        due.filter { it.id !in there }.forEach { show(it) }
        due.forEach(::disarm) // the other alarm: Android gives an app only so many in an hour
        keep(all.map { if (it in due) it.copy(shown = now) else it })
    }

    private fun mayShow(): Boolean {
        makeChannel()
        return allowed() == "yes"
    }

    private fun inShade() = notifications.activeNotifications.filter { it.id == NUMBER }.mapNotNull { it.tag }.toSet()

    /** Takes away the notifications of what isn't kept any more, or is to come again. Not by the old file: it may be damaged. */
    private fun tidy(all: List<Reminder>) {
        val brought = all.filter { it.shown != 0L }.map { it.id }.toSet()
        inShade().filter { it !in brought }.forEach { notifications.cancel(it, NUMBER) }
    }

    /** The notification with this [id] was swiped away: the person is done with it, so it doesn't come back. */
    fun swiped(id: String) = keep(read().filter { it.id != id || it.shown == 0L })

    /** What the notification with this [id] was about, once; null if there's none. */
    fun tapped(id: String): Tap? {
        val all = read()
        val one = all.find { it.id == id && it.shown > 0 } ?: return null
        keep(all - one)
        return Tap(one.profile)
    }

    /**
     * Android 12 and up: two alarms for each, neither exact, as that needs the person's leave there. The one comes within ten
     * minutes, but not while the phone lies still and dark for long; the other comes then too, usually within the hour.
     * Before it, that other one could come many hours late, so there it's exact, which needs no leave.
     */
    private fun arm(all: List<Reminder>) {
        val now = System.currentTimeMillis()
        all.filter { it.at > now }.forEach {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, it.at, alarm(it, "idle", 0)!!)
            } else {
                alarms.setWindow(AlarmManager.RTC_WAKEUP, it.at, WINDOW, alarm(it, "soon", 0)!!)
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, it.at, alarm(it, "idle", 0)!!)
            }
        }
    }

    private fun disarm(one: Reminder) = listOf("soon", "idle").forEach { which ->
        alarm(one, which, PendingIntent.FLAG_NO_CREATE)?.let {
            alarms.cancel(it)
            it.cancel()
        }
    }

    /** Its action is all it says: Android takes two that differ only in what they carry for the same. */
    private fun alarm(one: Reminder, which: String, flags: Int): PendingIntent? = PendingIntent.getBroadcast(
        context, 0, Intent(context, ReminderReceiver::class.java).setAction("$DUE$which.${one.id}"),
        flags or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun show(one: Reminder, quietly: Boolean = false) {
        // To the screen that's there, closing Android's file sheet over it. Else there would be a second one, and the engine
        // answers only the newest
        val open = Intent(context, MainActivity::class.java).setAction(OPEN + one.id)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val swiped = Intent(context, ReminderReceiver::class.java).setAction(SWIPED + one.id)
        fun notification(said: String) = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.reminder)
            .setColor(context.getColor(R.color.launcher_ground))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setWhen(one.at).setShowWhen(true)
            .setContentText(said).setStyle(Notification.BigTextStyle().bigText(said))
        val public = context.getString(if (one.profile == null) R.string.reminder_backup else R.string.reminder_dose)
        notifications.notify(
            one.id, NUMBER,
            notification(one.said)
                .setContentIntent(PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE))
                .setDeleteIntent(PendingIntent.getBroadcast(context, 0, swiped, PendingIntent.FLAG_IMMUTABLE))
                .setAutoCancel(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(notification(public).build())
                // Only a group's first makes a sound then, and this one has none
                .apply { if (quietly) setGroup("again").setGroupAlertBehavior(Notification.GROUP_ALERT_SUMMARY) }
                .build(),
        )
    }

    private fun makeChannel() = notifications.createNotificationChannel(
        NotificationChannel(CHANNEL, context.getString(R.string.reminders), NotificationManager.IMPORTANCE_DEFAULT),
    )

    /** Whether the phone shows them: "yes", "no", or "notAsked" where the person can still be asked. */
    fun allowed(): String = when {
        notifications.areNotificationsEnabled() ->
            if (notifications.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) "no" else "yes"
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !askedFile.exists() -> "notAsked"
        else -> "no"
    }

    /** The person has answered the phone's question, whatever they said. */
    fun noteAsked() {
        askedFile.createNewFile()
    }

    /** How many wait and how many show, for the tests on simulated phones. */
    fun counts(): Map<String, Int> =
        mapOf("waiting" to read().count { it.shown == 0L }, "shown" to notifications.activeNotifications.count { it.id == NUMBER })

    private fun read(): List<Reminder> = if (file.exists()) ReminderList.read(file.readText()) else emptyList()

    /** Whole or not at all. */
    private fun keep(all: List<Reminder>) {
        val new = File(file.path + ".new")
        FileOutputStream(new).use {
            it.write(ReminderList.write(all).toByteArray())
            it.fd.sync()
        }
        check(new.renameTo(file))
    }

    companion object {
        /** What a tap opens the app with, before the reminder's id. Whose it is, only the file says: any app can open ours. */
        const val OPEN = "com.sanguity.app.OPEN."
        private const val DUE = "com.sanguity.app.DUE."

        /** What a swipe tells our own receiver, before the reminder's id. */
        const val SWIPED = "com.sanguity.app.SWIPED."
        private const val CHANNEL = "reminders"
        private const val NUMBER = 1

        /** The shortest Android 12 and up take. */
        private const val WINDOW = 10 * 60_000L

        val thread = Executors.newSingleThreadExecutor()

        /** What was tapped and hasn't been asked for yet. Only on [thread]. */
        var tap: Tap? = null

        /** Tells the app's screen, if there's one, that something was "tapped", or that the "clock" was changed. */
        @Volatile var tell: ((String) -> Unit)? = null
    }
}

/** What the app asks of them over its channel. */
class ReminderCalls(private val activity: MainActivity, private val channel: MethodChannel) {
    private val reminders = PhoneReminders(activity.applicationContext)
    private val tell: (String) -> Unit = { what -> activity.runOnUiThread { channel.invokeMethod(what, null) } }

    init {
        PhoneReminders.tell = tell
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    val new = call.argument<List<Map<String, Any?>>>("reminders")!!
                        .mapNotNull { ReminderList.sound(it["id"], it["at"], it["said"], it["profile"]) }
                    val unsure = call.argument<List<Number>>("unsure")!!.map { it.toLong() }.toSet()
                    val still = Still(call.argument<List<String>>("due")!!.toSet(), unsure)
                    aside(result) { reminders.set(new, still); null }
                }
                "allowed" -> aside(result) { reminders.allowed() }
                "ask" -> activity.askToRemind { aside(result) { reminders.allowed() } }
                "settings" -> result.success(activity.openReminderSettings())
                "takeTap" -> aside(result) {
                    PhoneReminders.tap?.let { mapOf("profile" to it.profile) }.also { PhoneReminders.tap = null }
                }
                "counts" -> aside(result) { reminders.counts() }
                else -> result.notImplemented()
            }
        }
    }

    fun stop() {
        if (PhoneReminders.tell === tell) PhoneReminders.tell = null
    }

    private fun aside(result: MethodChannel.Result, work: () -> Any?) = PhoneReminders.thread.execute {
        val done = runCatching(work)
        activity.runOnUiThread { done.fold(result::success) { result.error("failed", null, null) } }
    }
}
