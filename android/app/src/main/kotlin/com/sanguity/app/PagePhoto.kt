package com.sanguity.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Matrix
import android.graphics.Rect
import android.media.ExifInterface
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import kotlin.math.max
import kotlin.math.roundToInt

/** There's too little room for another page. */
class NoRoom : IOException()

/**
 * Makes a page of a photo the app's own camera just took: the part that was in the frame, upright, and no larger than a page has
 * to be. Never of a picture from anywhere else: those are only decoded behind the wall (Reader.kt).
 */
object PagePhoto {
    private const val ENOUGH = 20L shl 20 // for one more, and what the phone itself needs meanwhile

    /** Whether there's enough of it in this [folder]. */
    fun hasRoom(folder: File?) = (folder?.usableSpace ?: 0) >= ENOUGH

    /** [to] is there whole or not at all, and the [photo] is gone whatever comes of it. */
    fun cut(photo: File, to: File, part: InPhoto, side: Int, quality: Int) {
        val half = File(to.path + ".part")
        try {
            val page = page(photo, part, side)
            try {
                val whole = FileOutputStream(half).use { page.compress(Bitmap.CompressFormat.JPEG, quality, it).also { _ -> it.fd.sync() } }
                if (!whole || !half.renameTo(to)) throw IOException()
            } finally {
                page.recycle()
            }
        } catch (e: IOException) {
            throw if (hasRoom(to.parentFile)) e else NoRoom()
        } finally {
            half.delete()
            photo.delete()
        }
    }

    private fun page(photo: File, part: InPhoto, side: Int): Bitmap {
        val turns = when (ExifInterface(photo.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 0)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 1
            ExifInterface.ORIENTATION_ROTATE_180 -> 2
            ExifInterface.ORIENTATION_ROTATE_270 -> 3
            else -> 0
        }
        @Suppress("DEPRECATION") // the one without the flag is Android 12's
        val decoder = BitmapRegionDecoder.newInstance(photo.path, false) ?: throw IOException()
        val kept = try {
            val at = part.asKept(turns)
            fun Double.of(size: Int) = (this * size).roundToInt()
            val area = Rect(
                at.left.of(decoder.width), at.top.of(decoder.height), at.right.of(decoder.width), at.bottom.of(decoder.height),
            )
            val step = InPhoto.step(max(area.width(), area.height()), side)
            fun read(step: Int) =
                decoder.decodeRegion(area, BitmapFactory.Options().apply { inSampleSize = step }) ?: throw IOException()
            try {
                read(step)
            } catch (e: OutOfMemoryError) {
                read(step * 2) // less sharp, and better than none
            }
        } finally {
            decoder.recycle()
        }
        val smaller = minOf(1f, side.toFloat() / max(kept.width, kept.height))
        val upright = Matrix().apply {
            postScale(smaller, smaller)
            postRotate(turns * 90f)
        }
        return Bitmap.createBitmap(kept, 0, 0, kept.width, kept.height, upright, true).also { if (it != kept) kept.recycle() }
    }
}
