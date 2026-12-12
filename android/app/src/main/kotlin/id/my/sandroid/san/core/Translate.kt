package id.my.sandroid.san.core

import id.my.sandroid.san.link.Protocol

/**
 * One translation request: the prompt the phone sends to the computer's AI, and the checks around it.
 * Pure, so the limits and the wording are unit tests. The reply streams back through the same chat
 * link as Chat (docs/ANDROID_LINK.md): this app never holds an API key.
 */
object Translate {
    enum class Problem { EMPTY, TOO_LONG }

    /** The name the picker shows for [tag], or the tag itself when it is not one of ours. */
    fun name(tag: String): String = Languages.ALL.firstOrNull { it.tag == tag }?.name ?: tag

    /** The message: the target in its own language and tag, then the text untouched but trimmed. */
    fun prompt(text: String, to: String): String =
        "Translate the text below into ${name(to)} ($to). " +
            "Reply with the translation only: keep the meaning, tone, line breaks and formatting, " +
            "and do not explain.\n\n" + text.trim()

    /** Null when it can be sent, else why not (for a message under the box). */
    fun problem(text: String, to: String): Problem? = when {
        text.isBlank() -> Problem.EMPTY
        prompt(text, to).length > Protocol.CHAT_MAX_TEXT -> Problem.TOO_LONG
        else -> null
    }
}
