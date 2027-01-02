package com.sanguity.app

import kotlin.system.exitProcess

private class Invalid : Exception()

/** When a key of a hospital counts as gone: what of HospitalKeys.kt needs no phone. scripts/test_kotlin.sh runs it. */
fun main() {
    val locked = IllegalStateException(RuntimeException())
    val round = RuntimeException()
    round.initCause(RuntimeException(round))

    /** What a key's work that fails so comes to. */
    fun cameOf(fault: Exception) = runCatching { orGone<Unit>({ it is Invalid }) { throw fault } }.exceptionOrNull()

    val wrong = mapOf(
        "one that's no good any more is gone" to (cameOf(Invalid()) is NoSuchKey),
        "also where that's a cause of the fault's cause" to (cameOf(Exception(RuntimeException(Invalid()))) is NoSuchKey),
        "one that isn't there is gone" to (cameOf(NoSuchKey()) is NoSuchKey),
        "any other fault stays what it is, as of a locked phone" to (cameOf(locked) === locked),
        "causes that go round in a circle come to an end" to (cameOf(round) === round),
        "without a fault it's what came" to (orGone({ true }) { 7 } == 7),
    ).filterValues { !it }.keys
    wrong.forEach { println("FAIL: $it") }
    if (wrong.isNotEmpty()) exitProcess(1)
    println("All tests of a key that's gone passed!")
}
