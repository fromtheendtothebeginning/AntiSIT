/*
 * 学习通签到（AntiSIT 第三方 Cordis 拓展）
 *
 * 参考与协议依据：
 *  - AneryCoft/course_helper（GPL-3.0）：学习通多账号、签到类型、二维码解析与定位提交
 *  - aquamarine5/ChaoxingSignFaker：微信签到页取手势/签到码、位置签到的 locationResult 形式
 *  - HEDBS/chaoxing-sign、cxOrz/chaoxing-signin：各签到接口参数与 accountManage 姓名解析
 *
 * 所有请求走宿主 ctx.net.request（自带账号 Cookie），Cookie 存在 ctx.secrets。
 * 写操作（签到）每个账号只提交一次，不做自动重试；网络异常时提示用户先核实。
 */

const CX_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
  + '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

const CX_COOKIE_URLS = [
  'https://chaoxing.com',
  'https://passport2.chaoxing.com',
  'https://i.chaoxing.com',
  'https://mooc1.chaoxing.com',
  'https://mooc1-api.chaoxing.com',
  'https://mooc2-ans.chaoxing.com',
];

const LOCATION_API = 'https://anticraft.top/api/location/reverse';

const K_ACCOUNTS = 'cx.accounts.v1';
const K_ACTIVE = 'cx.active.v1';
const K_LOGS = 'cx.logs.v1';
const K_LOCS = 'cx.locations.v1';
const K_DEVICE = 'cx.device.v1';
const K_LOC_MIGRATED = 'cx.loc.gcj.v1';
const SECRET_PREFIX = 'cx.cookie.';

const SIGN_URL = 'https://mobilelearn.chaoxing.com/pptSign/stuSignajax';
const ACTIVE_INFO_URL = 'https://mobilelearn.chaoxing.com/v2/apis/active/getPPTActiveInfo';
const SIGN_DETAIL_URL = 'https://mobilelearn.chaoxing.com/newsign/signDetail';
const WX_PRESIGN_URL = 'https://mobilewx.chaoxing.com/widget/weixin/sign/stuSignController/preSign';

const TYPE_LABELS = {
  normal: '普通/拍照签到',
  qr: '二维码签到',
  gesture: '手势签到',
  location: '位置签到',
  code: '签到码签到',
};

const OTHER_KIND = { 0: 'normal', 2: 'qr', 3: 'gesture', 4: 'location', 5: 'code' };

let ctx = null;
let ui = { sub: null, tabs: null, seg: null, content: null };

const state = {
  accounts: [],
  activeId: '',
  logs: [],
  locations: [],
  tab: 'sign',
  courses: [],
  activities: [],
  loadingActs: false,
  actError: '',
  deviceId: '',
};

// ==================== 小工具 ====================

function el(tag, attrs, children) {
  return window.AntiUI.el(tag, attrs, children);
}

// AntiUI.card 在没有子节点时不会建 .au-card-body；这里保证卡片总有 body 可以后追加内容。
function makeCard(opts) {
  const next = Object.assign({}, opts || {});
  if (next.children == null || (Array.isArray(next.children) && next.children.length === 0)) {
    next.children = el('span');
  }
  return window.AntiUI.card(next);
}

function sleep(ms) {
  return new Promise(function (resolve) { setTimeout(resolve, ms); });
}

function errText(e) {
  if (!e) return '未知错误';
  if (typeof e === 'string') return e;
  return e.message || String(e);
}

function toast(text) {
  if (!ctx || !ctx.ui || ctx.ui.headless) return;
  try { ctx.ui.toast(String(text)); } catch (_) {}
}

function safeId(s) {
  return String(s == null ? '' : s).replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 64);
}

function randomCode() {
  try {
    const arr = new Uint8Array(12);
    crypto.getRandomValues(arr);
    let bin = '';
    for (let i = 0; i < arr.length; i += 1) bin += String.fromCharCode(arr[i]);
    return btoa(bin);
  } catch (_) {
    return 'dc' + Math.random().toString(36).slice(2) + Date.now().toString(36);
  }
}

function fmtTime(ms) {
  let n = Number(ms);
  if (!isFinite(n) || n <= 0) return '';
  if (n < 1e12) n *= 1000;
  const d = new Date(n);
  const p = function (v) { return v < 10 ? '0' + v : String(v); };
  return p(d.getMonth() + 1) + '-' + p(d.getDate()) + ' ' + p(d.getHours()) + ':' + p(d.getMinutes());
}

function decodeHtml(s) {
  return String(s == null ? '' : s)
    .replace(/\\u([0-9a-fA-F]{4})/g, function (_, h) {
      return String.fromCharCode(parseInt(h, 16));
    })
    .replace(/&#x([0-9a-fA-F]+);/g, function (_, h) {
      return String.fromCharCode(parseInt(h, 16));
    })
    .replace(/&#(\d+);/g, function (_, n) {
      return String.fromCharCode(parseInt(n, 10));
    })
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>');
}

