package com.sanguity.app

import android.annotation.SuppressLint
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors

/** Also the phone's side of lib/phone/phone.dart. An error is answered without its words: they may hold a path. */
class MainActivity : FlutterFragmentActivity() { // a fragment's: the phone's own lock needs one to show itself in
    private val files = PhoneFiles(this) // now: Android takes no new sheets once the activity has started
    private val adding = PhoneAdding(this)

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
        if (!isTheOne()) {
            // Flutter's part goes before it's shown, or its Dart side would begin, as another run of the app
            supportFragmentManager.executePendingTransactions()
            supportFragmentManager.beginTransaction()
                .apply { supportFragmentManager.fragments.forEach(::remove) }.commitNow()
            return finish()
        }
        one = this
        // One that's opened as it was had its intent already
        if (savedInstanceState == null) adding.sent(intent) else adding.restore(savedInstanceState)
    }

    /**
     * Another app can have Android make a second screen, in a task of its own or inside that app's, where that app could put
     * its own over it. The app has one engine and one lock, so there's one screen: the first is shown then, or a new one in
     * a task of the app's own. This one never begins.
     */
    private fun isTheOne(): Boolean {
        val first = one?.takeIf { !it.isFinishing && !it.isDestroyed }
        when {
            first != null -> (getSystemService(ACTIVITY_SERVICE) as ActivityManager).appTasks
                .firstOrNull { it.idNow() == first.taskId }?.moveToFront()
            isTaskRoot -> return true
            else -> {
                finish() // first: Android would only hand the intent to this one, the front one of its kind
                startActivity(
                    Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
            }
        }
        return false
    }

    @Suppress("DEPRECATION") // taskId is Android 10's
    private fun ActivityManager.AppTask.idNow() = runCatching { taskInfo.id }.getOrNull() // it may be gone by now

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        adding.sent(intent)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        adding.save(outState)
    }

    override fun onDestroy() {
        files.stop()
        adding.stop()
        if (one === this) one = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
                "pickToAdd" -> adding.pick(call.argument<Number>("most")!!.toLong(), result)
                "takeSent" -> adding.takeSent(call.argument<Number>("most")!!.toLong(), result)
                "stopCopying" -> adding.stopCopying(result)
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

        /** The app's screen. */
        @SuppressLint("StaticFieldLeak") // it's let go as it's destroyed
        var one: MainActivity? = null
    }
}
