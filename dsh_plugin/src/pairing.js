/** Parse and validate the pairing material copied from AntiSIT. */

export const DEFAULT_ENDPOINT = 'http://127.0.0.1:17653/mcp';
const MAX_CLIPBOARD = 8192;
const TOKEN_RE = /^[A-Za-z0-9._~+/=-]{16,512}$/;

export class PairingError extends Error {
  constructor(code, message) {
    super(message);
    this.name = 'PairingError';
    this.code = code;
  }
}

function fail(code, message) {
  throw new PairingError(code, message);
}

/** Only a loopback HTTP AntiSIT endpoint is ever allowed. */
export function validateEndpoint(raw) {
  if (typeof raw !== 'string' || raw.length === 0 || raw.length > 2048) {
    fail('url', 'AntiSIT 连接地址无效');
  }
  let parsed;
  try {
    parsed = new URL(raw);
  } catch {
    fail('url', 'AntiSIT 连接地址无效');
  }
  if (parsed.protocol !== 'http:') fail('url', 'AntiSIT 地址必须使用本机 HTTP');
  if (parsed.username || parsed.password) fail('url', 'AntiSIT 连接地址不能包含凭据');
  const host = parsed.hostname.toLowerCase();
  if (host !== '127.0.0.1' && host !== 'localhost') {
    fail('url', '只允许连接手机本机的 AntiSIT');
  }
  if (!parsed.port || !/^\d+$/.test(parsed.port)) fail('url', 'AntiSIT 连接地址缺少有效端口');
  const port = Number(parsed.port);
  if (port < 1 || port > 65535) fail('url', 'AntiSIT 连接地址缺少有效端口');
  if (parsed.pathname !== '/mcp' || parsed.search || parsed.hash) {
    fail('url', 'AntiSIT 连接地址必须是本机 /mcp');
  }
  // Normalize localhost to IPv4: AntiSIT binds to 127.0.0.1 only.
  return `http://127.0.0.1:${port}/mcp`;
}

function validateToken(raw) {
  if (typeof raw !== 'string') fail('token', '剪贴板里没有 AntiSIT 令牌');
  const token = raw.trim();
  if (!TOKEN_RE.test(token)) fail('token', 'AntiSIT 令牌格式不正确');
  return token;
}

function tokenFromHeader(value) {
  if (typeof value !== 'string') return undefined;
  return value.replace(/^Bearer\s+/i, '').trim();
}

function fromServerEntry(entry) {
  if (!entry || typeof entry !== 'object' || Array.isArray(entry)) return undefined;
  const headers = entry.headers;
  if (!headers || typeof headers !== 'object') return undefined;
  let auth;
  for (const [key, value] of Object.entries(headers)) {
    if (key.toLowerCase() === 'authorization') auth = value;
  }
  const token = tokenFromHeader(auth);
  if (!token) return undefined;
  return { url: validateEndpoint(entry.url), token: validateToken(token) };
}

function fromObject(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    fail('format', '剪贴板里不是 AntiSIT 连接配置');
  }
  if (value.kind === 'antisit-mcp') {
    if (value.v !== 1) fail('format', 'AntiSIT 连接配置版本不受支持');
    return { url: validateEndpoint(value.url), token: validateToken(value.token) };
  }
  // Also accept a single MCP server object or a standard mcpServers wrapper.
  const direct = fromServerEntry(value);
  if (direct) return direct;
  if (value.mcpServers && typeof value.mcpServers === 'object' && !Array.isArray(value.mcpServers)) {
    for (const entry of Object.values(value.mcpServers)) {
      const parsed = fromServerEntry(entry);
      if (parsed) return parsed;
    }
  }
  fail('format', '剪贴板里不是 AntiSIT 连接配置');
}

/**
 * Accept the AntiSIT pairing JSON, a standard mcpServers entry, or a bare
 * temporary token. Returns { url, token } and never echoes the token.
 */
export function parsePairing(clipboardText) {
  if (typeof clipboardText !== 'string') {
    fail('empty', '没有读到剪贴板，请允许 DSH Go 读取剪贴板后再试');
  }
  const text = clipboardText.replace(/^\uFEFF/, '').trim();
  if (!text) fail('empty', '剪贴板里没有文字');
  if (text.length > MAX_CLIPBOARD) fail('format', '剪贴板内容过长，请只复制 AntiSIT 令牌或连接配置');
  if (text.startsWith('{')) {
    let value;
    try {
      value = JSON.parse(text);
    } catch {
      fail('format', '剪贴板内容不是有效的 AntiSIT 连接配置');
    }
    return fromObject(value);
  }
  return { url: DEFAULT_ENDPOINT, token: validateToken(text) };
}
