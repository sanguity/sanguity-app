package com.sanguity.app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import android.view.WindowManager
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors

/** Also the phone's side of lib/phone/phone.dart. An error is answered without its words: they may hold a path. */
class MainActivity : FlutterFragmentActivity() { // a fragment's: the phone's own lock needs one to show itself in
    private val files = PhoneFiles(this) // now: Android takes no new sheets once the activity has started
    private val permission = registerForActivityResult(RequestPermission()) { answered() }
    private var asked: (() -> Unit)? = null
    private var reminders: ReminderCalls? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        Reader.ready(this) // before the engine's Python, which starts with the screen
        super.onCreate(savedInstanceState)
        // No picture of the records in the app switcher. Before Android 13 only FLAG_SECURE does it, and it stops
        // screenshots too
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        } else {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        opened(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        opened(intent)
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

    override fun onDestroy() {
        files.stop()
        reminders?.stop()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        reminders = ReminderCalls(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sanguity/reminders"))
        val key = PhoneKey(applicationContext)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sanguity/phone")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "readKey" -> aside(result) { key.read() }
                "keepKey" -> {
                    val text = call.argument<String>("text")!!
                    aside(result) { key.keep(text); null }
                }
                "saveFile" -> files.save(call.argument("path")!!, call.argument("name")!!, result)
                "pickFile" -> files.pick(call.argument("to")!!, result)
                "timeZone" -> result.success(TimeZone.getDefault().id)
                "sinceStart" -> result.success(SystemClock.elapsedRealtime())
                "keepOutOfBackups" -> result.success(null) // the manifest does it: allowBackup and dataExtractionRules
                else -> result.notImplemented()
            }
        }
    }

    /** Runs the work off the main thread, and answers on it. */
    private fun aside(result: MethodChannel.Result, work: () -> String?) = keyThread.execute {
        val done = runCatching(work) // the Keystore throws Errors too
        runOnUiThread { done.fold(result::success) { result.error("failed", null, null) } }
    }

    private companion object {
        /** One for the whole process: a new screen's work on the key waits for an old one's. */
        val keyThread = Executors.newSingleThreadExecutor()
    }
}
