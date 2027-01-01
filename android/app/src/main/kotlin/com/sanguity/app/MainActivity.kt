package com.sanguity.app

import android.Manifest
import android.annotation.SuppressLint
import android.app.ActivityManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.TimeZone
import java.util.concurrent.Executor
import java.util.concurrent.Executors

/** Also the phone's side of lib/phone/phone.dart. An error is answered without its words: they may hold a path. */
class MainActivity : FlutterFragmentActivity() { // a fragment's: the phone's own lock needs one to show itself in
    private val files = PhoneFiles(this) // now: Android takes no new sheets once the activity has started
    private val adding = PhoneAdding(this)
    private val permission = registerForActivityResult(RequestPermission()) { answered() }
    private var asked: (() -> Unit)? = null
    private var reminders: ReminderCalls? = null
    private var hospital: HospitalCalls? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        Reader.ready(this) // before the engine's Python, which starts with the screen
        bare(intent) // before Flutter reads it
        super.onCreate(savedInstanceState)
        // No picture of the records in the app switcher. Before Android 13 only FLAG_SECURE does it, and it stops
        // screenshots too
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        } else {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        opened(intent) // first: the one that takes this one's place isn't told what this one was opened with
        if (!isTheOne()) {
            // Flutter's part goes before it's shown, or its Dart side would begin, as another run of the app
            supportFragmentManager.executePendingTransactions()
            supportFragmentManager.beginTransaction()
                .apply { supportFragmentManager.fragments.forEach(::remove) }.commitNow()
            return finish()
        }
        one = this
        reminders?.begin()
        // One that's opened as it was had its intent already
        if (savedInstanceState == null) adding.sent(intent) else adding.restore(savedInstanceState)
    }

    /**
     * Takes out all that's in [intent] but PhoneAdding's mark. Any app can start this screen, and Flutter would do as extras of
     * its own say: use another engine, begin elsewhere in the Dart code. Flutter's tools send some to a build for trying out.
     */
    private fun bare(intent: Intent) {
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) return
        val mark = try {
            intent.getStringExtra(PhoneAdding.MARK)
        } catch (e: RuntimeException) { // something in it that can't be read
            null
        }
        intent.replaceExtras(null as Bundle?)
        if (mark != null) intent.putExtra(PhoneAdding.MARK, mark)
    }

    /**
     * Another app can have Android make a second screen, in a task of its own or inside that app's, where that app could put
     * its own over it. The app has one engine and one lock, so there's one screen: the first is shown then, or a new one in
     * a task of the app's own. This one never begins.
     */
    private fun isTheOne(): Boolean {
        val first = one?.takeIf { !it.isFinishing && !it.isDestroyed }
        // One that this one was started in place of, by CLEAR_TASK, may still seem to be there. It goes, so it can't be the one
        val replaced = isTaskRoot && first?.taskId == taskId
        if (first != null && !replaced && show(first.taskId)) {
            first.adding.sent(intent)
            return false
        }
        first?.finish() // or Android doesn't list its task, so it can't be shown: another takes its place
        // One the app started itself is in a task of its own. Android 9 may list that task only later, so without the mark
        // this could go on for ever. And being the first in a task isn't enough: the other app's screen may just have ended
        if (PhoneAdding.isOurs(intent.getStringExtra(PhoneAdding.MARK)) || isTaskRoot && ourTask(taskId) != null) return true
        finish() // first: Android would only hand the intent to this one, the front one of its kind
        startActivity(
            Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
                .putExtra(PhoneAdding.MARK, PhoneAdding.hand(null))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        return false
    }

    /** Whether the task could be brought to the front. */
    private fun show(task: Int) = runCatching { ourTask(task)?.moveToFront() }.getOrNull() != null

    /** Android lists the tasks that this app's screen began, and none that another app's did. */
    @Suppress("DEPRECATION") // taskId is Android 10's
    private fun ourTask(task: Int) = (getSystemService(ACTIVITY_SERVICE) as ActivityManager).appTasks
        .firstOrNull { runCatching { it.taskInfo.id }.getOrNull() == task } // it may be gone by now

    override fun onNewIntent(intent: Intent) {
        bare(intent)
        super.onNewIntent(intent)
        adding.sent(intent)
        opened(intent)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        adding.save(outState)
    }

    /**
     * Perhaps by a tap on a reminder. Any app can open this one, with anything it likes: only the id of a reminder that's
     * shown counts, and only once, as Android opens a screen it had closed with the same words again.
     */
    private fun opened(with: Intent) {
        val action = with.action ?: return
        if (!action.startsWith(PhoneReminders.OPEN)) return
        val all = PhoneReminders(applicationContext)
        PhoneReminders.thread.execute {
            runCatching { all.tapped(action.removePrefix(PhoneReminders.OPEN)) }.getOrNull()?.let {
                PhoneReminders.tap = it
                PhoneReminders.tell?.invoke("tapped")
            }
        }
    }

    /** Asks whether reminders may be shown. [then] is called with the question over, whatever came of it. */
    fun askToRemind(then: () -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || asked != null) return then()
        asked = then
        permission.launch(Manifest.permission.POST_NOTIFICATIONS)
    }

    /** Also in a new screen, if Android closed the one that asked: the answer comes to that. */
    private fun answered() {
        val all = PhoneReminders(applicationContext)
        PhoneReminders.thread.execute { runCatching { all.noteAsked() } } // before [asked] asks what came of it, on the same thread
        asked?.invoke()
        asked = null
    }

    /** Whether the phone has a page for them. */
    fun openReminderSettings() = try {
        startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
        true
    } catch (e: ActivityNotFoundException) {
        false
    }

    override fun onResume() {
        super.onResume()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) hospital?.signingIn?.inFront()
    }

    /** From Android 10 on a screen can stay resumed beside another app's window: in front is the one that was touched last. */
    override fun onTopResumedActivityChanged(isTopResumedActivity: Boolean) {
        super.onTopResumedActivityChanged(isTopResumedActivity)
        if (isTopResumedActivity) hospital?.signingIn?.inFront() else hospital?.signingIn?.behind()
    }

    override fun onPause() {
        hospital?.signingIn?.behind()
        super.onPause()
    }

    override fun onDestroy() {
        files.stop()
        hospital?.signingIn?.stop()
        adding.stop(forGood = isFinishing)
        if (one === this) one = null
        reminders?.stop()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        reminders = ReminderCalls(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sanguity/reminders"))
        if (one === this) reminders?.begin() // Flutter's part can come before this is the one, or after
        hospital = HospitalCalls(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sanguity/hospital"))
        val key = PhoneKey(applicationContext)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sanguity/phone")
        adding.tell = { channel.invokeMethod(it, null) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "readKey" -> aside(result) { key.read() }
                "keepKey" -> {
                    val text = call.argument<String>("text")!!
                    aside(result) { key.keep(text); null }
                }
                "saveFile" -> files.save(call.argument("path")!!, call.argument("name")!!, result)
                "pickFile" -> files.pick(call.argument("to")!!, result)
                "cutPage" -> cutPage(call, result)
                "hasRoomForPage" -> result.success(PagePhoto.hasRoom(cacheDir)) // where the camera leaves its photos
                "openSettings" -> openSettings(result)
                "openPage" -> openPage(call.argument("page")!!, result)
                "pickToAdd" -> adding.pick(call.argument<Number>("most")!!.toLong(), result)
                "takeSent" -> adding.takeSent(call.argument<Number>("most")!!.toLong(), result)
                "stopCopying" -> adding.stopCopying(result)
                "timeZone" -> result.success(TimeZone.getDefault().id)
                "sinceStart" -> result.success(SystemClock.elapsedRealtime())
                "about" -> {
                    val version = packageManager.getPackageInfo(packageName, 0).versionName
                    val phone = "${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE}"
                    result.success(mapOf("version" to version, "phone" to phone))
                }
                "openIssues" -> openIssues(result)
                "keepOutOfBackups" -> result.success(null) // the manifest does it: allowBackup and dataExtractionRules
                else -> result.notImplemented()
            }
        }
    }

    /** A page out of a photo the app's own camera just took. A thread of its own: the key's mustn't wait for pictures. */
    private fun cutPage(call: MethodCall, result: MethodChannel.Result) {
        val photo = File(call.argument<String>("photo")!!)
        val to = File(call.argument<String>("to")!!)
        val part = call.argument<List<Double>>("part")!!
        val side = call.argument<Int>("side")!!
        val quality = call.argument<Int>("quality")!!
        aside(result, pictures) { PagePhoto.cut(photo, to, InPhoto.of(part), side, quality); null }
    }

    /** The phone's settings, where they're about this app: its permissions are there. */
    private fun openSettings(result: MethodChannel.Result) {
        val page = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
        val opened = runCatching { startActivity(page) }.isSuccess
        if (opened) result.success(null) else result.error("failed", null, null)
    }

    /** In the phone's browser. Nothing but a page about a test: testPages in lib/phone/phone.dart says why it's by the letters. */
    private fun openPage(page: String, result: MethodChannel.Result) {
        val opened = page.startsWith("https://medlineplus.gov/") && runCatching {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(page)).addCategory(Intent.CATEGORY_BROWSABLE))
        }.isSuccess // it throws where there's no browser
        if (opened) result.success(null) else result.error("failed", null, null)
    }

    /** Where a fault is reported, in the phone's browser: this one page, and Dart can't name another. */
    private fun openIssues(result: MethodChannel.Result) {
        val page = Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/sanguity/sanguity-app/issues"))
        val opened = runCatching { startActivity(page) }.isSuccess // it throws where there's no browser
        if (opened) result.success(null) else result.error("failed", null, null)
    }

    /**
     * Runs the work off the main thread, and answers on it. An error is logged by its kind and the lines of code it went
     * through, never its words, as lib/log.dart does it.
     */
    fun aside(result: MethodChannel.Result, on: Executor = keyThread, work: () -> Any?) = on.execute {
        val done = runCatching(work) // the Keystore throws Errors too
        done.onFailure { error ->
            val lines = error.stackTrace.take(8).joinToString(" < ") { "${it.className}.${it.methodName}:${it.lineNumber}" }
            Log.e("sanguity", "Android's side: ${error.javaClass.name}, at $lines")
        }
        runOnUiThread { done.fold(result::success) { result.error(why(it), null, null) } }
    }

    private fun why(error: Throwable) = when (error) {
        is NoRoom -> "room"
        is NoSuchKey -> "gone"
        else -> "failed"
    }

    private companion object {
        /** One for the whole process: a new screen's work on the key waits for an old one's. */
        val keyThread = Executors.newSingleThreadExecutor()

        /** One photo at a time: each takes much memory. */
        val pictures = Executors.newSingleThreadExecutor()

        /** The app's screen. */
        @SuppressLint("StaticFieldLeak") // it's let go as it's destroyed
        var one: MainActivity? = null
    }
}
