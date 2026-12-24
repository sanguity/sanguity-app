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

/** Whose reminders something was changed for: those whose moment has passed go too then. */
class Changed(private val everyones: Boolean, private val of: Set<Long>) {
    fun has(one: Reminder) = everyones || one.profile in of
}

/** What's kept, as text, and what becomes of it: the part that needs no phone. */
object ReminderList {
    private const val MOST = 64
    private const val SAID_MOST = 200

    /** One that came later than this isn't shown any more: by then it's another day's, and "due" is wrong. */
    private const val LATEST = 12 * 60 * 60_000L

    /** So long a notification stays whatever the engine says, for its moment is over the second it comes. */
    private const val FRESH = 15 * 60_000L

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
     * What's kept once the engine has answered with [new]. It never has one whose moment has passed, so that says nothing
     * of whether the dose was logged. One not shown yet stays, as Android may bring it late, and so does a notification
     * that has only just come; unless something was changed.
     */
    fun next(old: List<Reminder>, new: List<Reminder>, changed: Changed, now: Long): List<Reminder> {
        val before = old.associateBy { it.id }
        val fresh = new.take(MOST).map {
            val same = before[it.id]
            // It came while the engine was answering
            if (same != null && same.at == it.at && it.at <= now) it.copy(shown = same.shown) else it
        }
        val ids = fresh.map { it.id }.toSet()
        val stay = old.filter {
            it.id !in ids && it.at <= now && !changed.has(it) && if (it.shown == 0L) !tooLate(it, now) else now - it.shown in 0..FRESH
        }
        return stay.takeLast(MOST) + fresh
    }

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
    fun set(new: List<Reminder>, changed: Changed) {
        val old = read()
        val all = ReminderList.next(old, new, changed, System.currentTimeMillis())
        keep(all) // first: an alarm that has no line in the file shows nothing
        val ids = all.map { it.id }.toSet()
        old.filter { it.id !in ids }.forEach(::disarm)
        // Not by the old file, which may have been damaged
        notifications.activeNotifications.filter { it.id == NUMBER && it.tag !in ids }.forEach { notifications.cancel(it.tag, NUMBER) }
        makeChannel()
        arm(all)
        showDue()
    }

    /** An alarm, or Android's word that it was started, that the app was updated, or that its clock or zone is another. */
    fun woken(forgotten: Boolean) {
        showDue()
        if (forgotten) arm(read())
    }

    private fun showDue() {
        val all = read()
        val now = System.currentTimeMillis()
        val due = all.filter { ReminderList.isDue(it, now) }
        if (due.isEmpty()) return
        makeChannel()
        due.forEach(::show)
        keep(all.map { if (it in due) it.copy(shown = now) else it })
        due.forEach(::disarm) // the other alarm: Android gives an app only so many in an hour
    }

    /** What the notification with this [id] was about, once; null if there's none. */
    fun tapped(id: String): Tap? {
        val all = read()
        val one = all.find { it.id == id && it.shown > 0 } ?: return null
        keep(all - one)
        return Tap(one.profile)
    }

    /**
     * Two alarms for each. Neither needs the person's leave, and neither is exact: the one comes within ten minutes, but not
     * while the phone lies still and dark for long; the other comes then too, but up to an hour late.
     */
    private fun arm(all: List<Reminder>) = all.filter { it.shown == 0L }.forEach {
        alarms.setWindow(AlarmManager.RTC_WAKEUP, it.at, WINDOW, alarm(it, "soon", 0)!!)
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, it.at, alarm(it, "idle", 0)!!)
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

    private fun show(one: Reminder) {
        val open = Intent(context, MainActivity::class.java).setAction(OPEN + one.id)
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
                .setAutoCancel(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(notification(public).build())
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

    /** Before the question, as no answer to it may be heard. */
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
        private const val CHANNEL = "reminders"
        private const val NUMBER = 1

        /** The shortest Android 12 and later take. Those before take any without asking for more. */
        private val WINDOW = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) 10 * 60_000L else 1L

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
                    val of = call.argument<List<Number>>("of")!!.map { it.toLong() }.toSet()
                    val changed = Changed(call.argument("everyones")!!, of)
                    aside(result) { reminders.set(new, changed); null }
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
