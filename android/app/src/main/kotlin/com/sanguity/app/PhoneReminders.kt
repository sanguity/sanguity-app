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
import java.time.DateTimeException
import java.time.Instant
import java.time.ZoneId
import java.util.TimeZone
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
 * What the engine says: the reminders still [ahead], and those whose moment has come that are still [due], as a dose of that
 * moment isn't logged. Of the profiles in [unsure] it can't tell, so theirs stay. [zone]: the time zone it goes by; null
 * where that isn't known.
 */
class Answer(val ahead: List<Reminder>, val due: List<Reminder>, val unsure: Set<Long>, val zone: String?) {
    private val stand = due.map { it.id }.toSet()

    fun stillHas(one: Reminder) = one.id in stand || one.profile in unsure

    /** The app has it all forgotten: other records take the place of these. */
    val isNothing get() = ahead.isEmpty() && due.isEmpty() && unsure.isEmpty()
}

/**
 * One that was brought, by whose dose it is and what the clock said at its moment. In another time zone the same dose has
 * another moment and another id, so this is how it's known there.
 */
data class Brought(val profile: Long?, val clock: String, val at: Long)

/**
 * What's kept: the reminders, the time zone they're for, and what was brought of late, also where that's gone since. [here]:
 * the time zone the phone was in when Android last woke this, or the engine answered for another; null before.
 */
data class Kept(
    val all: List<Reminder> = emptyList(), val zone: String? = null, val brought: List<Brought> = emptyList(),
    val here: String? = null,
) {
    /** With these brought at [now]. */
    fun bringing(ids: Set<String>, now: Long) = copy(
        all = all.map { if (it.id in ids) it.copy(shown = now) else it },
        brought = (brought + all.filter { it.id in ids }.mapNotNull { one ->
            ReminderList.clock(one.at, zone)?.let { Brought(one.profile, it, one.at) }
        }).distinct(),
    )

    fun without(id: String) = copy(all = all.filter { it.id != id })
}

/** What's kept, as text, and what becomes of it: the part that needs no phone. */
object ReminderList {
    private const val MOST = 64
    private const val SAID_MOST = 200

    /** One that came later than this isn't shown any more: by then it's another day's, and "due" is wrong. */
    private const val LATEST = 12 * 60 * 60_000L

    /** What was brought is known for so long: [LATEST], and what two time zones can be apart. */
    private const val KNOWN = 48 * 60 * 60_000L

    fun write(kept: Kept) = JSONObject()
        .put("all", JSONArray(
            kept.all.map {
                JSONObject().put("id", it.id).put("at", it.at).put("said", it.said).putOpt("profile", it.profile).put("shown", it.shown)
            },
        ))
        .putOpt("zone", kept.zone)
        .putOpt("here", kept.here)
        .put("brought", JSONArray(
            kept.brought.map { JSONObject().putOpt("profile", it.profile).put("clock", it.clock).put("at", it.at) },
        ))
        .toString()

    /** Whatever can't be read is left out: all of it, if the text is cut short. */
    fun read(text: String): Kept {
        val kept = try {
            JSONObject(text)
        } catch (e: JSONException) {
            return Kept()
        }
        return Kept(
            each(kept, "all") {
                sound(it.opt("id"), it.opt("at"), it.opt("said"), it.opt("profile"), (it.opt("shown") as? Number)?.toLong() ?: 0)
            }.distinctBy { it.id },
            kept.opt("zone") as? String,
            each(kept, "brought") {
                val clock = it.opt("clock") as? String
                val at = it.opt("at") as? Number
                if (clock == null || at == null || !isProfile(it.opt("profile"))) null
                else Brought((it.opt("profile") as? Number)?.toLong(), clock, at.toLong())
            },
            kept.opt("here") as? String,
        )
    }

    private fun <T : Any> each(kept: JSONObject, name: String, read: (JSONObject) -> T?): List<T> {
        val all = kept.optJSONArray(name) ?: return emptyList()
        return (0 until all.length()).mapNotNull { n -> all.optJSONObject(n)?.let(read) }
    }

    private fun isProfile(it: Any?) = it == null || it is Number

    /** From what the app sends, or null. */
    fun sound(id: Any?, at: Any?, said: Any?, profile: Any?, shown: Long = 0): Reminder? {
        if (id !is String || id.isEmpty() || id.length > 64 || at !is Number || said !is String || said.isEmpty()) return null
        return if (isProfile(profile)) Reminder(id, at.toLong(), said.take(SAID_MOST), (profile as? Number)?.toLong(), shown) else null
    }

    /** What the clock says at this moment in the [zone], or null where nobody knows that. */
    fun clock(at: Long, zone: String?): String? = try {
        zone?.let { Instant.ofEpochMilli(at).atZone(ZoneId.of(it)).toLocalDateTime().toString() }
    } catch (e: DateTimeException) {
        null
    }

