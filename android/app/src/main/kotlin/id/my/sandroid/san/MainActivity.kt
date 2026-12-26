package id.my.sandroid.san

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.WindowManager
import android.os.SystemClock
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import android.media.projection.MediaProjectionManager
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items as gridItems
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.foundation.lazy.rememberLazyListState
import kotlinx.coroutines.launch
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.runtime.SideEffect
import androidx.core.view.WindowCompat
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import id.my.sandroid.san.app.AppModel
import id.my.sandroid.san.app.BiometricGate
import id.my.sandroid.san.app.SanApp
import id.my.sandroid.san.app.Mode
import id.my.sandroid.san.app.Notifications
import id.my.sandroid.san.core.ApprovalSheetPlan
import id.my.sandroid.san.core.HomeText
import id.my.sandroid.san.core.Nav
import id.my.sandroid.san.core.Pills
import id.my.sandroid.san.core.Screen
import id.my.sandroid.san.core.SecureScreens
import id.my.sandroid.san.link.ApprovalRequest
import id.my.sandroid.san.link.QuestionRequest
import id.my.sandroid.san.link.LinkState
import id.my.sandroid.san.link.PairingPayload
import id.my.sandroid.san.sandroid.BotEmote
import id.my.sandroid.san.sandroid.BotState
import id.my.sandroid.san.sandroid.SandroidEngine
import id.my.sandroid.san.sandroid.SandroidView
import id.my.sandroid.san.ui.Panel
import id.my.sandroid.san.ui.c
import id.my.sandroid.san.ui.style
import id.my.sandroid.san.ui.tokens
import id.my.sandroid.san.core.TypeScale
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.heightIn
import androidx.compose.ui.semantics.Role
import id.my.sandroid.san.ui.SanTheme
import id.my.sandroid.san.core.HomePanel
import id.my.sandroid.san.link.DiscoveryState
import id.my.sandroid.san.ui.AddressSheet
import id.my.sandroid.san.ui.BatteryCard
import id.my.sandroid.san.ui.DiagnosticsScreen
import id.my.sandroid.san.ui.LicencesScreen
import id.my.sandroid.san.ui.LinkHealthPanel
import id.my.sandroid.san.ui.AgentRows
import id.my.sandroid.san.ui.DiscoveryHint
import id.my.sandroid.san.ui.ApprovalSheet
import id.my.sandroid.san.ui.MessagePanel
import id.my.sandroid.san.ui.PairingScreen
import id.my.sandroid.san.ui.DiffSheet
import id.my.sandroid.san.ui.QuestionSheet
import id.my.sandroid.san.ui.LaunchRow
import id.my.sandroid.san.ui.LaunchSheet
import id.my.sandroid.san.ui.ServicesPanel
import id.my.sandroid.san.ui.UsagePanel
import id.my.sandroid.san.ui.RecapPanel
import id.my.sandroid.san.ui.WardrobeScreen
import id.my.sandroid.san.ui.HeroCard
import id.my.sandroid.san.ui.RecentPanel
import id.my.sandroid.san.ui.BarClearance
import id.my.sandroid.san.ui.BottomBar
import id.my.sandroid.san.ui.NavigationRailBar
import id.my.sandroid.san.ui.PairConfirm
import id.my.sandroid.san.ui.ScanScreen
import id.my.sandroid.san.ui.SessionScreen
import id.my.sandroid.san.ui.ChatScreen
import id.my.sandroid.san.ui.SanVpnScreen
import id.my.sandroid.san.ui.TranslateScreen
import id.my.sandroid.san.ui.SandroidTouch
import id.my.sandroid.san.ui.HistoryScreen
import id.my.sandroid.san.ui.SettingsScreen
import id.my.sandroid.san.ui.SyncHubScreen
import id.my.sandroid.san.ui.StatusColors
import id.my.sandroid.san.ui.Gap
import id.my.sandroid.san.ui.Gutter
import id.my.sandroid.san.ui.ScreenTitle
import id.my.sandroid.san.ui.SectionTitle
import id.my.sandroid.san.ui.linkDotColor
import id.my.sandroid.san.ui.linkStatusText

