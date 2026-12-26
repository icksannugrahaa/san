package id.my.sandroid.san.ui

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import id.my.sandroid.san.app.SanVpnController
import id.my.sandroid.san.core.SanVpnAccount
import id.my.sandroid.san.core.SanVpnAccountMode
import id.my.sandroid.san.core.SanVpnMode
import id.my.sandroid.san.core.SanVpnNodeLocalizer
import id.my.sandroid.san.core.SanVpnProxyNode
import id.my.sandroid.san.core.SanVpnState
import id.my.sandroid.san.core.Spacing
import id.my.sandroid.san.core.TypeScale
import java.util.Locale

private enum class VpnTab { CONNECTION, ACCOUNTS }

@Composable
fun SanVpnScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val vpn = remember { SanVpnController.get(context) }
    val t = tokens()
    val isID = remember {
        val lang = Locale.getDefault().language.lowercase(Locale.ROOT)
        lang == "id" || lang == "in"
    }

    var activeTab by remember { mutableStateOf(VpnTab.CONNECTION) }
    var searchQuery by remember { mutableStateOf("") }

    var editingId by remember { mutableStateOf<String?>(null) }
    var formMode by remember { mutableStateOf(SanVpnAccountMode.CLOUDFLARE_WORKER) }
    var formLabel by remember { mutableStateOf("") }
    var formAccountId by remember { mutableStateOf("") }
    var formWorkerName by remember { mutableStateOf("san-warp") }
    var formApiToken by remember { mutableStateOf("") }
    var formSubUrl by remember { mutableStateOf("") }
    var formEnabled by remember { mutableStateOf(true) }

    fun resetForm() {
        editingId = null
        formMode = SanVpnAccountMode.CLOUDFLARE_WORKER
        formLabel = ""
        formAccountId = ""
        formWorkerName = "san-warp"
        formApiToken = ""
        formSubUrl = ""
        formEnabled = true
    }

    val vpnPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { result ->
        if (result.resultCode == Activity.RESULT_OK) {
            vpn.startAfterSync()
        }
    }

    fun toggleVpn() {
        if (vpn.connectionState.isActive) {
            vpn.stop()
        } else if (!vpn.connectionState.isBusy) {
            if (!vpn.hasEmbeddedEngine) {
                vpn.startAfterSync()
                return
            }
            val prep = VpnService.prepare(context)
            if (prep != null) {
                vpnPermissionLauncher.launch(prep)
            } else {
                vpn.startAfterSync()
            }
        }
    }

    fun shareConfig() {
        val uri = vpn.exportConfigUri() ?: return
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "SAN VPN config.yaml")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(intent, "Share config.yaml"))
    }

    Column(Modifier.fillMaxSize().padding(horizontal = Gutter)) {
        ScreenTitle(
            title = "SAN VPN",
            onBack = onBack,
            trailing = {
                Chip(
                    text = when {
                        vpn.connectionState.isActive -> if (isID) "Aktif" else "Active"
                        vpn.connectionState.isBusy -> "…"
                        else -> if (isID) "Siaga" else "Standby"
                    },
                    tint = if (vpn.connectionState.isActive) t.online.c() else t.textDim.c(),
                )
            },
        )

        // Top segmented switcher: VPN | Akun (N)
        Row(
            Modifier.fillMaxWidth()
                .padding(top = 4.dp, bottom = 10.dp)
                .clip(CircleShape)
                .background(t.panel.c())
                .border(1.dp, t.line.c(), CircleShape)
                .padding(4.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            SegmentedTabButton(
                label = if (isID) "Koneksi" else "VPN",
                selected = activeTab == VpnTab.CONNECTION,
                modifier = Modifier.weight(1f),
                onClick = { activeTab = VpnTab.CONNECTION },
            )
            SegmentedTabButton(
                label = if (isID) "Akun (${vpn.accounts.size})" else "Accounts (${vpn.accounts.size})",
                selected = activeTab == VpnTab.ACCOUNTS,
                modifier = Modifier.weight(1f),
                onClick = { activeTab = VpnTab.ACCOUNTS },
            )
        }

        if (activeTab == VpnTab.CONNECTION) {
            ConnectionTab(
                vpn = vpn,
                isID = isID,
                searchQuery = searchQuery,
                onSearchChange = { searchQuery = it },
                onToggleVpn = { toggleVpn() },
                onShareConfig = { shareConfig() },
                onOpenAccounts = { activeTab = VpnTab.ACCOUNTS },
            )
        } else {
            AccountsTab(
                vpn = vpn,
                isID = isID,
                editingId = editingId,
                formMode = formMode,
                onFormMode = { formMode = it },
                formLabel = formLabel,
                onFormLabel = { formLabel = it },
                formAccountId = formAccountId,
                onFormAccountId = { formAccountId = it },
                formWorkerName = formWorkerName,
                onFormWorkerName = { formWorkerName = it },
                formApiToken = formApiToken,
                onFormApiToken = { formApiToken = it },
                formSubUrl = formSubUrl,
                onFormSubUrl = { formSubUrl = it },
                formEnabled = formEnabled,
                onFormEnabled = { formEnabled = it },
                onEdit = { acct ->
                    editingId = acct.id
                    formMode = acct.mode
                    formLabel = acct.label
                    formAccountId = acct.accountId
                    formWorkerName = acct.workerName
                    formApiToken = ""
                    formSubUrl = ""
                    formEnabled = acct.enabled
                },
                onReset = { resetForm() },
            )
        }
    }
}

