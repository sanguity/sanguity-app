package com.sanguity.app

import android.app.Activity
import android.content.ClipData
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
        // As the launcher's own, so that the app's icon finds the same task later
        val on = Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
            .putExtra(PhoneAdding.MARK, PhoneAdding.mark())
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        on.clipData = files.toClip()
        try {
            startActivity(Intent(on).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) // the leave to read them, too
        } catch (e: SecurityException) { // there's none for one of them, and copying it will fail
            startActivity(on)
        }
        finish()
    }

    /** None if anything among them isn't an address: before Android 14 nothing else looks at what a list holds. */
    private fun files(): List<Uri> {
        @Suppress("DEPRECATION") // the newer ways need to be told what it is
        val told = if (intent.action == Intent.ACTION_VIEW) intent.data else intent.extras?.get(Intent.EXTRA_STREAM)
        val all = (told as? List<*> ?: listOf(told)).take(PhoneAdding.MOST_FILES + 1) // one too many is enough to say so
        return all.filterIsInstance<Uri>().takeIf { it.size == all.size }.orEmpty()
    }
}

private fun List<Uri>.toClip(): ClipData? {
    val items = map { ClipData.Item(it) }
    return items.firstOrNull()?.let { first ->
        ClipData(null, arrayOf("*/*"), first).also { clip -> items.drop(1).forEach(clip::addItem) }
    }
}

fun ClipData.uris(): List<Uri> = (0 until itemCount).mapNotNull { getItemAt(it).uri }
