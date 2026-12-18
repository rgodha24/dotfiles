// Thin Codex subscription proxy: picks a ChatGPT seat, swaps in its token, relays bytes.
// No retries, no body rewriting — the client sees exactly what chatgpt.com sends, like native codex.
//
// Routing: seats with a live 5h window (team) round-robin for new sessions; weekly-only seats
// (pro / pro lite) take overflow once every 5h seat is capped; capped seats with workspace usage
// credits come after that. A seat that keeps answering server_is_overloaded drops below all of
// those for a few minutes. Sessions stay on their seat while it
// stays eligible: a session only moves when its seat is blocked, never to chase a better seat
// (a move re-sends the whole context uncached).
//
// Reads the CLIProxyAPI auth files (codex-*.json). Token refresh is off by default because
// CLIProxyAPI refreshes those same files and codex refresh tokens are single-use; set
// CODEX_PROXY_REFRESH=1 once this is the only thing using them.
import { readdirSync, readFileSync, renameSync, statSync, writeFileSync } from "node:fs";
import type { Server, ServerWebSocket } from "bun";

const PORT = Number(process.env.PORT ?? 8320);
const HOST = process.env.HOST ?? "127.0.0.1";
const AUTH_DIR = process.env.AUTH_DIR ?? `${process.env.HOME}/.cli-proxy-api`;
const REFRESH = process.env.CODEX_PROXY_REFRESH === "1";
const UPSTREAM = "https://chatgpt.com/backend-api/codex";
const USAGE_URL = "https://chatgpt.com/backend-api/wham/usage";
const TOKEN_URL = "https://auth.openai.com/oauth/token";
const CLIENT_ID = "app_EMoamEEZ73f0CkXaXp7hrann";
const POLL_MS = 60_000;
const STICKY_TTL_MS = 60 * 60_000;
const HANDSHAKE_TIMEOUT_MS = 15_000;

type Window = { used: number; minutes: number; resetAt: number };
type Stats = { ok: number; overloaded: number; limited: number; failed: number };
type Account = {
  file: string;
  label: string;
  mtime: number;
  raw: Record<string, unknown>;
  accessToken: string;
  refreshToken: string;
  accountId: string;
  plan: string;
  expires: number;
  disabled: boolean;
  allowed: boolean;
  polled: boolean;
  windows: Window[];
  lastAssigned: number;
  refreshing?: Promise<void>;
  stats: Stats;
  credits: boolean; // capped seat can still run on workspace usage credits
  creditsBlockedUntil: number;
  overloads: number[];
};

const accounts = new Map<string, Account>();
const sessions = new Map<string, { file: string; seen: number }>();

const log = (...parts: unknown[]) => console.log(new Date().toISOString(), ...parts);
const short = (s: string | null | undefined) => (s ? s.slice(0, 13) : "-");

// ---------- accounts ----------

function labelFor(file: string) {
  return file.replace(/^codex-(?:[0-9a-f]{8}-)?/, "").replace(/(?:-team)?\.json$/, "");
}

function reload() {
  const seen = new Set<string>();
  for (const file of readdirSync(AUTH_DIR)) {
    if (!/^codex-.*\.json$/.test(file)) continue;
    const path = `${AUTH_DIR}/${file}`;
    let mtime: number;
    try {
      mtime = statSync(path).mtimeMs;
    } catch {
      continue;
    }
    seen.add(file);
    const existing = accounts.get(file);
    if (existing && existing.mtime === mtime) continue;
    let raw: Record<string, any>;
    try {
      raw = JSON.parse(readFileSync(path, "utf8"));
    } catch {
      continue; // mid-write; pick it up next pass
    }
    if (raw.type !== "codex" || !raw.access_token || !raw.account_id) continue;
    const acct: Account = existing ?? {
      file,
      label: labelFor(file),
      allowed: true,
      polled: false,
      windows: [],
      lastAssigned: 0,
      stats: { ok: 0, overloaded: 0, limited: 0, failed: 0 },
      credits: false,
      creditsBlockedUntil: 0,
      overloads: [],
    } as Account;
    Object.assign(acct, {
      mtime,
      raw,
      accessToken: raw.access_token,
      refreshToken: raw.refresh_token ?? "",
      accountId: raw.account_id,
      plan: raw.plan_type ?? "?",
      expires: raw.expired ? Date.parse(raw.expired) : 0,
      disabled: raw.disabled === true,
    });
    accounts.set(file, acct);
  }
  for (const file of accounts.keys()) if (!seen.has(file)) accounts.delete(file);
}

