import test from "node:test";
import assert from "node:assert/strict";
import {
  SanDriveClient,
  SanDriveError,
  joinPath,
  normalizePath,
} from "../src/core/sandrive";

function jsonResp(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

test("normalizePath and joinPath handle edge cases", () => {
  assert.equal(normalizePath(""), "/");
  assert.equal(normalizePath("san//shelf/./a/../b"), "/san/shelf/b");
  assert.equal(normalizePath("\\san\\a\\..\\b"), "/san/b");
  assert.equal(joinPath("/", "file.txt"), "/file.txt");
  assert.equal(joinPath("/san/shelf", "notes.md"), "/san/shelf/notes.md");
});

test("SanDriveClient handles health, CRUD, chunked upload, Range download, and HTTP errors", async () => {
  const parts = new Map();
  const payload = new TextEncoder().encode("Hello, SanDrive TS!");

  const mockFetch = async (url, init = {}) => {
    const parsed = new URL(url);
    const method = init.method ?? "GET";
    const headers = new Headers(init.headers);

    if (parsed.pathname === "/health") {
      assert.equal(headers.get("Authorization"), null);
      return jsonResp({ ok: true, service: "sandrive-gateway", node_id: "ibox-ima" });
    }

    assert.equal(headers.get("Authorization"), "Bearer sd_ts_token");

    if (parsed.pathname === "/api/v1/ls") {
      assert.equal(parsed.searchParams.get("path"), "/san");
      return jsonResp({
        path: "/san",
        items: [
          { id: "n1", path: "/san/docs", name: "docs", node_type: "dir", size_bytes: 0 },
          { id: "n2", path: "/san/docs/a.txt", name: "a.txt", node_type: "file", size_bytes: payload.byteLength },
        ],
      });
    }
    if (parsed.pathname === "/api/v1/stat") {
      const target = parsed.searchParams.get("path");
      if (target === "/san/unauth") return jsonResp({ error: "unauthorized", message: "bad token" }, 401);
      if (target === "/san/forbid") return jsonResp({ error: "forbidden", message: "denied" }, 403);
      return jsonResp({ node: { id: "n2", path: target, name: "a.txt", node_type: "file", size_bytes: 19 } });
    }
    if (parsed.pathname === "/api/v1/mkdir" && method === "POST") {
      return jsonResp({ node: { id: "n3", path: "/san/new", name: "new", node_type: "dir", size_bytes: 0 } }, 201);
    }
    if (parsed.pathname === "/api/v1/move" && method === "POST") {
      return jsonResp({ node: { id: "n2", path: "/san/b.txt", name: "b.txt", node_type: "file", size_bytes: 19 } });
    }
    if (parsed.pathname === "/api/v1/node" && method === "DELETE") {
      assert.equal(parsed.searchParams.get("permanent"), "1");
      return jsonResp({ deleted: true });
    }
    if (parsed.pathname === "/api/v1/uploads/init" && method === "POST") {
      return jsonResp({ session: { id: "sess_1", path: "/san/hello.txt", chunk_size: 6, expected_parts: 4 } }, 201);
    }
    if (parsed.pathname.startsWith("/api/v1/uploads/sess_1/part/") && method === "PUT") {
      const idx = Number(parsed.pathname.split("/").pop());
      parts.set(idx, new Uint8Array(init.body));
      return jsonResp({ ok: true, part_index: idx });
    }
    if (parsed.pathname === "/api/v1/uploads/sess_1/complete" && method === "POST") {
      return jsonResp({ node: { id: "n9", path: "/san/hello.txt", name: "hello.txt", node_type: "file", size_bytes: payload.byteLength } });
    }
    if (parsed.pathname === "/api/v1/files/download") {
      if (headers.get("Range") === "bytes=7-14") {
        return new Response(payload.slice(7, 15), {
          status: 206,
          headers: { "Content-Range": `bytes 7-14/${payload.byteLength}` },
        });
      }
      return new Response(payload, { status: 200 });
    }
    return jsonResp({ error: "not_found" }, 404);
  };

  const client = new SanDriveClient(
    { baseUrl: "https://sandrive.test/", token: "sd_ts_token", rootPrefix: "/san", chunkSize: 6 },
    mockFetch,
  );

  const health = await client.health();
  assert.equal(health.ok, true);
  assert.equal(health.node_id, "ibox-ima");

  const items = await client.list("/san/");
  assert.equal(items.length, 2);
  assert.equal(items[0].node_type, "dir");

  assert.equal((await client.stat("/san/a.txt")).id, "n2");
  assert.equal((await client.mkdir("/san/new")).path, "/san/new");
  assert.equal((await client.move("/san/a.txt", "/san/b.txt")).path, "/san/b.txt");
  await client.delete("/san/b.txt", true);

  const progress = [];
  const uploaded = await client.uploadBytes(payload, "/san/hello.txt", {
    mimeType: "text/plain",
    onProgress: (done, total) => progress.push([done, total]),
  });
  assert.equal(uploaded.id, "n9");
  assert.equal(progress.length, 4);
  assert.deepEqual(progress[progress.length - 1], [payload.byteLength, payload.byteLength]);

  const combined = new Uint8Array(payload.byteLength);
  let pos = 0;
  for (let i = 0; i < 4; i += 1) {
    const chunk = parts.get(i);
    combined.set(chunk, pos);
    pos += chunk.byteLength;
  }
  assert.deepEqual(combined, payload);

  const full = await client.downloadBytes("/san/hello.txt");
  assert.deepEqual(full, payload);

  const range = await client.downloadBytes("/san/hello.txt", { start: 7, end: 14 });
  assert.equal(new TextDecoder().decode(range), "SanDrive");

  await assert.rejects(
    () => client.stat("/san/unauth"),
    (err) => err instanceof SanDriveError && err.statusCode === 401,
  );
  await assert.rejects(
    () => client.stat("/san/forbid"),
    (err) => err instanceof SanDriveError && err.statusCode === 403,
  );
});
