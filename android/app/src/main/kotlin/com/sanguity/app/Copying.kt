package com.sanguity.app

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.UUID

/** They're more bytes than may be added at once. */
class TooBig : IOException()

/**
 * A file as another app hands it over. Its [name] and its [size], -1 where none is told, are what that app says, and may
 * be anything. [whole] throws once the [bytes] are read, if the app says that it broke off.
 */
class Handed(val name: String?, val size: Long, val bytes: InputStream, val whole: () -> Unit)

/**
 * Copies files to add to adding/0, 1, … in [tmp], in place of what's there: all of them, whole and with at most [most]
 * bytes together, or none. Until then they're in a folder of their own beside it, which lib/adding.dart deletes too if the
 * app ends meanwhile. Nothing of Android's is in here, so that scripts/test_kotlin.sh can try it.
 */
class Copying(private val tmp: File, private val most: Long) {
    private val part = File(tmp, "adding-" + UUID.randomUUID())
    @Volatile private var stopped = false
    private var placed = false

    /** The names, as they were told. Takes as long as the other app wants, so never on the main thread. */
    fun all(files: Sequence<Handed>): List<String?> {
        val names = mutableListOf<String?>()
        val old = File(part.path + "-old")
        try {
            part.mkdirs()
            var left = most
            for (file in files) {
                left -= file.bytes.use { copy(file, File(part, "${names.size}"), left) }
                names += file.name
            }
            place(old)
            return names
        } finally {
            part.deleteRecursively()
            old.deleteRecursively()
        }
    }

    /** Whether that was in time; else they're in their place. The other app may still hold up [all], but nothing waits for it. */
    @Synchronized
    fun stop(): Boolean {
        stopped = !placed
        return stopped
    }

    @Synchronized
    private fun place(old: File) {
        val place = File(tmp, "adding")
        place.renameTo(old) // deleting it can take a while, and a stop would wait for that
        if (stopped || !part.renameTo(place)) throw IOException()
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