class MainActivity : ComponentActivity() {
    private val model get() = (application as SanApp).model
    private var screen by mutableStateOf(Screen.HOME)
    /** The session whose details are open. */
    private var detailPill by mutableStateOf<String?>(null)
    /** The approval the user closed without deciding (the sheet stays down for it), and the session whose question is open. */
    private var closedApproval by mutableStateOf<String?>(null)
    private var questionPill by mutableStateOf<String?>(null)
    /** The "New Claude Code session" sheet is open. */
    private var launchOpen by mutableStateOf(false)
    private var confirming = false
    private val screenCaptureLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val data = result.data
        if (result.resultCode == RESULT_OK && data != null) {
            val p = model.syncHub.screenRequestParams
            val usb = model.isUsbConnected
            id.my.sandroid.san.sync.ScreenMirrorService.start(
                this,
                result.resultCode,
                data,
                maxWidth = if (usb) 460 else minOf(p.maxWidth, 420),
                quality = if (usb) 54 else minOf(p.quality, 48),
                fps = if (usb) 24 else 15,
            )
            model.message = "Screen Monitor active"
        } else {
            model.syncHub.setScreenMirrorState(false, 0, 0, "Screen share cancelled on phone")
        }
    }

    private val filePickLauncher = registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isNotEmpty()) {
            for (u in uris) model.syncHub.sendUriToMac(u)
            model.message = "Sending ${uris.size} file(s) to Mac Files & Shelf…"
        }
    }

    private fun requestScreenShare() {
        val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager ?: return
        screenCaptureLauncher.launch(mgr.createScreenCaptureIntent())
    }
    override fun attachBaseContext(newBase: Context) {
        super.attachBaseContext(id.my.sandroid.san.app.AppLanguage.wrap(newBase))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        model.languageChanged(id.my.sandroid.san.app.AppLanguage.current(this))
        enableEdgeToEdge()
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
        model.resume()
        setContent {
            SanTheme(model.settings.theme, model.settings.dynamicColour) {
                // Dark icons on a light page; the camera screen is black in both themes, so its icons are light.
                val lightPage = !tokens().isDark && screen != Screen.SCAN
                SideEffect {
                    val bars = WindowCompat.getInsetsController(window, window.decorView)
                    bars.isAppearanceLightStatusBars = lightPage
                    bars.isAppearanceLightNavigationBars = lightPage
                }
                Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(if (screen == Screen.HOME || screen == Screen.SCAN) WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom) else WindowInsets.safeDrawing)) {
                        val useRail = maxWidth >= 600.dp
                        val tabs = Nav.tabs()
                        val keyboardOpen = WindowInsets.ime.getBottom(LocalDensity.current) > 0
                        val barVisible = Nav.barVisible(screen, keyboardOpen)
                        val hasUnsavedShelfFiles = model.syncHub.fileHistory.any { !it.savedToDevice }
                        BackHandler(enabled = Nav.back(screen) != null) { Nav.back(screen)?.let { screen = it } }
                        Row(Modifier.fillMaxSize()) {
                            if (barVisible && useRail) {
                                NavigationRailBar(
                                    tabs, Nav.tabOf(screen), onSelect = { screen = Nav.screenOf(it) },
                                    alert = model.approvals.isNotEmpty(),
                                    syncAlert = hasUnsavedShelfFiles,
                                )
                            }
                            // Chat & Sync keep content clear above the bottom bar on phones; on foldables the side rail leaves full vertical height.
                            val bottomPad = if (barVisible && !useRail && (screen == Screen.CHAT || screen == Screen.SYNC)) BarClearance else 0.dp
                            Box(Modifier.weight(1f).fillMaxSize().padding(bottom = bottomPad)) {
                            when (screen) {
                                Screen.SCAN -> ScanScreen(
                                    onBack = { screen = Screen.HOME },
                                    // True if it was a pairing code: the camera is released and the user is asked to confirm.
                                    onText = { text -> model.requestPairing(text).also { if (it) screen = Screen.HOME } },
                                )
                                Screen.CHAT -> ChatScreen(
                                    model, onHome = { screen = Screen.HOME }, onSettings = { screen = Screen.SETTINGS },
                                    onTranslate = { screen = Screen.TRANSLATE },
                                )
                                Screen.TRANSLATE -> TranslateScreen(model, onBack = { screen = Screen.CHAT })
                                Screen.VPN -> SanVpnScreen(onBack = { screen = Screen.SETTINGS })
                                Screen.SESSION -> SessionScreen(model, detailPill.orEmpty(), onBack = { screen = Screen.HOME })
                                Screen.GALLERY -> Gallery(onBack = { screen = Screen.SETTINGS })
                                Screen.SETTINGS -> SettingsScreen(
                                    model, onHistory = { screen = Screen.HISTORY },
                                    onGallery = { screen = Screen.GALLERY }, onWardrobe = { screen = Screen.WARDROBE }, onOverlay = ::setOverlay,
                                    onDiagnostics = { screen = Screen.DIAGNOSTICS }, onLicences = { screen = Screen.LICENCES },
                                    onSyncHub = { screen = Screen.SYNC },
                                    onVpn = { screen = Screen.VPN },
                                )
                                Screen.SYNC -> SyncHubScreen(
                                    model = model,
                                    onBack = null,
                                    onRequestScreenShare = ::requestScreenShare,
                                )
                                Screen.LICENCES -> LicencesScreen(onBack = { screen = Screen.SETTINGS })
                                Screen.WARDROBE -> WardrobeScreen(model, onBack = { screen = Screen.SETTINGS })
                                Screen.DIAGNOSTICS -> DiagnosticsScreen(model, onBack = { screen = Screen.SETTINGS })
                                Screen.HISTORY -> HistoryScreen(model, onBack = { screen = Screen.SETTINGS })
                                Screen.HOME -> if (model.mode == Mode.NONE) PairingScreen(model, onScan = { screen = Screen.SCAN }, onAbout = { screen = Screen.SETTINGS }) else Home(
                                    model, onApprove = ::approve, onOverlay = ::setOverlay,
                                    onSession = { detailPill = it; screen = Screen.SESSION },
                                    onScan = { screen = Screen.SCAN }, onReview = { closedApproval = null }, onQuestion = { questionPill = it },
                                    onHistory = { screen = Screen.HISTORY }, onDiagnostics = { screen = Screen.DIAGNOSTICS },
                                    onLaunch = { model.launchReset(); launchOpen = true },
                                )
                            }
                            }
                        }
                        if (barVisible && !useRail) {
                            BottomBar(
                                tabs, Nav.tabOf(screen), onSelect = { screen = Nav.screenOf(it) },
                                alert = model.approvals.isNotEmpty(),
                                syncAlert = hasUnsavedShelfFiles,
                                modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 16.dp),
                            )
                        }
                        // A request for permission rises over whatever is on screen until it is decided or closed.
                        val pending = ApprovalSheetPlan.next(model.approvals, closedApproval)
                        if (pending != null && screen != Screen.SCAN) ApprovalSheet(model, pending, onAllow = ::approve, onDismiss = { closedApproval = pending.fingerprint })
                        questionPill?.let { QuestionSheet(model, it, onDismiss = { questionPill = null }, onSend = ::sendAnswer) }
                        DiffSheet(model)
                        if (launchOpen && screen == Screen.HOME && model.mode == Mode.PAIRED) {
                            LaunchSheet(model, onDismiss = { launchOpen = false; model.launchReset() }, onSend = ::sendLaunch)
                        }
                        // Pairing, chat, an approval and a question never show in screenshots or in the recent-apps card.
                        val secure = SecureScreens.needed(
                            screen, pairing = model.mode == Mode.NONE, approvalSheetShown = pending != null && screen != Screen.SCAN,
                            questionSheetShown = questionPill != null, pairConfirmShown = model.pairRequest != null,
                            launchSheetShown = launchOpen && screen == Screen.HOME && model.mode == Mode.PAIRED,
                        )
                        SideEffect {
                            if (secure) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE) else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            window.decorView.filterTouchesWhenObscured = secure
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) window.setHideOverlayWindows(secure)
                        }
                        // A scanned code or a link from the camera app: the user decides before anything is paired.
                        model.pairRequest?.let { PairConfirm(model, it) }
                    }
                }
            }
        }
        handle(intent)
    }

    override fun onStart() {
        super.onStart()
        model.inForeground = true
        model.syncHub.refreshControlReady()
        model.refreshOverlayPermission() // maybe granted meanwhile, from this app's switch or Android's settings
        model.refreshBattery() // the battery setting may have been changed in Android's screen
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            model.syncHub.syncClipboardIfChanged()
        }
    }

    override fun onStop() {
        model.inForeground = false
        super.onStop()
    }

    /**
     * The pill over other apps needs a one-time system permission. The choice is saved first: even if
     * Android recreates the app while the user is in Settings, it is remembered, and the pill works as
     * soon as the permission is there.
     */
    private fun setOverlay(on: Boolean) {
        model.useOverlay(on)
        if (on && !model.overlayPermitted()) {
            model.message = getString(R.string.msg_overlay_permission)
            startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    /** A san://pair link (from the camera app or a browser) or a tap on an approval notification. */
    private fun handle(i: Intent?) {
        i ?: return
        Log.d("SanLaunch", "MainActivity intent: action=${i.action} data=${i.data != null}")
        i.data?.let { uri ->
            if (uri.scheme == "san") {
                // Opened from the camera app or a browser: never paired without the user's OK.
                if (!model.requestPairing(uri.toString())) model.message = getString(R.string.msg_bad_link)
                i.data = null // handled once: a rotation must not ask again
            }
        }
        // Never read from the intent: this activity is exported, any app could send these extras. The requests come
        // from LaunchActivity (ours, not exported) through the model, once.
        model.launch.takeSession()?.let { pill ->
            // A tap on a widget row. The session screen says so itself if it has ended, and fills in when the link is back.
            if (model.isPaired || model.mode != Mode.NONE) { detailPill = pill; screen = Screen.SESSION }
        }
        // A tap on a widget button: a screen of the closed list ([LaunchScreen]), even when the app is locked, not connected or not paired.
        model.launch.takeScreen()?.let { screen = it.screen }
        // A tap on a Sync Hub notification action, routed through non-exported LaunchActivity.
        model.launch.takeSyncAction()?.let { action ->
            screen = Screen.SYNC
            when (action) {
                id.my.sandroid.san.core.PendingLaunch.SyncAction.OPEN_HUB -> Unit
                id.my.sandroid.san.core.PendingLaunch.SyncAction.PUSH_CLIP -> window.decorView.post {
                    if (model.syncHub.pushCurrentClipboardToMac()) {
                        model.message = "Sent clipboard to Mac Copies."
                        android.widget.Toast.makeText(this, "Sent clipboard to Mac Copies", android.widget.Toast.LENGTH_SHORT).show()
                    } else {
                        model.message = "Clipboard is empty or sensitive."
                    }
                }
                id.my.sandroid.san.core.PendingLaunch.SyncAction.PICK_FILE -> window.decorView.post {
                    filePickLauncher.launch(arrayOf("*/*"))
                }
                id.my.sandroid.san.core.PendingLaunch.SyncAction.START_SCREEN -> window.decorView.post {
                    requestScreenShare()
                }
            }
        }
        // Text shared to SAN from another app (ShareActivity, which only keeps cleaned text): it waits in the model for the chat box.
        if (model.shareDraft.pending()) screen = Screen.CHAT
        val launch = model.launch.take() ?: return
        val fp = launch.fingerprint
        if (launch.allow) {
            val request = model.approvals.firstOrNull { it.fingerprint == fp }
            when {
                request != null -> approve(request)
                // The app was closed: the desktop offers the request again once the link is back.
                model.linkState != LinkState.CONNECTED -> model.wantAllow = fp
                else -> model.message = getString(R.string.msg_not_pending)
            }
        }
    }

    /**
     * An answer to a question: only after the same screen-lock check as Allow. The lock prompt shows what is about to be
     * sent (the labels picked); nothing about it is logged or stored.
     */
    private fun sendAnswer(request: QuestionRequest, picks: List<List<String>>) {
        if (confirming) return
        confirming = true
        BiometricGate.confirm(
            this, getString(R.string.question_confirm_title), picks.joinToString("; ") { it.joinToString(", ") }, getString(R.string.msg_need_lock),
            onSuccess = {
                confirming = false
                questionPill = null
                model.message = getString(if (model.answerQuestion(request.fingerprint, picks)) R.string.question_sent else R.string.question_not_sent)
            },
            onFail = { confirming = false; if (it.isNotBlank()) model.message = it },
        )
    }

    /**
     * A new Claude Code session on the computer: only after the same screen-lock check as Allow. The lock prompt shows the project and
     * the start of the words; nothing about them is logged or stored.
     */
    private fun sendLaunch(project: id.my.sandroid.san.link.LaunchProject, prompt: String) {
        if (confirming) return
        confirming = true
        BiometricGate.confirm(
            this, getString(R.string.launch_confirm_title), id.my.sandroid.san.core.LaunchFlow.summary(project, prompt), getString(R.string.msg_need_lock),
            onSuccess = { confirming = false; model.launchSend(project.id, prompt) },
            onFail = { confirming = false; if (it.isNotBlank()) model.message = it },
        )
    }

    /** Allow: only after the biometric / screen-lock check. */
    private fun approve(r: ApprovalRequest) {
        if (confirming) return // a second tap must not open a second prompt
        if (!ApprovalSheetPlan.canAllowHere(r)) { model.message = getString(R.string.approval_on_computer); return }
        confirming = true
        BiometricGate.confirm(
            this, getString(R.string.action_allow), "${r.tool}: ${r.command}", getString(R.string.msg_need_lock),
            onSuccess = { confirming = false; model.decide(r.fingerprint, allow = true) },
            onFail = { confirming = false; if (it.isNotBlank()) model.message = it },
        )
    }
}

@Composable
private fun Home(
    model: AppModel, onApprove: (ApprovalRequest) -> Unit, onOverlay: (Boolean) -> Unit, onSession: (String) -> Unit,
    onScan: () -> Unit, onHistory: () -> Unit, onReview: () -> Unit, onQuestion: (String) -> Unit, onDiagnostics: () -> Unit,
    onLaunch: () -> Unit,
) {
    val engines = remember { HashMap<String, SandroidEngine>() }
    val miniEngines = remember { HashMap<String, SandroidEngine>() }
    val touches = remember { HashMap<String, SandroidTouch>() }
    val clock = remember { { SystemClock.elapsedRealtimeNanos() / 1e6 } }
    var selected by rememberSaveable { mutableStateOf<String?>(null) }
    val listState = rememberLazyListState()
    var addressOpen by rememberSaveable { mutableStateOf(false) }

    // Allow tapped on a notification before the link was back: open the prompt once the request is here.
    LaunchedEffect(model.approvals, model.wantAllow) {
        val fp = model.wantAllow ?: return@LaunchedEffect
        model.approvals.firstOrNull { it.fingerprint == fp }?.let {
            model.wantAllow = null
            onApprove(it)
        }
    }

    // The PC's Home panel: the agent that matters in a big card, the others as pills.
    val focus = HomePanel.focus(model.sessions, selected)
    val key = focus?.pillId ?: HOME_KEY
    val engine = engines.getOrPut(key) { SandroidEngine(clock, sound = model.sounds) }
    val touch = touches.getOrPut(key) { SandroidTouch(engine, model.sounds) { model.sessions.firstOrNull { it.pillId == key }?.state ?: BotState.IDLE } }
    val state = focus?.state ?: BotState.SLEEPING // no agent: a sleeping Sandroid
    if (engine.state != state && !touch.dizzy) engine.setState(state)

    // The hero wears what the computer says, or what the user picked here (a new engine starts dressed, a change animates).
    val dressed = remember { HashSet<SandroidEngine>() }
    model.dress().let { outfit -> if (dressed.add(engine)) engine.setOutfit(outfit, animated = false) else engine.setOutfit(outfit) }

    // The hero's Sandroid wears its agent's colour, like the small ones (never white by default).
    engine.bodyColor = focus?.let { HomePanel.colorHex(it) }?.let { HomePanel.rgb(it) }

    val pair = HomePanel.link(model.isPaired, model.mode == Mode.DEMO, hasApproval = model.approvals.isNotEmpty())
    // Items, in order: the hero, [message], then the other agents, ask, recent.
    val others = HomePanel.others(model.sessions, focus)
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = BarClearance),
        verticalArrangement = Arrangement.spacedBy(Gap),
    ) {
        item {
            HeroCard(
                focus, engine, touch.modifier, pair, HomeText.running(model.sessions),
                linkDot = linkDotColor(model), linkText = linkStatusText(model),
                onDetails = if (focus != null && HomePanel.hasDetails(focus)) ({ onSession(focus.pillId) }) else null,
                onQuestion = if (focus != null && focus.state == BotState.QUESTION) ({ onQuestion(focus.pillId) }) else null,
                canAnswer = focus != null && model.questionFor(focus.pillId) != null,
                onLink = {
                    when (pair) {
                        HomePanel.Link.PAIR -> onScan() // not reachable on Home (no computer shows the pairing screen), harmless
                        HomePanel.Link.APPROVAL -> onReview()
                        HomePanel.Link.NONE -> {}
                    }
                },
            )
        }
        // The link had worked and ended: what happened and how long ago, instead of a silent state. And, only if it would help, the battery setting.
        if (model.mode == Mode.PAIRED && model.linkState != LinkState.CONNECTED) {
            item { Box(Modifier.padding(horizontal = Gutter)) { LinkHealthPanel(model, onDiagnostics) } }
        }
        if (model.batteryHintVisible) item { Box(Modifier.padding(horizontal = Gutter)) { BatteryCard(model) } }
        // The saved address failed and a search found nothing: a calm hint with two ways out.
        if (model.mode == Mode.PAIRED && model.linkState != LinkState.CONNECTED && model.discovery == DiscoveryState.NOT_FOUND) {
            item { Box(Modifier.padding(horizontal = Gutter)) { DiscoveryHint(onPairAgain = onScan, onEnterAddress = { addressOpen = true }) } }
        }
        model.message?.let { msg ->
            item { Box(Modifier.padding(horizontal = Gutter)) { MessagePanel(msg) { model.message = null } } }
        }


        if (others.isNotEmpty()) {
            item {
                Box(Modifier.padding(horizontal = Gutter)) {
                    AgentRows(
                        others,
                        engineFor = { s ->
                            miniEngines.getOrPut(s.pillId) {
                                SandroidEngine(clock).apply {
                                    isMini = true
                                    bodyColor = HomePanel.colorHex(s)?.let { HomePanel.rgb(it) }
                                }
                            }.also {
                                it.bodyColor = HomePanel.colorHex(s)?.let { hex -> HomePanel.rgb(hex) }
                                if (it.state != s.state) it.setState(s.state)
                            }
                        },
                        onPick = { selected = it.pillId },
                    )
                }
            }
        }

        // A paired computer: start a Claude Code session there. The sheet says what is missing when the computer does not offer it.
        if (model.mode == Mode.PAIRED) item { Box(Modifier.padding(horizontal = Gutter)) { LaunchRow(onLaunch) } }

        if (model.recap != null) item { Box(Modifier.padding(horizontal = Gutter)) { RecapPanel(model.recap) } }
        if (model.usage != null) item { Box(Modifier.padding(horizontal = Gutter)) { UsagePanel(model.usage) } }
        if (model.services.isNotEmpty()) item { Box(Modifier.padding(horizontal = Gutter)) { ServicesPanel(model.services) } }
        item { Box(Modifier.padding(horizontal = Gutter)) { RecentPanel(model.decisions, onHistory) } }

        // Only when the switch is on but Android still refuses: the one thing Home must say about it.
        if (model.overlayWished && !model.overlayPermission) item { Box(Modifier.padding(horizontal = Gutter)) { OverlayHint(onOverlay) } }
        item { Spacer(Modifier.height(Gutter)) }
    }
    // After the list, so it draws over it.
    if (addressOpen) AddressSheet(model) { addressOpen = false }
}

