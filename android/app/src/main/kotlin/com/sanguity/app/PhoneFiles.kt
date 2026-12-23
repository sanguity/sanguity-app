package com.sanguity.app

import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts.CreateDocument
import androidx.activity.result.contract.ActivityResultContracts.OpenDocument
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import kotlin.concurrent.thread

/**
 * Android's save sheet and its file picker, one at a time. Android may end the app while one is in front; the answer
 * then comes to a new activity, where nobody waits for it.
 */
class PhoneFiles(private val activity: ComponentActivity) {
    private class Asked(val file: File, val result: MethodChannel.Result)

    private var asked: Asked? = null // until it's answered, so the copying is part of it. On the main thread only
    @Volatile private var stopped = false
    private val resolver get() = activity.contentResolver
    private val saveSheet =
        activity.registerForActivityResult(CreateDocument("application/octet-stream")) { placed(it) }
    private val pickSheet = activity.registerForActivityResult(OpenDocument()) { picked(it) }

    fun save(path: String, name: String, result: MethodChannel.Result) =
        ask(File(path), result) { saveSheet.launch(name) }

    fun pick(to: String, result: MethodChannel.Result) =
        ask(File(to), result) { pickSheet.launch(arrayOf("*/*")) }

    /** The screen is gone, and whoever asked with it. A file being saved is finished: better whole than half. */
    fun stop() {
        stopped = true
    }

    private fun ask(file: File, result: MethodChannel.Result, open: () -> Unit) {
        if (asked != null) return result.error("busy", null, null)
        asked = Asked(file, result)
        try {
            open()
        } catch (e: RuntimeException) { // a phone without the sheet
            answer(null)
        }
    }

    /** null: it failed. */
    private fun answer(done: Boolean?) {
        val result = asked?.result ?: return
        asked = null
        if (done != null) result.success(done) else result.error("failed", null, null)
    }

    private fun placed(uri: Uri?) {
        val from = asked?.file
        when {
            uri == null -> answer(false)
            from == null -> thread { if (isDocument(uri)) deleteIfEmpty(uri) }
            else -> copy { write(from, uri) }
        }
    }

    private fun picked(uri: Uri?) {
        val to = asked?.file
        when {
            uri == null -> answer(false)
            to != null -> copy { read(uri, to) }
        }
    }

    private fun copy(work: () -> Unit) {
        thread {
            val done = try {
                work()
                true
            } catch (e: Exception) { // another app is behind the document, so any kind
                null
            }
            activity.runOnUiThread { answer(done) }
        }
    }

    /** Another app can answer in the sheet's place, and a file: address may name one of our own files. */
    private fun isDocument(uri: Uri) = uri.scheme == "content"

    private fun write(from: File, uri: Uri) {
        if (!isDocument(uri)) throw IOException()
        var emptied = false
        try {
            FileInputStream(from).use { source ->
                val document = resolver.openFileDescriptor(uri, "wt") ?: throw IOException()
                emptied = true
                ParcelFileDescriptor.AutoCloseOutputStream(document).use {
                    source.copyTo(it)
                    it.flush()
                    try {
                        Os.fsync(it.fd)
                    } catch (e: ErrnoException) {
                        if (e.errno != OsConstants.EINVAL) throw e // EINVAL: no disk behind it, as with a cloud's
                    }
                }
            }
        } catch (e: Exception) {
            // Not one that was there already, chosen to be replaced, if it's still whole
            if (emptied) delete(uri) else deleteIfEmpty(uri)
            throw e
        }
    }

    private fun read(uri: Uri, to: File) {
        if (!isDocument(uri)) throw IOException()
        // Android may end the app halfway, so an older one may be there still
        activity.cacheDir.listFiles { file -> file.name.startsWith(PART) }?.forEach { it.delete() }
        val part = File.createTempFile(PART, null, activity.cacheDir)
        try {
            (resolver.openInputStream(uri) ?: throw IOException()).use { source ->
                FileOutputStream(part).use {
                    val some = ByteArray(1 shl 16)
                    while (!stopped) {
                        val size = source.read(some)
                        if (size < 0) break
                        it.write(some, 0, size)
                    }
                }
            }
            // A new screen may have put its own there by now
            if (stopped || !part.renameTo(to)) throw IOException()
        } finally {
            part.delete()
        }
    }

    private fun deleteIfEmpty(uri: Uri) {
        val empty = try {
            resolver.openInputStream(uri)?.use { it.read() < 0 } ?: false
        } catch (e: Exception) {
            false
        }
        if (empty) delete(uri)
    }

    private fun delete(uri: Uri) {
        try {
            DocumentsContract.deleteDocument(resolver, uri)
        } catch (e: Exception) { // some places don't let go of a document
        }
    }

    private companion object {
        const val PART = "sanguity-picked"
    }
}
