// Pure TypeScript client for the SanDrive REST API (zero external dependencies).
// Store bearer tokens in OS secure storage — never hardcode or write them to plain files.

export interface SanDriveConfig {
  baseUrl: string;
  token: string;
  rootPrefix?: string;
  chunkSize?: number;
}

export interface SanDriveNode {
  id: string;
  parent_id?: string | null;
  path: string;
  name: string;
  node_type: "dir" | "file" | string;
  size_bytes: number;
  mime_type?: string | null;
  updated_at?: string | null;
}

export interface SanDriveHealth {
  ok: boolean;
  service?: string;
  node_id?: string;
}

export interface SanDriveUploadSession {
  id: string;
  path?: string;
  chunk_size: number;
  expected_parts: number;
}

export interface SanDriveUploadOptions {
  mimeType?: string;
  onProgress?: (uploadedBytes: number, totalBytes: number) => void;
}

export class SanDriveError extends Error {
  readonly statusCode: number;

  constructor(statusCode: number, message: string) {
    super(message);
    this.name = "SanDriveError";
    this.statusCode = statusCode;
  }
}

export const DEFAULT_SANDRIVE_BASE_URL = "https://sandrive.sandroid.my.id";
export const DEFAULT_SANDRIVE_ROOT_PREFIX = "/san";
export const DEFAULT_SANDRIVE_CHUNK_SIZE = 8 * 1024 * 1024;

export function normalizePath(raw: string): string {
  const replaced = raw.replace(/\\/g, "/");
  const parts: string[] = [];
  for (const segment of replaced.split("/")) {
    if (!segment || segment === ".") continue;
    if (segment === "..") {
      parts.pop();
      continue;
    }
    parts.push(segment);
  }
  return parts.length === 0 ? "/" : `/${parts.join("/")}`;
}

export function joinPath(base: string, name: string): string {
  const cleanBase = normalizePath(base);
  const cleanName = name.replace(/\\/g, "/");
  return cleanBase === "/" ? normalizePath(`/${cleanName}`) : normalizePath(`${cleanBase}/${cleanName}`);
}

export class SanDriveClient {
  readonly baseUrl: string;
  readonly rootPrefix: string;
  readonly chunkSize: number;
  private readonly token: string;
  private readonly fetchImpl: typeof fetch;

  constructor(config: SanDriveConfig, fetchImpl?: typeof fetch) {
    this.baseUrl = config.baseUrl.replace(/\/+$/, "");
    this.token = config.token;
    this.rootPrefix = normalizePath(config.rootPrefix ?? DEFAULT_SANDRIVE_ROOT_PREFIX);
    this.chunkSize = Math.max(1, config.chunkSize ?? DEFAULT_SANDRIVE_CHUNK_SIZE);
    this.fetchImpl = fetchImpl ?? globalThis.fetch.bind(globalThis);
  }

  async health(): Promise<SanDriveHealth> {
    const res = await this.fetchImpl(`${this.baseUrl}/health`, { method: "GET" });
    await this.ensureOk(res);
    return (await res.json()) as SanDriveHealth;
  }

  async list(path = "/"): Promise<SanDriveNode[]> {
    const encoded = encodeURIComponent(normalizePath(path));
    const res = await this.authFetch(`/api/v1/ls?path=${encoded}`, { method: "GET" });
    const data = (await res.json()) as { items: SanDriveNode[] };
    return data.items;
  }

  async stat(path: string): Promise<SanDriveNode> {
    const encoded = encodeURIComponent(normalizePath(path));
    const res = await this.authFetch(`/api/v1/stat?path=${encoded}`, { method: "GET" });
    const data = (await res.json()) as { node: SanDriveNode };
    return data.node;
  }

