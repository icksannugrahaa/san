package id.my.sandroid.san

import id.my.sandroid.san.core.Languages
import id.my.sandroid.san.core.Translate
import id.my.sandroid.san.link.Protocol
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The translation prompt and its limits, without Android or the computer. */
class TranslateTest {
    @Test fun thePromptNamesTheTargetAndKeepsTheText() {
        val prompt = Translate.prompt("  Good morning  ", "ja")
        assertTrue(prompt.contains("日本語 (ja)"))
        assertTrue(prompt.endsWith("Good morning"))
    }

    @Test fun everyOfferedLanguageHasAName() {
        for (language in Languages.ALL) assertEquals(language.name, Translate.name(language.tag))
        assertEquals("xx", Translate.name("xx"))
    }

    @Test fun emptyTextIsRefused() {
        assertEquals(Translate.Problem.EMPTY, Translate.problem("   \n ", "id"))
    }

    @Test fun textThatWouldNotFitOneMessageIsRefused() {
        assertEquals(Translate.Problem.TOO_LONG, Translate.problem("a".repeat(Protocol.CHAT_MAX_TEXT), "id"))
        assertNull(Translate.problem("a", "id"))
    }
}
