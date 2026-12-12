import { it, expect } from "vitest";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import matter from "gray-matter";
import { recordFilePath, writeRecord } from "../src/write.js";

it("preserves quotes, backslashes and newlines in a record title", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "san-frontmatter-"));
  try {
    const config = { brainPath: dir } as Parameters<typeof writeRecord>[2];
    const session = { id: "test-session", date: "2026-01-01", projectNameHint: "demo", filesModified: [] } as Parameters<typeof writeRecord>[0];
    const title = 'A \\ path with "quotes"\nand a new line';
    const digest = { title, projects: ["demo"], summary: "Summary", elements: [], files_touched: [] } as unknown as Parameters<typeof writeRecord>[1];
    writeRecord(session, digest, config);
    const file = recordFilePath(config, session.id, session.date, "demo");
    expect(matter(fs.readFileSync(file, "utf8")).data.title).toBe(title);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
