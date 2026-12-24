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
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.TimeZone
import java.util.concurrent.Executors
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * One of the engine's reminders. [profile] is the number of whose dose it is, null for a backup's. [shown]: when its
 * notification was put up, 0 before. [clock]: what the clock says as it's to come, wherever the phone is by then; null where
 * nobody knows. [at] is when that is where the phone is now, or was as it came. [passed]: a flight went over that time, so it
 * never came, and only the engine can say whether it still should.
 */
data class Reminder(
    val id: String, val at: Long, val said: String, val profile: Long?, val shown: Long = 0,
    val clock: String? = null, val passed: Boolean = false,
) {
    /** The same dose's, which has another moment and another id in each time zone. */
    fun isOf(other: Reminder) = clock != null && clock == other.clock && profile == other.profile
}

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
 * What's kept: the reminders, the time zone the engine last worked them out for, and what was brought of late, also where
 * that's gone since. [here]: the time zone the phone was in when last looked at.
 */
data class Kept(
    val all: List<Reminder> = emptyList(), val zone: String? = null, val brought: List<Brought> = emptyList(),
    val here: String? = zone,
) {
    /** With these brought at [now]. */
    fun bringing(ids: Set<String>, now: Long) = copy(
        all = all.map { if (it.id in ids) it.copy(shown = now) else it },
        brought = (brought + all.filter { it.id in ids }.mapNotNull { one ->
            one.clock?.let { Brought(one.profile, it, one.at) }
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
                    .putOpt("clock", it.clock).put("passed", it.passed)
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
        val zone = kept.opt("zone") as? String
        return Kept(
            each(kept, "all") {
                sound(it.opt("id"), it.opt("at"), it.opt("said"), it.opt("profile"), (it.opt("shown") as? Number)?.toLong() ?: 0)
                    ?.copy(clock = it.opt("clock") as? String, passed = it.opt("passed") == true)
            }.distinctBy { it.id }.map { clocked(it, zone) },
            zone,
            each(kept, "brought") {
                val clock = it.opt("clock") as? String
                val at = it.opt("at") as? Number
                if (clock == null || at == null || !isProfile(it.opt("profile"))) null
                else Brought((it.opt("profile") as? Number)?.toLong(), clock, at.toLong())
            },
            kept.opt("here") as? String ?: zone,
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

    /** With its clock's time, where it has none: from the engine, or in a file from before they were kept. */
    fun clocked(one: Reminder, zone: String?) = if (one.clock != null) one else one.copy(clock = clock(one.at, zone))

    /**
     * When the [clock] says that in the [zone]. A time that comes twice, as the clocks go back, is its first; one they skip is
     * the moment they do. Both as the engine has it. null where nobody knows.
     */
    fun moment(clock: String?, zone: String?): Long? = try {
        if (clock == null || zone == null) null
        else {
            val time = LocalDateTime.parse(clock)
            val there = ZoneId.of(zone)
            val skipped = there.rules.getTransition(time)?.takeIf { it.isGap }
            (skipped?.instant ?: time.atZone(there).toInstant()).toEpochMilli()
        }
    } catch (e: DateTimeException) {
        null
    }

    /**
     * What's kept, by the clock as it is [now] in the [zone] the phone is in: the engine isn't asked.
     *   - One that hasn't come is to come when this clock says its time.
     *   - If that's over here, and by the clock of before was still ahead, a flight has passed over it. It waits for the engine
     *     (or for a clock that has it ahead again), as a dose taken before the flight may count for this time.
     *   - One that came keeps its moment, and so doesn't come again where its time is still ahead. Only if the clock was put
     *     back to before that moment is it to come again, and not where its time here is over: then it shows on.
     */
    fun here(kept: Kept, zone: String?, now: Long) = kept.copy(
        all = kept.all.map { one ->
            if (one.shown != 0L && one.at <= now) return@map one
            val at = moment(one.clock, zone) ?: one.at
            if (one.shown != 0L && at <= now) one.copy(at = at)
            else one.copy(at = at, shown = 0, passed = at <= now && (one.passed || one.at > now))
        },
        here = zone ?: kept.here,
    )

    /** Whether a dose's reminder that hasn't come has another moment [here] than where the engine last worked them out. */
    fun isElsewhere(kept: Kept, now: Long) = kept.all.any {
        it.profile != null && it.shown == 0L && !tooLate(it, now) && moment(it.clock, kept.zone) != moment(it.clock, kept.here)
    }

    /**
     * What's kept once the engine has given its [answer]. One that's still ahead and isn't in it goes. One whose moment has
     * come stays as it was, brought or not, exactly while it still stands; where a flight passed over it, it's to come now.
     * In another time zone each takes the place of the same dose's, and those come in that never were.
     */
    fun next(old: Kept, answer: Answer, now: Long): Kept {
        if (answer.isNothing) return Kept()
        val isElsewhere = old.zone != null && answer.zone != null && answer.zone != old.zone
        val before = old.all.associateBy { it.id }
        val fresh = answer.ahead.take(MOST).map { clocked(it, answer.zone) }.map {
            val same = before[it.id] ?: old.all.find { one -> isElsewhere && one.shown != 0L && one.isOf(it) }
            // It came while the engine was answering
            if (same != null && it.at <= now) it.copy(shown = same.shown) else it
        }
        val ids = fresh.map { it.id }.toSet()
        val due = answer.due.filter { it.id !in ids }.map { clocked(it, answer.zone) }
        val stay = old.all.filter { it.id !in ids && it.at <= now && !tooLate(it, now) && answer.stillHas(it) }
            .filterNot { one -> isElsewhere && (due + fresh).any { it.id != one.id && it.isOf(one) } }
            .map { it.copy(passed = false) }
        val brought = old.brought.filter { it.at <= now && now - it.at <= KNOWN } // one that's ahead again is to come again
        val new = if (isElsewhere) newHere(old, brought, due, stay.map { it.id }.toSet()) else emptyList()
        return Kept(new + stay + fresh, answer.zone ?: old.zone, brought)
    }

    /**
     * What's [due] in the time zone the phone is in now, and isn't among [ids]. A dose whose reminder shows has this one in its
     * place, brought already. One that came and is gone, swiped away or tapped, doesn't come back. Any other is to come.
     */
    private fun newHere(old: Kept, brought: List<Brought>, due: List<Reminder>, ids: Set<String>) =
        due.filter { it.id !in ids }.take(MOST).mapNotNull { one ->
            val shown = old.all.find { it.shown != 0L && it.isOf(one) }
            when {
                shown != null -> one.copy(shown = shown.shown)
                brought.any { it.profile == one.profile && it.clock == one.clock } -> null
                else -> one
            }
        }

    /** What was brought and stands, but isn't among those that [show]: Android takes them away at an update and a restart. */
    fun lost(all: List<Reminder>, show: Set<String>, now: Long) =
        all.filter { it.shown != 0L && it.at <= now && !tooLate(it, now) && it.id !in show }

    fun isDue(one: Reminder, now: Long) = one.shown == 0L && !one.passed && one.at <= now && !tooLate(one, now)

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

    /** Takes the place of all that's set. An answer can still go by the zone the phone was in before. */
    fun set(answer: Answer) {
        val now = System.currentTimeMillis()
        val old = here(read(), now)
        val new = here(ReminderList.next(old, answer, now), now)
        keep(new) // first: an alarm that has no line in the file shows nothing
        val ids = new.all.map { it.id }.toSet()
        old.all.filter { it.id !in ids }.forEach(::disarm)
        tidy(new.all)
        arm(new.all)
        val before = old.all.map { it.id }.toSet()
        showAgain(new.all.filter { it.id !in before }) // the same dose's as one that showed, in another time zone
        showDue()
        if (!ReminderList.isElsewhere(new, now)) notifications.cancel(ELSEWHERE) // the engine has worked them out for this one
    }

    private fun here(kept: Kept, now: Long) = ReminderList.here(kept, TimeZone.getDefault().id, now)

    /**
     * An alarm; or, with [forgotten], Android's word that the phone was started, that the app was updated, or that the clock or
     * zone is another. [emptied]: it was one of the first two, which take the notifications away too.
     */
    fun woken(forgotten: Boolean, emptied: Boolean) {
        val now = System.currentTimeMillis()
        val old = read()
        val new = here(old, now)
        val all = new.all
        val isMoved = new.here != old.here
        if (new != old) {
            keep(new)
            tidy(all)
        }
        if (forgotten || isMoved) {
            all.filter { it.passed }.forEach(::disarm)
            arm(all)
        }
        if (emptied) showAgain(all)
        showDue()
        // Only as the zone changes, so that it stays away once it was swiped away; and where Android has taken it away
        if (!ReminderList.isElsewhere(new, now)) notifications.cancel(ELSEWHERE)
        else if (isMoved || emptied) sayElsewhere()
    }

    /** With the app closed only the clock's times are known here, not which dose of before counts for one of them. */
    private fun sayElsewhere() {
        if (!mayShow()) return
        val said = context.getString(R.string.elsewhere)
        val open = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        notifications.notify(
            ELSEWHERE,
            silent(notification(said))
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
                    PhoneReminders.tap?.let { mapOf("profile" to it.profile) }.also { PhoneReminders.tap = null }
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