async function refresh(acct: Account) {
  if (!REFRESH || !acct.refreshToken || acct.expires - Date.now() > 24 * 3600_000) return;
  acct.refreshing ??= (async () => {
    try {
      const res = await fetch(TOKEN_URL, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          client_id: CLIENT_ID,
          grant_type: "refresh_token",
          refresh_token: acct.refreshToken,
          scope: "openid profile email",
        }),
      });
      if (!res.ok) return log("refresh failed", acct.label, res.status);
      const tok: any = await res.json();
      const now = new Date();
      const next = {
        ...acct.raw,
        access_token: tok.access_token,
        refresh_token: tok.refresh_token ?? acct.refreshToken,
        id_token: tok.id_token ?? acct.raw.id_token,
        last_refresh: now.toISOString(),
        expired: new Date(now.getTime() + (tok.expires_in ?? 864000) * 1000).toISOString(),
      };
      const path = `${AUTH_DIR}/${acct.file}`;
      writeFileSync(`${path}.tmp`, JSON.stringify(next, null, 2), { mode: 0o600 });
      renameSync(`${path}.tmp`, path);
      acct.mtime = -1; // force reload
      reload();
      log("refreshed", acct.label);
    } catch (err) {
      log("refresh error", acct.label, String(err));
    } finally {
      acct.refreshing = undefined;
    }
  })();
  await acct.refreshing;
}

async function poll(acct: Account) {
  await refresh(acct);
  try {
    const res = await fetch(USAGE_URL, {
      headers: {
        authorization: `Bearer ${acct.accessToken}`,
        "chatgpt-account-id": acct.accountId,
        originator: "codex_cli_rs",
      },
    });
    if (!res.ok) {
      acct.allowed = false; // signed out or revoked; CLIProxyAPI's refresh lands via reload()
      acct.polled = true;
      return log("usage poll", acct.label, res.status);
    }
    const body: any = await res.json();
    const rl = body.rate_limit ?? {};
    acct.allowed = rl.allowed !== false && rl.limit_reached !== true;
    const credits = body.credits ?? {};
    acct.credits =
      credits.has_credits === true && credits.overage_limit_reached !== true && body.spend_control?.reached !== true;
    acct.windows = [rl.primary_window, rl.secondary_window]
      .filter(Boolean)
      .map((w: any) => ({
        used: w.used_percent ?? 0,
        minutes: Math.round((w.limit_window_seconds ?? 0) / 60),
        resetAt: (w.reset_at ?? 0) * 1000,
      }));
    acct.plan = body.plan_type ?? acct.plan;
    acct.polled = true;
  } catch (err) {
    log("usage poll error", acct.label, String(err));
  }
}

async function pollAll() {
  reload();
  await Promise.all([...accounts.values()].filter((a) => !a.disabled).map(poll));
}

// update from an in-stream codex.rate_limits event (same shape codex itself parses)
function observeRateLimits(acct: Account, ev: any) {
  const rl = ev?.rate_limits;
  if (!rl) return;
  acct.windows = [rl.primary, rl.secondary].filter(Boolean).map((w: any) => ({
    used: w.used_percent ?? 0,
    minutes: w.window_minutes ?? 0,
    resetAt: (w.reset_at ?? 0) * 1000,
  }));
  if (acct.windows.some((w) => w.used >= 100 && w.resetAt > Date.now())) markLimited(acct);
}

function markLimited(acct: Account) {
  // a limit error on a seat that was already capped means its credits ran out too
  if (!acct.allowed) acct.creditsBlockedUntil = Date.now() + 10 * 60_000;
  if (!acct.allowed) return;
  acct.allowed = false;
  log("limited", acct.label);
  setTimeout(() => poll(acct), 5_000);
}

// ---------- routing ----------

const hasFiveHour = (a: Account) => a.windows.some((w) => w.minutes === 300);
const OVERLOAD_WINDOW_MS = 5 * 60_000;
function overloaded(a: Account) {
  const cutoff = Date.now() - OVERLOAD_WINDOW_MS;
  a.overloads = a.overloads.filter((t) => t > cutoff);
  return a.overloads.length >= 2;
}
const onCredits = (a: Account) => !a.allowed;
const tier = (a: Account) => (onCredits(a) ? 2 : hasFiveHour(a) ? 0 : 1) + (overloaded(a) ? 3 : 0);
const eligible = (a: Account) =>
  !a.disabled && (a.allowed || (a.credits && a.creditsBlockedUntil < Date.now()));

function pick(sessionKey: string | null, assign: boolean): Account | undefined {
  const now = Date.now();
  const pool = [...accounts.values()].filter(eligible);
  const best = pool.length ? Math.min(...pool.map(tier)) : Infinity;
  if (sessionKey) {
    const bound = sessions.get(sessionKey);
    const acct = bound && accounts.get(bound.file);
    if (bound && acct && now - bound.seen < STICKY_TTL_MS && eligible(acct)) {
      bound.seen = now;
      return acct;
    }
  }
  let acct = pool.filter((a) => tier(a) === best).sort((a, b) => a.lastAssigned - b.lastAssigned)[0];
  // nothing eligible: send it to the seat that frees up first and let chatgpt.com say why
  acct ??= [...accounts.values()]
    .filter((a) => !a.disabled)
    .sort((a, b) => resetOf(a) - resetOf(b))[0];
  if (acct && assign) {
    acct.lastAssigned = now;
    if (sessionKey) sessions.set(sessionKey, { file: acct.file, seen: now });
  }
  return acct;
}

