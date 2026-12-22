// AntiSIT 设计工作台 · 本地服务
// 同一端口同时提供：构建后的站点（/）、编辑器（/studio/）、成品预览（/preview/）
import http from "node:http";
import fs from "node:fs";
import fsp from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { spawn } from "node:child_process";
import { buildDeliver } from "./export.mjs";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, "..");
const DIST = path.join(ROOT, "site", "dist");
const STUDIO = HERE;
const PUBLIC = path.join(STUDIO, "public");
const UPLOADS = path.join(STUDIO, "uploads");
const STATE_FILE = path.join(STUDIO, "state.json");
const STATE_BAK = path.join(STUDIO, "state.json.bak");
const STATE_TMP = path.join(STUDIO, "state.json.tmp");
const HISTORY = path.join(STUDIO, "history");
const HISTORY_MAX = 600;
const HISTORY_GAP = 60 * 1000;
const HISTORY_LATEST = "state-latest.json";
let lastHistoryAt = 0;
const DELIVER = path.join(ROOT, "deliver", "antiSIT");

const MIME = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".webp": "image/webp",
  ".svg": "image/svg+xml",
  ".ico": "image/x-icon",
  ".woff2": "font/woff2",
  ".txt": "text/plain; charset=utf-8",
  ".md": "text/markdown; charset=utf-8"
};

function send(res, code, body, type = "application/json; charset=utf-8") {
  const buf = Buffer.isBuffer(body) ? body : Buffer.from(typeof body === "string" ? body : JSON.stringify(body));
  res.writeHead(code, { "Content-Type": type, "Cache-Control": "no-store" });
  res.end(buf);
}

async function readBody(req, limit = 20 * 1024 * 1024) {
  const chunks = [];
  let size = 0;
  for await (const c of req) {
    size += c.length;
    if (size > limit) throw new Error("body too large");
    chunks.push(c);
  }
  return Buffer.concat(chunks);
}

