package com.sanguity.app

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * What other apps share files to, or open them with. It shows nothing and hands on where the files are to MainActivity,
 * which copies them. Were they sent to that one, Android would make another of it, inside the other app's task, and the
 * app's one engine would be taken from the first.
 */
class SentActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val files = try {
            files()
        } catch (e: RuntimeException) { // another app wrote it
            emptyList()
        }
        val leaves = files.filter {
            try {
                // This screen's leave to read it ends with this screen. The app's own lasts until PhoneAdding gives it back
                grantUriPermission(packageName, it, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                true
            } catch (e: RuntimeException) { // there's none, and copying it may fail
                false
            }
        }
        startActivity(toTheApp(this, PhoneAdding.Lot(files, leaves)))
        finish()
    }

    /** None if anything among them isn't an address: before Android 14 nothing else looks at what a list holds. */
    private fun files(): List<Uri> {
        @Suppress("DEPRECATION") // the newer ways need to be told what it is
        val told = if (intent.action == Intent.ACTION_VIEW) intent.data else intent.extras?.get(Intent.EXTRA_STREAM)
        val all = (told as? List<*> ?: listOf(told)).take(MOST_FILES + 1) // one too many is enough to say so
        return all.filterIsInstance<Uri>().takeIf { it.size == all.size }.orEmpty()
    }
}

/**
 * Brings MainActivity to the front, with all that's over it in its task gone, and hands it [lot] if there is one. As the
 * launcher's own, so that the app's icon finds the same task later. The files aren't in it: Android keeps it, and the app
 * switcher couldn't open the app with it once the leave to read them is over.
 */
internal fun toTheApp(from: Activity, lot: PhoneAdding.Lot?): Intent =
    Intent.makeMainActivity(ComponentName(from, MainActivity::class.java))
        .putExtra(PhoneAdding.MARK, PhoneAdding.hand(lot))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
