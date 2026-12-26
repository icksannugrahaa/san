// The language names in the SAN window's own language: Rust names each one in
// English ("French (Canada)"), a language subtag is turned into the local name
// ("français (Canada)"), and a regional variant becomes "français (Canada) ·
// English (Canada)" when the variant's English hint differs from the base
// language's. The catalog itself lives once, in Rust (flow/languages.rs).

import type { Language } from "../core/flow";

/** The local name of a language code ("fr-CA" → "français (Canada)"), or the English one. */
export function languageName(code: string, english: string): string {
  const locale = document.documentElement.lang || undefined;
  let base = english;
  try {
    const name = new Intl.DisplayNames(locale ? [locale, "en"] : ["en"], { type: "language" }).of(code);
    if (name) base = name;
  } catch {
    // An engine without Intl.DisplayNames: the English name is already there.
  }
  return variant(base, code, locale);
}

/** Where the language is from, when the language alone does not say it. */
export function languageRegion(code: string, locale: string | undefined): string {
  const region = code.split("-")[1];
  if (!region || region.length !== 2) return "";
  try {
    return new Intl.DisplayNames(locale ? [locale, "en"] : ["en"], { type: "region" }).of(region.toUpperCase()) ?? "";
  } catch {
    return region;
  }
}

function variant(name: string, code: string, locale: string | undefined): string {
  const region = languageRegion(code, locale);
  return region && !name.includes(region) ? `${name} (${region})` : name;
}

/** The code of the language that matches the window's locale, else English. */
export function localeLanguage(languages: Language[]): string {
  const tag = (document.documentElement.lang || navigator.language || "en").toLowerCase();
  const exact = languages.find((l) => l.code.toLowerCase() === tag);
  if (exact) return exact.code;
  const base = tag.split("-")[0];
  return languages.find((l) => l.code.toLowerCase().split("-")[0] === base)?.code ?? "en-US";
}
