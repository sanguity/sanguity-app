package com.sanguity.app

/**
 * Where something is in a photo, in fractions of its width and height. A camera keeps its photos as its sensor lies, and says
 * beside them by how many quarters to the right they're turned to be seen.
 */
data class InPhoto(val left: Double, val top: Double, val right: Double, val bottom: Double) {
    /** The same place in the photo as it's kept, of one that's seen after so many [turns]. */
    fun asKept(turns: Int) = when (turns) {
        1 -> InPhoto(top, 1 - right, bottom, 1 - left)
        2 -> InPhoto(1 - right, 1 - bottom, 1 - left, 1 - top)
        3 -> InPhoto(1 - bottom, left, 1 - top, right)
        else -> this
    }

    companion object {
        /** As lib/scanning.dart sends it; what lies outside the photo is left out. */
        fun of(part: List<Double>): InPhoto {
            require(part.size == 4 && part.all { it.isFinite() })
            val (left, top, right, bottom) = part.map { it.coerceIn(0.0, 1.0) }
            require(left < right && top < bottom)
            return InPhoto(left, top, right, bottom)
        }

        /** Every how many pixels to read so that [longest] is still [side] or more: a power of two, as Android's decoder takes it. */
        fun step(longest: Int, side: Int): Int {
            var step = 1
            while (longest / (step * 2) >= side) step *= 2
            return step
        }
    }
}
