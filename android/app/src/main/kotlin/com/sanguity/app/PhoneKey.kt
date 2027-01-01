package com.sanguity.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.security.Key
import java.security.KeyStore
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The key to the records, as text. It's in a file, wrapped by another key that never leaves the Android Keystore, so a
 * copy of the file opens nothing. Slow, so never on the main thread, and one call at a time. HospitalKeys keeps its texts the
 * same way, in files of its own and by a [name] of its own in the Keystore; [trial] is a name for a moment.
 */
class PhoneKey(private val file: File, private val name: String, private val trial: String) {
    constructor(context: Context) : this(File(context.noBackupFilesDir, "data-key"), "sanguity-data-key", "sanguity-trial")

    /** The text, or null when the phone holds none that can ever be read again. Throws when it can't tell. */
    fun read(): String? {
        val wrapped = try {
            Files.readAllBytes(file.toPath())
        } catch (e: NoSuchFileException) { // and not File.exists(), which says no to any error
            return null
        }
        return unwrap(wrapped)
    }

    /** Keeps the text in place of the one there. Throws if it can't, and the old one is still there then. */
    fun keep(text: String) {
        read() // one that can't be read now may be fine later, so it isn't written over
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.ENCRYPT_MODE, wrapper() ?: make(name))
        check(cipher.iv.size == IV_BYTES)
        val new = File(file.path + ".new")
        try {
            FileOutputStream(new).use {
                it.write(cipher.iv + cipher.doFinal(text.toByteArray()))
                it.fd.sync()
            }
            check(unwrap(Files.readAllBytes(new.toPath())) == text)
            Os.rename(new.path, file.path)
        } finally {
            new.delete()
        }
        // The rename must outlast a power cut too: records sealed with this key come next. It's done, so no error now
        runCatching {
            val folder = Os.open(file.parent, OsConstants.O_RDONLY, 0)
            try { Os.fsync(folder) } finally { Os.close(folder) }
        }
    }

    private fun unwrap(wrapped: ByteArray): String? {
        if (wrapped.size < IV_BYTES + TAG_BYTES) return null // cut short: it can't pass its check
        repeat(2) { // a failed check means the key is gone for good, so it's not believed the first time
            val cipher = Cipher.getInstance(CIPHER)
            val key = wrapper() ?: return null
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BYTES * 8, wrapped, 0, IV_BYTES))
            try {
                return String(cipher.doFinal(wrapped, IV_BYTES, wrapped.size - IV_BYTES))
            } catch (e: AEADBadTagException) {
            }
        }
        return null
    }

    private fun wrapper() = find(name, trial) as SecretKey?

    companion object {
        const val STORE = "AndroidKeyStore"
        private const val CIPHER = "AES/GCM/NoPadding"
        private const val IV_BYTES = 12
        private const val TAG_BYTES = 16

        /** The Keystore's key of that name, or null when there's none. */
        fun find(name: String, trial: String): Key? {
            val store = KeyStore.getInstance(STORE).apply { load(null) }
            store.getKey(name, null)?.let { return it }
            // Up to Android 11, a Keystore that doesn't answer says "none" too. One that makes a key answers, so ask again
            make(trial)
            store.deleteEntry(trial)
            return store.getKey(name, null)
        }

        private fun make(name: String): SecretKey {
            val spec = KeyGenParameterSpec.Builder(name, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(256)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build()
            return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).apply { init(spec) }.generateKey()
        }
    }
}
