package id.my.sandroid.san.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.ProxyInfo
import android.net.VpnService
import android.os.ParcelFileDescriptor
import id.my.sandroid.san.R
import id.my.sandroid.san.core.NotificationIds
import id.my.sandroid.san.core.SanVpnPorts
import id.my.sandroid.san.core.SanVpnState
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * Android VpnService that launches an optional bundled `libmihomo.so` engine from `nativeLibraryDir`
 * (SELinux-compliant when `jniLibs.useLegacyPackaging = true`), waits for its loopback controller,
 * and routes traffic through the local Mihomo proxy while disallowing SAN itself to avoid loops.
 */
class SanVpnService : VpnService() {
    private var vpnInterface: ParcelFileDescriptor? = null
    private var mihomoProcess: Process? = null
    private var activePort: Int = SanVpnPorts.DEFAULT.manualMixedPort
    @Volatile private var stopping = false

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopVpn()
                return START_NOT_STICKY
            }
            ACTION_SWITCH_PORT -> {
                val port = intent.getIntExtra(EXTRA_PORT, SanVpnPorts.DEFAULT.manualMixedPort)
                if (port != activePort && vpnInterface != null) {
                    activePort = port
                    establishTunnel(port)
                }
                return START_STICKY
            }
            else -> {
                activePort = intent?.getIntExtra(EXTRA_PORT, SanVpnPorts.DEFAULT.manualMixedPort)
                    ?: SanVpnPorts.DEFAULT.manualMixedPort
                startForeground(NotificationIds.VPN_ID, buildNotification("Starting SAN VPN…"))
                stopping = false
                thread(name = "san-vpn-start", isDaemon = true) { startVpnWorker() }
                return START_STICKY
            }
        }
    }

    private fun startVpnWorker() {
        val controller = SanVpnController.get(applicationContext)
        val engine = engineBinary(applicationContext)
        if (!engine.exists() || !engine.canExecute()) {
            controller.onServiceStateChanged(
                SanVpnState.ERROR,
                "Embedded Mihomo engine (libmihomo.so) is not bundled. Export config.yaml or run scripts/fetch-mihomo-android.sh before building.",
            )
            stopVpn()
            return
        }

        val vpnDir = File(filesDir, "vpn").apply { mkdirs() }
        val configFile = File(vpnDir, "config.yaml")
        if (!configFile.exists()) {
            controller.onServiceStateChanged(SanVpnState.ERROR, "config.yaml missing. Sync an account first.")
            stopVpn()
            return
        }

        try {
            stopMihomoSync()
            val proc = ProcessBuilder(
                engine.absolutePath,
                "-d",
                vpnDir.absolutePath,
                "-f",
                configFile.absolutePath,
            )
                .directory(vpnDir)
                .redirectErrorStream(true)
                .start()
            mihomoProcess = proc
            // Drain stdout/stderr so the process never blocks on a full pipe buffer; never log secrets.
            thread(name = "san-vpn-drain", isDaemon = true) {
                try {
                    proc.inputStream.use { input ->
                        val buf = ByteArray(1024)
                        while (input.read(buf) >= 0) { /* discard */ }
                    }
                } catch (_: Exception) {
                }
            }

            val readinessError = waitForControllerReady(timeoutMs = 8_000L)
            if (readinessError != null) {
                controller.onServiceStateChanged(
                    SanVpnState.ERROR,
                    "Mihomo controller did not become ready on 127.0.0.1:${SanVpnPorts.DEFAULT.controllerPort}: $readinessError",
                )
                stopVpn()
                return
            }

            if (stopping) return
            val established = establishTunnel(activePort)
            if (!established) {
                controller.onServiceStateChanged(SanVpnState.ERROR, "Failed to establish Android VPN tunnel.")
                stopVpn()
                return
            }

            updateNotification("Connected · Proxy 127.0.0.1:$activePort")
            controller.onServiceStateChanged(SanVpnState.CONNECTED, null)
            controller.onServiceConnectedAsync()
        } catch (e: Exception) {
            controller.onServiceStateChanged(SanVpnState.ERROR, e.message ?: "Failed to start SAN VPN.")
            stopVpn()
        }
    }

    private fun establishTunnel(proxyPort: Int): Boolean {
        return try {
            val prev = vpnInterface
            val builder = Builder()
                .setSession("SAN VPN")
                .addAddress("10.233.233.1", 30)
                .addRoute("0.0.0.0", 0)
                .addDisallowedApplication(packageName)
                .setHttpProxy(ProxyInfo.buildDirectProxy("127.0.0.1", proxyPort))
            val fd = builder.establish() ?: return false
            vpnInterface = fd
            try { prev?.close() } catch (_: Exception) {}
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun waitForControllerReady(timeoutMs: Long): String? {
        val deadline = System.currentTimeMillis() + timeoutMs
        val url = URL("http://127.0.0.1:${SanVpnPorts.DEFAULT.controllerPort}/version")
        var lastError: String? = null
        while (!stopping && System.currentTimeMillis() < deadline) {
            val proc = mihomoProcess
            if (proc == null || !proc.isAlive) {
                val exitCode = try { proc?.exitValue() } catch (_: Exception) { null }
                return if (exitCode != null) "process exited (code $exitCode)" else "process stopped"
            }
            try {
                val conn = (url.openConnection() as HttpURLConnection).apply {
                    connectTimeout = 1_000
                    readTimeout = 1_000
                    requestMethod = "GET"
                }
                val code = try {
                    conn.responseCode
                } finally {
                    conn.disconnect()
                }
                if (code in 200..299) return null
                lastError = "HTTP $code"
            } catch (e: Exception) {
                lastError = e.message?.takeIf { it.isNotBlank() } ?: e.javaClass.simpleName
            }
            try { Thread.sleep(250L) } catch (_: InterruptedException) { return "interrupted" }
        }
        if (stopping) return "stopped"
        return lastError ?: "timed out"
    }

    private fun stopVpn() {
        stopping = true
        stopMihomoSync()
        try { vpnInterface?.close() } catch (_: Exception) {}
        vpnInterface = null
        val controller = SanVpnController.get(applicationContext)
        if (controller.connectionState != id.my.sandroid.san.core.SanVpnState.ERROR) {
            controller.onServiceStateChanged(SanVpnState.OFF, null)
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun stopMihomoSync() {
        val proc = mihomoProcess ?: return
        mihomoProcess = null
        try {
            proc.destroy()
            if (!proc.waitFor(1, TimeUnit.SECONDS)) {
                proc.destroyForcibly()
            }
        } catch (_: Exception) {
            try { proc.destroyForcibly() } catch (_: Exception) {}
        }
    }

    override fun onRevoke() {
        stopVpn()
        super.onRevoke()
    }

    override fun onDestroy() {
        stopping = true
        stopMihomoSync()
        try { vpnInterface?.close() } catch (_: Exception) {}
        vpnInterface = null
        super.onDestroy()
    }

    private fun ensureChannel() {
        val nm = getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "SAN VPN", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Active SAN VPN connection status"
                    setShowBadge(false)
                },
            )
        }
    }

    private fun buildNotification(text: String): Notification {
        ensureChannel()
        val stopIntent = Intent(this, SanVpnService::class.java).apply { action = ACTION_STOP }
        val stopPending = PendingIntent.getService(
            this,
            NotificationIds.requestCode("vpn:stop"),
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_sandroid)
            .setContentTitle("SAN VPN")
            .setContentText(text)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, "Disconnect", stopPending).build())
            .build()
    }

    private fun updateNotification(text: String) {
        getSystemService(NotificationManager::class.java).notify(NotificationIds.VPN_ID, buildNotification(text))
    }

    companion object {
        const val ACTION_START = "id.my.sandroid.san.vpn.START"
        const val ACTION_STOP = "id.my.sandroid.san.vpn.STOP"
        const val ACTION_SWITCH_PORT = "id.my.sandroid.san.vpn.SWITCH_PORT"
        const val EXTRA_PORT = "proxy_port"
        private const val CHANNEL_ID = "san_vpn"

        fun engineBinary(context: Context): File =
            File(context.applicationInfo.nativeLibraryDir, "libmihomo.so")

        fun hasEmbeddedEngine(context: Context): Boolean {
            val file = engineBinary(context)
            return file.exists() && file.canExecute()
        }

        fun start(context: Context, port: Int) {
            val intent = Intent(context, SanVpnService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_PORT, port)
            }
            context.startForegroundService(intent)
        }

        fun switchPort(context: Context, port: Int) {
            val intent = Intent(context, SanVpnService::class.java).apply {
                action = ACTION_SWITCH_PORT
                putExtra(EXTRA_PORT, port)
            }
            context.startService(intent)
        }

        fun stop(context: Context) {
            val intent = Intent(context, SanVpnService::class.java).apply { action = ACTION_STOP }
            context.startService(intent)
        }
    }
}