private const val HOME_KEY = "home"

@Composable
private fun OverlayHint(onOverlay: (Boolean) -> Unit) {
    Panel {
        Row(Modifier.padding(start = Gutter), verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.overlay_missing), Modifier.weight(1f).padding(vertical = 12.dp), style = TypeScale.SECONDARY.style(tokens().textDim.c()))
            Text(
                stringResource(R.string.overlay_allow),
                Modifier.heightIn(min = 48.dp).clickable(role = Role.Button) { onOverlay(true) }.padding(horizontal = 16.dp, vertical = 14.dp),
                style = TypeScale.LABEL.style(tokens().text.c()), maxLines = 1,
            )
        }
    }
}

/** Every state and emote, drawn live. Handy to check the port by eye. */
@Composable
private fun Gallery(onBack: () -> Unit) {
    val clock = remember { { SystemClock.elapsedRealtimeNanos() / 1e6 } }
    val states = remember { BotState.entries.map { s -> s to SandroidEngine(clock).apply { setState(s, force = true) } } }
    val emotes = remember { BotEmote.entries.map { e -> e to SandroidEngine(clock).apply { setPermanentEmote(e) } } }
    Column(Modifier.padding(horizontal = Gutter)) {
        ScreenTitle(stringResource(R.string.gallery), onBack)
        Spacer(Modifier.height(Gap))
        LazyVerticalGrid(GridCells.Fixed(3), horizontalArrangement = Arrangement.spacedBy(Gap), verticalArrangement = Arrangement.spacedBy(Gap)) {
            gridItems(states) { (s, e) -> GalleryCell(s.key, e) }
            gridItems(emotes) { (m, e) -> GalleryCell(m.key, e) }
        }
    }
}

@Composable
private fun GalleryCell(label: String, engine: SandroidEngine) {
    Box(Modifier.fillMaxWidth()) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            SandroidView(engine, Modifier.fillMaxWidth().aspectRatio(1f))
            Text(label, style = MaterialTheme.typography.labelSmall)
        }
    }
}
