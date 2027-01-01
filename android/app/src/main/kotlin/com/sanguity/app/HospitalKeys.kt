package com.sanguity.app

import android.content.Context
import android.os.Build
import android.security.KeyStoreException
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.File
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.Signature
import java.security.interfaces.RSAPublicKey
import java.security.spec.RSAKeyGenParameterSpec

/**
 * For the connections to hospitals: the keys that sign for them, which the Android Keystore makes and never gives out, and what
 * the app needs to fetch again, as texts kept as PhoneKey keeps the records' key. Android deletes all of it with the app. Slow,
 * so never on the main thread, and one call at a time. An id is a text of plain letters (lib/hospital/phone_side.dart).
 */
class HospitalKeys(context: Context) {
    private val folder = File(context.noBackupFilesDir, "hospital")

    /** A new key. Its public half. Fails if that id has one: a fault halfway would take the old one along. */
    fun make(id: String): Map<String, ByteArray> {
        check(named(id) !in names())
        val spec = KeyGenParameterSpec.Builder(named(id), KeyProperties.PURPOSE_SIGN)
            .setAlgorithmParameterSpec(RSAKeyGenParameterSpec(2048, RSAKeyGenParameterSpec.F4))
            .setDigests(KeyProperties.DIGEST_SHA384)
            .setSignaturePaddings(KeyProperties.SIGNATURE_PADDING_RSA_PKCS1)
            .build()
        val made = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, PhoneKey.STORE)
            .apply { initialize(spec) }
            .generateKeyPair()
        val half = made.public as RSAPublicKey
        return mapOf("modulus" to half.modulus.toByteArray(), "exponent" to half.publicExponent.toByteArray())
    }

    /** By RS384. Throws [NoSuchKey] if there's none, or one that's no good any more. */
    fun sign(id: String, what: ByteArray): ByteArray = orGone(::isGone) {
        val key = PhoneKey.find(named(id), TRIAL) ?: throw NoSuchKey()
        Signature.getInstance("SHA384withRSA").run {
            initSign(key as PrivateKey)
            update(what)
            sign()
        }
    }

    /** Whether the Keystore says by this that the key is gone for good. A phone that's locked says something else. */
    private fun isGone(fault: Throwable) = fault is KeyPermanentlyInvalidatedException ||
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && fault is KeyStoreException &&
        (fault.numericErrorCode == KeyStoreException.ERROR_KEY_DOES_NOT_EXIST ||
            fault.numericErrorCode == KeyStoreException.ERROR_KEY_CORRUPTED)

    /** What deleting says isn't enough: an older Android's can fail without a word. So it's looked at afterwards. */
    fun drop(id: String) {
        val deleted = runCatching { store().deleteEntry(named(id)) }
        if (named(id) in names()) throw deleted.exceptionOrNull() ?: IllegalStateException()
    }

    fun all(): List<String> = names().filter { it.startsWith(KEY) }.map { it.removePrefix(KEY) }

    /** Of all the app's keys. A Keystore that doesn't answer lists none, so one that's just made has to be among them. */
    private fun names(): List<String> {
        PhoneKey.make(TRIAL)
        val store = store()
        val names = store.aliases().toList()
        check(TRIAL in names)
        runCatching { store.deleteEntry(TRIAL) } // one that stays does no harm
        return names
    }

    fun keep(id: String, text: String) {
        Files.createDirectories(folder.toPath())
        place(id).keep(text)
    }

    /** By their ids, without those that can never be read again. */
    fun kept(): Map<String, String> {
        val files = try {
            Files.list(folder.toPath()).use { all -> all.iterator().asSequence().map { it.fileName.toString() }.toList() }
        } catch (e: NoSuchFileException) { // and not File.isDirectory, which says no to any error
            return emptyMap()
        }
        val ids = files.filter { ID.matches(it) } // not a .new one, which a stop can leave
        return ids.mapNotNull { id -> place(id).read()?.let { id to it } }.toMap()
    }

    fun dropKept(id: String) {
        val file = file(id)
        Files.deleteIfExists(file.toPath())
        Files.deleteIfExists(File(file.path + ".new").toPath())
    }

    private fun store() = KeyStore.getInstance(PhoneKey.STORE).apply { load(null) }

    private fun named(id: String) = KEY + checked(id)

    private fun file(id: String) = File(folder, checked(id))

    private fun place(id: String) = PhoneKey(file(id), WRAPPER, TRIAL)

    private fun checked(id: String) = id.also { require(ID.matches(it)) }

    private companion object {
        /** Before the id of each key that signs. The wrapper's own name doesn't begin so. */
        const val KEY = "sanguity-hospital-key-"
        const val WRAPPER = "sanguity-hospital-kept"
        const val TRIAL = "sanguity-hospital-trial"
        val ID = Regex("[A-Za-z0-9_-]{1,140}")
    }
}
