package id.my.sandroid.san.sandroid

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.LinearGradientShader
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.PaintingStyle
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import id.my.sandroid.san.sandroid.outfit.Outfit
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Pure-math 60fps Articulated Skeletal Rig for Sandroid on Android (1:1 port of macOS SandroidArticulatedRig.swift).
 * Draws 2-segment articulated arms (shoulder + elbow + hand), 2-segment articulated legs (hip + knee + ankle/boot),
 * torso with glowing chest core & outfits, articulated head with trailing spring antennae, pine visor, and ground shadow.
 */
data class SandroidRigPose(
    val rx: Double = 0.0,
    val ry: Double = 0.0,
    val rotDeg: Double = 0.0,
    val sx: Double = 1.0,
    val sy: Double = 1.0,
    val torsoDeg: Double = 0.0,
    val headDeg: Double = 0.0,
    val antLDeg: Double = 0.0,
    val antRDeg: Double = 0.0,
    val armLDeg: Double = 16.0,
    val elbowLDeg: Double = -24.0,
    val armRDeg: Double = -16.0,
    val elbowRDeg: Double = 24.0,
    val legLDeg: Double = 5.0,
    val kneeLDeg: Double = -6.0,
    val footLDeg: Double = 0.0,
    val legRDeg: Double = -5.0,
    val kneeRDeg: Double = 6.0,
    val footRDeg: Double = 0.0,
    val coreScale: Double = 1.0,
    val coreOpacity: Double = 0.92,
    val jetActive: Boolean = false,
    val jetScale: Double = 1.0,
)

object SandroidArticulatedRig {
    private val SHELL_TOP = Color(0xFF65D6A0)
    private val SHELL_MID = Color(0xFF49C08A)
    private val SHELL_DEEP = Color(0xFF38AE78)
    private val GRAPHITE = Color(0xFF152E27)
    private val STROKE = Color(0xFF153E30)
    private val SILVER = Color(0xFFB9E2CE)
    private val VISOR_TOP = Color(0xFF061D1A)
    private val VISOR_BOT = Color(0xFF102E26)
    private val LED_GLOW = Color(0xFFBDFFD6)

    fun usesArticulatedBody(e: SandroidEngine, r: Double): Boolean =
        !e.isMini && r >= 26.0 && e.morph < 0.35

    fun usesDroidRenderer(e: SandroidEngine): Boolean = e.morph < 0.35

    fun headOffsetY(r: Double, fullBody: Boolean = true): Double =
        if (fullBody) -r * (42.0 / 62.0) else -r * 0.14
    fun headRadius(r: Double, fullBody: Boolean = true): Double =
        if (fullBody) r * (40.0 / 62.0) else r * 0.84
    fun usesNativeHeadwear(outfit: Outfit): Boolean = outfit == Outfit.SANTA_HAT || outfit == Outfit.PARTY_HAT

