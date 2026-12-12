package id.my.sandroid.san.sync

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Path
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.DisplayMetrics
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import id.my.sandroid.san.app.SanApp
import id.my.sandroid.san.link.ServerMsg
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Optional AccessibilityService enabling remote touch, swipe, navigation keys, and keyboard typing
 * from the paired Mac while Screen Monitor is active.
 */
class PhoneControlService : AccessibilityService() {
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        (application as? SanApp)?.model?.syncHub?.refreshControlReady()
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        if (instance === this) instance = null
        (application as? SanApp)?.model?.syncHub?.refreshControlReady()
        return super.onUnbind(intent)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Control-only service; does not inspect or log user events.
    }

    override fun onInterrupt() {}

    /** Physical full-screen dimensions matching MediaProjection capture (includes status & nav bars). */
    private fun physicalScreenSize(): Pair<Float, Float> {
        val wm = getSystemService(Context.WINDOW_SERVICE) as? WindowManager
        if (wm != null && Build.VERSION.SDK_INT >= 30) {
            val bounds = wm.maximumWindowMetrics.bounds
            if (bounds.width() > 0 && bounds.height() > 0) {
                return bounds.width().toFloat() to bounds.height().toFloat()
            }
        }
        val dm = DisplayMetrics()
        @Suppress("DEPRECATION")
        wm?.defaultDisplay?.getRealMetrics(dm)
        if (dm.widthPixels > 0 && dm.heightPixels > 0) {
            return dm.widthPixels.toFloat() to dm.heightPixels.toFloat()
        }
        val fallback = resources.displayMetrics
        return fallback.widthPixels.toFloat().coerceAtLeast(1f) to fallback.heightPixels.toFloat().coerceAtLeast(1f)
    }

    private fun runOnMainSync(block: () -> Boolean): Boolean {
        if (Looper.myLooper() == Looper.getMainLooper()) return block()
        val result = AtomicBoolean(false)
        val latch = CountDownLatch(1)
        mainHandler.post {
            try {
                result.set(block())
            } catch (_: Throwable) {
                result.set(false)
            } finally {
                latch.countDown()
            }
        }
        latch.await(350L, TimeUnit.MILLISECONDS)
        return result.get()
    }

    private fun performRemoteInput(msg: ServerMsg.ScreenInput): Boolean = runOnMainSync {
        val (w, h) = physicalScreenSize()

        when (msg.kind) {
            "tap" -> {
                val px = (msg.x.toFloat() * w).coerceIn(1f, w - 1f)
                val py = (msg.y.toFloat() * h).coerceIn(1f, h - 1f)
                val path = Path().apply { moveTo(px, py) }
                val gesture = GestureDescription.Builder()
                    .addStroke(GestureDescription.StrokeDescription(path, 0L, 55L))
                    .build()
                dispatchGesture(gesture, null, null)
            }
            "swipe" -> {
                val x1 = (msg.x.toFloat() * w).coerceIn(1f, w - 1f)
                val y1 = (msg.y.toFloat() * h).coerceIn(1f, h - 1f)
                val x2 = (msg.x2.toFloat() * w).coerceIn(1f, w - 1f)
                val y2 = (msg.y2.toFloat() * h).coerceIn(1f, h - 1f)
                val path = Path().apply {
                    moveTo(x1, y1)
                    if (x1 != x2 || y1 != y2) lineTo(x2, y2)
                }
                val gesture = GestureDescription.Builder()
                    .addStroke(GestureDescription.StrokeDescription(path, 0L, msg.durationMs.toLong().coerceIn(50L, 1500L)))
                    .build()
                dispatchGesture(gesture, null, null)
            }
            "key" -> when (msg.key) {
                "back" -> performGlobalAction(GLOBAL_ACTION_BACK)
                "home" -> performGlobalAction(GLOBAL_ACTION_HOME)
                "recents" -> performGlobalAction(GLOBAL_ACTION_RECENTS)
                "backspace" -> editFocusedText { current ->
                    if (current.isNotEmpty()) current.dropLast(1) else current
                }
                "enter" -> {
                    val focused = findFocusedEditable()
                    if (focused != null && Build.VERSION.SDK_INT >= 30) {
                        val ok = focused.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.id)
                        focused.recycle()
                        ok
                    } else {
                        focused?.recycle()
                        editFocusedText { it + "\n" }
                    }
                }
                else -> false
            }
            "text" -> {
                val addition = msg.text.orEmpty()
                if (addition.isEmpty()) true
                else editFocusedText(additionForPasteFallback = addition) { current -> current + addition }
            }
            else -> false
        }
    }

    private fun findFocusedEditable(): AccessibilityNodeInfo? {
        val focused = findFocus(AccessibilityNodeInfo.FOCUS_INPUT)
        if (focused != null) {
            if (focused.isEditable) return focused
            focused.recycle()
        }
        // Fallback: scan interactive windows (dialogs, Compose overlays, WebViews).
        for (win in windows.orEmpty()) {
            val root = win.root ?: continue
            val found = findFocusedEditableInTree(root)
            if (found != null) {
                if (found !== root) root.recycle()
                return found
            }
            root.recycle()
        }
        return null
    }

    private fun findFocusedEditableInTree(node: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        if (node.isEditable && node.isFocused) return node
        for (i in 0 until node.childCount) {
            val child = node.getChild(i) ?: continue
            val match = findFocusedEditableInTree(child)
            if (match != null) {
                if (match !== child) child.recycle()
                return match
            }
            child.recycle()
        }
        return null
    }

    private fun editFocusedText(
        additionForPasteFallback: String? = null,
        transform: (String) -> String,
    ): Boolean {
        val node = findFocusedEditable() ?: return false
        return try {
            val current = node.text?.toString().orEmpty()
            val hint = if (Build.VERSION.SDK_INT >= 26) node.hintText?.toString().orEmpty() else ""
            val effective = if (hint.isNotEmpty() && current == hint) "" else current
            val next = transform(effective)
            val args = Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, next)
            }
            if (node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)) {
                true
            } else if (!additionForPasteFallback.isNullOrEmpty()) {
                val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                cm?.setPrimaryClip(ClipData.newPlainText("san-remote", additionForPasteFallback))
                node.performAction(AccessibilityNodeInfo.ACTION_PASTE)
            } else {
                false
            }
        } finally {
            node.recycle()
        }
    }

    companion object {
        @Volatile private var instance: PhoneControlService? = null

        val isReady: Boolean get() = instance != null

        fun handleInput(msg: ServerMsg.ScreenInput): Boolean =
            instance?.performRemoteInput(msg) == true
    }
}
