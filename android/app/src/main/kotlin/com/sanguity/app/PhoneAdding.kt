package com.sanguity.app

import android.content.Context
import android.content.Intent
import android.content.res.AssetFileDescriptor
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.OsConstants
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts.OpenMultipleDocuments
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlin.concurrent.thread

/**
 * Files to add to the records: the ones picked, and the ones other apps send, which come by way of SentActivity and wait
 * here until lib/phone/phone.dart asks for them. Whatever another app says or does is taken for anything: its names, sizes,
 * addresses, and how long it takes. All of it on the main thread, but for the copying.
 */
class PhoneAdding(private val activity: ComponentActivity) {
    private class Asked(val result: MethodChannel.Result, val copying: Copying) {
        var copies = false // else the picker is up
    }

    /** Uncopied files that belong together. [picked]: here, and not sent by another app. */
    private class Lot(val files: List<Uri>, val picked: Boolean)

    private var asked: Asked? = null // until it's answered
    private val waiting = ArrayDeque<Lot>()
    private var dropped = false // some of what came isn't in it, and that's to be said
    private val sheet = activity.registerForActivityResult(OpenFiles()) { picked(it) }

    /** Tells the Dart side something: "sent" when there's something to ask for, "copying" when files begin to be copied. */
    var tell: (String) -> Unit = {}

    fun pick(most: Long, result: MethodChannel.Result) {
        val mine = ask(most, result) ?: return
        try {
            sheet.launch(arrayOf("*/*"))
        } catch (e: RuntimeException) { // a phone without the sheet
            answer(mine) { it.error("failed", null, null) }
        }
    }

    /** Copies the ones that wait longest. Whatever comes of it, they're not sent another time. */
    fun takeSent(most: Long, result: MethodChannel.Result) {
        if (asked == null && waiting.isEmpty() && !dropped) return result.success(null)
        val mine = ask(most, result) ?: return
        val lot = waiting.removeFirstOrNull()
        if (lot != null) return copy(mine, lot)
        dropped = false
        answer(mine) { it.error("dropped", null, null) }
    }

    /**
     * The files that go with [intent], if it's one of SentActivity's: any app can start MainActivity, and with any intent.
     * Android can bring one again, as when the app is opened from the app switcher, but its mark is good for once.
     */
    fun sent(intent: Intent) {
        val mark = try {
            intent.getStringExtra(MARK)
        } catch (e: RuntimeException) { // another app wrote it
            null
        }
        handed.remove(mark)?.let { wait(Lot(it, picked = false)) }
    }

    private fun wait(lot: Lot) {
        if (waiting.size < MOST_LOTS) {
            waiting += lot
        } else {
            dropped = true
            giveBack(lot)
        }
        tell("sent")
    }