    fun solvePose(e: SandroidEngine, nowSec: Double): SandroidRigPose {
        val t = nowSec
        val coreScale = 0.94 + 0.12 * (0.5 + 0.5 * sin(t * 2.9))
        val coreOp = 0.80 + 0.20 * (0.5 + 0.5 * sin(t * 2.9))
        val isWaving = e.waveStart > 0.0 && nowSec >= e.waveStart && nowSec < e.waveUntil
        val isJumping = e.oy < -0.08

        if (isWaving) {
            val wt = nowSec - e.waveStart
            val hop = max(0.0, sin(wt * 5.6))
            val crouch = max(0.0, -sin(wt * 5.6))
            return SandroidRigPose(
                ry = -hop * 0.18 + crouch * 0.06,
                sx = 1.0 + crouch * 0.05 - hop * 0.04,
                sy = 1.0 - crouch * 0.05 + hop * 0.05,
                torsoDeg = -5.0 + sin(wt * 5.6) * 3.5,
                headDeg = -8.0 + sin(wt * 5.6 - 0.4) * 5.0,
                armRDeg = -132.0 + sin(wt * 12.0) * 12.0,
                elbowRDeg = 10.0 + sin(wt * 12.0 - 0.55) * 38.0,
                armLDeg = 30.0 + sin(wt * 5.6) * 18.0,
                elbowLDeg = -36.0 - hop * 18.0,
                legLDeg = 8.0 + crouch * 12.0 + hop * 12.0,
                kneeLDeg = -10.0 - crouch * 24.0 - hop * 18.0,
                footLDeg = crouch * 12.0,
                legRDeg = -8.0 - crouch * 12.0 - hop * 14.0,
                kneeRDeg = 10.0 + crouch * 24.0 + hop * 22.0,
                footRDeg = -crouch * 12.0,
                antLDeg = -10.0 + sin(wt * 12.0 - 0.8) * 11.0,
                antRDeg = 10.0 + sin(wt * 12.0 - 0.8) * 11.0,
                coreScale = coreScale, coreOpacity = coreOp,
            )
        }

        if (isJumping) {
            val hover = sin(t * 6.0)
            return SandroidRigPose(
                armLDeg = 48.0 + hover * 10.0,
                elbowLDeg = -32.0 + sin(t * 8.0) * 10.0,
                armRDeg = -48.0 - hover * 10.0,
                elbowRDeg = 32.0 - sin(t * 8.0) * 10.0,
                legLDeg = 16.0 + sin(t * 6.0) * 8.0,
                kneeLDeg = -32.0 + sin(t * 6.0 - 0.6) * 10.0,
                footLDeg = 16.0,
                legRDeg = -16.0 + cos(t * 6.0) * 8.0,
                kneeRDeg = 32.0 + cos(t * 6.0 - 0.6) * 10.0,
                footRDeg = -16.0,
                antLDeg = -18.0 - hover * 8.0,
                antRDeg = 18.0 + hover * 8.0,
                coreScale = coreScale, coreOpacity = coreOp,
                jetActive = true, jetScale = 0.85 + abs(sin(t * 28.0)) * 0.45,
            )
        }

        return when (e.state) {
            BotState.WORKING -> {
                val alt = sin(t * 11.0)
                val tap = max(0.0, sin(t * 7.0))
                SandroidRigPose(
                    ry = -abs(sin(t * 5.5)) * 0.07,
                    torsoDeg = sin(t * 4.5) * 2.5,
                    headDeg = 4.0 + sin(t * 5.5) * 3.0,
                    armLDeg = -14.0 + alt * 15.0, elbowLDeg = -64.0 - alt * 26.0,
                    armRDeg = 14.0 + alt * 15.0, elbowRDeg = 64.0 - alt * 26.0,
                    legLDeg = 5.0, kneeLDeg = -8.0,
                    legRDeg = -6.0 - tap * 10.0, kneeRDeg = 10.0 + tap * 18.0, footRDeg = -tap * 18.0,
                    antLDeg = -6.0 + alt * 6.0, antRDeg = 6.0 - alt * 6.0,
                    coreScale = coreScale, coreOpacity = coreOp,
                )
            }
            BotState.THINKING, BotState.SEARCHING, BotState.QUESTION -> {
                val sway = sin(t * 2.2)
                SandroidRigPose(
                    rx = -0.05 + sway * 0.04, ry = sway * 0.03,
                    torsoDeg = -4.0 + sway * 2.5,
                    headDeg = -10.0 + sin(t * 1.9) * 6.0,
                    armRDeg = -52.0 + sin(t * 3.2) * 5.0, elbowRDeg = 108.0 + sin(t * 4.5) * 8.0,
                    armLDeg = 28.0 + sway * 5.0, elbowLDeg = -58.0 - sway * 6.0,
                    legLDeg = 4.0, kneeLDeg = -6.0,
                    legRDeg = -12.0 + sway * 4.0, kneeRDeg = 18.0 - sway * 5.0, footRDeg = -6.0,
                    antLDeg = -8.0 + sin(t * 2.5) * 9.0, antRDeg = 12.0 + cos(t * 2.5) * 9.0,
                    coreScale = coreScale, coreOpacity = coreOp,
                )
            }
            BotState.APPROVAL -> {
                val b = max(0.0, sin(t * 6.4))
                val c = max(0.0, -sin(t * 6.4))
                SandroidRigPose(
                    ry = -b * 0.18 + c * 0.06,
                    sx = 1.0 + c * 0.07 - b * 0.05, sy = 1.0 - c * 0.07 + b * 0.06,
                    headDeg = sin(t * 6.4) * 5.0,
                    armLDeg = 76.0 + b * 48.0, elbowLDeg = -24.0 + sin(t * 12.0) * 24.0,
                    armRDeg = -76.0 - b * 48.0, elbowRDeg = 24.0 - sin(t * 12.0) * 24.0,
                    legLDeg = 8.0 + c * 14.0 + b * 12.0, kneeLDeg = -10.0 - c * 24.0 - b * 18.0,
                    legRDeg = -8.0 - c * 14.0 - b * 12.0, kneeRDeg = 10.0 + c * 24.0 + b * 18.0,
                    antLDeg = -14.0 - b * 12.0, antRDeg = 14.0 + b * 12.0,
                    coreScale = coreScale, coreOpacity = coreOp,
                )
            }
            BotState.FINISHED -> {
                val s = sin(t * 5.6)
                val hop = max(0.0, s)
                val dip = max(0.0, -s)
                val kickL = max(0.0, sin(t * 5.6))
                val kickR = max(0.0, -sin(t * 5.6))
                SandroidRigPose(
                    ry = -hop * 0.17 + dip * 0.05,
                    rotDeg = sin(t * 2.8) * 5.0,
                    headDeg = sin(t * 2.8 - 0.3) * 6.0,
                    armLDeg = 95.0 + sin(t * 8.4) * 24.0, elbowLDeg = -26.0 - cos(t * 8.4) * 22.0,
                    armRDeg = -95.0 - sin(t * 8.4) * 24.0, elbowRDeg = 26.0 + cos(t * 8.4) * 22.0,
                    legLDeg = 8.0 + kickL * 20.0, kneeLDeg = -10.0 - kickL * 28.0,
                    legRDeg = -8.0 - kickR * 20.0, kneeRDeg = 10.0 + kickR * 28.0,
                    antLDeg = -12.0 - hop * 12.0, antRDeg = 12.0 + hop * 12.0,
                    coreScale = coreScale, coreOpacity = coreOp,
                )
            }
            BotState.DIZZY -> {
                val w = t * 4.8
                val s = sin(w)
                SandroidRigPose(
                    rx = s * 0.13, rotDeg = s * 12.0, headDeg = cos(w) * 14.0,
                    armLDeg = 55.0 + s * 42.0, elbowLDeg = -30.0 + cos(w) * 35.0,
                    armRDeg = -55.0 + s * 42.0, elbowRDeg = 30.0 + cos(w) * 35.0,
                    legLDeg = 12.0 - s * 18.0, kneeLDeg = -16.0 - abs(s) * 20.0,
                    legRDeg = -12.0 - s * 18.0, kneeRDeg = 16.0 + abs(s) * 20.0,
                    antLDeg = -s * 24.0, antRDeg = -s * 24.0,
                    coreScale = coreScale, coreOpacity = coreOp,
                )
            }
            BotState.ERROR -> {
                val sh = sin(t * 16.0)
                val st = sin(t * 6.5)
                SandroidRigPose(
                    rx = sh * 0.06, rotDeg = sh * 3.0, headDeg = -sh * 4.0,
                    armLDeg = 34.0 + sh * 14.0, elbowLDeg = -68.0 - abs(sh) * 18.0,
                    armRDeg = -34.0 + sh * 14.0, elbowRDeg = 68.0 + abs(sh) * 18.0,
                    legLDeg = 6.0 + max(0.0, st) * 14.0, kneeLDeg = -8.0 - max(0.0, st) * 26.0,
                    legRDeg = -6.0 - max(0.0, -st) * 14.0, kneeRDeg = 8.0 + max(0.0, -st) * 26.0,
                    antLDeg = -16.0 + sh * 10.0, antRDeg = 16.0 + sh * 10.0,
                    coreScale = coreScale, coreOpacity = coreOp,
                )
            }
            BotState.SLEEPING, BotState.RATELIMIT -> {
                val br = sin(t * 1.8)
                SandroidRigPose(
                    ry = 0.06 + br * 0.04,
                    sx = 1.0 + br * 0.03, sy = 1.0 - br * 0.03,
                    torsoDeg = 3.0 + br * 2.0, headDeg = 10.0 + br * 4.5,
                    armLDeg = 8.0 + br * 4.0, elbowLDeg = -16.0 - br * 5.0,
                    armRDeg = -8.0 - br * 4.0, elbowRDeg = 16.0 + br * 5.0,
                    legLDeg = 8.0, kneeLDeg = -16.0, footLDeg = 8.0,
                    legRDeg = -8.0, kneeRDeg = 16.0, footRDeg = -8.0,
                    antLDeg = -14.0 - br * 5.0, antRDeg = 14.0 + br * 5.0,
                    coreScale = coreScale, coreOpacity = coreOp,
                )
            }
            BotState.IDLE -> {
                val sw = sin(t * 1.9)
                val br = sin(t * 3.8)
                val shiftL = max(0.0, sw)
                val shiftR = max(0.0, -sw)
                SandroidRigPose(
                    rx = sw * 0.055,
                    ry = -br * 0.045 + abs(sw) * 0.02,
                    torsoDeg = sw * 2.8,
                    headDeg = -sw * 4.2 + sin(t * 1.1) * 3.5,
                    armLDeg = 16.0 + sw * 15.0 + br * 4.0,
                    elbowLDeg = -24.0 - shiftL * 18.0 - br * 6.0,
                    armRDeg = -16.0 + sw * 15.0 - br * 4.0,
                    elbowRDeg = 24.0 + shiftR * 18.0 + br * 6.0,
                    legLDeg = 5.0 + shiftL * 9.0 - shiftR * 4.0,
                    kneeLDeg = -6.0 - shiftL * 16.0,
                    footLDeg = shiftL * 8.0,
                    legRDeg = -5.0 - shiftR * 9.0 + shiftL * 4.0,
                    kneeRDeg = 6.0 + shiftR * 16.0,
                    footRDeg = -shiftR * 8.0,
                    antLDeg = -6.0 - sin(t * 1.9 - 0.55) * 11.0,
                    antRDeg = 6.0 + sin(t * 1.9 - 0.35) * 11.0,
                    coreScale = coreScale, coreOpacity = coreOp,
                )
            }
        }
    }

