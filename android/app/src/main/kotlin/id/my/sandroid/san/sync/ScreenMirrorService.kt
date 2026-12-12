package id.my.sandroid.san.sync

import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.util.Base64
import androidx.core.app.NotificationCompat
import id.my.sandroid.san.MainActivity
import id.my.sandroid.san.R
import id.my.sandroid.san.app.SanApp
import id.my.sandroid.san.link.Protocol
import java.io.ByteArrayOutputStream
import java.util.concurrent.atomic.AtomicInteger

/**
 * Foreground MediaProjection service that streams adaptive JPEG frames over the existing
 * encrypted AndroidLink TLS channel so Mac can monitor and control the phone screen.
 */
class ScreenMirrorService : Service() {
    private var projection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var captureThread: HandlerThread? = null
    private var captureHandler: Handler? = null
    private val frameSeq = AtomicInteger(0)
    @Volatile private var lastSentMs = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopMirror()
            stopSelf()
            return START_NOT_STICKY
        }

        val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        val data: Intent? = if (Build.VERSION.SDK_INT >= 33) {
            intent?.getParcelableExtra(EXTRA_RESULT_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra(EXTRA_RESULT_DATA)
        }
        val maxWidth = (intent?.getIntExtra(EXTRA_MAX_WIDTH, 460) ?: 460).coerceIn(240, 640)
        val quality = (intent?.getIntExtra(EXTRA_QUALITY, 52) ?: 52).coerceIn(25, 80)
        val fps = (intent?.getIntExtra(EXTRA_FPS, 20) ?: 20).coerceIn(2, 30)

        if (resultCode != Activity.RESULT_OK || data == null) {
            stopSelf()
            return START_NOT_STICKY
        }

        val notif = buildNotification()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(NOTIF_ID, notif)
        }

        startMirror(resultCode, data, maxWidth, quality, fps)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        stopMirror()
        super.onDestroy()
    }

    private fun startMirror(resultCode: Int, data: Intent, maxWidth: Int, startQuality: Int, fps: Int) {
        stopMirror()
        val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager ?: run {
            stopSelf(); return
        }
        val mp = mgr.getMediaProjection(resultCode, data) ?: run {
            stopSelf(); return
        }
        projection = mp

        val wm = getSystemService(Context.WINDOW_SERVICE) as? android.view.WindowManager
        val (srcW, srcH) = if (wm != null && Build.VERSION.SDK_INT >= 30) {
            val b = wm.maximumWindowMetrics.bounds
            b.width().coerceAtLeast(360) to b.height().coerceAtLeast(640)
        } else {
            val dm = resources.displayMetrics
            dm.widthPixels.coerceAtLeast(360) to dm.heightPixels.coerceAtLeast(640)
        }
        val scale = maxWidth.toFloat() / srcW.toFloat()
        val outW = ((srcW * scale).toInt().coerceIn(240, maxWidth) / 2) * 2
        val outH = ((srcH * scale).toInt().coerceIn(320, 1440) / 2) * 2
        val dpi = (resources.displayMetrics.densityDpi * scale).toInt().coerceAtLeast(120)

        val thread = HandlerThread("san-screen-mirror").apply { start() }
        val handler = Handler(thread.looper)
        captureThread = thread
        captureHandler = handler

        mp.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                stopMirror()
                stopSelf()
            }
        }, handler)

        val reader = ImageReader.newInstance(outW, outH, PixelFormat.RGBA_8888, 3)
        imageReader = reader
        val minIntervalMs = (1000L / fps.coerceAtLeast(2))
        val syncHub = (application as? SanApp)?.model?.syncHub
        val jpegBuf = ByteArrayOutputStream(32 * 1024)
        var reusableRaw: Bitmap? = null
        var reusableCropped: Bitmap? = null
        var reusableCanvas: android.graphics.Canvas? = null
        val cropRect = android.graphics.Rect(0, 0, outW, outH)
        // Adaptive single-pass JPEG quality remembered across frames so complex screens
        // never waste 3-4 re-encode loops per frame.
        var adaptiveQuality = startQuality.coerceIn(28, 72)
        val maxB64 = Protocol.MAX_SCREEN_FRAME_BASE64 - 2048

        reader.setOnImageAvailableListener({ r ->
            val img = r.acquireLatestImage() ?: return@setOnImageAvailableListener
            try {
                val now = System.currentTimeMillis()
                if (now - lastSentMs < minIntervalMs) return@setOnImageAvailableListener
                lastSentMs = now

                val plane = img.planes[0]
                val buffer = plane.buffer
                val pixelStride = plane.pixelStride
                val rowStride = plane.rowStride
                val rowPadding = rowStride - pixelStride * outW
                val paddedW = outW + rowPadding / pixelStride
                var rawBmp = reusableRaw
                if (rawBmp == null || rawBmp.width != paddedW || rawBmp.height != outH) {
                    rawBmp?.recycle()
                    rawBmp = Bitmap.createBitmap(paddedW, outH, Bitmap.Config.ARGB_8888)
                    reusableRaw = rawBmp
                }
                rawBmp.copyPixelsFromBuffer(buffer)
                val targetBmp: Bitmap = if (paddedW == outW) {
                    rawBmp
                } else {
                    var crop = reusableCropped
                    if (crop == null || crop.width != outW || crop.height != outH) {
                        crop?.recycle()
                        crop = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
                        reusableCropped = crop
                        reusableCanvas = android.graphics.Canvas(crop)
                    }
                    reusableCanvas?.drawBitmap(rawBmp, cropRect, cropRect, null)
                    crop
                }

                val (b64, usedQ) = encodeAdaptiveJpeg(targetBmp, adaptiveQuality, maxB64, jpegBuf)
                if (b64 != null) {
                    // Track optimal quality smoothly: step up slightly when plenty of headroom remains.
                    adaptiveQuality = when {
                        usedQ < adaptiveQuality -> usedQ
                        b64.length < (maxB64 * 62) / 100 && adaptiveQuality < startQuality -> (adaptiveQuality + 2).coerceAtMost(startQuality)
                        else -> adaptiveQuality
                    }
                    syncHub?.sendScreenFrame(frameSeq.incrementAndGet(), outW, outH, b64)
                } else if (adaptiveQuality > 28) {
                    adaptiveQuality = (adaptiveQuality - 8).coerceAtLeast(28)
                }
            } catch (_: Throwable) {
                // Skip individual frame errors cleanly.
            } finally {
                img.close()
            }
        }, handler)

        virtualDisplay = mp.createVirtualDisplay(
            "SanScreenMirror",
            outW,
            outH,
            dpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            reader.surface,
            null,
            handler,
        )

        isRunning = true
        lastWidth = outW
        lastHeight = outH
        syncHub?.setScreenMirrorState(true, outW, outH, null)
    }

    private fun encodeAdaptiveJpeg(
        bitmap: Bitmap,
        initialQuality: Int,
        maxBase64Len: Int,
        out: ByteArrayOutputStream,
    ): Pair<String?, Int> {
        var q = initialQuality
        val maxRawBytes = (maxBase64Len * 3) / 4
        while (q >= 22) {
            out.reset()
            bitmap.compress(Bitmap.CompressFormat.JPEG, q, out)
            if (out.size() <= maxRawBytes) {
                val b64 = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
                if (b64.length <= maxBase64Len) return b64 to q
            }
            q -= 10
        }
        return null to initialQuality
    }

    private fun stopMirror() {
        val wasRunning = isRunning
        isRunning = false
        runCatching { virtualDisplay?.release() }
        virtualDisplay = null
        runCatching { imageReader?.close() }
        imageReader = null
        runCatching { projection?.stop() }
        projection = null
        captureThread?.quitSafely()
        captureThread = null
        captureHandler = null
        if (wasRunning) {
            (application as? SanApp)?.model?.syncHub?.setScreenMirrorState(false, 0, 0, null)
        }
    }

    private fun buildNotification(): android.app.Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL_ID, "Screen Mirroring", NotificationManager.IMPORTANCE_LOW))
        }
        val stopIntent = Intent(this, ScreenMirrorService::class.java).setAction(ACTION_STOP)
        val stopPi = PendingIntent.getService(this, 1, stopIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val openPi = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Sharing screen to Mac")
            .setContentText("SAN LAN Screen Monitor is active")
            .setOngoing(true)
            .setContentIntent(openPi)
            .addAction(0, "Stop", stopPi)
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "san_screen_mirror"
        private const val NOTIF_ID = 7901
        private const val ACTION_STOP = "id.my.sandroid.san.sync.STOP_MIRROR"
        private const val EXTRA_RESULT_CODE = "result_code"
        private const val EXTRA_RESULT_DATA = "result_data"
        private const val EXTRA_MAX_WIDTH = "max_width"
        private const val EXTRA_QUALITY = "quality"
        private const val EXTRA_FPS = "fps"

        @Volatile var isRunning = false
        @Volatile var lastWidth = 0
        @Volatile var lastHeight = 0

        fun start(context: Context, resultCode: Int, data: Intent, maxWidth: Int = 440, quality: Int = 55, fps: Int = 10) {
            val intent = Intent(context, ScreenMirrorService::class.java).apply {
                putExtra(EXTRA_RESULT_CODE, resultCode)
                putExtra(EXTRA_RESULT_DATA, data)
                putExtra(EXTRA_MAX_WIDTH, maxWidth)
                putExtra(EXTRA_QUALITY, quality)
                putExtra(EXTRA_FPS, fps)
            }
            if (Build.VERSION.SDK_INT >= 26) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            runCatching { context.stopService(Intent(context, ScreenMirrorService::class.java)) }
        }
    }
}