    /** The leave to read what was sent, but for what was sent again and still waits. */
    private fun giveBack(lot: Lot) {
        if (lot.picked) return // that one goes with the screen
        val wanted = (waiting.map { it.files } + handed.values).flatten().toSet()
        for (file in lot.files.toSet() - wanted) {
            try {
                activity.revokeUriPermission(activity.packageName, file, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (e: RuntimeException) { // there was none
            }
        }
    }

    /** For when Android ends the app and opens it again as it was. Its leave to read the files lasts at least as long. */
    fun save(state: Bundle) {
        var room = 100_000 // letters: Android ends an app that keeps too much
        var fits = true
        for ((i, lot) in waiting.withIndex()) {
            val texts = lot.files.mapTo(ArrayList()) { it.toString() }
            room -= texts.sumOf { it.length }
            fits = room >= 0
            if (!fits) break
            state.putStringArrayList("$WAITING-$i", texts)
            state.putBoolean("$WAITING-$i-picked", lot.picked)
        }
        state.putBoolean("$WAITING-dropped", dropped || !fits)
    }

    fun restore(state: Bundle) {
        dropped = state.getBoolean("$WAITING-dropped")
        for (i in 0 until MOST_LOTS) {
            val texts = state.getStringArrayList("$WAITING-$i") ?: return
            waiting += Lot(texts.map(Uri::parse), state.getBoolean("$WAITING-$i-picked"))
        }
    }

    fun stopCopying(result: MethodChannel.Result) {
        val mine = asked
        if (mine != null && mine.copies && mine.copying.stop()) answer(mine) { it.error("stopped", null, null) }
        result.success(null)
    }

    /** The screen is gone, and whoever asked with it. */
    fun stop() {
        asked?.copying?.stop()
        asked = null
        tell = {}
    }

    private fun ask(most: Long, result: MethodChannel.Result): Asked? {
        if (asked != null) {
            result.error("busy", null, null)
            return null
        }
        return Asked(result, Copying(File(activity.filesDir, "sanguity/tmp"), most)).also { asked = it }
    }

    private fun answer(mine: Asked, how: (MethodChannel.Result) -> Unit) {
        if (asked !== mine) return // it was stopped
        asked = null
        how(mine.result)
        if (waiting.isNotEmpty() || dropped) tell("sent") // it may have been told that this one was busy
    }

    private fun picked(files: List<Uri>) {
        val mine = asked?.takeIf { !it.copies }
        val lot = Lot(files, picked = true)
        when {
            // Android ended the app behind the sheet, so nobody waits for them any more: they wait
            mine == null -> if (files.isNotEmpty()) wait(lot)
            files.isEmpty() -> answer(mine) { it.success(null) }
            else -> copy(mine, lot)
        }
    }

    private fun copy(mine: Asked, lot: Lot) {
        val files = lot.files
        if (files.isEmpty()) return answer(mine) { it.error("none", null, null) }
        if (files.size > MOST_FILES) {
            giveBack(lot)
            return answer(mine) { it.error("many", null, null) }
        }
        mine.copies = true
        tell("copying")
        thread {
            val done = runCatching {
                val names = mine.copying.all(files.asSequence().map(::open))
                mapOf("folder" to mine.copying.folder, "names" to names, "picked" to lot.picked)
            }
            activity.runOnUiThread {
                giveBack(lot)
                answer(mine) { result -> done.fold(result::success) { result.error(why(it), null, null) } }
            }
        }
    }

    private fun why(error: Throwable) = when {
        error is TooBig -> "big"
        generateSequence(error) { it.cause }.take(10).any { it is ErrnoException && it.errno == OsConstants.ENOSPC } ->
            "room"
        else -> "failed"
    }

    private fun open(file: Uri): Handed {
        if (!isAnothers(file)) throw IOException()
        val (name, size) = told(file)
        val opened = activity.contentResolver.openAssetFileDescriptor(file, "r") ?: throw IOException()
        val part = opened.declaredLength.takeIf { it != AssetFileDescriptor.UNKNOWN_LENGTH } ?: -1
        val pipe = opened.parcelFileDescriptor
        return Handed(name, maxOf(size, part), opened.createInputStream()) {
            if (pipe.canDetectErrors()) pipe.checkError()
        }
    }

    /** Not a file: address, nor one of a part of this app: they could name its own files. */
    private fun isAnothers(file: Uri): Boolean {
        val place = file.authority?.substringAfterLast('@') // before it can be the number of one of the phone's users
        if (file.scheme != "content" || place.isNullOrEmpty()) return false
        return activity.packageManager.resolveContentProvider(place, 0)?.packageName != activity.packageName
    }

    /** The name and the size it says it has, or null and -1. */
    private fun told(file: Uri): Pair<String?, Long> = try {
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        activity.contentResolver.query(file, columns, null, null, null)?.use {
            if (!it.moveToFirst()) return@use null
            val name = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            val size = it.getColumnIndex(OpenableColumns.SIZE)
            Pair(
                if (name < 0) null else it.getString(name)?.take(1000), // of which phone.dart makes a name
                if (size < 0 || it.isNull(size)) -1 else it.getLong(size),
            )
        }
    } catch (e: Exception) {
        null
    } ?: Pair(null, -1)

    /** Not a note or the like that lives in a cloud and is no file. */
    private class OpenFiles : OpenMultipleDocuments() {
        override fun createIntent(context: Context, input: Array<String>) =
            super.createIntent(context, input).addCategory(Intent.CATEGORY_OPENABLE)
    }

    companion object {
        /** Where SentActivity's intent has its mark, each time another. */
        const val MARK = "com.sanguity.app.sent"
        private val handed = mutableMapOf<String?, List<Uri>>() // by their mark, until MainActivity has its intent

        /** Leaves [files] here for MainActivity, and says what to mark the intent for it with. */
        fun hand(files: List<Uri>) = UUID.randomUUID().toString().also { handed[it] = files }

        /** At once. */
        const val MOST_FILES = 500

        /** How often something may be sent before any of it is taken. */
        private const val MOST_LOTS = 20
        private const val WAITING = "adding"
    }
}
