package com.sanguity.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.os.Process
import android.util.Log
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * A person's pictures and PDFs, opened by Android's own decoders: only ever in the walled-off reader (Reader.kt), whose Python
 * asks for it through cpp/reader.c (python/phone_host/eyes.py). Whatever is thrown here says there that it can't be read.
 */
object Pictures {
    private const val MOST = 60_000_000L // pixels, as in eyes.py. A picture of more isn't decoded
    private const val MOST_WHOLE = 50_000_000L // of a kind that may be held whole, at 4 bytes each, however small it's wanted
    private const val ENOUGH = 15_000_000L // to read words in, as in cpp/words.c: a quarter of the most
    private const val SIDE = 4096 // the longest side of a page's picture, as in eyes.py
    private const val ROWS = 64

    private var context: Context? = null

    /** By ReaderService. */
    fun ready(context: Context) {
        this.context = context
    }

    /** Never in the app's own process. The line is for scripts/test_android_reader.sh, which looks at whose it is. */
    private fun behindTheWall() {
        check(Process.isIsolated())
        Log.i("sanguity", "A picture is opened")
    }

    /** What Tesseract reads English by (scripts/build_tesseract.sh), out of the app's package. */
    @JvmStatic
    fun english(): ByteArray = checkNotNull(context).assets.open("eng.traineddata").use { it.readBytes() }

    /**
     * The picture as it's stored, a byte for each pixel, on white. `size`: the width and height eyes.py found in it, which it must
     * have here too; and then those of what's given back: half as wide or less if it's big.
     */
    @JvmStatic
    fun grey(data: ByteBuffer, size: IntArray): ByteArray {
        behindTheWall()
        val how = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeStream(Bytes(data), null, how)
        require(how.outWidth > 0 && how.outHeight > 0 && how.outWidth.toLong() * how.outHeight <= MOST)
        require(how.outWidth == size[0] && how.outHeight == size[1])
        how.inJustDecodeBounds = false
        how.inSampleSize = 1
        while ((how.outWidth / how.inSampleSize).toLong() * (how.outHeight / how.inSampleSize) > ENOUGH) how.inSampleSize *= 2
        val picture = requireNotNull(BitmapFactory.decodeStream(Bytes(data), null, how))
        val width = picture.width
        val grey = ByteArray(width * picture.height)
        val row = IntArray(width * ROWS)
        for (top in 0 until picture.height step ROWS) {
            val rows = min(ROWS, picture.height - top)
            picture.getPixels(row, 0, width, 0, top, width, rows)
            for (i in 0 until width * rows) {
                val c = row[i]
                val light = (77 * (c shr 16 and 255) + 150 * (c shr 8 and 255) + 29 * (c and 255)) shr 8
                val there = c ushr 24
                grey[top * width + i] = ((light * there + 255 * (255 - there)) / 255).toByte()
            }
        }
        size[0] = width
        size[1] = picture.height
        picture.recycle()
        return grey
    }

    /** The picture as it was taken, as a PNG, no wider than `width`. `wide`, `high`: what eyes.py found in it, or 0 if it didn't look. */
    @JvmStatic
    fun picture(data: ByteBuffer, width: Int, wide: Int, high: Int): ByteArray {
        behindTheWall()
        // One that's cut short or damaged throws, where BitmapFactory would fill it up
        val picture = ImageDecoder.decodeBitmap(ImageDecoder.createSource(data)) { decoder, info, _ ->
            val w = info.size.width
            val h = info.size.height
            // Here a photo taken on its side is upright already
            require(wide == 0 || (w == wide && h == high) || (w == high && h == wide))
            val streams = info.mimeType == "image/jpeg" || info.mimeType == "image/png"
            require(w.toLong() * h <= if (streams) MOST else MOST_WHOLE)
            val scale = min(1f, scale(w, h, width))
            decoder.setTargetSize(scaled(w, scale), scaled(h, scale))
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
        if (!picture.hasAlpha()) return png(picture)
        val sheet = sheet(picture.width, picture.height)
        Canvas(sheet).drawBitmap(picture, 0f, 0f, null)
        picture.recycle()
        return png(sheet)
    }

    /** A page of a PDF, which is all of the open file `fd`, as a PNG. One with a password throws. */
    @JvmStatic
    fun page(fd: Int, page: Int, width: Int): ByteArray = ParcelFileDescriptor.adoptFd(fd).use { file ->
        behindTheWall()
        PdfRenderer(file).use { pdf ->
            require(page < pdf.pageCount)
            pdf.openPage(page).use {
                require(it.width > 0 && it.height > 0)
                val scale = scale(it.width, it.height, width)
                val sheet = sheet(scaled(it.width, scale), scaled(it.height, scale))
                it.render(sheet, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                png(sheet)
            }
        }
    }

    private fun scale(w: Int, h: Int, width: Int) = min(width.toFloat() / w, SIDE.toFloat() / h)

    private fun scaled(side: Int, scale: Float) = max(1, (side * scale).roundToInt())

    /** White paper. */
    private fun sheet(w: Int, h: Int) = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.WHITE) }

    private fun png(picture: Bitmap): ByteArray {
        picture.setHasAlpha(false) // nothing shines through, and the PNG is smaller for it
        val out = ByteArrayOutputStream()
        check(picture.compress(Bitmap.CompressFormat.PNG, 100, out))
        picture.recycle()
        return out.toByteArray()
    }

    /** What's in memory, read without a copy of all of it. */
    private class Bytes(data: ByteBuffer) : InputStream() {
        private val left = data.duplicate()

        override fun read(): Int = if (left.hasRemaining()) left.get().toInt() and 255 else -1

        override fun read(to: ByteArray, at: Int, most: Int): Int {
            if (most == 0) return 0
            val n = min(most, left.remaining())
            if (n == 0) return -1
            left.get(to, at, n)
            return n
        }

        override fun available() = left.remaining()

        override fun markSupported() = true

        override fun mark(most: Int) {
            left.mark()
        }

        override fun reset() {
            left.reset()
        }
    }
}
