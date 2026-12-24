package com.sanguity.app

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** Also the phone's side of lib/phone/phone.dart. An error is answered without its words: they may hold a path. */
class MainActivity : FlutterFragmentActivity() { // a fragment's: the phone's own lock needs one to show itself in
    private val files = PhoneFiles(this) // now: Android takes no new sheets once the activity has started
    private val adding = PhoneAdding(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // No picture of the records in the app switcher. Before Android 13 only FLAG_SECURE does it, and it stops
        // screenshots too
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        } else {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        // One that's opened as it was had its intent already
        if (savedInstanceState == null) adding.sent(intent) else adding.restore(savedInstanceState)
    }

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