    private fun fillPaint(c: Color) = Paint().apply { color = c; isAntiAlias = true }
    private fun strokePaint(c: Color, w: Float) = Paint().apply {
        color = c; isAntiAlias = true; style = PaintingStyle.Stroke
        strokeWidth = w; strokeCap = StrokeCap.Round; strokeJoin = StrokeJoin.Round
    }

    private fun drawRR(c: Canvas, x: Double, y: Double, w: Double, h: Double, rad: Double, p: Paint) {
        val rr = max(0.0, min(rad, min(w / 2, h / 2))).toFloat()
        c.drawRoundRect(x.toFloat(), y.toFloat(), (x + w).toFloat(), (y + h).toFloat(), rr, rr, p)
    }

    private fun rrPath(x: Double, y: Double, w: Double, h: Double, rad: Double): Path {
        val rr = max(0.0, min(rad, min(w / 2, h / 2))).toFloat()
        return Path().apply {
            addRoundRect(androidx.compose.ui.geometry.RoundRect(x.toFloat(), y.toFloat(), (x + w).toFloat(), (y + h).toFloat(), rr, rr))
        }
    }

    private fun Rgb.toColor(a: Float = 1f) =
        Color(r.toFloat().coerceIn(0f, 1f), g.toFloat().coerceIn(0f, 1f), b.toFloat().coerceIn(0f, 1f), a.coerceIn(0f, 1f))

