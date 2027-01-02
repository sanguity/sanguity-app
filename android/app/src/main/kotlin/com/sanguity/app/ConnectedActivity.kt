package com.sanguity.app

import android.app.Activity
import android.net.Uri
import android.os.Bundle

/**
 * Where a hospital's page for signing in leads back to. It shows nothing: it hands the address to the sign-in that's going on,
 * brings the app in front of the browser, and ends. Any app or web page can open it with anything, so without a sign-in, or with
 * another address, it does nothing at all. What the address is worth is for lib/hospital/ to say, by the state in it.
 */
class ConnectedActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val address = intent.dataString
        // The address isn't in the intent to the app: Android keeps that
        if (address != null && isOurs(address) && SigningIn.came(address)) startActivity(toTheApp(this, null))
        finish()
    }

    /** By its letters, read anew: the parts another app says that an address has can differ from them. */
    private fun isOurs(address: String): Boolean {
        if (address.length > MOST_LETTERS) return false
        val at = Uri.parse(address)
        return at.scheme == "https" && at.encodedAuthority == "sanguity.com" && at.encodedPath == "/app/connected"
    }

    private companion object {
        const val MOST_LETTERS = 20_000
    }
}