    /**
     * What's kept once the engine has given its [answer]. One that's still ahead and isn't in it goes. One whose moment has
     * come stays as it was, brought or not, exactly while it still stands. In another time zone those come in that never were.
     */
    fun next(old: Kept, answer: Answer, now: Long): Kept {
        if (answer.isNothing) return Kept()
        val before = old.all.associateBy { it.id }
        val fresh = answer.ahead.take(MOST).map {
            val same = before[it.id]
            // It came while the engine was answering
            if (same != null && it.at <= now) it.copy(shown = same.shown) else it
        }
        val ids = fresh.map { it.id }.toSet()
        val stay = old.all.filter { it.id !in ids && it.at <= now && !tooLate(it, now) && answer.stillHas(it) }
        val brought = old.brought.filter { it.at <= now && now - it.at <= KNOWN } // one that's ahead again is to come again
        val isElsewhere = old.zone != null && answer.zone != null && answer.zone != old.zone
        val new = if (isElsewhere) newHere(old, brought, answer, ids + stay.map { it.id }, now) else emptyList()
        // Those that count as brought from the start: known by their moment here from now on
        val marks = new.filter { it.shown != 0L }.mapNotNull { one -> clock(one.at, answer.zone)?.let { Brought(one.profile, it, one.at) } }
        return Kept(new + stay + fresh, answer.zone ?: old.zone, (brought + marks).distinct(), if (isElsewhere) answer.zone else old.here)
    }

    /**
     * What's due in the time zone the phone is in now, and isn't among [ids]. A dose whose reminder shows has this one in its
     * place, brought already. One that came at this very moment and is gone, swiped away or tapped, doesn't come back. Where
     * one of the same clock time came at another moment, a dose taken then may count for another time here, so the engine's
     * word holds: this one shows, as brought already, so without a sound. Any other is to come.
     */
    private fun newHere(old: Kept, brought: List<Brought>, answer: Answer, ids: Set<String>, now: Long) =
        answer.due.filter { it.id !in ids }.take(MOST).mapNotNull { one ->
            val clock = clock(one.at, answer.zone)
            val shown = old.all.find { it.shown != 0L && it.profile == one.profile && clock != null && clock(it.at, old.zone) == clock }
            when {
                shown != null -> one.copy(shown = shown.shown)
                brought.any { it.profile == one.profile && it.at == one.at } -> null
                brought.any { it.profile == one.profile && it.clock == clock } -> one.copy(shown = now)
                else -> one
            }
        }

    /** By a clock that may have been put back: what was brought is to come again where its moment is ahead once more. */
    fun byClock(all: List<Reminder>, now: Long) = all.map { if (it.at > now) it.copy(shown = 0) else it }

    /** What was brought and stands, but isn't among those that [show]: Android takes them away at an update and a restart. */
    fun lost(all: List<Reminder>, show: Set<String>, now: Long) =
        all.filter { it.shown != 0L && it.at <= now && !tooLate(it, now) && it.id !in show }

    /** Whether a dose's reminder still ahead comes at another time by the clock [here] than by the one it was set for. */
    fun isElsewhere(kept: Kept, here: String, now: Long) = kept.all.any {
        val (set, said) = clock(it.at, kept.zone) to clock(it.at, here)
        it.profile != null && it.at > now && set != null && said != null && set != said
    }

    fun isDue(one: Reminder, now: Long) = one.shown == 0L && one.at <= now && !tooLate(one, now)

    private fun tooLate(one: Reminder, now: Long) = now - one.at > LATEST
}

