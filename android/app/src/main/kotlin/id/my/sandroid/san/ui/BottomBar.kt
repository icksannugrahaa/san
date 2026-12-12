package id.my.sandroid.san.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import id.my.sandroid.san.R
import id.my.sandroid.san.core.BarFit
import id.my.sandroid.san.core.IconKind
import id.my.sandroid.san.core.Spacing
import id.my.sandroid.san.core.SpokenLabels
import id.my.sandroid.san.core.Tab
import id.my.sandroid.san.core.TypeScale
import id.my.sandroid.san.sandroid.BotState
import id.my.sandroid.san.sandroid.SandroidConst

private fun Tab.icon() = when (this) {
    Tab.HOME -> IconKind.HOME
    Tab.SYNC -> IconKind.SYNC
    Tab.CHAT -> IconKind.CHAT
    Tab.SETTINGS -> IconKind.SLIDERS
}

@Composable
private fun Tab.labelText(): String = when (this) {
    Tab.HOME -> stringResource(R.string.tab_home)
    Tab.SYNC -> "Sync"
    Tab.CHAT -> stringResource(R.string.tab_chat)
    Tab.SETTINGS -> stringResource(R.string.tab_settings)
}

/**
 * The docked SAN bottom bar: Obsidian/Ceramic pill with Home, Sync, Chat and Settings.
 * Active tab highlights with SAN's signature Emerald tint; [alert] marks pending approvals on Home;
 * [syncAlert] marks live unsaved Mac Shelf files on Sync.
 */
@Composable
fun BottomBar(
    tabs: List<Tab>,
    selected: Tab?,
    onSelect: (Tab) -> Unit,
    alert: Boolean,
    modifier: Modifier = Modifier,
    syncAlert: Boolean = false,
) {
    val t = tokens()
    val homeAlert = stringResource(R.string.tab_home_alert)
    val accent = t.online.c()
    Row(
        // At least 64 dp, taller when the font is large, so labels are never cut.
        modifier.fillMaxWidth().padding(horizontal = 24.dp).height(IntrinsicSize.Min).heightIn(min = 64.dp)
            .clip(CircleShape).background(t.panel.c()).border(1.dp, t.line.c(), CircleShape).padding(6.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        for (tab in tabs) {
            val on = tab == selected
            val label = tab.labelText()
            Box(
                Modifier.weight(1f).fillMaxHeight().heightIn(min = Spacing.MIN_TOUCH.dp).clip(CircleShape)
                    .background(if (on) accent.copy(alpha = if (t.isDark) 0.16f else 0.12f) else Color.Transparent)
                    .then(if (on) Modifier.border(1.dp, accent.copy(alpha = 0.36f), CircleShape) else Modifier)
                    .selectable(selected = on, role = Role.Tab, onClick = { onSelect(tab) })
                    .semantics { contentDescription = SpokenLabels.tab(label, alert && tab == Tab.HOME, homeAlert) },
                contentAlignment = Alignment.Center,
            ) {
                Column(Modifier.padding(horizontal = BarFit.ITEM_SIDE_PADDING_DP.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    SanIcon(tab.icon(), tint = if (on) accent else t.textDim.c(), size = 21.dp)
                    Text(label, style = TypeScale.LABEL.style(if (on) accent else t.textDim.c()), maxLines = 1, softWrap = false)
                }
                if (alert && tab == Tab.HOME) {
                    val amber = SandroidConst.STATES[BotState.APPROVAL]?.color?.let(::rgbColor) ?: Color(0xFFF5A524)
                    Box(Modifier.align(Alignment.TopCenter).padding(start = 22.dp, top = 4.dp).size(9.dp).clip(CircleShape).background(amber).border(2.dp, t.panel.c(), CircleShape))
                }
                if (syncAlert && tab == Tab.SYNC) {
                    Box(Modifier.align(Alignment.TopCenter).padding(start = 22.dp, top = 4.dp).size(8.dp).clip(CircleShape).background(accent).border(2.dp, t.panel.c(), CircleShape))
                }
            }
        }
    }
}

/**
 * Adaptive Navigation Rail for foldable & tablet screens (>= 600 dp wide).
 * Uses the exact same 4 tabs, icons, and accessibility roles as [BottomBar].
 */
@Composable
fun NavigationRailBar(
    tabs: List<Tab>,
    selected: Tab?,
    onSelect: (Tab) -> Unit,
    alert: Boolean,
    modifier: Modifier = Modifier,
    syncAlert: Boolean = false,
) {
    val t = tokens()
    val homeAlert = stringResource(R.string.tab_home_alert)
    val accent = t.online.c()
    val shape = RoundedCornerShape(24.dp)
    Column(
        modifier.width(84.dp).fillMaxHeight().padding(start = 12.dp, top = 16.dp, bottom = 16.dp)
            .clip(shape).background(t.panel.c()).border(1.dp, t.line.c(), shape).padding(vertical = 12.dp, horizontal = 6.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        for (tab in tabs) {
            val on = tab == selected
            val label = tab.labelText()
            val itemShape = RoundedCornerShape(16.dp)
            Box(
                Modifier.fillMaxWidth().heightIn(min = 56.dp).clip(itemShape)
                    .background(if (on) accent.copy(alpha = if (t.isDark) 0.16f else 0.12f) else Color.Transparent)
                    .then(if (on) Modifier.border(1.dp, accent.copy(alpha = 0.36f), itemShape) else Modifier)
                    .selectable(selected = on, role = Role.Tab, onClick = { onSelect(tab) })
                    .semantics { contentDescription = SpokenLabels.tab(label, alert && tab == Tab.HOME, homeAlert) },
                contentAlignment = Alignment.Center,
            ) {
                Column(Modifier.padding(vertical = 6.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    SanIcon(tab.icon(), tint = if (on) accent else t.textDim.c(), size = 22.dp)
                    Text(label, style = TypeScale.LABEL.style(if (on) accent else t.textDim.c()), maxLines = 1, softWrap = false)
                }
                if (alert && tab == Tab.HOME) {
                    val amber = SandroidConst.STATES[BotState.APPROVAL]?.color?.let(::rgbColor) ?: Color(0xFFF5A524)
                    Box(Modifier.align(Alignment.TopEnd).padding(top = 6.dp, end = 8.dp).size(9.dp).clip(CircleShape).background(amber).border(2.dp, t.panel.c(), CircleShape))
                }
                if (syncAlert && tab == Tab.SYNC) {
                    Box(Modifier.align(Alignment.TopEnd).padding(top = 6.dp, end = 8.dp).size(8.dp).clip(CircleShape).background(accent).border(2.dp, t.panel.c(), CircleShape))
                }
            }
        }
    }
}