function resetOf(a: Account) {
  const blocking = a.windows.filter((w) => w.used >= 100).map((w) => w.resetAt);
  return blocking.length ? Math.max(...blocking) : 0;
}

function sessionKeyOf(req: Request) {
  const h = req.headers;
  return h.get("session_id") ?? h.get("session-id") ?? h.get("thread-id") ?? h.get("conversation_id");
}

// ---------- forwarding ----------

const DROP = new Set([
  "host", "authorization", "chatgpt-account-id", "connection", "upgrade", "content-length",
  "accept-encoding", "keep-alive", "transfer-encoding", "proxy-connection", "te", "trailer",
]);

function upstreamHeaders(req: Request, acct: Account) {
  const h = new Headers();
  for (const [k, v] of req.headers) {
    if (DROP.has(k) || k.startsWith("sec-websocket-")) continue;
    h.set(k, v);
  }
  h.set("authorization", `Bearer ${acct.accessToken}`);
  h.set("chatgpt-account-id", acct.accountId);
  return h;
}

// classify a chunk of upstream output for stats; returns a terminal outcome if it has one
function scan(acct: Account, text: string): "ok" | "overloaded" | "limited" | "failed" | null {
  if (text.includes('"codex.rate_limits"')) {
    for (const line of text.split("\n")) {
      const json = line.startsWith("data: ") ? line.slice(6) : line;
      if (json.includes('"codex.rate_limits"')) {
        try {
          observeRateLimits(acct, JSON.parse(json));
        } catch {}
      }
    }
  }
  if (text.includes('"type":"response.completed"')) return "ok";
  if (text.includes("server_is_overloaded")) return "overloaded";
  if (text.includes("usage_limit_reached") || text.includes("rate_limit_exceeded")) {
    markLimited(acct);
    return "limited";
  }
  if (text.includes('"type":"response.failed"') || text.startsWith('{"type":"error"')) return "failed";
  return null;
}

function record(acct: Account, outcome: keyof Stats, what: string, key: string | null, started: number) {
  acct.stats[outcome]++;
  if (outcome === "overloaded") acct.overloads.push(Date.now());
  // the turn already failed, so re-picking costs nothing extra; lets the retry land elsewhere
  if (key && (outcome === "overloaded" || outcome === "limited")) sessions.delete(key);
  log(what, `sess=${short(key)}`, `acct=${acct.label}`, outcome, `${((Date.now() - started) / 1000).toFixed(1)}s`);
}

async function proxyHttp(req: Request, url: URL) {
  const key = sessionKeyOf(req);
  const isTurn = req.method === "POST" && url.pathname.startsWith("/v1/responses");
  const acct = pick(key, isTurn);
  if (!acct) return Response.json({ error: { message: "no codex accounts", type: "server_error" } }, { status: 503 });
  await refresh(acct);
  const started = Date.now();
  const res = await fetch(UPSTREAM + url.pathname.replace(/^\/v1/, "") + url.search, {
    method: req.method,
    headers: upstreamHeaders(req, acct),
    body: req.method === "GET" || req.method === "HEAD" ? undefined : await req.arrayBuffer(),
    redirect: "manual",
  });
  const headers = new Headers(res.headers);
  for (const h of ["content-encoding", "content-length", "transfer-encoding", "connection"]) headers.delete(h);
  if (!isTurn) return new Response(res.body, { status: res.status, headers });
  if (res.status === 429) markLimited(acct);
  if (!res.ok || !res.body) {
    record(acct, res.status === 429 ? "limited" : res.status === 503 ? "overloaded" : "failed", `http ${res.status}`, key, started);
    return new Response(res.body, { status: res.status, headers });
  }
  let outcome: ReturnType<typeof scan> = null;
  const decoder = new TextDecoder();
  const body = res.body.pipeThrough(
    new TransformStream<Uint8Array, Uint8Array>({
      transform(chunk, ctl) {
        outcome ??= scan(acct, decoder.decode(chunk, { stream: true }));
        ctl.enqueue(chunk);
      },
      flush() {
        record(acct, outcome ?? "failed", "http", key, started);
      },
    }),
  );
  return new Response(body, { status: res.status, headers });
}

type WsData = { up: WebSocket; acct: Account; key: string | null; buffered: (string | ArrayBuffer)[]; client?: ServerWebSocket<WsData>; turnStarted: number; turnDone: boolean };