@Composable
private fun SegmentedTabButton(
    label: String,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val t = tokens()
    val reduced = reducedMotion()
    val bg by animateColorAsState(
        targetValue = if (selected) t.primaryButton.c() else t.panel.c(),
        animationSpec = if (reduced) snap() else tween(180),
        label = "tabBg",
    )
    val fg = if (selected) t.onPrimaryButton.c() else t.textDim.c()
    Box(
        modifier
            .heightIn(min = Spacing.MIN_TOUCH.dp)
            .clip(CircleShape)
            .background(bg)
            .clickable(role = Role.Tab, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            label,
            style = TypeScale.BODY.style(fg).copy(fontWeight = FontWeight.SemiBold),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

// MARK: - Connection Tab

@Composable
private fun ConnectionTab(
    vpn: SanVpnController,
    isID: Boolean,
    searchQuery: String,
    onSearchChange: (String) -> Unit,
    onToggleVpn: () -> Unit,
    onShareConfig: () -> Unit,
    onOpenAccounts: () -> Unit,
) {
    val t = tokens()
    val reduced = reducedMotion()

    val heroWash = when (vpn.connectionState) {
        SanVpnState.CONNECTED -> t.online.c()
        SanVpnState.ERROR -> t.danger.c()
        else -> null
    }
    val ringColor by animateColorAsState(
        targetValue = when (vpn.connectionState) {
            SanVpnState.CONNECTED -> t.online.c()
            SanVpnState.ERROR -> t.danger.c()
            SanVpnState.STARTING, SanVpnState.STOPPING -> t.textDim.c()
            SanVpnState.OFF -> t.line.c()
        },
        animationSpec = if (reduced) snap() else tween(220),
        label = "powerRing",
    )
    val powerBg by animateColorAsState(
        targetValue = if (vpn.connectionState.isActive) t.primaryButton.c() else t.panel2.c(),
        animationSpec = if (reduced) snap() else tween(220),
        label = "powerBg",
    )
    val powerFg = if (vpn.connectionState.isActive) t.onPrimaryButton.c() else t.text.c()

    val vpnGateCount = remember(vpn.nodes) { vpn.nodes.count { !it.isDirectWarp } }
    val filteredNodes = remember(vpn.displayedNodes, searchQuery) {
        val q = searchQuery.trim().lowercase(Locale.ROOT)
        if (q.isEmpty()) vpn.displayedNodes
        else vpn.displayedNodes.filter {
            it.localizedName.lowercase(Locale.ROOT).contains(q) ||
                it.countryCode?.lowercase(Locale.ROOT)?.contains(q) == true
        }
    }

    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        // 1. Hero Connection Card
        item {
            Panel(wash = heroWash) {
                Column(
                    Modifier.fillMaxWidth().padding(horizontal = Spacing.INSIDE.dp, vertical = 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    // Tactile circular power button
                    val powerLabel = when (vpn.connectionState) {
                        SanVpnState.CONNECTED -> if (isID) "Matikan VPN" else "Disconnect VPN"
                        SanVpnState.STARTING, SanVpnState.STOPPING -> if (isID) "Memproses" else "Working"
                        SanVpnState.OFF, SanVpnState.ERROR -> if (isID) "Nyalakan VPN" else "Connect VPN"
                    }
                    Box(
                        Modifier
                            .size(100.dp)
                            .clip(CircleShape)
                            .background(ringColor.copy(alpha = if (vpn.connectionState.isActive) 0.22f else 0.14f))
                            .border(2.dp, ringColor, CircleShape),
                        contentAlignment = Alignment.Center,
                    ) {
                        Box(
                            Modifier
                                .alpha(if (vpn.connectionState.isBusy) 0.65f else 1f)
                                .heightIn(min = Spacing.MIN_TOUCH.dp)
                                .size(80.dp)
                                .clip(CircleShape)
                                .background(powerBg)
                                .clickable(enabled = !vpn.connectionState.isBusy, role = Role.Button, onClick = onToggleVpn)
                                .semantics { contentDescription = powerLabel },
                            contentAlignment = Alignment.Center,
                        ) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                Text(
                                    when (vpn.connectionState) {
                                        SanVpnState.CONNECTED -> "ON"
                                        SanVpnState.STARTING, SanVpnState.STOPPING -> "…"
                                        SanVpnState.OFF, SanVpnState.ERROR -> "OFF"
                                    },
                                    fontSize = 20.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = powerFg,
                                )
                                Text(
                                    when (vpn.connectionState) {
                                        SanVpnState.CONNECTED -> if (isID) "Terhubung" else "Connected"
                                        SanVpnState.STARTING -> if (isID) "Mulai…" else "Starting…"
                                        SanVpnState.STOPPING -> if (isID) "Berhenti…" else "Stopping…"
                                        SanVpnState.ERROR -> "Tap"
                                        SanVpnState.OFF -> if (isID) "Ketuk" else "Tap"
                                    },
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = powerFg.copy(alpha = 0.85f),
                                )
                            }
                        }
                    }

                    val headline = when (vpn.connectionState) {
                        SanVpnState.CONNECTED -> if (isID) "Koneksi Terlindungi" else "Protected Connection"
                        SanVpnState.STARTING -> if (isID) "Menyiapkan Tunnel…" else "Preparing Tunnel…"
                        SanVpnState.STOPPING -> if (isID) "Memutus Koneksi…" else "Disconnecting…"
                        SanVpnState.ERROR -> if (isID) "Perlu Perhatian" else "Needs Attention"
                        SanVpnState.OFF -> if (isID) "VPN Tidak Aktif" else "VPN is Off"
                    }
                    Text(
                        headline,
                        style = TypeScale.HEADLINE.style(t.text.c()),
                        textAlign = TextAlign.Center,
                    )

                    // Live exit chip when connected
                    val info = vpn.exitInfo
                    if (vpn.connectionState.isActive && info != null) {
                        val flag = if (info.countryCode.isEmpty()) "🌐" else SanVpnNodeLocalizer.flagEmoji(info.countryCode)
                        val country = if (info.countryCode.isEmpty()) "WARP"
                        else Locale("", info.countryCode).getDisplayCountry(Locale.getDefault()).ifBlank { info.countryCode }
                        Chip(text = "$flag $country · ${info.ip}", tint = t.online.c())
                    } else {
                        val modeDesc = when (vpn.mode) {
                            SanVpnMode.DIRECT_WARP -> if (isID) "Mode: Direct WARP (Cepat & Aman)" else "Mode: Direct WARP (Fast & Safe)"
                            SanVpnMode.VPN_GATE_MANUAL -> {
                                val current = vpn.nodes.firstOrNull { it.rawName == vpn.selectedExitNode }
                                if (current != null) "${current.flag} ${current.localizedName}"
                                else if (isID) "Mode: VPN Gate (Pilih Negara)" else "Mode: VPN Gate (Pick Country)"
                            }
                            SanVpnMode.VPN_GATE_AUTO_ROTATE -> if (isID) "Mode: Auto-Rotate IP" else "Mode: Auto-Rotate IP"
                        }
                        Chip(text = modeDesc)
                    }

                    // Contextual message or helpful note
                    vpn.statusMessage?.takeIf { it.isNotBlank() }?.let { msg ->
                        Text(
                            msg,
                            style = TypeScale.SECONDARY.style(
                                if (vpn.connectionState == SanVpnState.ERROR) t.danger.c() else t.textDim.c(),
                            ),
                            textAlign = TextAlign.Center,
                            modifier = Modifier.padding(horizontal = 8.dp),
                        )
                    }
                }
            }
        }

        // 2. Friendly onboarding card when no account exists yet
        if (vpn.accounts.isEmpty()) {
            item {
                Panel {
                    Column(
                        Modifier.fillMaxWidth().padding(Spacing.INSIDE.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text(
                            if (isID) "Mulai dalam 3 Langkah" else "Get Started in 3 Steps",
                            style = TypeScale.BODY.style(t.text.c()).copy(fontWeight = FontWeight.SemiBold),
                        )
                        SetupStepRow("1", if (isID) "Tambah akun Cloudflare Worker atau URL /sub manual." else "Add a Cloudflare Worker account or manual /sub URL.")
                        SetupStepRow("2", if (isID) "Tekan Deploy & Init (otomatis daftar WARP) lalu Sync." else "Tap Deploy & Init (auto-registers WARP) then Sync.")
                        SetupStepRow("3", if (isID) "Kembali ke tab Koneksi lalu tekan tombol OFF → ON." else "Return here and tap the circular OFF button.")
                        Spacer(Modifier.height(2.dp))
                        PillButton(
                            text = if (isID) "Tambah Akun Sekarang" else "Add Account Now",
                            onClick = onOpenAccounts,
                            modifier = Modifier.fillMaxWidth(),
                            kind = PillKind.PRIMARY,
                        )
                    }
                }
            }
        }

        // 3. Descriptive Mode Selector
        item {
            SectionHeading(if (isID) "Mode Koneksi" else "Connection Mode")
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                ModeOptionCard(
                    emoji = "⚡",
                    title = "Direct WARP",
                    subtitle = if (isID) "Paling cepat & stabil — cocok untuk harian & banking." else "Fastest & most reliable — best for daily use & banking.",
                    selected = vpn.mode == SanVpnMode.DIRECT_WARP,
                    onClick = { vpn.updateMode(SanVpnMode.DIRECT_WARP) },
                )
                ModeOptionCard(
                    emoji = "🌍",
                    title = if (isID) "VPN Gate (Pilih Negara)" else "VPN Gate (Pick Country)",
                    subtitle = if (isID) "2-hop WARP → relay residensial/datacenter pilihanmu." else "2-hop WARP → choose a residential or datacenter relay.",
                    badge = if (vpnGateCount > 0) "$vpnGateCount" else null,
                    selected = vpn.mode == SanVpnMode.VPN_GATE_MANUAL,
                    onClick = { vpn.updateMode(SanVpnMode.VPN_GATE_MANUAL) },
                )
                ModeOptionCard(
                    emoji = "🔄",
                    title = if (isID) "VPN Gate Auto-Rotate" else "VPN Gate Auto-Rotate",
                    subtitle = if (isID) "Merotasi IP keluar otomatis (round-robin)." else "Automatically rotates exit IP (round-robin).",
                    selected = vpn.mode == SanVpnMode.VPN_GATE_AUTO_ROTATE,
                    onClick = { vpn.updateMode(SanVpnMode.VPN_GATE_AUTO_ROTATE) },
                )
            }
        }

        // 4. Calm safety note when using public VPN Gate relays
        if (vpn.mode.usesVpnGate) {
            item {
                Box(
                    Modifier.fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(t.danger.c().copy(alpha = 0.10f))
                        .border(1.dp, t.danger.c().copy(alpha = 0.35f), RoundedCornerShape(14.dp))
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                ) {
                    Text(
                        if (isID) {
                            "Catatan keamanan: VPN Gate memakai relay sukarelawan publik. Hindari banking/login sensitif; gunakan Direct WARP untuk harian."
                        } else {
                            "Safety note: VPN Gate uses public volunteer relays. Avoid banking or sensitive logins; use Direct WARP for daily use."
                        },
                        style = TypeScale.SECONDARY.style(t.text.c()),
                    )
                }
            }
        }

        // 5. Contextual Mode Actions / Server List
        when (vpn.mode) {
            SanVpnMode.DIRECT_WARP -> {
                item {
                    SectionHeading(if (isID) "Aksi Cepat" else "Quick Actions")
                    Panel {
                        Column(
                            Modifier.fillMaxWidth().padding(Spacing.INSIDE.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Text(
                                if (isID) {
                                    "Trafik keluar langsung melalui Cloudflare WARP terdekat. Tekan Sync untuk memperbarui daftar server."
                                } else {
                                    "Traffic exits directly via the nearest Cloudflare WARP edge. Tap Sync to refresh servers."
                                },
                                style = TypeScale.SECONDARY.style(t.textDim.c()),
                            )
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                PillButton(
                                    text = if (vpn.isSyncing) "Sync…" else "Sync Node",
                                    onClick = { vpn.syncAndReload() },
                                    modifier = Modifier.weight(1f),
                                    kind = PillKind.PRIMARY,
                                    enabled = !vpn.isSyncing,
                                )
                                if (vpn.hasConfigFile) {
                                    PillButton(
                                        text = "Export YAML",
                                        onClick = onShareConfig,
                                        kind = PillKind.SECONDARY,
                                        sidePadding = 14.dp,
                                    )
                                }
                            }
                        }
                    }
                }
            }

            SanVpnMode.VPN_GATE_AUTO_ROTATE -> {
                item {
                    SectionHeading(if (isID) "Rotasi Otomatis" else "Auto-Rotate Pool")
                    Panel {
                        Column(
                            Modifier.fillMaxWidth().padding(Spacing.INSIDE.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Text(
                                    if (isID) "$vpnGateCount relay tersedia untuk rotasi" else "$vpnGateCount relays ready for rotation",
                                    Modifier.weight(1f),
                                    style = TypeScale.BODY.style(t.text.c()).copy(fontWeight = FontWeight.SemiBold),
                                )
                                Chip(text = "round-robin")
                            }
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                PillButton(
                                    text = if (vpn.isTestingLatency) "…" else if (isID) "Uji Latency" else "Latency",
                                    onClick = { vpn.testLatencies() },
                                    modifier = Modifier.weight(1f),
                                    enabled = !vpn.isTestingLatency,
                                    sidePadding = 10.dp,
                                )
                                PillButton(
                                    text = if (vpn.isSyncing) "…" else "Sync",
                                    onClick = { vpn.syncAndReload() },
                                    kind = PillKind.PRIMARY,
                                    enabled = !vpn.isSyncing,
                                    sidePadding = 14.dp,
                                )
                                if (vpn.hasConfigFile) {
                                    PillButton(
                                        text = "YAML",
                                        onClick = onShareConfig,
                                        sidePadding = 12.dp,
                                    )
                                }
                            }
                        }
                    }
                }
            }

            SanVpnMode.VPN_GATE_MANUAL -> {
                item {
                    Row(
                        Modifier.fillMaxWidth().padding(top = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        SectionHeading(
                            if (isID) "Pilih Server Keluar" else "Choose Exit Server",
                            modifier = Modifier.weight(1f),
                        )
                        Chip(text = "${filteredNodes.size}")
                    }
                }

                item {
                    OutlinedTextField(
                        value = searchQuery,
                        onValueChange = onSearchChange,
                        placeholder = {
                            Text(
                                if (isID) "Cari negara (mis. Jepang, Korea)…" else "Search country (e.g. Japan, Korea)…",
                                color = t.textFaint.c(),
                            )
                        },
                        singleLine = true,
                        shape = RoundedCornerShape(14.dp),
                        colors = OutlinedTextFieldDefaults.colors(
                            focusedContainerColor = t.panel.c(),
                            unfocusedContainerColor = t.panel.c(),
                            focusedBorderColor = t.online.c(),
                            unfocusedBorderColor = t.line.c(),
                            focusedTextColor = t.text.c(),
                            unfocusedTextColor = t.text.c(),
                            cursorColor = t.online.c(),
                        ),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }

                item {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        PillButton(
                            text = if (vpn.isTestingLatency) "…" else if (isID) "Uji Latency" else "Latency",
                            onClick = { vpn.testLatencies() },
                            modifier = Modifier.weight(1f),
                            enabled = !vpn.isTestingLatency,
                            sidePadding = 6.dp,
                        )
                        PillButton(
                            text = if (isID) (if (vpn.onlyAlive) "✓ Hidup" else "Hidup saja") else (if (vpn.onlyAlive) "✓ Alive" else "Alive only"),
                            onClick = { vpn.toggleOnlyAlive() },
                            modifier = Modifier.weight(1f),
                            kind = if (vpn.onlyAlive) PillKind.PRIMARY else PillKind.SECONDARY,
                            sidePadding = 6.dp,
                        )
                        PillButton(
                            text = if (vpn.isSyncing) "…" else "Sync",
                            onClick = { vpn.syncAndReload() },
                            enabled = !vpn.isSyncing,
                            sidePadding = 10.dp,
                        )
                        if (vpn.hasConfigFile) {
                            PillButton(
                                text = "YAML",
                                onClick = onShareConfig,
                                sidePadding = 10.dp,
                            )
                        }
                    }
                }

                if (filteredNodes.isEmpty()) {
                    item {
                        Panel {
                            Box(Modifier.fillMaxWidth().padding(20.dp), contentAlignment = Alignment.Center) {
                                Text(
                                    when {
                                        searchQuery.isNotBlank() -> if (isID) "Tidak ada negara yang cocok." else "No matching countries."
                                        vpn.onlyAlive -> if (isID) "Belum ada server hidup. Nyalakan VPN lalu tekan Uji Latency." else "No alive servers yet. Turn VPN ON and run Latency."
                                        else -> if (isID) "Belum ada server. Buka tab Akun lalu Sync." else "No servers yet. Open Accounts and Sync."
                                    },
                                    style = TypeScale.SECONDARY.style(t.textDim.c()),
                                    textAlign = TextAlign.Center,
                                )
                            }
                        }
                    }
                } else {
                    items(filteredNodes, key = { it.rawName }) { node ->
                        NodeRow(
                            node = node,
                            selected = node.rawName == vpn.selectedExitNode,
                            isID = isID,
                            onClick = { vpn.selectExitNode(node.rawName) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun SetupStepRow(number: String, text: String) {
    val t = tokens()
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(
            Modifier.size(22.dp).clip(CircleShape).background(t.primaryButton.c().copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center,
        ) {
            Text(number, fontSize = 11.sp, fontWeight = FontWeight.Bold, color = t.online.c())
        }
        Text(text, style = TypeScale.SECONDARY.style(t.textDim.c()), modifier = Modifier.weight(1f))
    }
}

@Composable
private fun ModeOptionCard(
    emoji: String,
    title: String,
    subtitle: String,
    badge: String? = null,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val t = tokens()
    val shape = RoundedCornerShape(16.dp)
    val bg = if (selected) t.primaryButton.c().copy(alpha = 0.14f) else t.panel.c()
    val border = if (selected) t.online.c().copy(alpha = 0.7f) else t.line.c()
    Row(
        Modifier.fillMaxWidth()
            .heightIn(min = Spacing.MIN_TOUCH.dp)
            .clip(shape)
            .background(bg)
            .border(if (selected) 1.5.dp else 1.dp, border, shape)
            .clickable(role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier.size(38.dp).clip(RoundedCornerShape(11.dp)).background(t.panel2.c()),
            contentAlignment = Alignment.Center,
        ) {
            Text(emoji, fontSize = 18.sp)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    title,
                    style = TypeScale.BODY.style(if (selected) t.online.c() else t.text.c()).copy(fontWeight = FontWeight.SemiBold),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                badge?.let { Chip(text = it, tint = if (selected) t.online.c() else t.textDim.c()) }
            }
            Text(
                subtitle,
                style = TypeScale.SECONDARY.style(t.textDim.c()),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Box(
            Modifier.size(20.dp).clip(CircleShape)
                .border(2.dp, if (selected) t.online.c() else t.line.c(), CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            if (selected) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(t.online.c()))
            }
        }
    }
}

@Composable
private fun NodeRow(
    node: SanVpnProxyNode,
    selected: Boolean,
    isID: Boolean,
    onClick: () -> Unit,
) {
    val t = tokens()
    val shape = RoundedCornerShape(14.dp)
    val bg = if (selected) t.primaryButton.c().copy(alpha = 0.14f) else t.panel.c()
    val border = if (selected) t.online.c().copy(alpha = 0.65f) else t.line.c()
    Row(
        Modifier.fillMaxWidth()
            .heightIn(min = Spacing.MIN_TOUCH.dp)
            .clip(shape)
            .background(bg)
            .border(if (selected) 1.5.dp else 1.dp, border, shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(node.flag, fontSize = 20.sp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                node.localizedName,
                style = TypeScale.BODY.style(if (selected) t.online.c() else t.text.c()).copy(
                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                ),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            node.isResidential?.let { isRes ->
                Text(
                    if (isRes) (if (isID) "Residensial" else "Residential") else "Datacenter",
                    style = TypeScale.SECONDARY.style(if (isRes) t.online.c() else t.textDim.c()),
                )
            }
        }
        node.delayMs?.let { delay ->
            val color = when {
                delay < 0 -> t.danger.c()
                delay < 250 -> t.online.c()
                delay < 600 -> t.textDim.c()
                else -> t.danger.c()
            }
            Chip(text = if (delay >= 0) "$delay ms" else "timeout", tint = color)
        }
        if (selected) {
            Text("✓", style = TypeScale.BODY.style(t.online.c()).copy(fontWeight = FontWeight.Bold))
        }
    }
}

// MARK: - Accounts Tab

@Composable
private fun AccountsTab(
    vpn: SanVpnController,
    isID: Boolean,
    editingId: String?,
    formMode: SanVpnAccountMode,
    onFormMode: (SanVpnAccountMode) -> Unit,
    formLabel: String,
    onFormLabel: (String) -> Unit,
    formAccountId: String,
    onFormAccountId: (String) -> Unit,
    formWorkerName: String,
    onFormWorkerName: (String) -> Unit,
    formApiToken: String,
    onFormApiToken: (String) -> Unit,
    formSubUrl: String,
    onFormSubUrl: (String) -> Unit,
    formEnabled: Boolean,
    onFormEnabled: (Boolean) -> Unit,
    onEdit: (SanVpnAccount) -> Unit,
    onReset: () -> Unit,
) {
    val t = tokens()
    val fieldColors = OutlinedTextFieldDefaults.colors(
        focusedContainerColor = t.panel2.c(),
        unfocusedContainerColor = t.panel2.c(),
        focusedBorderColor = t.online.c(),
        unfocusedBorderColor = t.line.c(),
        focusedTextColor = t.text.c(),
        unfocusedTextColor = t.text.c(),
        cursorColor = t.online.c(),
    )

    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (vpn.accounts.isNotEmpty()) {
            item { SectionHeading(if (isID) "Akun Tersimpan" else "Saved Accounts") }
            items(vpn.accounts, key = { it.id }) { acct ->
                Panel(wash = if (acct.initialized && acct.enabled) t.online.c() else null) {
                    Column(
                        Modifier.fillMaxWidth().padding(Spacing.INSIDE.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            StateDot(if (acct.initialized) t.online.c() else t.textDim.c())
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(
                                    acct.label,
                                    style = TypeScale.BODY.style(t.text.c()).copy(fontWeight = FontWeight.SemiBold),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Chip(text = if (acct.mode == SanVpnAccountMode.CLOUDFLARE_WORKER) "CF Worker" else "Manual /sub")
                                    Chip(
                                        text = if (acct.initialized) {
                                            if (isID) "Siap dipakai" else "Ready"
                                        } else {
                                            if (isID) "Perlu Deploy" else "Needs Deploy"
                                        },
                                        tint = if (acct.initialized) t.online.c() else t.textDim.c(),
                                    )
                                }
                            }
                            SanSwitch(
                                checked = acct.enabled,
                                onChange = { vpn.toggleAccountEnabled(acct.id) },
                                label = acct.label,
                            )
                        }
                        if (acct.workerUrl.isNotBlank()) {
                            Text(
                                acct.workerUrl,
                                style = TypeScale.SECONDARY.style(t.textDim.c()).copy(fontFamily = FontFamily.Monospace),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        acct.lastError?.takeIf { it.isNotEmpty() }?.let { err ->
                            Text(err, style = TypeScale.SECONDARY.style(t.danger.c()))
                        }
                        RowDivider()
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            if (acct.mode == SanVpnAccountMode.CLOUDFLARE_WORKER) {
                                val deploying = vpn.deployingAccountId == acct.id
                                PillButton(
                                    text = if (deploying) "Deploying…" else "Deploy & Init",
                                    onClick = { vpn.deployAndInitialize(acct.id) },
                                    kind = PillKind.PRIMARY,
                                    enabled = vpn.deployingAccountId == null,
                                    sidePadding = 12.dp,
                                )
                            }
                            PillButton(
                                text = "Sync",
                                onClick = { vpn.syncAndReload() },
                                kind = PillKind.SECONDARY,
                                sidePadding = 12.dp,
                            )
                            Spacer(Modifier.weight(1f))
                            TextButton(onClick = { onEdit(acct) }) { Text("Edit") }
                            TextButton(onClick = { vpn.deleteAccount(acct.id) }) {
                                Text(if (isID) "Hapus" else "Delete", color = t.danger.c())
                            }
                        }
                    }
                }
            }
        }

        item {
            SectionHeading(
                if (editingId == null) (if (isID) "Tambah Akun Baru" else "Add New Account")
                else (if (isID) "Edit Akun" else "Edit Account"),
            )
            Panel {
                Column(
                    Modifier.fillMaxWidth().padding(Spacing.INSIDE.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        PillButton(
                            "CF Worker",
                            onClick = { onFormMode(SanVpnAccountMode.CLOUDFLARE_WORKER) },
                            modifier = Modifier.weight(1f),
                            kind = if (formMode == SanVpnAccountMode.CLOUDFLARE_WORKER) PillKind.PRIMARY else PillKind.SECONDARY,
                        )
                        PillButton(
                            "Manual /sub",
                            onClick = { onFormMode(SanVpnAccountMode.MANUAL_SUB) },
                            modifier = Modifier.weight(1f),
                            kind = if (formMode == SanVpnAccountMode.MANUAL_SUB) PillKind.PRIMARY else PillKind.SECONDARY,
                        )
                    }
                    Text(
                        if (formMode == SanVpnAccountMode.CLOUDFLARE_WORKER) {
                            if (isID) "Izin minimum API Token: Workers Scripts (Edit), Workers KV Storage (Edit), Account Settings (Read)."
                            else "Minimum API Token scopes: Workers Scripts (Edit), Workers KV Storage (Edit), Account Settings (Read)."
                        } else {
                            if (isID) "Tempelkan URL /sub dari Worker yang sudah aktif. Disimpan terenkripsi di Android Keystore."
                            else "Paste a /sub URL from an existing Worker. Stored encrypted in Android Keystore."
                        },
                        style = TypeScale.SECONDARY.style(t.textDim.c()),
                    )
                    OutlinedTextField(
                        value = formLabel,
                        onValueChange = onFormLabel,
                        label = { Text(if (isID) "Label (mis. Akun Utama)" else "Label (e.g. Main Account)") },
                        singleLine = true,
                        shape = RoundedCornerShape(12.dp),
                        colors = fieldColors,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    if (formMode == SanVpnAccountMode.CLOUDFLARE_WORKER) {
                        OutlinedTextField(
                            value = formAccountId,
                            onValueChange = onFormAccountId,
                            label = { Text("Cloudflare Account ID") },
                            singleLine = true,
                            shape = RoundedCornerShape(12.dp),
                            colors = fieldColors,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        OutlinedTextField(
                            value = formWorkerName,
                            onValueChange = onFormWorkerName,
                            label = { Text("Worker Name") },
                            singleLine = true,
                            shape = RoundedCornerShape(12.dp),
                            colors = fieldColors,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        OutlinedTextField(
                            value = formApiToken,
                            onValueChange = onFormApiToken,
                            label = {
                                Text(
                                    if (editingId != null) {
                                        if (isID) "API Token (kosongkan jika tidak diubah)" else "API Token (keep if empty)"
                                    } else "API Token",
                                )
                            },
                            singleLine = true,
                            visualTransformation = PasswordVisualTransformation(),
                            shape = RoundedCornerShape(12.dp),
                            colors = fieldColors,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    } else {
                        OutlinedTextField(
                            value = formSubUrl,
                            onValueChange = onFormSubUrl,
                            label = {
                                Text(
                                    if (editingId != null) {
                                        if (isID) "URL /sub (kosongkan jika tidak diubah)" else "/sub URL (keep if empty)"
                                    } else "Subscription /sub URL",
                                )
                            },
                            singleLine = true,
                            visualTransformation = PasswordVisualTransformation(),
                            shape = RoundedCornerShape(12.dp),
                            colors = fieldColors,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(if (isID) "Aktifkan akun" else "Enable account", style = TypeScale.BODY.style(t.text.c()))
                        Spacer(Modifier.width(8.dp))
                        SanSwitch(
                            checked = formEnabled,
                            onChange = onFormEnabled,
                            label = if (isID) "Aktifkan akun" else "Enable account",
                        )
                        Spacer(Modifier.weight(1f))
                        if (editingId != null) {
                            TextButton(onClick = onReset) { Text(if (isID) "Batal" else "Cancel") }
                        }
                        PillButton(
                            if (isID) "Simpan" else "Save",
                            onClick = {
                                vpn.saveAccount(
                                    id = editingId,
                                    label = formLabel,
                                    mode = formMode,
                                    accountId = formAccountId,
                                    workerName = formWorkerName,
                                    apiToken = formApiToken,
                                    manualSubUrl = formSubUrl,
                                    enabled = formEnabled,
                                )
                                onReset()
                            },
                            kind = PillKind.PRIMARY,
                        )
                    }
                }
            }
        }

        item {
            SectionHeading(if (isID) "Preferensi" else "Preferences")
            Panel {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = Spacing.INSIDE.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(if (isID) "Aktifkan IPv6 WARP" else "Enable WARP IPv6", style = TypeScale.BODY.style(t.text.c()))
                        Text(
                            if (isID) "Biarkan mati jika jaringan seluler hanya IPv4." else "Keep off on IPv4-only mobile networks.",
                            style = TypeScale.SECONDARY.style(t.textDim.c()),
                        )
                    }
                    SanSwitch(
                        checked = vpn.ipv6Enabled,
                        onChange = { vpn.updateIpv6(it) },
                        label = if (isID) "Aktifkan IPv6 WARP" else "Enable WARP IPv6",
                    )
                }
            }
        }
    }
}
