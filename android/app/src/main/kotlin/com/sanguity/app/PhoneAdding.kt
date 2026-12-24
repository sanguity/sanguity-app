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
        var lot: Lot? = null // what's being copied, else the picker is up
    }

    /**
     * Uncopied files that belong together. [leaves]: those the app got its own leave to read, to be given back. [picked]: here,
     * and not sent by another app; that leave goes with the screen.
     */
    class Lot(val files: List<Uri>, val leaves: List<Uri> = listOf(), val picked: Boolean = false)

    private var asked: Asked? = null // until it's answered
    private val waiting = ArrayDeque<Lot>()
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
        handed.remove(intent.getStringExtra(MARK))?.let(::wait)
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

    /** The leave to read what was sent, but for what something that still waits, or is being copied, needs. */
    private fun giveBack(lot: Lot) {
        if (lot.leaves.isEmpty()) return
        val wanted = (waiting + handed.values + asked?.lot).filterNotNull().flatMap { it.files }.map { it.place() }
        for (file in lot.leaves.toSet()) {
            val place = file.place()
            if (wanted.any(place::takesAlong)) continue
            try {
                activity.revokeUriPermission(activity.packageName, file, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (e: RuntimeException) { // there was none
            }
        }
    }

    private fun Uri.place() = Place(authority, pathSegments)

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
            val leaves = lot.leaves.toSet()
            state.putBooleanArray("$WAITING-$i-leaves", BooleanArray(lot.files.size) { lot.files[it] in leaves })
            state.putBoolean("$WAITING-$i-picked", lot.picked)
        }
        state.putBoolean("$WAITING-dropped", dropped || !fits)
    }

    fun restore(state: Bundle) {
        dropped = dropped || state.getBoolean("$WAITING-dropped")
        for (i in 0 until MOST_LOTS) {
            val files = state.getStringArrayList("$WAITING-$i")?.map(Uri::parse) ?: return
            val has = state.getBooleanArray("$WAITING-$i-leaves")
            val leaves = files.filterIndexed { n, _ -> has?.getOrNull(n) == true }
            waiting += Lot(files, leaves, state.getBoolean("$WAITING-$i-picked"))
        }
    }

    fun stopCopying(result: MethodChannel.Result) {
        val mine = asked
        if (mine?.lot != null && mine.copying.stop()) answer(mine) { it.error("stopped", null, null) }
        result.success(null)
    }

    /** The screen is gone, and whoever asked with it. [forGood]: Android doesn't open it again as it was. */
    fun stop(forGood: Boolean) {
        asked?.copying?.stop()
        asked = null
        tell = {}
        if (!forGood) return
        if (waiting.isNotEmpty()) dropped = true // Back at the lock, say: the next opening says so
        val lots = waiting.toList()
        waiting.clear()
        lots.forEach(::giveBack)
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
        val mine = asked?.takeIf { it.lot == null }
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
        mine.lot = lot
        tell("copying")
        thread {
            val done = runCatching {
                val names = mine.copying.all(files, ::open)
                mapOf("folder" to mine.copying.folder, "names" to names, "picked" to lot.picked)
            }
            activity.runOnUiThread {
                mine.lot = null
                giveBack(lot)
                answer(mine) { result -> done.fold(result::success) { result.error(why(it), null, null) } }
            }
        }
    }

    private fun why(error: Throwable) = when {
        error is TooBig -> "big"
        error is TooMany -> "many"
        generateSequence(error) { it.cause }.take(10).any { it is ErrnoException && it.errno == OsConstants.ENOSPC } ->
            "room"
        else -> "failed"
    }

    private fun open(file: Uri) = anothers(file.scheme, file.authority, activity.packageName, ::ownerOf) {
        val (name, size) = told(file)
        val opened = activity.contentResolver.openAssetFileDescriptor(file, "r") ?: throw IOException()
        val part = opened.declaredLength.takeIf { it != AssetFileDescriptor.UNKNOWN_LENGTH } ?: -1
        val pipe = opened.parcelFileDescriptor
        Handed(name, maxOf(size, part), opened.createInputStream()) {
            if (pipe.canDetectErrors()) pipe.checkError()
        }
    }

    private fun ownerOf(authority: String) = activity.packageManager.resolveContentProvider(authority, 0)?.packageName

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
        /** Where an intent of the app's own for MainActivity has its mark, each time another. */
        const val MARK = "com.sanguity.app.sent"
        private val handed = mutableMapOf<String?, Lot?>() // by their mark, until MainActivity has its intent

        /** Some of what came isn't kept, and that's to be said: by the next screen, if this one is gone. */
        private var dropped = false

        /** Leaves [lot] here for MainActivity, if there is one, and says what to mark the intent for it with. */
        fun hand(lot: Lot?) = UUID.randomUUID().toString().also { handed[it] = lot }

        /** Whether it's the app itself that starts MainActivity with [mark], which wasn't looked at by [sent] yet. */
        fun isOurs(mark: String?) = mark in handed

        /** How often something may be sent before any of it is taken. */
        private const val MOST_LOTS = 20
        private const val WAITING = "adding"
    }
}