const sendableClose = (c: number) => (c === 1000 || (c >= 1001 && c <= 1003) || (c >= 1007 && c <= 1014) || (c >= 3000 && c <= 4999) ? c : 1011);

async function proxyWebsocket(req: Request, url: URL, server: Server) {
  const key = sessionKeyOf(req);
  const acct = pick(key, true);
  if (!acct) return Response.json({ error: { message: "no codex accounts", type: "server_error" } }, { status: 503 });
  await refresh(acct);
  const target = `${UPSTREAM.replace(/^https/, "wss")}${url.pathname.replace(/^\/v1/, "")}${url.search}`;
  // connect upstream first so a rejected handshake reaches the client as an HTTP error, not a dead socket
  const up = new WebSocket(target, { headers: Object.fromEntries(upstreamHeaders(req, acct)) } as any);
  up.binaryType = "arraybuffer";
  const data: WsData = { up, acct, key, buffered: [], turnStarted: Date.now(), turnDone: false };
  up.onmessage = (ev) => {
    const msg = ev.data as string | ArrayBuffer;
    if (typeof msg === "string") {
      const outcome = scan(acct, msg);
      if (outcome && !data.turnDone) {
        data.turnDone = true; // an overload sends both an error and a response.failed frame
        record(acct, outcome, "ws", key, data.turnStarted);
      }
    }
    if (data.client) data.client.send(msg);
    else data.buffered.push(msg);
  };
  const opened = await new Promise<boolean>((resolve) => {
    const timer = setTimeout(() => resolve(false), HANDSHAKE_TIMEOUT_MS);
    up.onopen = () => (clearTimeout(timer), resolve(true));
    up.onerror = () => (clearTimeout(timer), resolve(false));
    up.onclose = () => (clearTimeout(timer), resolve(false));
  });
  if (!opened) {
    try { up.close(); } catch {}
    record(acct, "failed", "ws handshake", key, data.turnStarted);
    return Response.json({ error: { message: "upstream websocket handshake failed", type: "server_error" } }, { status: 502 });
  }
  up.onclose = (ev) => data.client?.close(sendableClose(ev.code), ev.reason);
  up.onerror = () => data.client?.close(1011, "upstream error");
  if (server.upgrade(req, { data })) return undefined;
  up.close();
  return new Response("upgrade failed", { status: 400 });
}

// ---------- server ----------

function status() {
  return {
    port: PORT,
    refresh: REFRESH,
    sessions: sessions.size,
    accounts: [...accounts.values()].map((a) => ({
      label: a.label,
      plan: a.plan,
      eligible: eligible(a),
      tier: tier(a),
      onCredits: onCredits(a),
      credits: a.credits,
      overloads5m: a.overloads.length,
      windows: a.windows.map((w) => ({ used: w.used, minutes: w.minutes, resetAt: new Date(w.resetAt).toISOString() })),
      stats: a.stats,
    })),
  };
}

await pollAll();
setInterval(pollAll, POLL_MS);
setInterval(() => {
  const cutoff = Date.now() - STICKY_TTL_MS;
  for (const [k, v] of sessions) if (v.seen < cutoff) sessions.delete(k);
}, 5 * 60_000);

Bun.serve<WsData, never>({
  hostname: HOST,
  port: PORT,
  idleTimeout: 0, // SSE turns can sit quiet while the model thinks
  async fetch(req, server) {
    const url = new URL(req.url);
    if (url.pathname === "/status") return Response.json(status());
    if (!url.pathname.startsWith("/v1/")) return new Response("not found", { status: 404 });
    try {
      if (req.headers.get("upgrade")?.toLowerCase() === "websocket") return await proxyWebsocket(req, url, server);
      return await proxyHttp(req, url);
    } catch (err) {
      log("proxy error", url.pathname, String(err));
      return Response.json({ error: { message: String(err), type: "server_error" } }, { status: 502 });
    }
  },
  websocket: {
    idleTimeout: 960,
    maxPayloadLength: 256 * 1024 * 1024,
    open(ws) {
      ws.data.client = ws;
      for (const msg of ws.data.buffered) ws.send(msg);
      ws.data.buffered = [];
    },
    message(ws, msg) {
      if (typeof msg === "string" && msg.includes('"response.create"')) {
        ws.data.turnStarted = Date.now();
        ws.data.turnDone = false;
      }
      ws.data.up.send(msg);
    },
    close(ws, code, reason) {
      try { ws.data.up.close(sendableClose(code), reason); } catch {}
    },
  },
});

log(`codex-proxy on ${HOST}:${PORT}`, [...accounts.values()].map((a) => `${a.label}:${eligible(a) ? "ok" : "capped"}`).join(" "));
