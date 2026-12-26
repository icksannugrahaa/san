package id.my.sandroid.san.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import id.my.sandroid.san.R
import id.my.sandroid.san.app.AppModel
import id.my.sandroid.san.core.ChatRole
import id.my.sandroid.san.core.ChatSession
import id.my.sandroid.san.core.ChatStatus
import id.my.sandroid.san.core.IconKind
import id.my.sandroid.san.core.Languages
import id.my.sandroid.san.core.Spacing
import id.my.sandroid.san.core.Translate
import id.my.sandroid.san.core.TypeScale

/**
 * Translate text into any of the app's languages with the computer's AI: the same chat link as Chat,
 * one request at a time, nothing stored. The target list is [Languages.ALL], so the language the phone
 * already knows is the language it can translate into.
 */
@Composable
fun TranslateScreen(model: AppModel, onBack: () -> Unit) {
    var text by rememberSaveable { mutableStateOf("") }
    var to by rememberSaveable { mutableStateOf(Languages.ALL.first().tag) }
    var refusal by remember { mutableStateOf<ChatSession.Refusal?>(null) }
    var problem by remember { mutableStateOf<Translate.Problem?>(null) }
    var pickerOpen by remember { mutableStateOf(false) }
    val clipboard = LocalClipboardManager.current
    val t = tokens()

    LaunchedEffect(Unit) { model.chatRefreshModels() }

    val answer = model.translateMessages.lastOrNull { it.role == ChatRole.ASSISTANT }
    val target = Languages.ALL.firstOrNull { it.tag == to }

    Column(Modifier.fillMaxSize().padding(horizontal = Gutter)) {
        ScreenTitle(stringResource(R.string.translate_title), onBack)
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(Gap)) {
            item {
                SectionHeading(stringResource(R.string.translate_to))
                Box {
                    Row(
                        Modifier.heightIn(min = Spacing.MIN_TOUCH.dp).clip(CircleShape).background(t.panel2.c())
                            .clickable(role = Role.Button) { pickerOpen = true }.padding(horizontal = 14.dp),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            target?.name ?: to, style = TypeScale.LABEL.style(t.text.c()),
                            maxLines = 1, overflow = TextOverflow.Ellipsis,
                        )
                        SanIcon(IconKind.CHEVRON, tint = t.textDim.c(), size = 16.dp, modifier = Modifier.rotate(90f), mirror = false)
                    }
                    DropdownMenu(expanded = pickerOpen, onDismissRequest = { pickerOpen = false }) {
                        for (language in Languages.ALL) {
                            DropdownMenuItem(
                                text = { Text(language.name) },
                                onClick = { to = language.tag; pickerOpen = false },
                            )
                        }
                    }
                }
            }
            item {
                SectionHeading(stringResource(R.string.translate_input))
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it; refusal = null; problem = null },
                    modifier = Modifier.fillMaxWidth(),
                    placeholder = { Text(stringResource(R.string.translate_placeholder), color = t.textFaint.c()) },
                    minLines = 4, maxLines = 10,
                    shape = RoundedCornerShape(20.dp),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedContainerColor = t.panel.c(), unfocusedContainerColor = t.panel.c(),
                        focusedBorderColor = t.textDim.c(), unfocusedBorderColor = t.line.c(),
                        focusedTextColor = t.text.c(), unfocusedTextColor = t.text.c(), cursorColor = t.text.c(),
                    ),
                )
            }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    val canSend = model.chatAvailable && !model.translateBusy && text.isNotBlank()
                    PillButton(
                        stringResource(R.string.translate_action),
                        onClick = {
                            val p = Translate.problem(text, to)
                            problem = p
                            if (p == null) refusal = model.translateSend(text, to)
                        },
                        kind = PillKind.PRIMARY, enabled = canSend,
                    )
                    if (model.translateBusy) {
                        PillButton(stringResource(R.string.chat_stop), { model.translateCancel() })
                    } else if (answer != null) {
                        PillButton(stringResource(R.string.translate_clear), { model.translateClear() })
                    }
                }
            }
            if (!model.chatAvailable) {
                item {
                    Panel {
                        Column(Modifier.padding(Gutter), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(stringResource(chatStateTitle(model.chatTabState)), style = TypeScale.HEADLINE.style(t.text.c()))
                            Text(stringResource(chatStateBody(model.chatTabState)), style = TypeScale.SECONDARY.style(t.textDim.c()))
                        }
                    }
                }
            }
            val note = when {
                problem == Translate.Problem.TOO_LONG -> R.string.chat_ref_too_long
                problem == Translate.Problem.EMPTY -> R.string.translate_ref_empty
                refusal == ChatSession.Refusal.NO_MODEL -> R.string.chat_ref_no_model
                refusal == ChatSession.Refusal.BUSY -> R.string.chat_ref_busy
                refusal == ChatSession.Refusal.OFFLINE -> R.string.chat_ref_offline
                refusal == ChatSession.Refusal.TOO_LONG -> R.string.chat_ref_too_long
                else -> null
            }
            if (note != null) item { Text(stringResource(note), style = TypeScale.SECONDARY.style(t.danger.c())) }
            item {
                SectionHeading(stringResource(R.string.translate_result))
                when {
                    answer == null -> Text(
                        stringResource(R.string.translate_empty), Modifier.padding(horizontal = 4.dp),
                        style = TypeScale.BODY.style(t.textDim.c()),
                    )
                    else -> Panel {
                        Column(Modifier.padding(Gutter), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            if (answer.text.isEmpty() && answer.status == ChatStatus.STREAMING) {
                                Text(stringResource(R.string.translate_busy), style = TypeScale.BODY.style(t.textDim.c()))
                            } else {
                                SelectionContainer { Text(answer.text, style = TypeScale.BODY.style(t.text.c())) }
                            }
                            if (answer.status == ChatStatus.FAILED) {
                                Text(reasonText(answer.reason), style = TypeScale.SECONDARY.style(t.danger.c()))
                            } else if (answer.status == ChatStatus.DONE && answer.text.isNotEmpty()) {
                                PillButton(
                                    stringResource(R.string.translate_copy),
                                    { clipboard.setText(AnnotatedString(answer.text)) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
