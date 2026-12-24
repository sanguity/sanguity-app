package com.sanguity.app

import android.app.Activity
import android.content.ClipData
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.core.content.IntentCompat

/**
 * What other apps share files to, or open them with. It shows nothing and hands on where the files are to MainActivity,
 * which copies them. Were they sent to that one, Android would make another of it, inside the other app's task, and the
 * app's one engine would be taken from the first.
 */
class SentActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val files = try {
            files().filterNotNull().take(PhoneAdding.MOST_FILES + 1) // one too many is enough to say so
        } catch (e: RuntimeException) { // another app wrote it
            emptyList()
        }
        // As the launcher's own, so that the app's icon finds the same task later
        val on = Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
            .putExtra(PhoneAdding.SENT, true)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        on.clipData = files.toClip()
        try {
            startActivity(Intent(on).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) // the leave to read them, too
        } catch (e: SecurityException) { // there's none for one of them, and copying it will fail
            startActivity(on)
        }
        finish()
    }

    private fun files(): List<Uri?> = when (intent.action) {
        Intent.ACTION_SEND -> listOf(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
        Intent.ACTION_SEND_MULTIPLE ->
            IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
        Intent.ACTION_VIEW -> listOf(intent.data)
        else -> emptyList()
    }
}

private fun List<Uri>.toClip(): ClipData? {
    val items = map { ClipData.Item(it) }
    return items.firstOrNull()?.let { first ->
        ClipData(null, arrayOf("*/*"), first).also { clip -> items.drop(1).forEach(clip::addItem) }
    }
}

fun ClipData.uris(): List<Uri> = (0 until itemCount).mapNotNull { getItemAt(it).uri }