    fun drawArticulatedDroid(
        c: Canvas,
        e: SandroidEngine,
        nowSec: Double,
        r: Double,
        cx: Double,
        cy: Double,
        drawFaceCallback: (Canvas, Path, Double, Double, Double) -> Unit,
    ) {
        val pose = solvePose(e, nowSec)
        val alpha = max(0.0, 1.0 - e.morph * 2.6).toFloat()
        if (alpha <= 0.01f) return

        val u = r / 62.0
        val isPumpkin = e.outfit == Outfit.PUMPKIN
        // Always keep Sandroid's signature jade-green chassis (never washed white/pink by integration or state colors!)
        val shellTop = if (isPumpkin) Color(0xFFFFA94D) else SHELL_TOP
        val shellMid = if (isPumpkin) Color(0xFFF76707) else SHELL_MID
        val shellDeep = if (isPumpkin) Color(0xFFD9480F) else SHELL_DEEP
        val ledCol = when (e.state) {
            BotState.APPROVAL, BotState.RATELIMIT -> Color(0xFFFBBF24)
            BotState.QUESTION -> Color(0xFF60A5FA)
            BotState.ERROR -> Color(0xFFF87171)
            BotState.DIZZY -> Color(0xFFF472B6)
            else -> LED_GLOW
        }
        val lw = max(1.6, 2.6 * u).toFloat()
        val stPaint = strokePaint(STROKE.copy(alpha = 0.95f * alpha), lw)
        val stThin = strokePaint(STROKE.copy(alpha = 0.95f * alpha), lw * 0.85f)
        val deepFill = fillPaint(shellDeep.copy(alpha = alpha))
        val silverFill = fillPaint(SILVER.copy(alpha = alpha))
        val graphiteFill = fillPaint(GRAPHITE.copy(alpha = alpha))

        // 1. Dynamic ground shadow (shrinks when jumping)
        val floorY = cy + 92 * u
        val lift = max(0.0, -pose.ry * r - e.oy * r)
        val shScale = max(0.50, 1.0 - lift / (r * 1.8))
        val shW = (42 * u * shScale).toFloat()
        val shH = (6.5 * u * shScale).toFloat()
        val shX = (cx + pose.rx * r).toFloat()
        c.drawOval(
            Rect(shX - shW, floorY.toFloat() - shH, shX + shW, floorY.toFloat() + shH),
            fillPaint(Color.Black.copy(alpha = (0.28 * shScale * alpha).toFloat())),
        )

        // 2. Character root
        c.save()
        c.translate((cx + pose.rx * r).toFloat(), (cy + pose.ry * r).toFloat())
        val totalRot = (e.tilt * 180.0 / PI) + pose.rotDeg
        if (abs(totalRot) > 0.01) c.rotate(totalRot.toFloat())
        c.scale((e.sx * pose.sx).toFloat(), (e.sy * pose.sy).toFloat())

        // 3. Jetpack flames
        if (pose.jetActive) {
            c.save()
            c.translate(0f, (52 * u).toFloat())
            c.scale(1f, pose.jetScale.toFloat())
            for (sd in intArrayOf(-1, 1)) {
                val outer = Path().apply {
                    moveTo((sd * 22 * u).toFloat(), 0f)
                    lineTo((sd * 34 * u).toFloat(), (42 * u).toFloat())
                    lineTo((sd * 11 * u).toFloat(), (9 * u).toFloat())
                    close()
                }
                c.drawPath(outer, fillPaint(Color(0xFFFF7A1A).copy(alpha = 0.92f * alpha)))
                val inner = Path().apply {
                    moveTo((sd * 21 * u).toFloat(), (2 * u).toFloat())
                    lineTo((sd * 27 * u).toFloat(), (27 * u).toFloat())
                    lineTo((sd * 14 * u).toFloat(), (9 * u).toFloat())
                    close()
                }
                c.drawPath(inner, fillPaint(Color(0xFFFFF3C4).copy(alpha = 0.96f * alpha)))
            }
            c.restore()
        }

        // 4. Articulated 2-Segment Legs: Hip (+48*u) -> Thigh -> Silver Knee -> Shin -> Boot
        fun drawLeg(hipX: Double, hipDeg: Double, kneeDeg: Double, footDeg: Double, isLeft: Boolean) {
            c.save()
            c.translate(hipX.toFloat(), (48 * u).toFloat())
            c.rotate(hipDeg.toFloat())
            drawRR(c, -8.5 * u, -5 * u, 17 * u, 24 * u, 8.5 * u, deepFill)
            drawRR(c, -8.5 * u, -5 * u, 17 * u, 24 * u, 8.5 * u, stPaint)

            c.translate(0f, (17 * u).toFloat())
            c.rotate(kneeDeg.toFloat())
            drawRR(c, -7.5 * u, -4 * u, 15 * u, 21 * u, 7.5 * u, deepFill)
            drawRR(c, -7.5 * u, -4 * u, 15 * u, 21 * u, 7.5 * u, stPaint)
            c.drawCircle(Offset.Zero, (5 * u).toFloat(), silverFill)
            c.drawCircle(Offset.Zero, (5 * u).toFloat(), stThin)

            c.translate(0f, (15 * u).toFloat())
            c.rotate(footDeg.toFloat())
            val bx = if (isLeft) -13.5 * u else -12.5 * u
            drawRR(c, bx, -2 * u, 26 * u, 13.5 * u, 6.5 * u, graphiteFill)
            drawRR(c, bx, -2 * u, 26 * u, 13.5 * u, 6.5 * u, stPaint)
            drawRR(c, bx + 1.5 * u, 8.8 * u, 23 * u, 3.2 * u, 1.6 * u, silverFill)
            c.restore()
        }
        drawLeg(-12 * u, pose.legLDeg, pose.kneeLDeg, pose.footLDeg, true)
        drawLeg(12 * u, pose.legRDeg, pose.kneeRDeg, pose.footRDeg, false)

        // 5. Articulated Torso (-8*u .. +54*u) + Attached Shoulders & Head
        c.save()
        c.translate(0f, (48 * u).toFloat())
        c.rotate(pose.torsoDeg.toFloat())
        c.translate(0f, (-48 * u).toFloat())

        // 5a. Articulated 2-Segment Arms
        fun drawArm(shX: Double, shDeg: Double, elDeg: Double) {
            c.save()
            c.translate(shX.toFloat(), (4 * u).toFloat())
            c.rotate(shDeg.toFloat())
            drawRR(c, -8 * u, -6 * u, 16 * u, 27 * u, 8 * u, deepFill)
            drawRR(c, -8 * u, -6 * u, 16 * u, 27 * u, 8 * u, stPaint)
            c.drawCircle(Offset.Zero, (3.8 * u).toFloat(), silverFill)

            c.translate(0f, (19 * u).toFloat())
            c.rotate(elDeg.toFloat())
            drawRR(c, -7.2 * u, -4 * u, 14.4 * u, 23 * u, 7.2 * u, deepFill)
            drawRR(c, -7.2 * u, -4 * u, 14.4 * u, 23 * u, 7.2 * u, stPaint)
            c.drawCircle(Offset.Zero, (4.8 * u).toFloat(), silverFill)
            c.drawCircle(Offset.Zero, (4.8 * u).toFloat(), stThin)
            drawRR(c, -7.2 * u, 13 * u, 14.4 * u, 12.5 * u, 6.2 * u, graphiteFill)
            drawRR(c, -7.2 * u, 13 * u, 14.4 * u, 12.5 * u, 6.2 * u, stPaint)
            drawRR(c, -5.2 * u, 12.2 * u, 10.4 * u, 2.4 * u, 1.2 * u, silverFill)
            c.restore()
        }
        drawArm(-36 * u, pose.armLDeg, pose.elbowLDeg)
        drawArm(36 * u, pose.armRDeg, pose.elbowRDeg)

        // 5b. Torso shell + outfit garment + pulsing chest core
        val torsoGrad = Paint().apply {
            isAntiAlias = true
            shader = LinearGradientShader(
                Offset(0f, (-8 * u).toFloat()), Offset(0f, (54 * u).toFloat()),
                listOf(shellTop.copy(alpha = alpha), shellMid.copy(alpha = alpha), shellDeep.copy(alpha = alpha)),
            )
        }
        drawRR(c, -31 * u, -8 * u, 62 * u, 62 * u, 17 * u, torsoGrad)
        if (e.outfit == Outfit.SANTA_HAT) {
            drawRR(c, -30.5 * u, -6 * u, 61 * u, 57 * u, 16 * u, fillPaint(Color(0xFFB91C1C).copy(alpha = alpha)))
            drawRR(c, -29 * u, 34 * u, 58 * u, 6 * u, 2.5 * u, fillPaint(Color(0xFFF8FAFC).copy(alpha = alpha)))
        } else if (e.outfit == Outfit.PARTY_HAT) {
            drawRR(c, -30.5 * u, -6 * u, 61 * u, 57 * u, 16 * u, fillPaint(Color(0xFF1E293B).copy(alpha = alpha)))
        } else if (e.outfit == Outfit.NONE) {
            drawRR(c, -30.5 * u, -6 * u, 61 * u, 56 * u, 16 * u, fillPaint(Color(0xFF0F5237).copy(alpha = 0.95f * alpha)))
            drawRR(c, -29 * u, 32 * u, 58 * u, 5.5 * u, 1.5 * u, fillPaint(Color(0xFFF2ECD9).copy(alpha = 0.92f * alpha)))
            drawRR(c, -29 * u, 40.5 * u, 58 * u, 2.8 * u, 1 * u, fillPaint(Color(0xFFF2ECD9).copy(alpha = 0.92f * alpha)))
        }
        drawRR(c, -31 * u, -8 * u, 62 * u, 62 * u, 17 * u, stPaint)

        val coreY = (18 * u).toFloat()
        c.drawCircle(Offset(0f, coreY), (11.5 * u).toFloat(), silverFill)
        c.drawCircle(Offset(0f, coreY), (11.5 * u).toFloat(), stThin)
        c.drawCircle(Offset(0f, coreY), (7.4 * u * pose.coreScale).toFloat(), fillPaint(ledCol.copy(alpha = (pose.coreOpacity * alpha).toFloat())))
        for (bx in doubleArrayOf(-13.0, -3.0, 7.0)) {
            drawRR(c, bx * u, 36 * u, 6 * u, 2.4 * u, 1.2 * u, fillPaint(SILVER.copy(alpha = 0.92f * alpha)))
        }

        // Neck collar
        drawRR(c, -10 * u, -15 * u, 20 * u, 11 * u, 4 * u, graphiteFill)
        drawRR(c, -10 * u, -15 * u, 20 * u, 11 * u, 4 * u, stThin)

        // 6. Articulated Head pivoted at Neck (-12*u), Head Center at (-42*u)
        c.save()
        c.translate(0f, (-12 * u).toFloat())
        c.rotate(pose.headDeg.toFloat())
        c.translate(0f, (12 * u).toFloat())

        val headCy = headOffsetY(r)
        val headRx = 47 * u
        val headRy = 34 * u
        c.translate(0f, headCy.toFloat())

        // 6a. Dual trailing spring antennae
        val antSway = sin(e.yaw) * headRx * 0.12
        val antStem = strokePaint(GRAPHITE.copy(alpha = alpha), max(2.2, 4.4 * u).toFloat())
        val antOrbStroke = strokePaint(GRAPHITE.copy(alpha = 0.85f * alpha), max(1.2, 1.8 * u).toFloat())
        for (pair in listOf(-1 to pose.antLDeg, 1 to pose.antRDeg)) {
            val sd = pair.first
            c.save()
            c.translate((sd * 25 * u + antSway * 0.4).toFloat(), (-33 * u).toFloat())
            c.rotate(pair.second.toFloat())
            c.drawLine(Offset.Zero, Offset((sd * 9 * u).toFloat(), (-22 * u).toFloat()), antStem)
            val orbR = max(2.4, 5.2 * u).toFloat()
            val orbCenter = Offset((sd * 9 * u).toFloat(), (-24 * u).toFloat())
            c.drawCircle(orbCenter, orbR * 1.65f, fillPaint(ledCol.copy(alpha = (0.28 * pose.coreOpacity * alpha).toFloat())))
            c.drawCircle(orbCenter, orbR, fillPaint(ledCol.copy(alpha = alpha)))
            c.drawCircle(orbCenter, orbR, antOrbStroke)
            c.restore()
        }

        // 6b. Graphite side ear-pods
        val podW = 10 * u
        val podH = 28 * u
        for (sd in intArrayOf(-1, 1)) {
            val px = sd * headRx - (if (sd > 0) 2 * u else podW - 2 * u)
            drawRR(c, px, -podH * 0.5 + 1 * u, podW, podH, 5 * u, graphiteFill)
            drawRR(c, px, -podH * 0.5 + 1 * u, podW, podH, 5 * u, stThin)
            drawRR(c, px + (if (sd > 0) 4.5 * u else 1.5 * u), -podH * 0.28 + 1 * u, 3.6 * u, podH * 0.56, 1.8 * u, silverFill)
        }

        // 6c. Glossy jade rounded-box head shell (always signature jade green!)
        val headGrad = Paint().apply {
            isAntiAlias = true
            shader = LinearGradientShader(
                Offset(0f, (-headRy).toFloat()), Offset(0f, headRy.toFloat()),
                listOf(shellTop.copy(alpha = alpha), shellMid.copy(alpha = alpha), shellDeep.copy(alpha = alpha)),
            )
        }
        drawRR(c, -headRx, -headRy, headRx * 2, headRy * 2, 25 * u, headGrad)
        val gloss = Path().apply {
            moveTo((-29 * u).toFloat(), (-28 * u).toFloat())
            quadraticTo(0f, (-32 * u).toFloat(), (29 * u).toFloat(), (-28 * u).toFloat())
        }
        c.drawPath(gloss, strokePaint(Color.White.copy(alpha = 0.38f * alpha), max(1.5, 2.8 * u).toFloat()))
        drawRR(c, -headRx, -headRy, headRx * 2, headRy * 2, 25 * u, stPaint)

        // 6d. Pine visor + graphite bezel + glass sheen
        val px = sin(e.yaw) * headRx * 0.24
        val py = -sin(e.pitch) * headRy * 0.14
        val bw = 82 * u
        val bh = 41 * u
        drawRR(c, -bw * 0.5 + px, -bh * 0.5 + 2.5 * u + py, bw, bh, 16 * u, graphiteFill)
        val vw = 76 * u
        val vh = 35 * u
        val vx = -vw * 0.5 + px
        val vy = -vh * 0.5 + 2.5 * u + py
        val visorPaint = Paint().apply {
            isAntiAlias = true
            shader = LinearGradientShader(
                Offset(vx.toFloat(), vy.toFloat()), Offset(vx.toFloat(), (vy + vh).toFloat()),
                listOf(VISOR_TOP.copy(alpha = alpha), VISOR_BOT.copy(alpha = alpha)),
            )
        }
        drawRR(c, vx, vy, vw, vh, 14 * u, visorPaint)
        drawRR(c, vx + 10 * u, vy + 4 * u, 26 * u, 5 * u, 2.5 * u, fillPaint(Color.White.copy(alpha = 0.11f * alpha)))

        // 6e. Eyes, blush & glowing smile clipped to visor
        val visorPath = rrPath(vx, vy, vw, vh, 14 * u)
        drawFaceCallback(c, visorPath, headRadius(r), 38 * u, 22 * u)

        // 6f. Authentic crisp bot-sandroid Headwear (Natal / New Year)
        if (e.outfit == Outfit.SANTA_HAT) {
            val cap = Path().apply {
                moveTo((-41 * u).toFloat(), (-28 * u).toFloat())
                quadraticTo((-3 * u).toFloat(), (-72 * u).toFloat(), (45 * u).toFloat(), (-35 * u).toFloat())
                lineTo((35 * u).toFloat(), (-25 * u).toFloat())
                quadraticTo((1 * u).toFloat(), (-46 * u).toFloat(), (-37 * u).toFloat(), (-25 * u).toFloat())
                close()
            }
            c.drawPath(cap, fillPaint(Color(0xFFDC2626).copy(alpha = alpha)))
            c.drawPath(cap, strokePaint(Color(0xFF7F1D1D).copy(alpha = alpha), lw * 0.85f))
            drawRR(c, -45 * u, -34 * u, 88 * u, 11.5 * u, 5.8 * u, fillPaint(Color(0xFFF8FAFC).copy(alpha = alpha)))
            c.drawCircle(Offset((44.5 * u).toFloat(), (-35.5 * u).toFloat()), (8.5 * u).toFloat(), fillPaint(Color(0xFFF8FAFC).copy(alpha = alpha)))
        } else if (e.outfit == Outfit.PARTY_HAT) {
            val cone = Path().apply {
                moveTo(0f, (-68 * u).toFloat())
                lineTo((-23 * u).toFloat(), (-30 * u).toFloat())
                lineTo((23 * u).toFloat(), (-30 * u).toFloat())
                close()
            }
            c.drawPath(cone, fillPaint(Color(0xFF0F766E).copy(alpha = alpha)))
            c.drawPath(cone, strokePaint(Color(0xFFF59E0B).copy(alpha = alpha), lw))
            c.drawCircle(Offset(0f, (-68 * u).toFloat()), (5.5 * u).toFloat(), fillPaint(Color(0xFFFBBF24).copy(alpha = alpha)))
        }

        c.restore() // head
        c.restore() // torso
        c.restore() // root
    }

