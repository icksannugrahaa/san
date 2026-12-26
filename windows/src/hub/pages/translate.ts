// Translate: any text, into any language Flow can write, by Claude. The
// dictation translates what you say; this page translates what you paste.
// Port of HubTranslatePage.swift.

import { h, clear } from "../../views/dom";
import { t } from "../../i18n/i18n";
import { FlowBridge } from "../../core/flow";
import type { HubContext } from "../shell";
import { anchor, button, card, divider, iconButton, label, row, selectDisplay } from "../ui";
import { languageName, localeLanguage } from "../languages";

export async function translatePage(page: HTMLElement, ctx: HubContext) {
  const status = await ctx.refresh();
  const languages = status.languages ?? [];
  let target = status.prefs.translateToolTo || status.prefs.translateTo || localeLanguage(languages);
  page.append(ctx.hero("translate", t("Translate"), t("Any text, into any language Flow can write, by Claude.")));

  if (!status.hasClaudeKey) {
    page.append(anchor("flow.translate-key", card(row(t("Translate"), t("SAN answers with Claude: add your Claude key in Notch → Chat.")))));
  }

  const picker = selectDisplay(languages.map((l) => l.code), target, (code) => {
    const language = languages.find((l) => l.code === code);
    return language ? languageName(code, language.name) : code;
  }, (code) => {
    target = code;
    void ctx.setPrefs((p) => (p.translateToolTo = code));
  });

  const input = h("textarea", {
    class: "hub-textarea",
    placeholder: t("Paste or type the text to translate…"),
    style: "min-height:170px",
  }) as HTMLTextAreaElement;
  const out = h("div", { style: "white-space:pre-wrap;line-height:1.6" });
  const note = h("div", { class: "hub-note" });
  let busy = false;

  const action = button(t("Translate"), () => void run(), "primary");
  const cancel = button(t("Cancel"), () => {
    input.value = "";
    clear(out);
    clear(note);
    input.focus();
  });

  async function run() {
    const text = input.value.trim();
    if (!text || busy) return;
    busy = true;
    action.disabled = true;
    action.textContent = t("Translating…");
    clear(note);
    clear(out);
    try {
      out.textContent = await FlowBridge.translate(text, target);
    } catch (err) {
      note.textContent = `${t("Claude couldn't translate this text. Check the language and try again.")} ${String(err)}`;
    } finally {
      busy = false;
      action.disabled = false;
      action.textContent = t("Translate");
    }
  }

  page.append(label(t("Translate into")), card(picker));
  page.append(label(t("Text to translate")));
  page.append(
    card(input, divider(), h("div", { style: "display:flex;gap:8px;align-items:center" }, action, cancel)),
    note,
  );

  const result = h("div", { style: "display:flex;flex-direction:column;gap:8px" });
  const resultCard = card(
    h("div", { style: "display:flex;align-items:center;gap:8px" }, h("b", { text: t("Translation") }), h("div", { style: "flex:1" }), iconButton("copy", t("Copy"), () => {
      if (out.textContent) void FlowBridge.copy(out.textContent);
    })),
    divider(),
    out,
  );
  result.append(anchor("flow.translate-result", resultCard));
  page.append(result);
}
