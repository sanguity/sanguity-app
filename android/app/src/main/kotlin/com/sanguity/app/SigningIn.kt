package com.sanguity.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** The phone's side of lib/hospital/phone_side.dart. */
class HospitalCalls(private val activity: MainActivity, channel: MethodChannel) {
    private val keys = HospitalKeys(activity.applicationContext)
    val signingIn = SigningIn(activity)

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "makeKey" -> aside(call, result) { keys.make(it) }
                "sign" -> {
                    val what = call.argument<ByteArray>("what")!!
                    aside(call, result) { keys.sign(it, what) }
                }
                "dropKey" -> aside(call, result) { keys.drop(it); null }
                "keys" -> activity.aside(result, thread) { keys.all() }
                "keep" -> {
                    val text = call.argument<String>("text")!!
                    aside(call, result) { keys.keep(it, text); null }
                }
                "kept" -> activity.aside(result, thread) { keys.kept() }
                "dropKept" -> aside(call, result) { keys.dropKept(it); null }
                "signIn" -> signingIn.open(call.argument("page")!!, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun aside(call: MethodCall, result: MethodChannel.Result, work: (String) -> Any?) {
        val id = call.argument<String>("id")!!
        activity.aside(result, thread) { work(id) }
    }

    private companion object {
        /** Not the one of the records' key: making one of these can take long, and the records mustn't wait for it. */
        val thread = Executors.newSingleThreadExecutor()
    }
}

/**
 * A hospital's page for signing in, in the phone's browser over the app. It comes back by way of [ConnectedActivity], or the
 * person closes it. All on the main thread. Nothing of it outlives the screen, as what it was begun with doesn't either.
 */
class SigningIn(private val activity: Activity) {
    private var waits: MethodChannel.Result? = null
    private val main = Handler(Looper.getMainLooper())
    private val closed = Runnable { answer(null) }

    /** One that's still open is told that it's closed. */
    fun open(page: String, result: MethodChannel.Result) {
        answer(null)
        val at = Uri.parse(page)
        // For a result, which nobody waits for: only so does the browser learn which app opened the page. Chrome then hands that app its
        // address however the page led there, and else only soon after a tap. It throws without a browser
        val opened = at.scheme == "https" && runCatching { activity.startActivityForResult(inBrowser(at), NO_RESULT) }.isSuccess
        if (!opened) return result.error("failed", null, null)
        waits = result
        going = this
    }

    /** The app is in front: the page was closed, unless it's on its way back just now, or only the browser's start shows through. */
    fun inFront() {
        main.removeCallbacks(closed)
        if (waits != null) main.postDelayed(closed, 1000)
    }

    fun behind() = main.removeCallbacks(closed)

    /** The screen is gone, and with it whoever asked. */
    fun stop() {
        waits = null
        answer(null)
    }

    private fun answer(address: String?) {
        main.removeCallbacks(closed)
        if (going === this) going = null
        val to = waits
        waits = null
        to?.success(address)
    }

    /**
     * In a Custom Tab, which a browser makes of an intent with a session's place in it, and else in the browser itself. Where the
     * browser knows how, the tab has cookies of its own, gone with it: nobody is signed in there from before, and nobody stays
     * signed in on the hospital's site afterwards. Any other takes no notice, and has them stay as on its other pages. The
     * selector has Android look for what opens any page, as for a browser: else it could be a hospital's own app, which takes
     * its pages and never comes back here.
     */
    private fun inBrowser(page: Uri) = Intent(Intent.ACTION_VIEW, page).apply {
        putExtras(Bundle().apply { putBinder("android.support.customtabs.extra.SESSION", null) })
        putExtra("androidx.browser.customtabs.extra.ENABLE_EPHEMERAL_BROWSING", true)
        selector = Intent(Intent.ACTION_VIEW, Uri.fromParts("http", "", null)).addCategory(Intent.CATEGORY_BROWSABLE)
    }

    companion object {
        private var going: SigningIn? = null
        private const val NO_RESULT = 7301

        /** Hands the address to the sign-in that's going on. False if there's none: it's nobody's then. */
        fun came(address: String): Boolean {
            val one = going ?: return false
            one.answer(address)
            return true
        }
    }
}
