package com.sanguity.app

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.UUID

/** At once. */
const val MOST_FILES = 500

/** They're more bytes than may be added at once. */
class TooBig : IOException()

/** They're more than [MOST_FILES]. */
class TooMany : IOException()

/**
 * What [open] gives, for an address by its [scheme] and [authority], if it's another app's. Not a file: one, nor one of a part
 * of this app, [mine]: they could name its own files. [ownerOf] says whose part it is.
 */
fun <T> anothers(scheme: String?, authority: String?, mine: String, ownerOf: (String) -> String?, open: () -> T): T {
    val part = authority?.substringAfterLast('@') // before it can be the number of one of the phone's users
    if (scheme != "content" || part.isNullOrEmpty() || ownerOf(part) == mine) throw IOException()
    return open()
}

/** Where an address points, by its [authority] and the parts of its [path]. */
class Place(authority: String?, private val path: List<String>) {
    private val part = authority?.substringAfterLast('@')

    /** Whether the leave to read [other] goes too when this one's is given back: Android goes by how the path starts. */
    fun takesAlong(other: Place) =
        part == other.part && path.size <= other.path.size && path.indices.all { path[it] == other.path[it] }
}

/**
 * A file as another app hands it over. Its [name] and its [size], -1 where none is told, are what that app says, and may
 * be anything. [whole] throws once the [bytes] are read, if the app says that it broke off.
 */
class Handed(val name: String?, val size: Long, val bytes: InputStream, val whole: () -> Unit)

/**
 * Copies one lot of files to add to 0, 1, … in a new [folder] in [tmp]: all of them, whole and with at most [most] bytes
 * together, or none. Until then the folder has another name, and lib/adding.dart deletes it if the app ends meanwhile. Nothing
 * of Android's is in this file, so that scripts/test_kotlin.sh can try it.
 */
class Copying(private val tmp: File, private val most: Long) {
    /** Its name. */
    val folder = "adding-" + UUID.randomUUID()
    private val part = File(tmp, "$folder.part")
    @Volatile private var stopped = false
    private var placed = false

    /** The names, as they were told. Takes as long as the other app wants, so never on the main thread. */
    fun <T> all(files: List<T>, open: (T) -> Handed): List<String?> {
        if (files.size > MOST_FILES) throw TooMany()
        val names = mutableListOf<String?>()
        try {
            part.mkdirs()
            var left = most
            for (file in files.asSequence().map(open)) {
                left -= file.bytes.use { copy(file, File(part, "${names.size}"), left) }
                names += file.name
            }
            place()
            return names
        } finally {
            part.deleteRecursively()
        }
    }

    /** Whether that was in time; else they're in their place. The other app may still hold up [all], but nothing waits for it. */
    @Synchronized
    fun stop(): Boolean {
        stopped = !placed
        return stopped
    }

    @Synchronized
    private fun place() {
        if (stopped || !part.renameTo(File(tmp, folder))) throw IOException()
        placed = true
    }

    private fun copy(file: Handed, to: File, left: Long): Long {
        if (file.size > left) throw TooBig()
        var copied = 0L
        FileOutputStream(to).use {
            val some = ByteArray(1 shl 16)
            while (true) {
                val size = file.bytes.read(some)
                if (stopped) throw IOException()
                if (size < 0) break
                copied += size
                if (copied > left) throw TooBig()
                it.write(some, 0, size)
            }
        }
        file.whole()
        if (copied < file.size) throw IOException() // cut off
        return copied
    }
}
