/**
 * Sharing SanBots: export one or a whole team to a `.sanbots.json` file, import one from a file or
 * a GitHub URL. What is machine-specific stays home: the repository's path, the API access, the
 * Cloud, whether it was on. An imported Sandroid arrives off, never autonomous, and a code Sandroid
 * works on the repository picked at import.
 */
import fs from "node:fs";
import path from "node:path";
import type { BrainConfig } from "./config.js";
import { loadSandroid, loadSandroids, saveSandroid, type Sandroid, type SandroidInput } from "./sanbots.js";

export const SHARE_FORMAT = "san-sanbots";

/** One Sandroid in a shared file. */
export interface SharedSandroid {
  /** Its id where it was made: lets a Sandroid that follows another find it in the same file */
  id: string;
  name: string;
  kind: Sandroid["kind"];
  on: Sandroid["on"];
  after?: string;
  label?: string;
  tools?: Sandroid["tools"];
  urls?: string[];
  mail?: string;
  color: string;
  outfit: string;
  schedule: string;
  level: Sandroid["level"];
  budget: number;
  model: string;
  tone?: string;
  length?: string;
  lang?: string;
  team?: string;
  /** Leads its team */
  lead?: boolean;
  learns?: boolean;
  services?: string[];
  preset?: string;
  instructions: string;
}

export interface SharedFile {
  format: typeof SHARE_FORMAT;
  version: 1;
  sanbots: SharedSandroid[];
}

export function exportSandroids(config: BrainConfig, ids: string[]): SharedFile {
  const sanbots: SharedSandroid[] = [];
  for (const id of ids) {
    const m = loadSandroid(config, id);
    if (!m) throw new Error(`Sandroid introuvable : ${id}`);
    sanbots.push({
      id: m.id, name: m.name, kind: m.kind, on: m.on, color: m.color, outfit: m.outfit, schedule: m.schedule,
      level: m.level, budget: m.budget, model: m.model, instructions: m.instructions,
      ...(m.after ? { after: m.after } : {}),
      ...(m.on === "issue-label" ? { label: m.label } : {}),
      ...(m.kind === "repo" ? { tools: m.tools } : {}),
      ...(m.kind === "watch" ? { urls: m.urls } : {}),
      ...(m.kind === "mail" ? { mail: m.mail } : {}),
      ...(m.tone ? { tone: m.tone } : {}), ...(m.length ? { length: m.length } : {}), ...(m.lang ? { lang: m.lang } : {}),
      ...(m.team ? { team: m.team } : {}), ...(m.lead ? { lead: true } : {}), ...(m.learns ? { learns: true } : {}), ...(m.preset ? { preset: m.preset } : {}),
      ...(m.services.length ? { services: m.services } : {}),
    });
  }
  return { format: SHARE_FORMAT, version: 1, sanbots };
}

/** A file read back: what it holds, checked. */
export function parseShared(raw: string): SharedFile {
  let data: unknown;
  try { data = JSON.parse(raw); } catch { throw new Error("not a SanBots file (not JSON)"); }
  const d = data as Partial<SharedFile>;
  if (d?.format !== SHARE_FORMAT || !Array.isArray(d.sanbots)) throw new Error("not a SanBots file");
  const sanbots = d.sanbots.slice(0, 50).filter((m): m is SharedSandroid =>
    !!m && typeof m.name === "string" && typeof m.instructions === "string" && m.instructions.trim().length > 0);
  if (!sanbots.length) throw new Error("this file holds no Sandroid");
  return { format: SHARE_FORMAT, version: 1, sanbots };
}

/** A GitHub page of a file (github.com/…/blob/…) becomes its raw address; other https addresses stay. */
export function rawURL(url: string): string {
  const u = url.trim();
  if (!/^https:\/\//.test(u)) throw new Error("the address must start with https://");
  const blob = u.match(/^https:\/\/github\.com\/([^/]+)\/([^/]+)\/blob\/(.+)$/);
  if (blob) return `https://raw.githubusercontent.com/${blob[1]}/${blob[2]}/${blob[3]}`;
  const gist = u.match(/^https:\/\/gist\.github\.com\/([^/]+)\/([0-9a-f]+)\/?$/);
  if (gist) return `https://gist.githubusercontent.com/${gist[1]}/${gist[2]}/raw`;
  return u;
}

export async function readShared(source: { file?: string; url?: string }, fetcher: typeof fetch = fetch): Promise<SharedFile> {
  if (source.file) return parseShared(fs.readFileSync(path.resolve(source.file), "utf8"));
  if (!source.url) throw new Error("give a file or an address");
  const res = await fetcher(rawURL(source.url), { redirect: "follow", signal: AbortSignal.timeout(20_000) });
  if (!res.ok) throw new Error(`the address answered ${res.status}`);
  const text = await res.text();
  if (text.length > 1_000_000) throw new Error("this file is too big for a SanBots file");
  return parseShared(text);
}

/** What the import would add, for the preview. */
export function previewShared(f: SharedFile) {
  return f.sanbots.map(m => ({
    name: m.name, kind: m.kind, team: m.team ?? "", color: m.color, outfit: m.outfit,
    needsRepo: m.kind === "repo", instructions: m.instructions.slice(0, 400),
  }));
}

/** Adds the SanBots of a file, off. Code SanBots work on `repo`; one that follows a Sandroid of the same
 *  file follows its new copy, one that follows a Sandroid from elsewhere starts on a click instead. */
export function importShared(config: BrainConfig, f: SharedFile, opts: { repo?: string } = {}): string[] {
  if (f.sanbots.some(m => m.kind === "repo") && !opts.repo) throw new Error("pick the repository its code SanBots work on");
  const added = new Map<string, string>();
  const followers: SharedSandroid[] = [];
  const save = (m: SharedSandroid, on: Sandroid["on"], after?: string) => {
    const input: SandroidInput = {
      name: m.name, instructions: m.instructions,
      kind: (["brief", "mail", "repo", "watch"] as const).find(k => k === m.kind) ?? "brief",
      on, after, label: m.label, tools: m.tools, urls: m.urls, mail: m.mail,
      schedule: on === "after" ? "manual" : m.schedule, color: m.color, outfit: m.outfit,
      // never autonomous until the user says so here
      level: m.level === "autonome" ? "demander" : m.level,
      budget: m.budget, model: m.model, tone: m.tone, length: m.length, lang: m.lang,
      team: m.team, lead: m.lead === true && !!m.team?.trim() && !loadSandroids(config).some(x => x.lead && x.team === m.team?.trim()), learns: m.learns, services: Array.isArray(m.services) ? m.services.map(String) : undefined, enabled: false,
      ...(m.kind === "repo" ? { repo: opts.repo } : {}),
    };
    return saveSandroid(config, input).id;
  };
  for (const m of f.sanbots) {
    if (m.on === "after") { followers.push(m); continue; }
    added.set(m.id, save(m, m.on ?? "schedule"));
  }
  // a follower may follow a follower: as many rounds as it takes, then the rest start on a click
  let left = followers;
  while (left.length) {
    const ready = left.filter(m => m.after && added.has(m.after));
    if (!ready.length) { for (const m of left) added.set(m.id, save(m, "manual")); break; }
    for (const m of ready) added.set(m.id, save(m, "after", added.get(m.after!)));
    left = left.filter(m => !ready.includes(m));
  }
  return [...added.values()];
}
