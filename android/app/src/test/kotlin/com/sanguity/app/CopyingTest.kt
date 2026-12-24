package com.sanguity.app

import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.PipedInputStream
import java.io.PipedOutputStream
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlin.system.exitProcess

/** scripts/test_kotlin.sh runs it, without a phone. */
fun main() {
    fun handed(bytes: ByteArray, size: Long = -1, name: String? = "a", whole: () -> Unit = {}) =
        Handed(name, size, bytes.inputStream(), whole)

    /** Gives for ever, and counts what was taken. */
    class Endless : InputStream() {
        var given = 0L
        override fun read() = 0.also { given++ }
        override fun read(some: ByteArray, from: Int, size: Int) = size.also { given += it }
    }

    test("all of them, in their order, and their names as they were told") { tmp ->
        val it = Copying(tmp, 100)
        same(it.all(sequenceOf(handed(ByteArray(3) { 1 }, 3, "../x"), handed(byteArrayOf(2), name = null))), listOf("../x", null))
        check(Regex("adding-[0-9a-f-]{36}").matches(it.folder)) { it.folder } // phone.dart takes no other
        same(left(tmp), listOf("${it.folder}/0", "${it.folder}/1"))
        same(File(tmp, "${it.folder}/0").readBytes().toList(), listOf<Byte>(1, 1, 1))
        same(File(tmp, "${it.folder}/1").readBytes().toList(), listOf<Byte>(2))
    }
    test("as much as may be, together, and not a byte more") { tmp ->
        fails<TooBig> { Copying(tmp, 9).all(sequenceOf(handed(ByteArray(6)), handed(ByteArray(4)))) }
        same(left(tmp), listOf<String>())
        Copying(tmp, 10).all(sequenceOf(handed(ByteArray(6)), handed(ByteArray(4))))
        same(left(tmp).size, 2)
    }
    test("one that says it's too big isn't read at all") { tmp ->
        val endless = Endless()
        fails<TooBig> { Copying(tmp, 1000).all(sequenceOf(Handed("a", 1001, endless) {})) }
        same(endless.given, 0L)
        same(left(tmp), listOf<String>())
    }
    test("one that has no end, or lies about its size, is stopped at the limit") { tmp ->
        for (size in listOf(-1L, 0L, 5L)) {
            val endless = Endless()
            fails<TooBig> { Copying(tmp, 1_000_000).all(sequenceOf(Handed("a", size, endless) {})) }
            check(endless.given < 1_200_000) { "it read ${endless.given}" }
            same(left(tmp), listOf<String>())
        }
    }
    test("one that's cut off isn't taken for a whole one, nor are the others kept") { tmp ->
        fails<IOException> { Copying(tmp, 100).all(sequenceOf(handed(ByteArray(3)), handed(ByteArray(3), size = 4))) }
        fails<IOException> { Copying(tmp, 100).all(sequenceOf(handed(ByteArray(3)) { throw IOException() })) }
        same(left(tmp), listOf<String>())
    }
    test("one that can't be opened: the ones before it go too") { tmp ->
        fails<SecurityException> {
            Copying(tmp, 100).all(sequence { yield(handed(ByteArray(3))); throw SecurityException() })
        }
        same(left(tmp), listOf<String>())
    }
    test("stopped, while the other app says nothing: nothing is kept, whatever it says later") { tmp ->
        val theirs = PipedOutputStream()
        val ours = PipedInputStream(theirs)
        val copying = Copying(tmp, 100)
        val ended = CountDownLatch(1)
        thread {
            runCatching { copying.all(sequenceOf(Handed("a", -1, ours) {})) }
            ended.countDown()
        }
        theirs.write(1)
        theirs.flush()
        while (left(tmp).isEmpty()) Thread.sleep(5)
        check(!ended.await(200, TimeUnit.MILLISECONDS)) { "it didn't wait for more" }
        check(copying.stop())
        theirs.write(2)
        theirs.close()
        check(ended.await(5, TimeUnit.SECONDS)) { "it goes on" }
        same(left(tmp), listOf<String>())
    }
    test("stopped too late: they're there, and it says so") { tmp ->
        val copying = Copying(tmp, 100)
        copying.all(sequenceOf(handed(ByteArray(3))))
        check(!copying.stop())
        same(left(tmp), listOf("${copying.folder}/0"))
    }
    test("stopped, and let go only once another lot is there: that one stays, and alone") { tmp ->
        val held = CountDownLatch(1)
        val waits = CountDownLatch(1)
        val first = Copying(tmp, 100)
        val ended = thread {
            runCatching { first.all(sequenceOf(handed(ByteArray(3)) { waits.countDown(); held.await() })) }
        }
        waits.await()
        check(first.stop())
        val second = Copying(tmp, 100)
        second.all(sequenceOf(handed(byteArrayOf(7))))
        held.countDown()
        ended.join(5000)
        same(left(tmp), listOf("${second.folder}/0"))
        same(File(tmp, "${second.folder}/0").readBytes().toList(), listOf<Byte>(7))
    }
    if (failed > 0) exitProcess(1)
    println("All tests passed!")
}

private var failed = 0

private fun test(what: String, body: (File) -> Unit) {
    val folder = Files.createTempDirectory("copying").toFile()
    try {
        body(File(folder, "sanguity/tmp")) // not there yet, as at the app's first start
        println("ok: $what")
    } catch (e: Exception) {
        failed++
        println("FAIL: $what: $e")
    } finally {
        folder.deleteRecursively()
    }
}

private fun left(tmp: File) =
    tmp.walkTopDown().filter { it.isFile }.map { it.relativeTo(tmp).path }.sorted().toList()

private fun same(it: Any?, want: Any?) = check(it == want) { "It's $it, not $want" }

private inline fun <reified T : Exception> fails(body: () -> Unit) {
    val came = runCatching(body).exceptionOrNull()
    check(came is T) { "It came to $came" }
}