function stamp(d = new Date()) {
  const p = (n, w = 2) => String(n).padStart(w, "0");
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}-${p(d.getMilliseconds(), 3)}`;
}

async function readState() {
  // 主文件坏了就退回上一份备份；两份都读不到才用空状态
  for (const file of [STATE_FILE, STATE_BAK]) {
    try {
      const s = JSON.parse(await fsp.readFile(file, "utf8"));
      if (s && Array.isArray(s.edits)) return s;
    } catch {}
  }
  return { v: 1, edits: [], tokens: [], updatedAt: 0 };
}

async function saveHistory(data) {
  try {
    await fsp.mkdir(HISTORY, { recursive: true });
    // 最新一份每次保存都覆盖：即使两次快照间隔不到一分钟，也永远有“刚才”的版本
    await fsp.writeFile(path.join(HISTORY, HISTORY_LATEST), data, "utf8");
    const now = Date.now();
    if (now - lastHistoryAt < HISTORY_GAP) return; // 一分钟一个时间点，够找回，也不会刷爆磁盘
    lastHistoryAt = now;
    await fsp.writeFile(path.join(HISTORY, `state-${stamp()}.json`), data, "utf8");
    const files = (await fsp.readdir(HISTORY)).filter((f) => /^state-\d{8}-\d{6}-\d{3}\.json$/.test(f)).sort();
    for (const f of files.slice(0, Math.max(0, files.length - HISTORY_MAX))) {
      await fsp.rm(path.join(HISTORY, f), { force: true });
    }
  } catch (err) {
    console.error("写入历史版本失败", err);
  }
}

async function writeState(state) {
  state.updatedAt = Date.now();
  const data = JSON.stringify(state, null, 2);
  // 先写临时文件，再替换正式文件；替换前把上一版留成 .bak
  await fsp.writeFile(STATE_TMP, data, "utf8");
  try {
    // 主文件损坏时不要拿它覆盖上一份好备份
    JSON.parse(await fsp.readFile(STATE_FILE, "utf8"));
    await fsp.copyFile(STATE_FILE, STATE_BAK);
  } catch {}
  await fsp.rename(STATE_TMP, STATE_FILE);
  await saveHistory(data);
  return state;
}

async function listHistory(limit = 80) {
  await fsp.mkdir(HISTORY, { recursive: true });
  const files = [HISTORY_LATEST, ...(await fsp.readdir(HISTORY))
    .filter((f) => /^state-\d{8}-\d{6}-\d{3}\.json$/.test(f))
    .sort()
    .reverse()];
  const items = [];
  const seen = new Set();
  for (const file of files) {
    try {
      const s = JSON.parse(await fsp.readFile(path.join(HISTORY, file), "utf8"));
      const updatedAt = Number(s.updatedAt) || 0;
      if (seen.has(updatedAt)) continue;
      seen.add(updatedAt);
      items.push({
        file,
        updatedAt,
        edits: Array.isArray(s.edits) ? s.edits.length : 0,
        tokens: Array.isArray(s.tokens) ? s.tokens.length : 0
      });
      if (items.length >= limit) break;
    } catch {}
  }
  return items;
}

function historyPath(name) {
  if (name !== HISTORY_LATEST && !/^state-\d{8}-\d{6}-\d{3}\.json$/.test(name)) return null;
  return path.join(HISTORY, name);
}

function safeJoin(base, rel) {
  const p = path.resolve(base, "." + path.sep + rel);
  if (p !== base && !p.startsWith(base + path.sep)) return null;
  return p;
}

async function serveFile(res, file) {
  try {
    const st = await fsp.stat(file);
    if (!st.isFile()) return false;
    const ext = path.extname(file).toLowerCase();
    send(res, 200, await fsp.readFile(file), MIME[ext] || "application/octet-stream");
    return true;
  } catch {
    return false;
  }
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, "http://127.0.0.1");
  const pathname = decodeURIComponent(url.pathname);

  try {
    // ---------- API ----------
    if (pathname === "/api/state" && req.method === "GET") {
      return send(res, 200, await readState());
    }
    if (pathname === "/api/state" && (req.method === "PUT" || req.method === "POST")) {
      const raw = await readBody(req);
      const state = JSON.parse(raw.toString("utf8"));
      if (!state || typeof state !== "object" || !Array.isArray(state.edits)) throw new Error("bad state");
      await writeState(state);
      return send(res, 200, { ok: true, updatedAt: state.updatedAt, edits: state.edits.length, tokens: (state.tokens || []).length });
    }

    if (pathname === "/api/history" && req.method === "GET") {
      return send(res, 200, { items: await listHistory() });
    }

    if (pathname.startsWith("/api/history/") && req.method === "GET") {
      const file = historyPath(pathname.slice("/api/history/".length));
      if (!file || !(await serveFile(res, file))) return send(res, 404, { error: "version not found" });
      return;
    }

    if (pathname === "/api/restore" && req.method === "POST") {
      const body = JSON.parse((await readBody(req)).toString("utf8"));
      const file = historyPath(String(body.file || ""));
      if (!file) return send(res, 400, { error: "bad version" });
      const state = JSON.parse(await fsp.readFile(file, "utf8"));
      if (!state || !Array.isArray(state.edits)) return send(res, 400, { error: "bad version" });
      await writeState(state);
      return send(res, 200, { ok: true, state });
    }

    if (pathname === "/api/upload" && req.method === "POST") {
      const name = url.searchParams.get("name") || "image.png";
      const ext = path.extname(name).toLowerCase() || ".png";
      if (![".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg"].includes(ext)) {
        return send(res, 400, { error: "只支持 png / jpg / webp / gif / svg" });
      }
      await fsp.mkdir(UPLOADS, { recursive: true });
      const file = "up-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 7) + ext;
      await fsp.writeFile(path.join(UPLOADS, file), await readBody(req));
      return send(res, 200, { ok: true, url: "/studio/uploads/" + file });
    }

    if (pathname === "/api/export" && req.method === "POST") {
      // 优先用编辑器刚发来的内存状态：即使自动保存失败，成品也和眼前一致
      let state = null;
      try {
        const raw = await readBody(req);
        if (raw.length) {
          const body = JSON.parse(raw.toString("utf8"));
          state = body && body.state ? body.state : body;
        }
      } catch {}
      if (!state || !Array.isArray(state.edits)) state = await readState();
      const result = await buildDeliver({ state, distDir: DIST, outDir: DELIVER, uploadsDir: UPLOADS });
      return send(res, 200, { ok: true, ...result, saved: state.updatedAt || 0 });
    }

    if (pathname === "/api/reveal" && req.method === "POST") {
      const body = JSON.parse((await readBody(req)).toString("utf8"));
      const target = body.path && path.resolve(String(body.path));
      if (target && fs.existsSync(target)) {
        spawn("explorer.exe", [target], { detached: true, stdio: "ignore" }).unref();
      }
      return send(res, 200, { ok: true });
    }

    if (pathname === "/api/health") {
      return send(res, 200, {
        ok: true,
        dist: fs.existsSync(DIST),
        deliver: fs.existsSync(DELIVER),
        history: fs.existsSync(HISTORY),
        pid: process.pid
      });
    }

    // ---------- 静态资源 ----------
    if (pathname === "/favicon.ico") {
      res.writeHead(204, { "Cache-Control": "no-store" });
      return res.end();
    }
    if (pathname === "/studio") {
      res.writeHead(302, { Location: "/studio/" });
      return res.end();
    }
    if (pathname.startsWith("/studio/uploads/")) {
      const f = safeJoin(UPLOADS, pathname.slice("/studio/uploads/".length));
      if (f && (await serveFile(res, f))) return;
      return send(res, 404, "not found", "text/plain");
    }
    if (pathname.startsWith("/studio/")) {
      let rel = pathname.slice("/studio/".length);
      if (!rel || rel.endsWith("/")) rel += "index.html";
      const f = safeJoin(PUBLIC, rel);
      if (f && (await serveFile(res, f))) return;
      return send(res, 404, "not found", "text/plain");
    }
    if (pathname.startsWith("/preview/")) {
      const rel = pathname.slice("/preview/".length) || "index.html";
      const f = safeJoin(DELIVER, rel);
      if (f && (await serveFile(res, f))) return;
      return send(res, 404, "not found", "text/plain");
    }

    let rel = pathname === "/" ? "index.html" : pathname.slice(1);
    const f = safeJoin(DIST, rel);
    if (f && (await serveFile(res, f))) return;

    return send(res, 404, "not found", "text/plain");
  } catch (err) {
    console.error(err);
    return send(res, 500, { error: String(err && err.message ? err.message : err) });
  }
});

const PORT = Number(process.env.STUDIO_PORT || 5178);
server.listen(PORT, "127.0.0.1", async () => {
  const url = `http://127.0.0.1:${PORT}/studio/`;
  console.log("");
  console.log("  AntiSIT 设计工作台已启动");
  console.log("  ------------------------------------");
  console.log("  编辑器    " + url);
  console.log("  站点预览  http://127.0.0.1:" + PORT + "/");
  console.log("  成品预览  http://127.0.0.1:" + PORT + "/preview/");
  console.log("");
  if (process.env.STUDIO_NO_OPEN !== "1") {
    spawn("cmd", ["/c", "start", "", url], { detached: true, stdio: "ignore" }).unref();
  }
});

server.on("error", (err) => {
  if (err.code === "EADDRINUSE") {
    console.error(`端口 ${PORT} 被占用，可用 STUDIO_PORT=其他端口 再启动。`);
    process.exit(1);
  }
  throw err;
});