  async mkdir(path: string): Promise<SanDriveNode> {
    const res = await this.authFetch("/api/v1/mkdir", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ path: normalizePath(path) }),
    });
    const data = (await res.json()) as { node: SanDriveNode };
    return data.node;
  }

  async move(src: string, dst: string): Promise<SanDriveNode> {
    const res = await this.authFetch("/api/v1/move", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ src: normalizePath(src), dst: normalizePath(dst) }),
    });
    const data = (await res.json()) as { node: SanDriveNode };
    return data.node;
  }

  async delete(path: string, permanent = false): Promise<void> {
    const encoded = encodeURIComponent(normalizePath(path));
    const flag = permanent ? "1" : "0";
    await this.authFetch(`/api/v1/node?path=${encoded}&permanent=${flag}`, { method: "DELETE" });
  }

  async uploadBytes(
    data: Uint8Array,
    remotePath: string,
    opts: SanDriveUploadOptions = {},
  ): Promise<SanDriveNode> {
    const totalSize = data.byteLength;
    const initBody: Record<string, unknown> = {
      path: normalizePath(remotePath),
      total_size: totalSize,
      chunk_size: this.chunkSize,
    };
    if (opts.mimeType) initBody.mime_type = opts.mimeType;

    const initRes = await this.authFetch("/api/v1/uploads/init", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(initBody),
    });
    const { session } = (await initRes.json()) as { session: SanDriveUploadSession };
    const effectiveChunk = session.chunk_size > 0 ? session.chunk_size : this.chunkSize;
    const encodedId = encodeURIComponent(session.id);

    if (totalSize === 0) {
      await this.authFetch(`/api/v1/uploads/${encodedId}/part/0`, {
        method: "PUT",
        headers: { "Content-Type": "application/octet-stream" },
        body: new Uint8Array(0),
      });
      opts.onProgress?.(0, 0);
    } else {
      let offset = 0;
      let partIndex = 0;
      while (offset < totalSize) {
        const end = Math.min(offset + effectiveChunk, totalSize);
        const slice = data.slice(offset, end);
        await this.authFetch(`/api/v1/uploads/${encodedId}/part/${partIndex}`, {
          method: "PUT",
          headers: { "Content-Type": "application/octet-stream" },
          body: slice,
        });
        offset = end;
        partIndex += 1;
        opts.onProgress?.(offset, totalSize);
      }
    }

    const completeRes = await this.authFetch(`/api/v1/uploads/${encodedId}/complete`, {
      method: "POST",
    });
    const done = (await completeRes.json()) as { node: SanDriveNode };
    return done.node;
  }

  async downloadBytes(
    remotePath: string,
    range?: { start: number; end: number },
  ): Promise<Uint8Array> {
    const encoded = encodeURIComponent(normalizePath(remotePath));
    const headers: Record<string, string> = {};
    if (range) {
      headers.Range = `bytes=${range.start}-${range.end}`;
    }
    const res = await this.authFetch(`/api/v1/files/download?path=${encoded}`, {
      method: "GET",
      headers,
    });
    return new Uint8Array(await res.arrayBuffer());
  }

  private async authFetch(pathAndQuery: string, init: RequestInit): Promise<Response> {
    const headers = new Headers(init.headers);
    headers.set("Authorization", `Bearer ${this.token}`);
    const res = await this.fetchImpl(`${this.baseUrl}${pathAndQuery}`, { ...init, headers });
    await this.ensureOk(res);
    return res;
  }

  private async ensureOk(res: Response): Promise<void> {
    if (res.ok) return;
    let message = "";
    const text = await res.text().catch(() => "");
    if (text) {
      try {
        const parsed = JSON.parse(text) as { message?: string; error?: string };
        message = parsed.message ?? parsed.error ?? "";
      } catch {
        message = text.trim();
      }
    }
    if (!message) {
      if (res.status === 401) message = "SanDrive authentication failed (401).";
      else if (res.status === 403) message = "SanDrive access denied (403).";
      else if (res.status === 404) message = "SanDrive path not found (404).";
      else message = `SanDrive HTTP error ${res.status}.`;
    }
    throw new SanDriveError(res.status, message.slice(0, 240));
  }
}