    /** LOD 2 (Compact Overlay / Bust) & LOD 3 (Micro / Mini bots): always crisp jade-green bot-sandroid. */
    fun drawCompactOrMicroDroid(
        c: Canvas,
        e: SandroidEngine,
        nowSec: Double,
        r: Double,
        cx: Double,
        cy: Double,
        drawFaceCallback: (Canvas, Path, Double, Double, Double) -> Unit,
    ) {
        val pose = solvePose(e, nowSec)
        val alpha = max(0.0, 1.0 - e.morph * 2.6).toFloat()
        if (alpha <= 0.01f) return

        val isBust = !e.isMini && r >= 12.0
        val isPumpkin = e.outfit == Outfit.PUMPKIN && !e.isMini
        val custom = if (e.isMini) e.bodyColor else null
        val shellTop = when {
            isPumpkin -> Color(0xFFFFA94D)
            custom != null -> Color(
                (custom.r + (1.0 - custom.r) * 0.22).toFloat().coerceIn(0f, 1f),
                (custom.g + (1.0 - custom.g) * 0.22).toFloat().coerceIn(0f, 1f),
                (custom.b + (1.0 - custom.b) * 0.22).toFloat().coerceIn(0f, 1f),
            )
            else -> SHELL_TOP
        }
        val shellMid = when {
            isPumpkin -> Color(0xFFF76707)
            custom != null -> custom.toColor()
            else -> SHELL_MID
        }
        val shellDeep = when {
            isPumpkin -> Color(0xFFD9480F)
            custom != null -> Color(
                (custom.r * 0.80).toFloat().coerceIn(0f, 1f),
                (custom.g * 0.80).toFloat().coerceIn(0f, 1f),
                (custom.b * 0.80).toFloat().coerceIn(0f, 1f),
            )
            else -> SHELL_DEEP
        }
        val ledCol = when (e.state) {
            BotState.APPROVAL, BotState.RATELIMIT -> Color(0xFFFBBF24)
            BotState.QUESTION -> Color(0xFF60A5FA)
            BotState.ERROR -> Color(0xFFF87171)
            BotState.DIZZY -> Color(0xFFF472B6)
            else -> LED_GLOW
        }

        val u = r / (if (isBust) 46.0 else 44.0)
        val lw = max(1.2, 2.4 * u).toFloat()
        val stPaint = strokePaint(STROKE.copy(alpha = 0.95f * alpha), lw)
        val deepFill = fillPaint(shellDeep.copy(alpha = alpha))
        val silverFill = fillPaint(SILVER.copy(alpha = alpha))
        val graphiteFill = fillPaint(GRAPHITE.copy(alpha = alpha))

        c.save()
        c.translate((cx + pose.rx * r * 0.45).toFloat(), (cy + pose.ry * r * 0.45).toFloat())
        val rot = (e.tilt * 180.0 / PI) + pose.rotDeg * 0.5 + pose.headDeg * 0.45
        if (abs(rot) > 0.01) c.rotate(rot.toFloat())
        c.scale((e.sx * pose.sx).toFloat(), (e.sy * pose.sy).toFloat())

        if (isBust) {
            for (pair in listOf(-1 to pose.armLDeg * 0.55, 1 to pose.armRDeg * 0.55)) {
                c.save()
                c.translate((pair.first * 30 * u).toFloat(), (27 * u).toFloat())
                c.rotate(pair.second.toFloat())
                drawRR(c, -6 * u, -4 * u, 12 * u, 18 * u, 6 * u, deepFill)
                drawRR(c, -6 * u, -4 * u, 12 * u, 18 * u, 6 * u, stPaint)
                c.restore()
            }
            val bustGrad = Paint().apply {
                isAntiAlias = true
                shader = LinearGradientShader(
                    Offset(0f, (20 * u).toFloat()), Offset(0f, (48 * u).toFloat()),
                    listOf(shellMid.copy(alpha = alpha), shellDeep.copy(alpha = alpha)),
                )
            }
            drawRR(c, -26 * u, 20 * u, 52 * u, 28 * u, 12 * u, bustGrad)
            if (e.outfit == Outfit.SANTA_HAT) {
                drawRR(c, -25 * u, 21 * u, 50 * u, 25 * u, 11 * u, fillPaint(Color(0xFFB91C1C).copy(alpha = alpha)))
            } else if (e.outfit == Outfit.NONE) {
                drawRR(c, -25 * u, 21 * u, 50 * u, 25 * u, 11 * u, fillPaint(Color(0xFF0F5237).copy(alpha = 0.95f * alpha)))
            }
            drawRR(c, -26 * u, 20 * u, 52 * u, 28 * u, 12 * u, stPaint)
            c.drawCircle(Offset(0f, (33 * u).toFloat()), (7.5 * u).toFloat(), silverFill)
            c.drawCircle(Offset(0f, (33 * u).toFloat()), (4.8 * u * pose.coreScale).toFloat(), fillPaint(ledCol.copy(alpha = (pose.coreOpacity * alpha).toFloat())))
            drawRR(c, -8 * u, 15 * u, 16 * u, 7 * u, 3 * u, graphiteFill)
        }

        val headCy = if (isBust) -7 * u else 2 * u
        val headRx = (if (isBust) 44 else 46) * u
        val headRy = (if (isBust) 31 else 33) * u
        c.translate(0f, headCy.toFloat())

        val antSway = sin(e.yaw) * headRx * 0.12
        val antStem = strokePaint((if (e.isMini) shellMid else GRAPHITE).copy(alpha = alpha), max(1.6, (if (e.isMini) 5.2 else 4.2) * u).toFloat())
        for (pair in listOf(-1 to pose.antLDeg, 1 to pose.antRDeg)) {
            c.save()
            c.translate((pair.first * 23 * u + antSway * 0.4).toFloat(), (-headRy * 0.92).toFloat())
            c.rotate(pair.second.toFloat())
            c.drawLine(Offset.Zero, Offset((pair.first * 8 * u).toFloat(), (-19 * u).toFloat()), antStem)
            val orbR = max(2.0, (if (e.isMini) 5.4 else 4.8) * u).toFloat()
            c.drawCircle(Offset((pair.first * 8 * u).toFloat(), (-20.5 * u).toFloat()), orbR, fillPaint(ledCol.copy(alpha = alpha)))
            c.restore()
        }

        if (isBust) {
            val podW = 8.5 * u
            val podH = 24 * u
            for (sd in intArrayOf(-1, 1)) {
                val px = sd * headRx - (if (sd > 0) 1.5 * u else podW - 1.5 * u)
                drawRR(c, px, -podH * 0.5 + 1 * u, podW, podH, 4 * u, graphiteFill)
            }
        }

        val headGrad = Paint().apply {
            isAntiAlias = true
            shader = LinearGradientShader(
                Offset(0f, (-headRy).toFloat()), Offset(0f, headRy.toFloat()),
                listOf(shellTop.copy(alpha = alpha), shellMid.copy(alpha = alpha), shellDeep.copy(alpha = alpha)),
            )
        }
        drawRR(c, -headRx, -headRy, headRx * 2, headRy * 2, (if (isBust) 22 else 24) * u, headGrad)
        drawRR(c, -headRx, -headRy, headRx * 2, headRy * 2, (if (isBust) 22 else 24) * u, stPaint)

        val px = sin(e.yaw) * headRx * 0.22
        val py = -sin(e.pitch) * headRy * 0.14
        val vw = headRx * 1.62
        val vh = headRy * 1.16
        val vx = -vw * 0.5 + px
        val vy = -vh * 0.5 + 2 * u + py
        val visorPaint = Paint().apply {
            isAntiAlias = true
            shader = LinearGradientShader(
                Offset(vx.toFloat(), vy.toFloat()), Offset(vx.toFloat(), (vy + vh).toFloat()),
                listOf(VISOR_TOP.copy(alpha = alpha), VISOR_BOT.copy(alpha = alpha)),
            )
        }
        drawRR(c, vx, vy, vw, vh, vh * 0.38, visorPaint)
        val visorPath = rrPath(vx, vy, vw, vh, vh * 0.38)
        drawFaceCallback(c, visorPath, headRadius(r, fullBody = false), vw * 0.48, vh * 0.54)

        if (isBust && e.outfit == Outfit.SANTA_HAT) {
            val cap = Path().apply {
                moveTo((-36 * u).toFloat(), (-24 * u).toFloat())
                quadraticTo((-2 * u).toFloat(), (-62 * u).toFloat(), (38 * u).toFloat(), (-30 * u).toFloat())
                lineTo((30 * u).toFloat(), (-21 * u).toFloat())
                quadraticTo(0f, (-38 * u).toFloat(), (-32 * u).toFloat(), (-21 * u).toFloat())
                close()
            }
            c.drawPath(cap, fillPaint(Color(0xFFDC2626).copy(alpha = alpha)))
            drawRR(c, -39 * u, -29 * u, 76 * u, 9.5 * u, 4.8 * u, fillPaint(Color(0xFFF8FAFC).copy(alpha = alpha)))
            c.drawCircle(Offset((39 * u).toFloat(), (-30 * u).toFloat()), (7 * u).toFloat(), fillPaint(Color(0xFFF8FAFC).copy(alpha = alpha)))
        } else if (isBust && e.outfit == Outfit.PARTY_HAT) {
            val cone = Path().apply {
                moveTo(0f, (-58 * u).toFloat())
                lineTo((-19 * u).toFloat(), (-25 * u).toFloat())
                lineTo((19 * u).toFloat(), (-25 * u).toFloat())
                close()
            }
            c.drawPath(cone, fillPaint(Color(0xFF0F766E).copy(alpha = alpha)))
            c.drawPath(cone, strokePaint(Color(0xFFF59E0B).copy(alpha = alpha), lw))
            c.drawCircle(Offset(0f, (-58 * u).toFloat()), (4.5 * u).toFloat(), fillPaint(Color(0xFFFBBF24).copy(alpha = alpha)))
        }

        c.restore()
    }
}