function cleanName(raw) {
  let s = decodeHtml(String(raw == null ? '' : raw)).replace(/\s+/g, ' ').trim();
  s = s.replace(/^["'\s]+|["'\s]+$/g, '');
  if (!s || /^(null|undefined|none|未知用户|未知|学习通)$/i.test(s)) return '';
  return s.slice(0, 30);
}

function extractAccountName(html) {
  const text = String(html || '');
  const msgRe = /messageName["']?\s*[:=]\s*["']([^"']{1,40})["']/g;
  let m = msgRe.exec(text);
  while (m) {
    const name = cleanName(m[1]);
    if (name) return name;
    m = msgRe.exec(text);
  }
  const patterns = [
    /class="fr colorBlue"[^>]*>\s*([^<\s]+)\s*<\/p>/,
    /colorBlue[^>]*>([^<]{1,30})</,
    /class="[^"]*(?:user-name|userName|username|nick|nickname)[^"]*"[^>]*>\s*([^<]{1,30})\s*</,
    /id="[^"]*(?:userName|user-name|nick)[^"]*"[^>]*>\s*([^<]{1,30})\s*</,
  ];
  for (let i = 0; i < patterns.length; i += 1) {
    const hit = text.match(patterns[i]);
    if (hit) {
      const name = cleanName(hit[1]);
      if (name) return name;
    }
  }
  return '';
}

// ==================== 学习通 SSO 用户信息（RSA 设备信息） ====================

const RSA_MODULUS_HEX = 'bbf5df0eb748426f1c522120bac7c482c1306ca454b394b28725462aa0536ed5'
  + '34916b0e2111890e9ef11a2f5572a3157a1d7703af3c18bda15969968f40f1677c21d9cb9750c3172689f8121'
  + 'ea4bea0a5f0e3462ce1c548aa753977dd12ec459245d060957e3cf6396a55a35c412903c764d8982f836c0abd155fc1534f4849';

function textToUtf8Bytes(text) {
  if (typeof TextEncoder !== 'undefined') return Array.from(new TextEncoder().encode(String(text)));
  const enc = unescape(encodeURIComponent(String(text)));
  const out = [];
  for (let i = 0; i < enc.length; i += 1) out.push(enc.charCodeAt(i) & 255);
  return out;
}

function bytesToBase64(bytes) {
  let bin = '';
  for (let i = 0; i < bytes.length; i += 1) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

function randomNonZeroBytes(len) {
  const out = new Uint8Array(len);
  let filled = 0;
  while (filled < len) {
    try {
      const buf = new Uint8Array(Math.max(8, (len - filled) * 2));
      crypto.getRandomValues(buf);
      for (let i = 0; i < buf.length && filled < len; i += 1) {
        if (buf[i] !== 0) out[filled++] = buf[i];
      }
    } catch (_) {
      for (let i = filled; i < len; i += 1) out[i] = Math.floor(Math.random() * 255) + 1;
      filled = len;
    }
  }
  return out;
}

function rsaModPow(base, exp, mod) {
  let result = 1n;
  let b = base % mod;
  let e = exp;
  while (e > 0n) {
    if ((e & 1n) === 1n) result = (result * b) % mod;
    b = (b * b) % mod;
    e >>= 1n;
  }
  return result;
}

// RSA/ECB/PKCS1Padding，1024 位密钥，按 117 字节分块
function rsaPkcs1Encrypt(plainBytes) {
  const k = 128;
  const maxChunk = 117;
  const mod = BigInt('0x' + RSA_MODULUS_HEX);
  const exp = 65537n;
  const out = [];
  for (let off = 0; off < plainBytes.length; off += maxChunk) {
    const chunk = plainBytes.slice(off, off + maxChunk);
    const psLen = k - 3 - chunk.length;
    const block = new Uint8Array(k);
    block[0] = 0;
    block[1] = 2;
    const ps = randomNonZeroBytes(psLen);
    for (let i = 0; i < psLen; i += 1) block[2 + i] = ps[i];
    block[2 + psLen] = 0;
    for (let i = 0; i < chunk.length; i += 1) block[3 + psLen + i] = chunk[i];
    let hex = '';
    for (let i = 0; i < k; i += 1) hex += block[i].toString(16).padStart(2, '0');
    const c = rsaModPow(BigInt('0x' + hex), exp, mod);
    let chex = c.toString(16);
    if (chex.length < 256) chex = '0'.repeat(256 - chex.length) + chex;
    for (let i = 0; i < chex.length; i += 2) out.push(parseInt(chex.slice(i, i + 2), 16));
  }
  return bytesToBase64(out);
}

async function getDeviceId() {
  if (state.deviceId) return state.deviceId;
  try {
    const saved = await ctx.storage.get(K_DEVICE);
    if (saved) {
      state.deviceId = String(saved);
      return state.deviceId;
    }
  } catch (_) {}
  let id = '';
  try {
    const arr = new Uint8Array(16);
    crypto.getRandomValues(arr);
    for (let i = 0; i < arr.length; i += 1) id += arr[i].toString(16).padStart(2, '0');
  } catch (_) {
    id = (Date.now().toString(16) + Math.random().toString(16).slice(2)).slice(0, 32);
  }
  state.deviceId = id;
  try { await ctx.storage.set(K_DEVICE, id); } catch (_) {}
  return id;
}

async function fetchNameFromSso(cookie) {
  try {
    const deviceId = await getDeviceId();
    const deviceInfo = {
      app_name: 'com.chaoxing.mobile',
      app_ver: '6.7.4',
      board: 'caiman',
      brand: 'google',
      cdid: deviceId,
      cdtype: 'Pixel 9 Pro',
      cpu_ar: 'arm64-v8a,armeabi-v7a,armeabi',
      device_id: deviceId,
      dpi: '440',
      hardware: 'caiman',
      mediaDrmId: '',
      oaid: '1004',
      os_lang: '',
      os_name: 'REL',
      os_ver: '16',
      platform: 'android',
      resolution: '1080*2243',
      time_stamp: Date.now(),
    };
    const encrypted = rsaPkcs1Encrypt(textToUtf8Bytes(JSON.stringify(deviceInfo)));
    const res = await ctx.net.request({
      method: 'POST',
      url: 'https://sso.chaoxing.com/apis/login/userLogin4Uname.do',
      headers: {
        Cookie: cookie,
        'User-Agent': CX_UA,
        Accept: 'application/json, text/plain, */*',
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
        Referer: 'https://i.chaoxing.com/',
      },
      body: 'data=' + encodeURIComponent(encrypted),
    });
    if (loginExpired(res)) return '';
    let j = null;
    try { j = JSON.parse(String(res.text || '')); } catch (_) {}
    const msg = j && (j.msg || j.data);
    if (msg && typeof msg === 'object' && msg.name) return cleanName(msg.name);
  } catch (_) {}
  return '';
}

function labelForKind(kind) {
  return TYPE_LABELS[kind] || '签到';
}

function labelForOtherId(otherId) {
  const k = OTHER_KIND[Number(otherId)];
  return k ? labelForKind(k) : '签到';
}

function formEncode(obj) {
  const out = [];
  Object.keys(obj || {}).forEach(function (k) {
    const v = obj[k];
    if (v === undefined || v === null) return;
    out.push(encodeURIComponent(k) + '=' + encodeURIComponent(String(v)));
  });
  return out.join('&');
}

function normalizeCookie(raw) {
  let text = String(raw == null ? '' : raw).trim();
  text = text.replace(/^cookie\s*:\s*/i, '');
  const lines = text.split(/\r?\n/).map(function (s) { return s.trim(); }).filter(Boolean);
  let out = lines.join('; ');
  out = out.replace(/;\s*;/g, ';').replace(/^\s*;\s*|\s*;\s*$/g, '');
  return out.indexOf('=') > 0 ? out : '';
}

function cookieMap(cookie) {
  const map = {};
  String(cookie || '').split(';').forEach(function (part) {
    const i = part.indexOf('=');
    if (i <= 0) return;
    map[part.slice(0, i).trim()] = part.slice(i + 1).trim();
  });
  return map;
}

function cookieValue(cookie, name) {
  const map = cookieMap(cookie);
  return map[name] || '';
}

function cookieKey(id) {
  return SECRET_PREFIX + id;
}

async function loadCookie(id) {
  try {
    const v = await ctx.secrets.get(cookieKey(id));
    return normalizeCookie(v || '');
  } catch (_) {
    return '';
  }
}

function accountIdentity(acc, cookie) {
  const cm = cookieMap(cookie);
  const uid = String((acc && acc.uid) || cm['_uid'] || cm['UID'] || cm['puid'] || '');
  const fid = String((acc && acc.fid) || cm['fid'] || '0');
  return { uid: uid, fid: fid, name: String((acc && acc.name) || '') };
}

function activeAccount() {
  for (let i = 0; i < state.accounts.length; i += 1) {
    if (state.accounts[i].id === state.activeId) return state.accounts[i];
  }
  return state.accounts.length ? state.accounts[0] : null;
}

async function persistAccounts() {
  await ctx.storage.set(K_ACCOUNTS, state.accounts);
  await ctx.storage.set(K_ACTIVE, state.activeId || '');
}

async function saveLogs() {
  if (state.logs.length > 200) state.logs = state.logs.slice(0, 200);
  await ctx.storage.set(K_LOGS, state.logs);
}

function confirmDialog(title, text, confirmText) {
  try {
    if (ctx.ui.confirm) {
      return Promise.resolve(ctx.ui.confirm({
        title: title,
        text: text,
        confirmText: confirmText || '确定',
        danger: true,
      })).then(function (v) { return !!v; });
    }
  } catch (_) {}
  try { return Promise.resolve(window.confirm(text || title)); } catch (_) { return Promise.resolve(false); }
}

// ==================== 持久化 ====================

async function loadState() {
  let accounts = await ctx.storage.get(K_ACCOUNTS);
  state.accounts = Array.isArray(accounts) ? accounts : [];
  for (let i = 0; i < state.accounts.length; i += 1) {
    const a = state.accounts[i];
    if (a.nameResolved !== true && (!a.name || /^学习通\s/.test(a.name))) {
      a.name = '账号 ' + String(a.uid || '').slice(-4);
      a.nameResolved = false;
    }
  }
  state.activeId = (await ctx.storage.get(K_ACTIVE)) || '';
  let logs = await ctx.storage.get(K_LOGS);
  state.logs = Array.isArray(logs) ? logs : [];
  let locs = await ctx.storage.get(K_LOCS);
  state.locations = Array.isArray(locs) ? locs : [];
  const locMigrated = await ctx.storage.get(K_LOC_MIGRATED);
  if (!locMigrated) {
    let changed = false;
    state.locations = state.locations.map(function (p) {
      const lat = Number(p && p.lat);
      const lng = Number(p && p.lng);
      if (!isFinite(lat) || !isFinite(lng)) return p;
      const g = bd09ToGcj02(lat, lng);
      changed = true;
      return Object.assign({}, p, { lat: g.lat, lng: g.lng });
    });
    if (changed) await ctx.storage.set(K_LOCS, state.locations);
    await ctx.storage.set(K_LOC_MIGRATED, true);
  }
  let hasActive = false;
  for (let i = 0; i < state.accounts.length; i += 1) {
    if (state.accounts[i].id === state.activeId) hasActive = true;
  }
  if (!hasActive) state.activeId = state.accounts.length ? state.accounts[0].id : '';
}

// ==================== 网络 ====================

function loginExpired(res) {
  if (!res) return false;
  if (res.status === 401 || res.status === 403) return true;
  const url = String(res.url || '');
  const text = String(res.text || '');
  if (url.indexOf('passport2.chaoxing.com/login') >= 0) return true;
  if (text.length < 40000 && text.indexOf('passport2.chaoxing.com/login') >= 0) return true;
  return false;
}

async function cxFetch(cookie, url, opts) {
  opts = opts || {};
  const headers = {
    Cookie: cookie,
    'User-Agent': CX_UA,
    'Accept-Language': 'zh-CN,zh;q=0.9',
    Accept: '*/*',
    Referer: opts.referer || 'https://mooc1.chaoxing.com/',
  };
  if (opts.headers) Object.assign(headers, opts.headers);
  let body;
  let method = opts.method || 'GET';
  if (opts.form) {
    method = opts.method || 'POST';
    headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
    body = formEncode(opts.form);
  }
  const res = await ctx.net.request({ method: method, url: url, headers: headers, body: body });
  if (loginExpired(res)) {
    const err = new Error('学习通登录已失效，请到「账号」页重新登录该账号');
    err.code = 'LOGIN';
    throw err;
  }
  return res;
}

async function fetchAccountMeta(cookie, uid, fid) {
  let name = '';
  async function getPage(url, referer) {
    const res = await ctx.net.request({
      method: 'GET',
      url: url,
      headers: {
        Cookie: cookie,
        'User-Agent': CX_UA,
        'Accept-Language': 'zh-CN,zh;q=0.9',
        Accept: '*/*',
        Referer: referer,
      },
    });
    if (res.status === 401 || res.status === 403
        || String(res.url || '').indexOf('passport2.chaoxing.com/login') >= 0) {
      const err = new Error('学习通登录已失效，请重新登录该账号');
      err.code = 'LOGIN';
      throw err;
    }
    return String(res.text || '');
  }
  try {
    const html = await getPage(
      'https://passport2.chaoxing.com/mooc/accountManage',
      'https://passport2.chaoxing.com/',
    );
    name = extractAccountName(html);
  } catch (e) {
    if (e && e.code === 'LOGIN') throw e;
  }
  if (!name) {
    name = await fetchNameFromSso(cookie);
  }
  if (!name) {
    try {
      const html2 = await getPage('https://i.chaoxing.com/base', 'https://i.chaoxing.com/');
      name = extractAccountName(html2);
    } catch (e2) {
      if (e2 && e2.code === 'LOGIN') throw e2;
    }
  }
  const nameResolved = !!name;
  if (!name) name = '账号 ' + String(uid || fid || '').slice(-4);
  return {
    name: name,
    nameResolved: nameResolved,
    uid: String(uid || ''),
    fid: String(fid || '0'),
  };
}

async function refreshAccountName(acc, cookie) {
  if (!acc || !cookie) return false;
  let meta;
  try {
    meta = await fetchAccountMeta(cookie, acc.uid, acc.fid);
  } catch (_) {
    return false;
  }
  if (meta.nameResolved) {
    acc.name = meta.name;
    acc.nameResolved = true;
    await persistAccounts();
    return true;
  }
  if (!acc.nameResolved) acc.nameResolved = false;
  return false;
}

async function addAccountByCookie(raw) {
  const cookie = normalizeCookie(raw);
  if (!cookie) {
    toast('没有识别到有效 Cookie，需要形如 _uid=...; _d=... 的整段文本');
    return null;
  }
  const cm = cookieMap(cookie);
  const uid = cm['_uid'] || cm['UID'] || cm['puid'] || cm['uf'] || '';
  if (!uid) {
    toast('Cookie 里缺少 _uid，请复制完整后再试');
    return null;
  }
  const fid = cm['fid'] || cm['FID'] || '0';
  let meta;
  try {
    meta = await fetchAccountMeta(cookie, uid, fid);
  } catch (e) {
    toast(errText(e));
    return null;
  }
  const id = 'cx_' + safeId(uid);
  let acc = null;
  for (let i = 0; i < state.accounts.length; i += 1) {
    if (state.accounts[i].id === id) acc = state.accounts[i];
  }
  if (!acc) {
    acc = {
      id: id,
      uid: String(uid),
      fid: String(fid),
      name: meta.name,
      nameResolved: !!meta.nameResolved,
      addedAt: Date.now(),
      dcode: randomCode(),
    };
    state.accounts.push(acc);
  } else {
    acc.uid = String(uid);
    acc.fid = String(fid);
    if (meta.nameResolved || !acc.name) acc.name = meta.name;
    acc.nameResolved = !!meta.nameResolved || acc.nameResolved === true;
    if (!acc.dcode) acc.dcode = randomCode();
  }
  await ctx.secrets.set(cookieKey(id), cookie);
  if (!state.activeId) state.activeId = id;
  await persistAccounts();
  return acc;
}

async function loginViaWeb() {
  if (ctx.ui.headless) return;
  try {
    // 先清掉 WebView CookieStore，否则扫码页可能沿用上一个账号的登录态
    for (let i = 0; i < 2; i += 1) {
      let r = null;
      try { r = await ctx.login.clear({ cookieUrls: CX_COOKIE_URLS }); } catch (_) { r = { ok: false }; }
      if (!r || r.ok !== false) break;
      await sleep(300);
    }
    const result = await ctx.login.open({
      url: 'https://passport2.chaoxing.com/login?fid=&refer=http://i.chaoxing.com',
      cookieUrls: CX_COOKIE_URLS,
      title: '登录学习通',
      successCookie: '_uid',
      successUrlPrefix: 'https://i.chaoxing.com',
    });
    const cookie = normalizeCookie(result && result.cookieHeader);
    if (!cookie) {
      toast('没有拿到学习通 Cookie，请重试');
      return;
    }
    const acc = await addAccountByCookie(cookie);
    if (!acc) return;
    toast('已添加账号：' + acc.name);
    state.activities = [];
    state.actError = '';
    render();
    loadActivities(false);
  } catch (e) {
    toast(errText(e));
  }
}

async function deleteAccount(acc) {
  const ok = await confirmDialog('删除账号', '将从本机移除「' + (acc.name || acc.uid) + '」及其加密保存的 Cookie。', '删除');
  if (!ok) return;
  state.accounts = state.accounts.filter(function (a) { return a.id !== acc.id; });
  try { await ctx.secrets.remove(cookieKey(acc.id)); } catch (_) {}
  if (state.activeId === acc.id) {
    state.activeId = state.accounts.length ? state.accounts[0].id : '';
  }
  await persistAccounts();
  state.activities = [];
  state.actError = '';
  render();
  if (state.activeId) loadActivities(false);
}

async function switchAccount(id) {
  if (state.activeId === id) return;
  state.activeId = id;
  await persistAccounts();
  state.activities = [];
  state.actError = '';
  render();
  loadActivities(false);
}

// ==================== 学习通接口 ====================

async function apiCourses(cookie) {
  const res = await cxFetch(cookie, 'https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&getTchClazzType=1&mcode=');
  let root = null;
  try { root = JSON.parse(String(res.text || '')); } catch (_) {
    throw new Error('课程列表返回异常，可能登录已失效');
  }
  const channels = (root && root.channelList) || [];
  const out = [];
  const seen = {};
  for (let i = 0; i < channels.length; i += 1) {
    const ch = channels[i];
    const c = ch && ch.content;
    if (!c || !c.course) continue;
    const data = c.course.data;
    if (!Array.isArray(data) || !data.length) continue;
    if (c.state !== undefined && c.state !== 0) continue;
    const first = data[0] || {};
    const courseId = String(first.id || '');
    const classId = String(c.id || '');
    const key = courseId + ':' + classId;
    if (!courseId || !classId || seen[key]) continue;
    seen[key] = true;
    out.push({
      courseId: courseId,
      classId: classId,
      cpi: String(c.cpi || ''),
      name: String(first.name || c.name || '未知课程'),
    });
  }
  return out;
}

async function apiActiveList(cookie, course) {
  const url = 'https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist'
    + '?fid=0&courseId=' + encodeURIComponent(course.courseId)
    + '&classId=' + encodeURIComponent(course.classId)
    + '&showNotStartedActive=0&_=' + Date.now();
  const res = await cxFetch(cookie, url, { referer: 'https://mobilelearn.chaoxing.com/' });
  let j = null;
  try { j = JSON.parse(String(res.text || '')); } catch (_) { return []; }
  const list = j && j.data && j.data.activeList;
  return Array.isArray(list) ? list : [];
}

async function loadActivities(manual) {
  const acc = activeAccount();
  if (!acc) { render(); return; }
  if (state.loadingActs) return;
  state.loadingActs = true;
  state.actError = '';
  render();
  try {
    const cookie = await loadCookie(acc.id);
    if (!cookie) throw new Error('该账号没有保存的 Cookie，请到「账号」页重新登录');
    if (!acc.nameResolved) {
      refreshAccountName(acc, cookie).then(function (ok) {
        if (ok) render();
      }).catch(function () {});
    }
    const courses = await apiCourses(cookie);
    state.courses = courses;
    const queue = courses.slice();
    const found = [];
    let loginErr = null;
    const worker = async function () {
      while (queue.length && !loginErr) {
        const c = queue.shift();
        try {
          const list = await apiActiveList(cookie, c);
          for (let i = 0; i < list.length; i += 1) {
            const item = list[i];
            const t = Number(item.activeType);
            const statusOk = item.status === 1 || item.status === true || item.status === '1';
            if ((t === 2 || t === 74) && statusOk) {
              found.push({ item: item, course: c });
            }
          }
        } catch (e) {
          if (e && e.code === 'LOGIN') { loginErr = e; return; }
          // 单门课程失败跳过
        }
      }
    };
    const workers = [];
    const n = Math.min(4, Math.max(1, courses.length));
    for (let i = 0; i < n; i += 1) workers.push(worker());
    await Promise.all(workers);
    if (loginErr) throw loginErr;
    const map = {};
    const list = [];
    for (let i = 0; i < found.length; i += 1) {
      const entry = found[i];
      const id = String(entry.item.id);
      if (!id || map[id]) continue;
      map[id] = true;
      const it = Object.assign({}, entry.item, { _course: entry.course });
      list.push(it);
    }
    list.sort(function (a, b) { return Number(b.startTime || 0) - Number(a.startTime || 0); });
    state.activities = list;
    if (manual) toast('已刷新，' + list.length + ' 个进行中的签到');
  } catch (e) {
    state.actError = errText(e);
    state.activities = [];
    if (manual) toast(state.actError);
  } finally {
    state.loadingActs = false;
    render();
  }
}

async function apiActiveInfo(cookie, activeId) {
  const res = await cxFetch(cookie, ACTIVE_INFO_URL + '?activeId=' + encodeURIComponent(activeId), {
    referer: 'https://mobilelearn.chaoxing.com/',
  });
  let j = null;
  try { j = JSON.parse(String(res.text || '')); } catch (_) {
    throw new Error('活动信息返回异常');
  }
  if (j && j.result !== undefined && Number(j.result) !== 1) {
    throw new Error(j.msg || j.errorMsg || '获取活动信息失败');
  }
  const data = j && j.data ? j.data : j;
  if (!data || typeof data !== 'object') throw new Error('获取活动信息失败');
  return data;
}

async function apiSignDetail(cookie, activeId, code) {
  let url = SIGN_DETAIL_URL + '?activePrimaryId=' + encodeURIComponent(activeId) + '&type=1';
  if (code) url += '&msg=' + encodeURIComponent(code);
  const res = await cxFetch(cookie, url, { referer: 'https://mobilelearn.chaoxing.com/' });
  try { return JSON.parse(String(res.text || '')); } catch (_) { return null; }
}

function qrExpiredByDetail(detail, code) {
  if (!detail || !code) return false;
  if (Number(detail.isOver) === 1) return true;
  if (detail.signCode && String(detail.signCode) !== String(code)) return true;
  return false;
}

function parseSigninScheme(raw) {
  const body = raw.replace(/^SIGNIN:/i, '');
  const part = body.split('-')[0];
  const out = {};
  part.split('&').forEach(function (kv) {
    const i = kv.indexOf('=');
    if (i <= 0) return;
    out[kv.slice(0, i).trim().toLowerCase()] = kv.slice(i + 1).trim();
  });
  return { activeId: out.aid || out.id || '', code: out.code || out.c || '', enc: out.enc || '' };
}

function parseQuery(raw) {
  const out = {};
  String(raw || '').replace(/^[?&]/, '').split('&').forEach(function (kv) {
    const i = kv.indexOf('=');
    if (i <= 0) return;
    try {
      out[kv.slice(0, i).trim().toLowerCase()] = decodeURIComponent(kv.slice(i + 1));
    } catch (_) {
      out[kv.slice(0, i).trim().toLowerCase()] = kv.slice(i + 1);
    }
  });
  return out;
}

async function resolveQr(raw, cookie) {
  const text = String(raw || '').trim();
  if (!text) throw new Error('二维码内容为空');
  if (/^SIGNIN:/i.test(text)) {
    const r = parseSigninScheme(text);
    if (!r.activeId && !r.enc) throw new Error('无法识别二维码内容');
    return r;
  }
  if (!/^https?:\/\//i.test(text)) {
    if (/[?&]?enc=/.test(text)) {
      const q = parseQuery(text);
      return { activeId: q.id || q.aid || '', code: q.c || q.code || '', enc: q.enc || '' };
    }
    throw new Error('二维码不是学习通签到链接');
  }
  let activeId = '';
  let code = '';
  let enc = '';
  try {
    const u = new URL(text);
    const q = {};
    u.searchParams.forEach(function (v, k) { q[String(k).toLowerCase()] = v; });
    activeId = q.id || q.aid || '';
    code = q.c || q.code || '';
    enc = q.enc || '';
  } catch (_) {
    throw new Error('二维码链接无法解析');
  }
  if (enc) return { activeId: activeId, code: code, enc: enc };

  // 链接里没有 enc：按 course_helper 的做法访问一次二维码链接，从跳转地址或页面里取 enc
  const res = await ctx.net.request({
    method: 'GET',
    url: text,
    headers: { Cookie: cookie || '', 'User-Agent': CX_UA, Referer: 'https://mobilelearn.chaoxing.com/' },
  });
  const texts = [String(res.url || ''), String(res.text || '')];
  for (let i = 0; i < texts.length; i += 1) {
    const t = texts[i];
    const m1 = t.match(/[?&]enc=([^&\s'"<>]+)/);
    if (m1) {
      try { enc = decodeURIComponent(m1[1]); } catch (_) { enc = m1[1]; }
    }
    if (!activeId) {
      const mId = t.match(/[?&](?:id|aid)=([^&\s'"<>]+)/);
      if (mId) {
        try { activeId = decodeURIComponent(mId[1]); } catch (_) { activeId = mId[1]; }
      }
    }
    if (enc) break;
  }
  if (!enc) {
    for (let i = 0; i < texts.length; i += 1) {
      try {
        const dec = decodeURIComponent(texts[i]);
        const m = dec.match(/[?&]enc=([^&\s'"<>]+)/);
        if (m) { enc = decodeURIComponent(m[1]); break; }
      } catch (_) {}
    }
  }
  if (!enc) throw new Error('未能在二维码链接中找到 enc 参数');
  return { activeId: activeId, code: code, enc: enc };
}

async function extractCodeFromWx(cookie, activeId, uid) {
  const url = WX_PRESIGN_URL + '?activeId=' + encodeURIComponent(activeId)
    + '&puid=' + encodeURIComponent(uid || '');
  const res = await cxFetch(cookie, url, { referer: 'https://mobilelearn.chaoxing.com/' });
  const html = String(res.text || '');
  const m = html.match(/id="signCode"\s+value="([^"]+)"/)
    || html.match(/id=['"]signCode['"][^>]*value=['"]([^'"]+)['"]/);
  return m ? decodeHtml(m[1]) : '';
}

async function prepareSign(cookie, act, uid) {
  // 尽量模拟 App 打开签到页的行为（预签到 + analysis），失败不影响后续提交
  try {
    const qs = formEncode({
      courseId: act.courseId || '',
      classId: act.classId || '',
      activePrimaryId: act.activeId,
      general: '1',
      sys: '1',
      ls: '1',
      appType: '15',
      tid: '',
      uid: uid || '',
      ut: 's',
    });
    await cxFetch(cookie, 'https://mobilelearn.chaoxing.com/newsign/preSign?' + qs, {
      referer: 'https://mobilelearn.chaoxing.com/',
    });
    const r = await cxFetch(cookie,
      'https://mobilelearn.chaoxing.com/pptSign/analysis?vs=1&DB_STRATEGY=RANDOM&aid=' + encodeURIComponent(act.activeId),
      { referer: 'https://mobilelearn.chaoxing.com/' });
    const m = String(r.text || '').match(/code='\+'([^']*)'/);
    if (m && m[1]) {
      await cxFetch(cookie,
        'https://mobilelearn.chaoxing.com/pptSign/analysis2?DB_STRATEGY=RANDOM&code=' + encodeURIComponent(m[1]),
        { referer: 'https://mobilelearn.chaoxing.com/' });
    }
    await sleep(200);
  } catch (e) {
    // 预签到只是尽力而为，真正的签到请求再判断登录态
  }
}

function buildSignForm(kind, acc, cookie, act, payload) {
  const idn = accountIdentity(acc, cookie);
  const base = {
    activeId: String(act.activeId),
    courseId: String(act.courseId || ''),
    uid: idn.uid,
    clientip: '',
    appType: '15',
    fid: idn.fid,
    name: idn.name,
    deviceCode: acc.dcode || '',
  };
  const loc = payload && payload.location;
  const hasLoc = !!(loc && isFinite(Number(loc.lat)) && isFinite(Number(loc.lng)));
  const locText = hasLoc ? (String(loc.address || '').trim() || '未知位置') : '';

  if (kind === 'normal') {
    const f = Object.assign({}, base, { latitude: '-1', longitude: '-1' });
    if (payload && payload.objectId) f.objectId = payload.objectId;
    return f;
  }
  if (kind === 'code' || kind === 'gesture') {
    return Object.assign({}, base, {
      latitude: '-1',
      longitude: '-1',
      signCode: String((payload && payload.signCode) || ''),
      validate: '',
    });
  }
  if (kind === 'location') {
    const lat = Number(loc.lat);
    const lng = Number(loc.lng);
    return Object.assign({}, base, {
      address: locText,
      latitude: lat.toFixed(6),
      longitude: lng.toFixed(6),
      ifTiJiao: '1',
      validate: '',
      vpProbability: '-1',
      vpStrategy: '',
      currentFaceId: '',
      ifCFP: '0',
      faceEnc: '',
      locationResult: JSON.stringify({
        result: 1,
        latitude: lat,
        longitude: lng,
        address: locText,
        mockData: { strategy: 0, probability: -1 },
        locType: 161,
      }),
    });
  }
  if (kind === 'qr') {
    const f = Object.assign({}, base, {
      location: '',
      latitude: '-1',
      longitude: '-1',
      vpProbability: '',
      vpStrategy: '',
      enc2: '',
      currentFaceId: '',
      ifCFP: '0',
      faceEnc: '',
    });
    const enc = String((payload && payload.enc) || '');
    if (enc) f.enc = enc;
    if (hasLoc) {
      const lat = Number(loc.lat);
      const lng = Number(loc.lng);
      f.location = JSON.stringify({ result: 1, address: locText, longitude: lng, latitude: lat });
      f.locationResult = JSON.stringify({
        result: 1,
        latitude: lat,
        longitude: lng,
        address: locText,
        mockData: { strategy: 0, probability: -1 },
        locType: 161,
      });
      f.vpProbability = '-1';
    }
    return f;
  }
  return base;
}

function classifySignResult(text) {
  const t = String(text == null ? '' : text).trim();
  if (!t) return { ok: false, uncertain: true, msg: '服务器没有返回内容，结果未确认，请先到学习通核实' };
  if (t === 'success') return { ok: true, msg: '签到成功' };
  if (t === 'success2') return { ok: false, msg: '已过截止时间' };
  if (/^validate/.test(t)) return { ok: false, msg: '需要滑块验证，请在活动页或学习通 App 内完成' };
  if (t.indexOf('请重新扫描') >= 0 || t.indexOf('二维码已过期') >= 0) {
    return { ok: false, msg: '二维码已过期，请重新扫码' };
  }
  try {
    const j = JSON.parse(t);
    if (j && typeof j === 'object') {
      const ok = j.result === 1 || j.result === '1' || j.status === true || j.status === 1;
      if (ok) return { ok: true, msg: j.msg || '签到成功' };
      return { ok: false, msg: String(j.msg || j.errorMsg || j.message || t).slice(0, 200) };
    }
  } catch (_) {}
  return { ok: false, msg: t.slice(0, 200) };
}

async function signForAccount(acc, act, kind, payload) {
  let cookie = '';
  try { cookie = await loadCookie(acc.id); } catch (_) {}
  if (!cookie) return { ok: false, msg: '该账号没有保存的 Cookie，请重新登录' };
  if (!acc.nameResolved) {
    try { await refreshAccountName(acc, cookie); } catch (_) {}
  }
  const idn = accountIdentity(acc, cookie);
  try {
    await prepareSign(cookie, act, idn.uid);
    const form = buildSignForm(kind, acc, cookie, act, payload);
    const res = await cxFetch(cookie, SIGN_URL, {
      method: 'POST',
      form: form,
      referer: act.url || 'https://mobilelearn.chaoxing.com/',
      headers: { 'X-Requested-With': 'XMLHttpRequest' },
    });
    return classifySignResult(res.text);
  } catch (e) {
    if (e && e.code === 'LOGIN') {
      return { ok: false, relogin: true, msg: '登录已失效，请到「账号」页重新登录该账号' };
    }
    // 写操作只提交一次：超时或连接异常后不能自动重试
    return {
      ok: false,
      uncertain: true,
      msg: '结果未确认（' + errText(e) + '），请先在学习通核实是否已签到，不要直接重复提交',
    };
  }
}

function addLog(acc, act, kind, result) {
  state.logs.unshift({
    t: Date.now(),
    account: (acc && (acc.name || acc.uid)) || '未知账号',
    activity: (act && act.name) || '签到',
    kind: kind,
    ok: !!(result && result.ok),
    uncertain: !!(result && result.uncertain),
    msg: (result && result.msg) || '',
  });
}

async function runSign(kind, act, payload, accounts, onProgress) {
  const results = new Array(accounts.length);
  const tasks = accounts.map(function (acc, index) {
    return (async function () {
      let r;
      try {
        r = await signForAccount(acc, act, kind, payload);
      } catch (e) {
        r = { ok: false, uncertain: true, msg: '结果未确认：' + errText(e) };
      }
      results[index] = r;
      addLog(acc, act, kind, r);
      if (onProgress) onProgress(index, r);
    })();
  });
  await Promise.all(tasks);
  await saveLogs();
  return results;
}

// ==================== 虚拟定位（地图选点） ====================

function bd09ToGcj02(bdLat, bdLng) {
  const xPi = Math.PI * 3000.0 / 180.0;
  const x = bdLng - 0.0065;
  const y = bdLat - 0.006;
  const z = Math.sqrt(x * x + y * y) - 0.00002 * Math.sin(y * xPi);
  const theta = Math.atan2(y, x) - 0.000003 * Math.cos(x * xPi);
  return { lat: z * Math.sin(theta), lng: z * Math.cos(theta) };
}

const locReverseCache = {};

// 地址解析走后端接口：前端不接触地图 key，也不展示经纬度
async function locReverse(lat, lng) {
  const key = Number(lat).toFixed(4) + ',' + Number(lng).toFixed(4);
  if (locReverseCache[key]) return locReverseCache[key];
  const url = LOCATION_API + '?lat=' + encodeURIComponent(Number(lat).toFixed(6))
    + '&lng=' + encodeURIComponent(Number(lng).toFixed(6));
  let res;
  try {
    res = await ctx.net.request({
      method: 'GET',
      url: url,
      headers: { 'User-Agent': CX_UA, Accept: 'application/json' },
    });
  } catch (e) {
    throw new Error('地址解析失败：' + errText(e));
  }
  let j = null;
  try { j = JSON.parse(String(res.text || '')); } catch (_) {}
  if (!res || res.status >= 400 || !j || !j.ok) {
    throw new Error((j && j.detail) || '地址解析失败');
  }
  const out = {
    address: String(j.address || ''),
    name: String(j.name || ''),
    landmark: String(j.landmark || j.name || ''),
  };
  locReverseCache[key] = out;
  return out;
}

function teacherLocation(info) {
  if (!info) return null;
  const latRaw = info.locationLatitude !== undefined ? info.locationLatitude : info.latitude;
  const lngRaw = info.locationLongitude !== undefined ? info.locationLongitude : info.longitude;
  const lat = Number(latRaw);
  const lng = Number(lngRaw);
  if (!isFinite(lat) || !isFinite(lng) || (lat === 0 && lng === 0)) return null;
  let addr = '';
  const candidates = [info.locationText, info.locationAddress, info.address];
  for (let i = 0; i < candidates.length; i += 1) {
    if (typeof candidates[i] === 'string' && candidates[i].trim()) { addr = candidates[i].trim(); break; }
  }
  return { lat: lat, lng: lng, address: addr, range: info.locationRange || info.locationrange || '' };
}

const MAP_TILE_SIZE = 256;

function mapWorldSize(z) {
  return MAP_TILE_SIZE * Math.pow(2, z);
}

function lngToMapX(lng, z) {
  return (lng + 180) / 360 * mapWorldSize(z);
}

function latToMapY(lat, z) {
  const c = Math.max(-85.05112878, Math.min(85.05112878, lat));
  const rad = c * Math.PI / 180;
  return (1 - Math.log(Math.tan(Math.PI / 4 + rad / 2)) / Math.PI) / 2 * mapWorldSize(z);
}

function mapXToLng(x, z) {
  const lng = x / mapWorldSize(z) * 360 - 180;
  return ((lng + 180) % 360 + 360) % 360 - 180;
}

function mapYToLat(y, z) {
  const n = Math.PI - 2 * Math.PI * y / mapWorldSize(z);
  return 180 / Math.PI * Math.atan(0.5 * (Math.exp(n) - Math.exp(-n)));
}

function mapTileUrl(z, x, y) {
  const s = ((x + y) % 4 + 4) % 4 + 1;
  return 'https://wprd0' + s + '.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=8&x='
    + x + '&y=' + y + '&z=' + z;
}

function makeMapPicker(panelState, tloc) {
  const loc = panelState.loc || (panelState.loc = { lat: '', lng: '', address: '', name: '', landmark: '' });
  if (loc.name == null) loc.name = '';
  if (loc.landmark == null) loc.landmark = '';

  let center = { lat: 30.8300, lng: 121.5000 };
  const hasLoc = loc.lat !== '' && loc.lng !== '' && loc.lat != null && loc.lng != null
    && isFinite(Number(loc.lat)) && isFinite(Number(loc.lng));
  if (hasLoc) {
    center = { lat: Number(loc.lat), lng: Number(loc.lng) };
  } else if (state.locations.length) {
    const p = state.locations[0];
    if (p && p.lat !== '' && p.lng !== '' && isFinite(Number(p.lat)) && isFinite(Number(p.lng))) {
      loc.lat = Number(p.lat);
      loc.lng = Number(p.lng);
      loc.address = p.address || '';
      loc.name = p.name || p.address || '';
      loc.landmark = '';
      center = { lat: loc.lat, lng: loc.lng };
    }
  }
  let zoom = 17;
  let dragging = false;
  let moved = false;
  let startX = 0;
  let startY = 0;
  let startPx = null;
  let resolveSeq = 0;

  const wrap = el('div', { class: 'ch-loc' });
  const viewport = el('div', { class: 'ch-map-viewport' });
  const tilesLayer = el('div', { class: 'ch-map-tiles' });
  viewport.appendChild(tilesLayer);
  const pin = el('div', {
    class: 'ch-map-pin',
    html: '<svg viewBox="0 0 24 24" width="34" height="34" fill="none" stroke="currentColor"'
      + ' stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">'
      + '<path d="M12 21s7-6.1 7-11a7 7 0 1 0-14 0c0 4.9 7 11 7 11z"/><circle cx="12" cy="10" r="2.6"/></svg>',
  });
  viewport.appendChild(pin);
  const chipEl = el('div', { class: 'ch-map-chip', text: '地图选点' });
  viewport.appendChild(chipEl);
  const zoomBtns = el('div', { class: 'ch-map-zoom' }, [
    el('button', { type: 'button', class: 'ch-map-zbtn', text: '＋', 'aria-label': '放大', onClick: function (e) {
      e.stopPropagation();
      setZoom(zoom + 1);
    } }),
    el('button', { type: 'button', class: 'ch-map-zbtn', text: '－', 'aria-label': '缩小', onClick: function (e) {
      e.stopPropagation();
      setZoom(zoom - 1);
    } }),
  ]);
  viewport.appendChild(zoomBtns);
  viewport.appendChild(el('div', { class: 'ch-map-attr', text: '高德地图' }));
  wrap.appendChild(viewport);

  const statusEl = el('div', { class: 'ch-map-status', text: '拖动地图选择位置，地址自动解析' });
  wrap.appendChild(statusEl);

  const addrIn = AntiUI.input({
    label: '签到地址',
    value: loc.address || '',
    placeholder: '拖动地图后自动解析，也可手动填写',
    onInput: function (e) { loc.address = e.target.value.trim(); },
  });
  wrap.appendChild(addrIn);

  const toolRow = el('div', { class: 'au-row-flex' });
  if (tloc) {
    toolRow.appendChild(AntiUI.button('老师指定位置', {
      variant: 'soft',
      icon: 'link',
      class: 'au-btn--sm',
      onClick: useTeacher,
    }));
  }
  toolRow.appendChild(AntiUI.button('重新解析', {
    variant: 'ghost',
    icon: 'refresh',
    class: 'au-btn--sm',
    onClick: function () { resolveCenter(); },
  }));
  toolRow.appendChild(AntiUI.button('存为常用位置', {
    variant: 'ghost',
    icon: 'plus',
    class: 'au-btn--sm',
    onClick: savePreset,
  }));
  wrap.appendChild(toolRow);

  const presetBox = el('div', { class: 'ch-presets' });
  wrap.appendChild(presetBox);

  function setChip(text, kind) {
    chipEl.textContent = text || '';
    chipEl.className = 'ch-map-chip' + (kind ? ' is-' + kind : '');
  }

  function setStatus(text, kind) {
    statusEl.textContent = text || '';
    statusEl.className = 'ch-map-status' + (kind ? ' is-' + kind : '');
  }

  function renderPresets() {
    presetBox.innerHTML = '';
    if (!state.locations.length) return;
    presetBox.appendChild(el('div', { class: 'ch-section-label', text: '常用位置' }));
    const rows = state.locations.map(function (p, index) {
      const title = p.name || p.address || '位置预设';
      const desc = (p.address && p.address !== title) ? p.address : '';
      return AntiUI.row({
        title: title,
        desc: desc,
        trailing: el('div', { class: 'ch-row-actions' }, [
          AntiUI.button('使用', {
            variant: 'soft',
            class: 'au-btn--sm',
            onClick: function () { fill(p); },
          }),
          AntiUI.iconButton('trash', {
            label: '删除预设',
            size: 16,
            onClick: async function () {
              state.locations.splice(index, 1);
              await ctx.storage.set(K_LOCS, state.locations);
              renderPresets();
            },
          }),
        ]),
      });
    });
    presetBox.appendChild(AntiUI.list(rows));
  }

  const tiles = {};

  function renderTiles() {
    const vw = viewport.clientWidth || 300;
    const vh = viewport.clientHeight || 260;
    const z = zoom;
    const cx = lngToMapX(center.lng, z);
    const cy = latToMapY(center.lat, z);
    const left = cx - vw / 2;
    const top = cy - vh / 2;
    const minX = Math.floor(left / MAP_TILE_SIZE);
    const maxX = Math.floor((left + vw) / MAP_TILE_SIZE);
    const minY = Math.floor(top / MAP_TILE_SIZE);
    const maxY = Math.floor((top + vh) / MAP_TILE_SIZE);
    const n = Math.pow(2, z);
    const wanted = {};
    for (let tx = minX; tx <= maxX; tx += 1) {
      for (let ty = minY; ty <= maxY; ty += 1) {
        if (ty < 0 || ty >= n) continue;
        const wx = ((tx % n) + n) % n;
        const key = z + '/' + wx + '/' + ty;
        wanted[key] = true;
        let img = tiles[key];
        if (!img) {
          img = document.createElement('img');
          img.className = 'ch-map-tile';
          img.draggable = false;
          img.alt = '';
          img.src = mapTileUrl(z, wx, ty);
          tiles[key] = img;
          tilesLayer.appendChild(img);
        }
        img.style.left = Math.round(tx * MAP_TILE_SIZE - left) + 'px';
        img.style.top = Math.round(ty * MAP_TILE_SIZE - top) + 'px';
      }
    }
    Object.keys(tiles).forEach(function (key) {
      if (!wanted[key]) {
        tiles[key].remove();
        delete tiles[key];
      }
    });
  }

  function centerPx() {
    return { x: lngToMapX(center.lng, zoom), y: latToMapY(center.lat, zoom) };
  }

  function setZoom(next) {
    zoom = Math.max(5, Math.min(18, next));
    renderTiles();
  }

  async function resolveCenter() {
    const seq = ++resolveSeq;
    const lat = center.lat;
    const lng = center.lng;
    loc.lat = lat;
    loc.lng = lng;
    loc.landmark = '';
    setChip('正在解析…');
    setStatus('正在解析地址…');
    try {
      const r = await locReverse(lat, lng);
      if (seq !== resolveSeq) return;
      loc.address = r.address || loc.address || '';
      loc.name = r.name || '';
      loc.landmark = r.landmark || r.name || '';
      addrIn.input.value = loc.address;
      setChip(loc.landmark || loc.name || '已定位', 'ok');
      const sub = (loc.name && loc.landmark && loc.name !== loc.landmark) ? ('所属：' + loc.name) : '地址已解析';
      setStatus(sub, 'ok');
    } catch (e) {
      if (seq !== resolveSeq) return;
      setChip('未识别到地标', 'err');
      setStatus('地址解析失败，可手动填写地址', 'err');
    }
  }

  async function lookupLandmark() {
    const seq = resolveSeq;
    try {
      const r = await locReverse(center.lat, center.lng);
      if (seq !== resolveSeq) return;
      if (!loc.landmark) loc.landmark = r.landmark || r.name || '';
      if (!loc.name) loc.name = r.name || '';
      if (loc.landmark || loc.name) setChip(loc.landmark || loc.name, 'ok');
    } catch (_) {}
  }

  function fill(p) {
    const lat = Number(p.lat);
    const lng = Number(p.lng);
    if (!isFinite(lat) || !isFinite(lng)) { toast('该预设缺少位置信息，请重新选择'); return; }
    resolveSeq += 1;
    loc.lat = lat;
    loc.lng = lng;
    loc.address = p.address || '';
    loc.name = p.name || '';
    loc.landmark = '';
    center = { lat: lat, lng: lng };
    addrIn.input.value = loc.address;
    renderTiles();
    if (loc.address) {
      setChip(p.name || p.address || '常用位置', 'ok');
      setStatus('已定位到常用位置', 'ok');
      lookupLandmark();
    } else {
      resolveCenter();
    }
  }

  function useTeacher() {
    if (!tloc) { toast('该活动没有指定位置'); return; }
    resolveSeq += 1;
    loc.lat = tloc.lat;
    loc.lng = tloc.lng;
    loc.address = tloc.address || '';
    loc.name = '';
    loc.landmark = '';
    center = { lat: tloc.lat, lng: tloc.lng };
    addrIn.input.value = loc.address;
    renderTiles();
    if (loc.address) {
      setChip('老师指定位置', 'ok');
      setStatus('已定位到老师指定位置', 'ok');
      lookupLandmark();
    } else {
      resolveCenter();
    }
    toast('已定位到老师指定位置');
  }

  async function savePreset() {
    const addr = String(addrIn.input.value || '').trim() || loc.address || '';
    const lat = Number(loc.lat);
    const lng = Number(loc.lng);
    if (!addr || !isFinite(lat) || !isFinite(lng)) { toast('请先在地图上选择位置'); return; }
    const dup = state.locations.some(function (x) {
      return (x.address && x.address === addr)
        || (Math.abs(Number(x.lat) - lat) < 1e-5 && Math.abs(Number(x.lng) - lng) < 1e-5);
    });
    if (dup) { toast('这个位置已经在常用位置里'); return; }
    state.locations.unshift({
      name: loc.name || loc.landmark || addr,
      address: addr,
      lat: lat,
      lng: lng,
    });
    await ctx.storage.set(K_LOCS, state.locations);
    renderPresets();
    toast('已存为常用位置');
  }

  function onDown(e) {
    if (e.pointerType === 'mouse' && e.button !== 0) return;
    if (e.target && e.target.closest && e.target.closest('.ch-map-zoom')) return;
    dragging = true;
    moved = false;
    startX = e.clientX;
    startY = e.clientY;
    startPx = centerPx();
    viewport.classList.add('is-dragging');
    try { viewport.setPointerCapture(e.pointerId); } catch (_) {}
    e.preventDefault();
  }

  function onMove(e) {
    if (!dragging) return;
    const dx = e.clientX - startX;
    const dy = e.clientY - startY;
    if (!moved && (Math.abs(dx) > 2 || Math.abs(dy) > 2)) moved = true;
    if (!moved) return;
    const world = mapWorldSize(zoom);
    let px = startPx.x - dx;
    px = ((px % world) + world) % world;
    let py = startPx.y - dy;
    py = Math.max(0, Math.min(world - 1, py));
    center = { lat: mapYToLat(py, zoom), lng: mapXToLng(px, zoom) };
    setChip('松开后解析');
    setStatus('拖动地图选择位置');
    renderTiles();
  }

  function onUp(e) {
    if (!dragging) return;
    dragging = false;
    viewport.classList.remove('is-dragging');
    try { viewport.releasePointerCapture(e.pointerId); } catch (_) {}
    if (moved) {
      moved = false;
      loc.address = '';
      loc.name = '';
      loc.landmark = '';
      addrIn.input.value = '';
      resolveCenter();
    }
  }

  viewport.addEventListener('pointerdown', onDown);
  viewport.addEventListener('pointermove', onMove);
  viewport.addEventListener('pointerup', onUp);
  viewport.addEventListener('pointercancel', onUp);
  viewport.addEventListener('dblclick', function (e) {
    e.preventDefault();
    setZoom(zoom + 1);
  });

  renderPresets();
  requestAnimationFrame(function () {
    renderTiles();
    if (loc.address) {
      const isTeacher = !!(tloc && Math.abs(Number(loc.lat) - tloc.lat) < 1e-6
        && Math.abs(Number(loc.lng) - tloc.lng) < 1e-6);
      setChip(isTeacher ? '老师指定位置' : '常用位置', 'ok');
      setStatus(isTeacher ? '已定位到老师指定位置' : '已定位到常用位置', 'ok');
      lookupLandmark();
    } else {
      resolveCenter();
    }
    if (window.ResizeObserver) {
      try {
        const ro = new ResizeObserver(function () { renderTiles(); });
        ro.observe(viewport);
      } catch (_) {}
    }
  });

  function read() {
    const lat = Number(loc.lat);
    const lng = Number(loc.lng);
    if (!isFinite(lat) || !isFinite(lng) || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
      throw new Error('请先在地图上选择位置');
    }
    const address = String(addrIn.input.value || '').trim() || loc.address || '';
    if (!address) throw new Error('地址还没有解析完成，请稍候或手动填写地址');
    loc.address = address;
    return { lat: lat, lng: lng, address: address };
  }

  return {
    node: wrap,
    read: read,
  };
}

// ==================== 页面渲染 ====================

function tabIndex() {
  if (state.tab === 'accounts') return 1;
  if (state.tab === 'logs') return 2;
  return 0;
}

function displayName(acc) {
  if (!acc) return '';
  if (acc.name) return acc.name;
  return '账号 ' + String(acc.uid || '').slice(-4);
}

function avatarText(name) {
  const s = String(name || '').trim();
  if (!s || /^账号\s/.test(s)) return '学';
  return s.slice(0, 1);
}

function avatarNode(name, size) {
  const node = el('div', { class: 'ch-avatar', text: avatarText(name) });
  if (size) {
    node.style.width = size + 'px';
    node.style.height = size + 'px';
    node.style.fontSize = Math.round(size * 0.42) + 'px';
  }
  return node;
}

async function refreshNameForAccount(acc) {
  const cookie = await loadCookie(acc.id);
  if (!cookie) { toast('账号凭据缺失，请重新登录'); return; }
  const ok = await refreshAccountName(acc, cookie);
  if (ok) {
    toast('已获取姓名：' + acc.name);
    render();
  } else {
    toast('姓名获取失败，请稍后重试');
  }
}

async function addAccountFlow() {
  let choice = null;
  try {
    if (window.AntiUI && window.AntiUI.actions) {
      choice = await window.AntiUI.actions({
        title: '添加账号',
        desc: '选择登录方式',
        items: [
          { label: '扫码登录', desc: '打开学习通网页版，用学习通 App 扫码', value: 'qr' },
          { label: '粘贴 Cookie', desc: '从浏览器开发者工具复制 Cookie 请求头', value: 'cookie' },
        ],
      });
    }
  } catch (_) {
    choice = 'qr';
  }
  if (choice === 'qr') await loginViaWeb();
  else if (choice === 'cookie') openPasteCookiePage();
}

function renderShell() {
  const root = ctx.ui.root;
  root.innerHTML = '';
  const wrap = document.createElement('div');
  wrap.className = 'ch';
  wrap.innerHTML = ''
    + '<div class="ch-head"><div class="ch-head-main">'
    + '<div class="ch-title">学习通签到</div>'
    + '<div class="ch-sub" id="ch-sub"></div>'
    + '</div></div>'
    + '<div class="ch-tabs" id="ch-tabs"></div>'
    + '<div class="ch-content" id="ch-content"></div>'
    + '<div class="ch-foot">二维码签到扫一次可为多个账号同时提交；位置签到在地图上选点，地址由服务端解析。'
    + '每个账号只提交一次，网络异常时请先到学习通核实。</div>';
  root.appendChild(wrap);
  ui.sub = wrap.querySelector('#ch-sub');
  ui.tabs = wrap.querySelector('#ch-tabs');
  ui.content = wrap.querySelector('#ch-content');
  ui.seg = AntiUI.segmented({
    items: ['签到', '账号', '记录'],
    index: tabIndex(),
    onChange: function (index) {
      state.tab = index === 1 ? 'accounts' : (index === 2 ? 'logs' : 'sign');
      render();
    },
  });
  ui.tabs.appendChild(ui.seg);
}

function render() {
  if (!ui.content) return;
  const acc = activeAccount();
  if (acc) {
    ui.sub.textContent = '当前账号 · ' + displayName(acc)
      + (acc.nameResolved === false ? ' · 姓名未获取' : '');
  } else {
    ui.sub.textContent = '添加学习通账号后开始';
  }
  if (ui.seg) ui.seg.set(tabIndex(), true);
  ui.content.innerHTML = '';
  if (state.tab === 'accounts') renderAccountsTab(ui.content);
  else if (state.tab === 'logs') renderLogsTab(ui.content);
  else renderSignTab(ui.content);
}

function renderSignTab(container) {
  const stack = el('div', { class: 'au-stack' });
  container.appendChild(stack);
  if (!state.accounts.length) {
    stack.appendChild(makeCard({
      title: '添加学习通账号',
      desc: '添加账号后可读取课程签到，并一次为多个账号提交。',
      children: [
        AntiUI.button('添加账号', { variant: 'primary', icon: 'plus', block: true, onClick: addAccountFlow }),
      ],
    }));
    return;
  }
  const acc = activeAccount();
  const hero = el('div', { class: 'ch-account-row' }, [
    avatarNode(displayName(acc), 44),
    el('div', { class: 'ch-account-main' }, [
      el('div', { class: 'ch-account-name', text: displayName(acc) }),
      el('div', {
        class: 'ch-account-meta',
        text: '当前账号 · UID ' + (acc.uid || '-')
          + (acc.nameResolved === false ? ' · 姓名未获取' : ''),
      }),
    ]),
    AntiUI.button('切换账号', {
      variant: 'ghost',
      class: 'ch-mini',
      onClick: function () { state.tab = 'accounts'; render(); },
    }),
  ]);
  const scanCard = makeCard({ children: [hero] });
  const scanBody = scanCard.querySelector('.au-card-body') || scanCard;
  scanBody.appendChild(el('div', { class: 'ch-scan-actions' }, [
    AntiUI.button('扫码多人签到', {
      variant: 'primary',
      block: true,
      icon: 'link',
      onClick: startQrScan,
    }),
    el('div', { class: 'ch-btn-row ch-btn-row--split' }, [
      AntiUI.button('输入二维码内容', { variant: 'soft', onClick: function () { openQrPastePanel(); } }),
      AntiUI.button('刷新活动', { variant: 'ghost', icon: 'refresh', onClick: function () { loadActivities(true); } }),
    ]),
  ]));
  stack.appendChild(scanCard);

  if (state.loadingActs) {
    stack.appendChild(el('div', { class: 'ch-center' }, AntiUI.loading('正在读取课程与签到活动…')));
    return;
  }
  if (state.actError) {
    stack.appendChild(makeCard({
      title: '读取活动失败',
      desc: state.actError,
      actions: [AntiUI.button('重试', { variant: 'soft', onClick: function () { loadActivities(true); } })],
    }));
    return;
  }
  if (!state.activities.length) {
    stack.appendChild(AntiUI.empty({
      icon: 'clock',
      title: '暂无进行中的签到',
      desc: '点「刷新活动」重新读取当前账号的课程活动，或直接使用「扫码多人签到」。',
      action: AntiUI.button('刷新活动', { variant: 'soft', onClick: function () { loadActivities(true); } }),
    }));
    return;
  }

  const listBox = el('div', { class: 'ch-act-list' });
  for (let i = 0; i < state.activities.length; i += 1) {
    const item = state.activities[i];
    const course = item._course || {};
    const title = String(item.nameOne || item.name || '签到活动');
    const typeLabel = labelForOtherId(item.otherId);
    const meta = (course.name || '未知课程') + (item.startTime ? ' · ' + fmtTime(item.startTime) : '');
    listBox.appendChild(el('div', { class: 'ch-act' }, [
      el('div', { class: 'ch-act-main' }, [
        el('div', { class: 'ch-act-title-row' }, [
          el('div', { class: 'ch-act-title', text: title }),
          el('span', { class: 'ch-type-badge', text: typeLabel }),
        ]),
        el('div', { class: 'ch-act-desc', text: meta }),
      ]),
      AntiUI.button('去签到', {
        variant: 'soft',
        class: 'ch-mini',
        onClick: (function (it) { return function () { openActivityPanel(it); }; })(item),
      }),
    ]));
  }
  stack.appendChild(makeCard({
    title: '进行中的签到 · ' + state.activities.length,
    desc: '点「去签到」可选择多个账号同时提交。',
    children: [listBox],
  }));
}

function renderAccountsTab(container) {
  const stack = el('div', { class: 'au-stack' });
  container.appendChild(stack);
  stack.appendChild(makeCard({
    title: '添加账号',
    desc: '支持扫码登录或粘贴 Cookie，可添加多个账号并随时切换。',
    children: [
      AntiUI.button('添加账号', { variant: 'primary', icon: 'plus', block: true, onClick: addAccountFlow }),
    ],
  }));

  const listCard = makeCard({
    title: '已添加账号 · ' + state.accounts.length,
    desc: '当前账号用于读取课程与活动；签到时可以勾选任意账号同时提交。',
  });
  const body = listCard.querySelector('.au-card-body') || listCard;
  if (!state.accounts.length) {
    body.appendChild(el('div', { class: 'ch-muted', text: '还没有账号' }));
  } else {
    const list = el('div', { class: 'ch-acc-list' });
    for (let i = 0; i < state.accounts.length; i += 1) {
      const acc = state.accounts[i];
      const isActive = acc.id === state.activeId;
      const actions = el('div', { class: 'ch-row-actions' }, [
        acc.nameResolved !== true
          ? AntiUI.iconButton('refresh', {
            label: '重新获取姓名',
            size: 17,
            onClick: (function (a) { return function () { refreshNameForAccount(a); }; })(acc),
          })
          : null,
        !isActive
          ? AntiUI.button('切换', {
            variant: 'soft',
            class: 'ch-mini',
            onClick: (function (id) { return function () { switchAccount(id); }; })(acc.id),
          })
          : null,
        AntiUI.iconButton('trash', {
          label: '删除账号',
          size: 17,
          onClick: (function (a) { return function () { deleteAccount(a); }; })(acc),
        }),
      ]);
      list.appendChild(el('div', { class: 'ch-acc-item' + (isActive ? ' is-active' : '') }, [
        avatarNode(displayName(acc), 40),
        el('div', { class: 'ch-acc-main' }, [
          el('div', { class: 'ch-acc-name-row' }, [
            el('span', { class: 'ch-acc-name', text: displayName(acc) }),
            isActive ? el('span', { class: 'ch-badge', text: '当前' }) : null,
            acc.nameResolved !== true ? el('span', { class: 'ch-badge ch-badge--muted', text: '姓名未获取' }) : null,
          ]),
          el('div', {
            class: 'ch-acc-sub',
            text: 'UID ' + (acc.uid || '-') + ' · fid ' + (acc.fid || '-'),
          }),
        ]),
        actions,
      ]));
    }
    body.appendChild(list);
  }
  stack.appendChild(listCard);
  stack.appendChild(el('div', {
    class: 'ch-note',
    text: '切换账号只影响课程与活动列表；删除账号会同时清除本机保存的登录凭据。',
  }));
}

function renderLogsTab(container) {
  const stack = el('div', { class: 'au-stack' });
  container.appendChild(stack);
  const card = makeCard({
    title: '签到记录 · ' + state.logs.length,
    desc: '最近 200 条本机记录',
  });
  const body = card.querySelector('.au-card-body');
  const target = body || card;
  if (!state.logs.length) {
    target.appendChild(el('div', { class: 'ch-muted', text: '还没有签到记录' }));
  } else {
    const list = el('div', { class: 'au-list' });
    for (let i = 0; i < state.logs.length; i += 1) {
      const log = state.logs[i];
      const status = log.ok ? '成功' : (log.uncertain ? '结果未确认' : '失败');
      list.appendChild(AntiUI.row({
        title: '[' + status + '] ' + (log.activity || '签到'),
        desc: (log.account || '') + ' · ' + labelForKind(log.kind) + ' · ' + fmtTime(log.t)
          + (log.msg ? ' · ' + log.msg : ''),
        icon: log.ok ? 'check' : 'info',
      }));
    }
    target.appendChild(list);
  }
  target.appendChild(el('div', { class: 'ch-btn-row' }, [
    AntiUI.button('清空记录', {
      variant: 'ghost',
      icon: 'trash',
      onClick: async function () {
        const ok = await confirmDialog('清空签到记录', '只清空本机保存的签到日志，不影响账号与签到状态。', '清空');
        if (!ok) return;
        state.logs = [];
        await saveLogs();
        render();
      },
    }),
  ]));
  stack.appendChild(card);
}

// ==================== 子页面 ====================

function openPasteCookiePage() {
  const page = ctx.ui.push({ onPop: function () { render(); } });
  const wrap = el('div', { class: 'au-page ch-panel' });
  wrap.appendChild(AntiUI.topbar({
    title: '粘贴 Cookie',
    subtitle: '从浏览器开发者工具复制',
    onBack: function () { page.close(); },
  }));
  const stack = el('div', { class: 'au-stack' });
  const ta = AntiUI.textarea({ placeholder: '_uid=...; _d=...; uf=...; fid=...', rows: 8 });
  stack.appendChild(makeCard({
    title: 'Cookie',
    desc: '浏览器登录 i.chaoxing.com 后，在开发者工具 Network 里复制请求头 Cookie 的完整值。',
    children: [
      ta,
      el('div', { class: 'ch-btn-row' }, [
        AntiUI.button('从剪贴板读取', {
          variant: 'soft',
          icon: 'copy',
          onClick: async function () {
            try {
              const t = await ctx.clipboard.read();
              if (t) ta.textarea.value = t;
            } catch (e) { toast(errText(e)); }
          },
        }),
        AntiUI.button('保存账号', {
          variant: 'primary',
          icon: 'check',
          onClick: async function () {
            const acc = await addAccountByCookie(ta.textarea.value);
            if (!acc) return;
            toast('已添加账号：' + acc.name);
            page.close();
            if (acc.id === state.activeId) loadActivities(false);
            else render();
          },
        }),
      ]),
    ],
  }));
  wrap.appendChild(stack);
  page.root.appendChild(wrap);
}

function openQrPastePanel() {
  const page = ctx.ui.push({ onPop: function () { render(); } });
  const wrap = el('div', { class: 'au-page ch-panel' });
  wrap.appendChild(AntiUI.topbar({
    title: '输入二维码内容',
    subtitle: '粘贴签到二维码链接或 enc 参数',
    onBack: function () { page.close(); },
  }));
  const stack = el('div', { class: 'au-stack' });
  const ta = AntiUI.textarea({
    placeholder: 'https://mobilelearn.chaoxing.com/widget/sign/e?id=...&c=...&enc=...',
    rows: 5,
  });
  stack.appendChild(makeCard({
    title: '二维码原文',
    desc: '把二维码识别出的链接粘贴到这里，解析后可为多个账号同时签到。',
    children: [
      ta,
      el('div', { class: 'ch-btn-row' }, [
        AntiUI.button('解析并继续', {
          variant: 'primary',
          icon: 'check',
          onClick: async function () {
            const text = ta.textarea.value.trim();
            if (!text) { toast('请先粘贴二维码内容'); return; }
            page.close();
            await handleQrText(text);
          },
        }),
      ]),
    ],
  }));
  wrap.appendChild(stack);
  page.root.appendChild(wrap);
}

async function startQrScan() {
  if (!state.accounts.length) {
    toast('请先添加学习通账号');
    state.tab = 'accounts';
    render();
    return;
  }
  let res;
  try { res = await ctx.scan.open(); } catch (e) { toast(errText(e)); return; }
  if (!res || !res.text) return;
  await handleQrText(res.text);
}

async function handleQrText(rawText) {
  const acc = activeAccount() || state.accounts[0];
  if (!acc) { toast('请先添加学习通账号'); return false; }
  const cookie = await loadCookie(acc.id);
  if (!cookie) { toast('当前账号凭据缺失，请重新登录'); return false; }
  let q;
  try {
    q = await resolveQr(rawText, cookie);
  } catch (e) {
    toast(errText(e));
    return false;
  }
  if (!q.activeId) {
    toast('二维码中缺少活动 ID，请从活动列表进入后再扫码');
    return false;
  }
  const act = {
    activeId: String(q.activeId),
    name: '二维码签到',
    courseId: '',
    classId: '',
    url: '',
  };
  let info = null;
  try {
    info = await apiActiveInfo(cookie, act.activeId);
  } catch (e) {
    toast(e && e.code === 'LOGIN' ? errText(e) : ('获取活动信息失败：' + errText(e)));
    return false;
  }
  act.courseId = String(info.courseId || info.courseid || '');
  act.classId = String(info.clazzid || info.classId || info.classid || '');
  act.name = String(info.nameOne || info.name || '二维码签到');
  act.url = String(info.url || '');
  if (q.code) {
    try {
      const detail = await apiSignDetail(cookie, act.activeId, q.code);
      if (qrExpiredByDetail(detail, q.code)) {
        toast('二维码已过期，请重新扫码');
        return false;
      }
    } catch (e) {
      if (e && e.code === 'LOGIN') { toast(errText(e)); return false; }
    }
  }
  openSignPanel({ act: act, info: info, kind: 'qr', enc: q.enc, code: q.code || '' });
  return true;
}

function kindFromInfo(info, fallback) {
  let other = info ? info.otherId : undefined;
  if (other === undefined || other === null || other === '') other = fallback;
  const n = Number(other);
  return OTHER_KIND[n] || 'normal';
}

async function openActivityPanel(item) {
  const acc = activeAccount() || state.accounts[0];
  if (!acc) return;
  const cookie = await loadCookie(acc.id);
  if (!cookie) { toast('当前账号凭据缺失，请重新登录'); return; }
  const course = item._course || {};
  const act = {
    activeId: String(item.id),
    name: String(item.nameOne || item.name || '签到活动'),
    courseId: String(course.courseId || item.courseId || ''),
    classId: String(course.classId || item.classId || ''),
    url: String(item.url || ''),
  };
  toast('正在读取签到信息…');
  let info = null;
  try {
    info = await apiActiveInfo(cookie, act.activeId);
  } catch (e) {
    toast(e && e.code === 'LOGIN' ? errText(e) : ('读取签到信息失败：' + errText(e)));
    return;
  }
  if (!act.courseId) act.courseId = String(info.courseId || info.courseid || '');
  if (!act.classId) act.classId = String(info.clazzid || info.classId || info.classid || '');
  if (info.nameOne || info.name) act.name = String(info.nameOne || info.name);
  const kind = kindFromInfo(info, item.otherId);
  openSignPanel({ act: act, info: info, kind: kind, enc: '', code: '' });
}

function openSignPanel(opts) {
  const act = opts.act;
  const info = opts.info || {};
  const kind = opts.kind || 'normal';
  const panelState = {
    act: act,
    info: info,
    kind: kind,
    enc: opts.enc || '',
    code: opts.code || '',
    signCode: '',
    objectId: '',
    useLocation: false,
    loc: null,
    selected: {},
    submitting: false,
    signedAny: false,
  };
  const page = ctx.ui.push({
    onPop: function () {
      render();
      if (panelState.signedAny) loadActivities(false);
    },
  });
  for (let i = 0; i < state.accounts.length; i += 1) panelState.selected[state.accounts[i].id] = true;

  const tloc = teacherLocation(info);
  if (tloc) {
    panelState.loc = { lat: tloc.lat, lng: tloc.lng, address: tloc.address || '', name: '', landmark: '' };
    if (kind === 'location') panelState.useLocation = true;
    if (kind === 'qr' && (Number(info.ifopenAddress) === 1 || tloc.lat || tloc.address)) {
      panelState.useLocation = true;
    }
  }

  let encInput = null;
  let signCodeInput = null;
  let objectIdInput = null;
  let locEditor = null;
  let submitBtn = null;
  let resultsBox = null;
  let selectedCountEl = null;
  const checkBoxes = [];

  function selectedAccounts() {
    return state.accounts.filter(function (a) { return !!panelState.selected[a.id]; });
  }

  function updateSubmitLabel() {
    if (!submitBtn) return;
    const label = submitBtn.querySelector('span');
    if (label) label.textContent = '为 ' + selectedAccounts().length + ' 个账号签到';
  }

  function refreshSelectedCount() {
    if (selectedCountEl) {
      selectedCountEl.textContent = '已选 ' + selectedAccounts().length + ' / ' + state.accounts.length;
    }
    updateSubmitLabel();
  }

  function collectPayload(kindArg, overrides) {
    if (kindArg === 'qr' && overrides && overrides.staticNoEnc) {
      let location = null;
      if (panelState.useLocation && locEditor) location = locEditor.read();
      return { enc: '', location: location };
    }
    if (kindArg === 'qr') {
      const enc = (encInput ? encInput.input.value.trim() : '') || panelState.enc || '';
      if (!enc) throw new Error('请先扫描二维码或填写 enc 参数');
      panelState.enc = enc;
      let location = null;
      if (panelState.useLocation && locEditor) location = locEditor.read();
      return { enc: enc, location: location };
    }
    if (kindArg === 'normal') {
      return { objectId: (objectIdInput ? objectIdInput.input.value.trim() : panelState.objectId) || '' };
    }
    if (kindArg === 'code' || kindArg === 'gesture') {
      const code = (signCodeInput ? signCodeInput.input.value.trim() : '') || panelState.signCode || '';
      if (!code) throw new Error(kindArg === 'gesture' ? '请填写或自动获取手势码' : '请填写或自动获取签到码');
      panelState.signCode = code;
      return { signCode: code };
    }
    if (kindArg === 'location') {
      if (!locEditor) throw new Error('缺少位置信息');
      const loc = locEditor.read();
      panelState.loc = loc;
      return { location: loc };
    }
    return {};
  }

  async function doSubmit(kindArg, overrides) {
    if (panelState.submitting) return;
    const accounts = selectedAccounts();
    if (!accounts.length) { toast('请至少选择一个账号'); return; }
    let payload;
    try {
      payload = collectPayload(kindArg, overrides);
    } catch (e) {
      toast(errText(e));
      return;
    }
    panelState.submitting = true;
    if (submitBtn) submitBtn.disabled = true;
    if (resultsBox) {
      resultsBox.innerHTML = '';
      resultsBox.appendChild(el('div', { class: 'ch-center' }, AntiUI.loading('正在提交…')));
    }
    const results = await runSign(kindArg, act, payload, accounts);
    panelState.submitting = false;
    if (submitBtn) {
      submitBtn.disabled = false;
      updateSubmitLabel();
    }
    if (results.some(function (r) { return r && r.ok; })) panelState.signedAny = true;
    if (resultsBox) {
      resultsBox.innerHTML = '';
      const rows = accounts.map(function (acc2, index) {
        const r = results[index] || { ok: false, msg: '没有结果' };
        const status = r.ok ? '成功' : (r.uncertain ? '结果未确认' : '失败');
        const cls = r.ok ? 'is-ok' : (r.uncertain ? 'is-warn' : 'is-err');
        return AntiUI.row({
          title: displayName(acc2),
          desc: r.msg || '',
          side: el('span', { class: 'ch-result-badge ' + cls, text: status }),
        });
      });
      resultsBox.appendChild(AntiUI.list(rows));
    }
    if (results.some(function (r) { return r && r.ok; })) toast('签到完成');
    render();
  }

  // ---- 页面内容 ----
  const children = [];

  const infoDesc = [];
  if (act.courseId) infoDesc.push('课程 ID ' + act.courseId);
  if (tloc) {
    infoDesc.push('指定位置：' + (tloc.address || '老师已设置签到位置')
      + (tloc.range ? ' · ' + tloc.range + ' 米内' : ''));
  }
  children.push(AntiUI.card({
    title: act.name || '签到活动',
    desc: infoDesc.join(' · '),
    children: [
      el('div', { class: 'au-row-flex' }, [
        el('span', { class: 'ch-type-badge', text: labelForKind(kind) }),
        el('span', { class: 'ch-muted ch-inline', text: '活动 ID ' + act.activeId }),
      ]),
    ],
  }));

  // 账号选择
  selectedCountEl = el('span', { class: 'ch-muted ch-inline' });
  const accRows = state.accounts.map(function (acc) {
    const cb = el('input', { type: 'checkbox', class: 'ch-check-input' });
    cb.checked = !!panelState.selected[acc.id];
    cb.addEventListener('click', function (e) { e.stopPropagation(); });
    cb.addEventListener('change', function () {
      panelState.selected[acc.id] = cb.checked;
      refreshSelectedCount();
    });
    checkBoxes.push(cb);
    return AntiUI.row({
      title: displayName(acc),
      desc: 'UID ' + (acc.uid || '-') + (acc.id === state.activeId ? ' · 当前账号' : ''),
      trailing: cb,
      onClick: function () {
        cb.checked = !cb.checked;
        panelState.selected[acc.id] = cb.checked;
        refreshSelectedCount();
      },
    });
  });
  refreshSelectedCount();
  children.push(AntiUI.card({
    title: '签到账号',
    desc: '默认全选，每个账号独立提交',
    children: [
      el('div', { class: 'ch-row-between' }, [
        selectedCountEl,
        el('div', { class: 'ch-row-actions' }, [
          AntiUI.button('全选', {
            variant: 'ghost',
            class: 'au-btn--sm',
            onClick: function () {
              state.accounts.forEach(function (a) { panelState.selected[a.id] = true; });
              checkBoxes.forEach(function (cb) { cb.checked = true; });
              refreshSelectedCount();
            },
          }),
          AntiUI.button('全不选', {
            variant: 'ghost',
            class: 'au-btn--sm',
            onClick: function () {
              state.accounts.forEach(function (a) { panelState.selected[a.id] = false; });
              checkBoxes.forEach(function (cb) { cb.checked = false; });
              refreshSelectedCount();
            },
          }),
        ]),
      ]),
      AntiUI.list(accRows),
    ],
  }));

  // 参数设置
  const formChildren = [];

  if (kind === 'normal') {
    if (Number(info.ifphoto) === 1) {
      formChildren.push(el('div', {
        class: 'ch-muted ch-inline',
        text: '拍照签到可不上传图片直接提交；如需带图，可填写图片 objectId。',
      }));
      objectIdInput = AntiUI.input({
        label: '图片 objectId（可选）',
        placeholder: '填写已上传图片的 objectId',
        onInput: function (e) { panelState.objectId = e.target.value.trim(); },
      });
      formChildren.push(objectIdInput);
    } else {
      formChildren.push(el('div', { class: 'ch-muted ch-inline', text: '普通签到无需填写内容，直接提交即可。' }));
    }
  } else if (kind === 'code' || kind === 'gesture') {
    const isGesture = kind === 'gesture';
    signCodeInput = AntiUI.input({
      label: isGesture ? '手势轨迹（1-9 顺序）' : '签到码',
      placeholder: isGesture ? '如 1235789' : '老师公布的签到码',
      inputmode: 'numeric',
      onInput: function (e) { panelState.signCode = e.target.value.trim(); },
    });
    formChildren.push(signCodeInput);
    const autoBtn = AntiUI.button(isGesture ? '自动获取手势码' : '自动获取签到码', {
      variant: 'soft',
      icon: 'refresh',
      onClick: async function () {
        autoBtn.disabled = true;
        try {
          const list = selectedAccounts();
          const acc = list.length ? list[0] : activeAccount();
          if (!acc) throw new Error('请先选择账号');
          const cookie = await loadCookie(acc.id);
          if (!cookie) throw new Error('账号凭据缺失，请重新登录');
          const idn = accountIdentity(acc, cookie);
          const code = await extractCodeFromWx(cookie, act.activeId, idn.uid);
          if (!code) throw new Error('微信签到页没有返回签到码，请手动输入');
          panelState.signCode = code;
          signCodeInput.input.value = code;
          toast('已获取：' + code);
        } catch (e) {
          toast(errText(e));
        }
        autoBtn.disabled = false;
      },
    });
    formChildren.push(el('div', { class: 'au-row-flex' }, [autoBtn]));
    formChildren.push(el('div', {
      class: 'ch-muted ch-inline',
      text: isGesture
        ? '自动获取会从微信签到页读取老师设置的手势序列，无需知道手势。'
        : '自动获取会尝试从微信签到页读取签到码，读取不到时请手动输入。',
    }));
  } else if (kind === 'location') {
    formChildren.push(el('div', {
      class: 'ch-muted ch-inline',
      text: '拖动地图选择位置，地址与附近地标会自动解析。',
    }));
    locEditor = makeMapPicker(panelState, tloc);
    formChildren.push(locEditor.node);
  } else if (kind === 'qr') {
    const scanBtn = AntiUI.button('扫描二维码', {
      variant: 'soft',
      icon: 'link',
      onClick: async function () {
        let res;
        try { res = await ctx.scan.open(); } catch (e) { toast(errText(e)); return; }
        if (!res || !res.text) return;
        try {
          const acc = activeAccount() || state.accounts[0];
          const cookie = acc ? await loadCookie(acc.id) : '';
          const q = await resolveQr(res.text, cookie || '');
          if (q.activeId && String(q.activeId) !== String(act.activeId)) {
            toast('这个二维码不是当前活动的，请回首页用「扫码多人签到」');
            return;
          }
          panelState.enc = q.enc;
          panelState.code = q.code || '';
          if (encInput) encInput.input.value = q.enc;
          if (panelState.code && cookie) {
            try {
              const detail = await apiSignDetail(cookie, act.activeId, panelState.code);
              if (qrExpiredByDetail(detail, panelState.code)) {
                toast('二维码已过期，请重新扫描');
                return;
              }
            } catch (_) {}
          }
          toast('已读取二维码参数');
        } catch (e) {
          toast(errText(e));
        }
      },
    });
    const dynamic = Number(info.ifrefreshewm) === 1;
    formChildren.push(el('div', {
      class: 'ch-muted ch-inline',
      text: dynamic
        ? '动态二维码会定时刷新：现场扫一次，所有勾选账号共用同一个 enc 同时提交。'
        : '扫一次后所有勾选账号同时提交；静态码也可以免扫码直接提交。',
    }));
    const qrRow = el('div', { class: 'au-row-flex' }, [scanBtn]);
    if (Number(info.ifrefreshewm) === 0) {
      qrRow.appendChild(AntiUI.button('免扫码签到（静态码）', {
        variant: 'primary',
        icon: 'check',
        onClick: function () { doSubmit('qr', { staticNoEnc: true }); },
      }));
    }
    formChildren.push(qrRow);
    encInput = AntiUI.input({
      label: 'enc 参数',
      value: panelState.enc || '',
      placeholder: '扫码后自动填入，也可粘贴二维码里的 enc',
      onInput: function (e) { panelState.enc = e.target.value.trim(); },
    });
    formChildren.push(encInput);

    const qrLocWrap = el('div', { style: { display: panelState.useLocation ? '' : 'none' } });
    const ensureQrLoc = function () {
      if (locEditor) return;
      locEditor = makeMapPicker(panelState, tloc);
      qrLocWrap.appendChild(locEditor.node);
    };
    formChildren.push(AntiUI.switchRow({
      title: '附带虚拟定位',
      desc: '需要按老师指定位置签到时打开',
      checked: !!panelState.useLocation,
      onChange: function (checked) {
        panelState.useLocation = checked;
        qrLocWrap.style.display = checked ? '' : 'none';
        if (checked) ensureQrLoc();
      },
    }));
    formChildren.push(qrLocWrap);
    if (panelState.useLocation) ensureQrLoc();
  }

  children.push(AntiUI.card({
    title: '签到设置',
    children: [el('div', { class: 'au-stack au-stack--tight' }, formChildren)],
  }));

  submitBtn = AntiUI.button('签到', {
    variant: 'primary',
    block: true,
    icon: 'check',
    onClick: function () { doSubmit(kind, null); },
  });
  updateSubmitLabel();
  children.push(submitBtn);

  resultsBox = el('div', { class: 'ch-results' });
  resultsBox.appendChild(el('div', { class: 'ch-muted ch-inline', text: '提交后在这里查看每个账号的结果' }));
  children.push(AntiUI.card({ title: '签到结果', children: [resultsBox] }));

  const pageView = AntiUI.page({
    topbar: AntiUI.topbar({
      title: kind === 'qr' ? '二维码签到' : labelForKind(kind),
      subtitle: act.name,
      onBack: function () { page.close(); },
    }),
    children: children,
  });
  page.root.appendChild(pageView);
}

// ==================== 入口 ====================

export default {
  name: 'course-helper',
  inject: ['ui', 'storage', 'secrets', 'net', 'login', 'scan', 'clipboard'],
  async apply(host) {
    ctx = host;
    await loadState();
    renderShell();
    render();
    ctx.effect(function () {
      return function () {
        ui = { sub: null, tabs: null, seg: null, content: null };
      };
    });
    if (activeAccount() && !ctx.ui.headless) {
      loadActivities(false);
    }
  },
};