/** Whose reminder was tapped, null for a backup's, and its moment. */
class Tap(val profile: Long?, val at: Long)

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
    fun set(answer: Answer) {
        val old = read()
        val new = ReminderList.next(old, answer, System.currentTimeMillis())
        keep(new) // first: an alarm that has no line in the file shows nothing
        val ids = new.all.map { it.id }.toSet()
        old.all.filter { it.id !in ids }.forEach(::disarm)
        tidy(new.all)
        arm(new.all)
        val before = old.all.map { it.id }.toSet()
        showAgain(new.all.filter { it.id !in before }) // of the same clock time as one that came, in another time zone
        showDue()
        noteZone(new, isNews = false)
    }

    /**
     * An alarm; or, with [forgotten], Android's word that the phone was started, that the app was updated, or that the clock or
     * zone is another. [emptied]: it was one of the first two, which take the notifications away too.
     */
    fun woken(forgotten: Boolean, emptied: Boolean) {
        val old = read()
        val all = ReminderList.byClock(old.all, System.currentTimeMillis())
        val new = old.copy(all = all, here = TimeZone.getDefault().id)
        noteZone(new, isNews = new.here != old.here || emptied)
        if (new != old) keep(new)
        if (all != old.all) tidy(all)
        if (forgotten) arm(all)
        if (emptied) showAgain(all)
        showDue()
    }

    /**
     * The notice that the phone is in another time zone: the reminders go by the clock there only once the app has asked the
     * engine. It goes when that's done, or the phone is back. Put up only as [isNews], so one swiped away stays away.
     */
    private fun noteZone(kept: Kept, isNews: Boolean) {
        if (!ReminderList.isElsewhere(kept, TimeZone.getDefault().id, System.currentTimeMillis())) return notifications.cancel(ELSEWHERE)
        if (!isNews || !mayShow()) return
        val open = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        notifications.notify(
            ELSEWHERE,
            silent(notification(context.getString(R.string.elsewhere)))
                .setContentIntent(PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE))
                .setAutoCancel(true)
                .setVisibility(Notification.VISIBILITY_PUBLIC) // it names nobody
                .build(),
        )
    }

    private fun notification(said: String) = Notification.Builder(context, CHANNEL)
        .setSmallIcon(R.drawable.reminder)
        .setColor(context.getColor(R.color.launcher_ground))
        .setCategory(Notification.CATEGORY_REMINDER)
        .setContentText(said).setStyle(Notification.BigTextStyle().bigText(said))

    /** Only a group's first makes a sound then, and this one has none. */
    private fun silent(one: Notification.Builder) = one.setGroup("again").setGroupAlertBehavior(Notification.GROUP_ALERT_SUMMARY)

    /** Those of [all] that were brought already and don't show, without a sound. */
    private fun showAgain(all: List<Reminder>) {
        if (all.any { it.shown != 0L } && mayShow()) {
            ReminderList.lost(all, inShade(), System.currentTimeMillis()).forEach { show(it, quietly = true) }
        }
    }

    /** Without the person's leave nothing counts as brought: it comes once they've given it, if it isn't too late by then. */
    private fun showDue() {
        val kept = read()
        val now = System.currentTimeMillis()
        val due = kept.all.filter { ReminderList.isDue(it, now) }
        if (due.isEmpty() || !mayShow()) return
        val there = inShade() // of a time when the phone was too full to note it
        due.filter { it.id !in there }.forEach { show(it) }
        due.forEach(::disarm) // the other alarm: Android gives an app only so many in an hour
        keep(kept.bringing(due.map { it.id }.toSet(), now))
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
    fun swiped(id: String) {
        val kept = read()
        if (kept.all.any { it.id == id && it.shown != 0L }) keep(kept.without(id))
    }

    /** What the notification with this [id] was about, once; null if there's none. */
    fun tapped(id: String): Tap? {
        val kept = read()
        val one = kept.all.find { it.id == id && it.shown > 0 } ?: return null
        keep(kept.without(id))
        return Tap(one.profile, one.at)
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
        fun notification(said: String) = this.notification(said).setWhen(one.at).setShowWhen(true)
        val public = context.getString(if (one.profile == null) R.string.reminder_backup else R.string.reminder_dose)
        notifications.notify(
            one.id, NUMBER,
            notification(one.said)
                .setContentIntent(PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE))
                .setDeleteIntent(PendingIntent.getBroadcast(context, 0, swiped, PendingIntent.FLAG_IMMUTABLE))
                .setAutoCancel(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(notification(public).build())
                .apply { if (quietly) silent(this) }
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
        mapOf("waiting" to read().all.count { it.shown == 0L }, "shown" to notifications.activeNotifications.count { it.id == NUMBER })

    private fun read(): Kept = if (file.exists()) ReminderList.read(file.readText()) else Kept()

    /** Whole or not at all. */
    private fun keep(kept: Kept) {
        val new = File(file.path + ".new")
        FileOutputStream(new).use {
            it.write(ReminderList.write(kept).toByteArray())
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

        /** The one notice that the phone is in another time zone. */
        private const val ELSEWHERE = 2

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
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    fun all(name: String) = call.argument<List<Map<String, Any?>>>(name)!!
                        .mapNotNull { ReminderList.sound(it["id"], it["at"], it["said"], it["profile"]) }
                    val unsure = call.argument<List<Number>>("unsure")!!.map { it.toLong() }.toSet()
                    val answer = Answer(all("reminders"), all("due"), unsure, call.argument<String>("zone"))
                    aside(result) { reminders.set(answer); null }
                }
                "allowed" -> aside(result) { reminders.allowed() }
                "ask" -> activity.askToRemind { aside(result) { reminders.allowed() } }
                "settings" -> result.success(activity.openReminderSettings())
                "takeTap" -> aside(result) {
                    PhoneReminders.tap?.let { mapOf("profile" to it.profile, "at" to it.at) }.also { PhoneReminders.tap = null }
                }
                "counts" -> aside(result) { reminders.counts() }
                else -> result.notImplemented()
            }
        }
    }

    /** From now on this screen is told. Not one that goes at once, or nobody would be once it's gone (MainActivity.isTheOne). */
    fun begin() {
        PhoneReminders.tell = tell
    }

    fun stop() {
        if (PhoneReminders.tell === tell) PhoneReminders.tell = null
    }

    private fun aside(result: MethodChannel.Result, work: () -> Any?) = PhoneReminders.thread.execute {
        val done = runCatching(work)
        activity.runOnUiThread { done.fold(result::success) { result.error("failed", null, null) } }
    }
}
