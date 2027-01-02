package com.sanguity.app

/** There's no key by that name, for sure. */
class NoSuchKey : Exception()

/**
 * What [work] comes to, with [NoSuchKey] in place of a fault that [isGone] says is one for good, of itself or of any of its
 * causes. Any other goes on as it is: it may pass.
 */
inline fun <T> orGone(isGone: (Throwable) -> Boolean, work: () -> T): T = try {
    work()
} catch (e: Exception) {
    throw if (generateSequence<Throwable>(e) { it.cause }.take(10).any { isGone(it) }) NoSuchKey() else e
}
