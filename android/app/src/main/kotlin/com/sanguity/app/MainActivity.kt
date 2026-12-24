package com.sanguity.app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors

/** Also the phone's side of lib/phone/phone.dart. An error is answered without its words: they may hold a path. */
class MainActivity : FlutterFragmentActivity() { // a fragment's: the phone's own lock needs one to show itself in
    private val files = PhoneFiles(this) // now: Android takes no new sheets once the activity has started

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
    }

    override fun onDestroy() {
        files.stop()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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

    /** In the phone's browser. The app can open this one page, and Dart can't name another. */
    private fun openIssues(result: MethodChannel.Result) {
        val page = Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/sanguity/sanguity-app/issues"))
        val opened = runCatching { startActivity(page) }.isSuccess // it throws where there's no browser
        if (opened) result.success(null) else result.error("failed", null, null)
    }

    /**
     * Runs the work off the main thread, and answers on it. An error is logged by its kind and the lines of code it went
     * through, never its words, as lib/log.dart does it.
     */
    private fun aside(result: MethodChannel.Result, work: () -> String?) = keyThread.execute {
        val done = runCatching(work) // the Keystore throws Errors too
        done.onFailure { error ->
            val lines = error.stackTrace.take(8).joinToString(" < ") { "${it.className}.${it.methodName}:${it.lineNumber}" }
            Log.e("sanguity", "Android's side: ${error.javaClass.name}, at $lines")
        }
        runOnUiThread { done.fold(result::success) { result.error("failed", null, null) } }
    }

    private companion object {
        /** One for the whole process: a new screen's work on the key waits for an old one's. */
        val keyThread = Executors.newSingleThreadExecutor()
    }
}
