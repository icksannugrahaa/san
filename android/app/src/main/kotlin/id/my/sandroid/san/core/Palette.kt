package id.my.sandroid.san.core

import kotlin.math.pow

/**
 * The app's colours as plain 0xAARRGGBB numbers, so a test can check that text stays readable on
 * its background (Theme.kt turns them into Compose colours). There is a dark and a light set.
 */
data class Palette(
    val background: Long, val card: Long, val line: Long,
    val text: Long, val textDim: Long, val accent: Long, val onAccent: Long, val error: Long,
) {
    companion object {
        val DARK = Palette(
            background = 0xFF0B0E12, card = 0xFF12171E, line = 0xFF273140,
            text = 0xFFF1F5F9, textDim = 0xFF94A3B8, accent = 0xFF34D399, onAccent = 0xFF04130D, error = 0xFFF87171,
        )

        /** Ceramic Paper Light palette with Deep Emerald accents. */
        val LIGHT = Palette(
            background = 0xFFEEF2F0, card = 0xFFFFFFFF, line = 0xFFC5D2CC,
            text = 0xFF0F171A, textDim = 0xFF475569, accent = 0xFF045D43, onAccent = 0xFFFFFFFF, error = 0xFFB91C1C,
        )

        private fun lin(c: Int): Double {
            val v = c / 255.0
            return if (v <= 0.03928) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4)
        }

        private fun luminance(argb: Long): Double {
            val r = ((argb shr 16) and 0xFF).toInt()
            val g = ((argb shr 8) and 0xFF).toInt()
            val b = (argb and 0xFF).toInt()
            return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        }

        /** WCAG contrast ratio, 1 (none) to 21 (black on white). */
        fun contrast(a: Long, b: Long): Double {
            val la = luminance(a)
            val lb = luminance(b)
            return (maxOf(la, lb) + 0.05) / (minOf(la, lb) + 0.05)
        }
    }
}
