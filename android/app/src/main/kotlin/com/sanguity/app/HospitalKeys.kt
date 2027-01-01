package com.sanguity.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.File
import java.nio.file.Files
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.Signature
import java.security.interfaces.RSAPublicKey
import java.security.spec.RSAKeyGenParameterSpec

/** There's no key by that name, for sure. */
class NoSuchKey : Exception()

/**
 * For the connections to hospitals: the keys that sign for them, which the Android Keystore makes and never gives out, and what
 * the app needs to fetch again, as texts kept as PhoneKey keeps the records' key. Android deletes all of it with the app. Slow,
 * so never on the main thread, and one call at a time. An id is a text of plain letters (lib/hospital/phone_side.dart).
 */
class HospitalKeys(context: Context) {
    private val folder = File(context.noBackupFilesDir, "hospital")

    /** A new key in place of an old one. Its public half. */
    fun make(id: String): Map<String, ByteArray> {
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

    /** By RS384. Throws [NoSuchKey] if there's none. */
    fun sign(id: String, what: ByteArray): ByteArray {
        val key = PhoneKey.find(named(id), TRIAL) ?: throw NoSuchKey()
        return Signature.getInstance("SHA384withRSA").run {
            initSign(key as PrivateKey)
            update(what)
            sign()
        }
    }

    fun drop(id: String) {
        val store = store()
        if (store.containsAlias(named(id))) store.deleteEntry(named(id))
    }

    fun all(): List<String> = store().aliases().toList().filter { it.startsWith(KEY) }.map { it.removePrefix(KEY) }

    fun keep(id: String, text: String) {
        check(folder.isDirectory || folder.mkdirs() || folder.isDirectory)
        place(id).keep(text)
    }

    /** By their ids, without those that can never be read again. */
    fun kept(): Map<String, String> {
        if (!folder.isDirectory) return emptyMap()
        val ids = checkNotNull(folder.list()).filter(ID::matches) // not a .new one, which a stop can leave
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
