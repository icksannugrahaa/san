// The languages Flow can translate into: speak in any language, the words are
// pasted in this one. Regional variants are their own entries (British or
// American English, Swiss or Québec French…) with what makes them different,
// so Claude writes the way people there write. Port of FlowLanguages.swift.

use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Language {
    pub code: &'static str,
    /// "French (Canada)": what Claude is told, and what the window shows.
    pub name: &'static str,
    /// What Claude is told on top of the language's name.
    pub hint: &'static str,
}

macro_rules! languages {
    ($(($code:literal, $name:literal, $hint:literal)),+ $(,)?) => {
        pub const ALL: &[Language] = &[$(Language { code: $code, name: $name, hint: $hint }),+];
    };
}

languages![
    // English
    ("en-US", "English (United States)", "American spelling and vocabulary (color, organize, apartment)."),
    ("en-GB", "English (United Kingdom)", "British spelling and vocabulary (colour, organise, flat)."),
    ("en-AU", "English (Australia)", "Australian English: British spelling, Australian vocabulary."),
    ("en-CA", "English (Canada)", "Canadian English: colour and centre, but organize."),
    ("en-IE", "English (Ireland)", "Irish English, British spelling."),
    ("en-NZ", "English (New Zealand)", "New Zealand English, British spelling."),
    ("en-IN", "English (India)", "Indian English, British spelling."),
    ("en-ZA", "English (South Africa)", "South African English, British spelling."),
    // French
    ("fr-FR", "French (France)", "French as written in France."),
    ("fr-CA", "French (Canada)", "Québec French: Québécois vocabulary where it is natural (courriel, magasiner, fin de semaine), still written French."),
    ("fr-CH", "French (Switzerland)", "Swiss French: septante, huitante, nonante; déjeuner, dîner, souper."),
    ("fr-BE", "French (Belgium)", "Belgian French: septante, nonante."),
    // German
    ("de-DE", "German (Germany)", "German as written in Germany."),
    ("de-CH", "German (Switzerland)", "Swiss Standard German: never write ß, always ss; Swiss vocabulary where natural (Velo, parkieren)."),
    ("de-AT", "German (Austria)", "Austrian German vocabulary where natural (Jänner, heuer)."),
    // Spanish
    ("es-ES", "Spanish (Spain)", "Spanish as written in Spain (vosotros)."),
    ("es-MX", "Spanish (Mexico)", "Mexican Spanish (ustedes, Mexican vocabulary)."),
    ("es-AR", "Spanish (Argentina)", "Rioplatense Spanish with voseo (vos tenés)."),
    ("es-CO", "Spanish (Colombia)", "Colombian Spanish."),
    ("es-419", "Spanish (Latin America)", "Neutral Latin American Spanish (ustedes)."),
    // Portuguese
    ("pt-BR", "Portuguese (Brazil)", "Brazilian Portuguese (você, Brazilian spelling)."),
    ("pt-PT", "Portuguese (Portugal)", "European Portuguese (tu, European spelling)."),
    // Italian
    ("it-IT", "Italian (Italy)", "Italian as written in Italy."),
    ("it-CH", "Italian (Switzerland)", "Swiss Italian."),
    // Dutch
    ("nl-NL", "Dutch (Netherlands)", "Dutch as written in the Netherlands."),
    ("nl-BE", "Dutch (Belgium)", "Flemish (Belgian Dutch)."),
    // Chinese
    ("zh-Hans", "Chinese (Simplified)", "Simplified Chinese, as written in mainland China."),
    ("zh-Hant", "Chinese (Traditional, Taiwan)", "Traditional Chinese, as written in Taiwan."),
    ("zh-HK", "Chinese (Traditional, Hong Kong)", "Traditional Chinese, as written in Hong Kong."),
    // Others
    ("tr", "Turkish", ""),
    ("ar", "Arabic", "Modern Standard Arabic."),
    ("he", "Hebrew", ""),
    ("fa", "Persian", "Persian (Farsi)."),
    ("hi", "Hindi", "Hindi in Devanagari script."),
    ("bn", "Bengali", ""),
    ("ur", "Urdu", ""),
    ("ta", "Tamil", ""),
    ("te", "Telugu", ""),
    ("mr", "Marathi", ""),
    ("ja", "Japanese", "Natural Japanese, polite form unless the speaker is casual."),
    ("ko", "Korean", "Natural Korean, polite form unless the speaker is casual."),
    ("th", "Thai", ""),
    ("vi", "Vietnamese", ""),
    ("id", "Indonesian", ""),
    ("ms", "Malay", ""),
    ("fil", "Filipino", "Filipino (Tagalog)."),
    ("ru", "Russian", ""),
    ("uk", "Ukrainian", "Ukrainian."),
    ("pl", "Polish", ""),
    ("cs", "Czech", ""),
    ("sk", "Slovak", ""),
    ("hu", "Hungarian", ""),
    ("ro", "Romanian", ""),
    ("bg", "Bulgarian", ""),
    ("el", "Greek", ""),
    ("hr", "Croatian", ""),
    ("sr", "Serbian", "Serbian in Cyrillic script."),
    ("sl", "Slovenian", ""),
    ("lt", "Lithuanian", ""),
    ("lv", "Latvian", ""),
    ("et", "Estonian", ""),
    ("sv", "Swedish", ""),
    ("da", "Danish", ""),
    ("nb", "Norwegian Bokmål", "Norwegian Bokmål."),
    ("fi", "Finnish", ""),
    ("is", "Icelandic", ""),
    ("ca", "Catalan", "Catalan."),
    ("eu", "Basque", "Basque."),
    ("gl", "Galician", "Galician."),
    ("ga", "Irish", "Irish (Gaelic)."),
    ("cy", "Welsh", "Welsh."),
    ("sw", "Swahili", "Swahili."),
    ("af", "Afrikaans", "Afrikaans."),
];

pub fn language(code: &str) -> Option<&'static Language> {
    ALL.iter().find(|l| l.code == code)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_language_is_there_once() {
        let mut codes: Vec<&str> = ALL.iter().map(|l| l.code).collect();
        codes.sort_unstable();
        let before = codes.len();
        codes.dedup();
        assert_eq!(codes.len(), before);
        assert!(language("fr-CA").is_some());
        assert!(language("xx").is_none());
    }
}
