package com.sanguity.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Where the frame is in a photo, however the camera was held: what of PagePhoto.kt needs no phone. */
class InPhotoTest {
    private fun same(it: InPhoto, vararg want: Double) =
        listOf(it.left, it.top, it.right, it.bottom).forEachIndexed { at, one -> assertEquals("$it", want[at], one, 1e-9) }

    @Test
    fun `a part at the top left, as it is seen, is where the sensor has it`() {
        val seen = InPhoto.of(listOf(.1, .2, .5, .4))
        same(seen.asKept(0), .1, .2, .5, .4)
        same(seen.asKept(1), .2, .5, .4, .9) // the sensor's left is seen at the top
        same(seen.asKept(2), .5, .6, .9, .8)
        same(seen.asKept(3), .6, .1, .8, .5)
    }

    @Test
    fun `what lies outside the photo is left out, and what is no part of one is refused`() {
        same(InPhoto.of(listOf(-.1, 0.0, 1.2, 1.0)), .0, .0, 1.0, 1.0)
        for (odd in listOf(listOf(.1, .2, .5), listOf(.5, .2, .1, .4), listOf(Double.NaN, .2, .5, .4))) {
            assertTrue("$odd", runCatching { InPhoto.of(odd) }.isFailure)
        }
    }

    @Test
    fun `a photo is read as small as still gives the longest side`() =
        assertEquals(listOf(1, 1, 1, 2, 4), listOf(2999, 3000, 5999, 6000, 12000).map { InPhoto.step(it, 3000) })
}
