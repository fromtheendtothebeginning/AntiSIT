import 'dart:convert';

import 'package:campus_core/campus_core.dart';

import 'extension_item.dart';
import 'ext_text.dart';

/// 生成页面引导脚本：注册宿主服务、接管下载与页面栈、加载拓展的 main.js。
String buildCordisBootstrap({
  required ExtensionItem item,
  required String mainJs,
  required String css,
  required String appVersion,
  bool headless = false,
}) {
  // 代码走 base64：不跟 <script> / JSON 转义打架，也不把源码直接摊在 HTML 里。
  final code = base64Encode(utf8.encode(mainJs));
  final style = base64Encode(utf8.encode(css));
  // 页面里的提示语也随包走：注入成一份 JSON，脚本按 key 取，不在 JS 里硬写中文。
  final ui = jsonEncode({
    'startFailed': etx('ext.open.startFailed'),
    'download': etx('ext.open.download'),
    'downloadUnreadable': etx('ext.open.downloadUnreadable'),
    'downloadTooBig': etx('ext.open.downloadTooBig'),
    'downloadMaxBytes': PluginConfig.intOf(
      'plugin_ext',
      'limits.downloadMaxBytes',
      8 * 1024 * 1024,
    ),
    'saved': etx('ext.open.saved'),
    'saveFailed': etx('ext.open.saveFailed'),
    'runtimeMissing': etx('ext.open.runtimeMissing'),
    'pluginShape': etx('ext.open.pluginShape'),
  });
  final meta = jsonEncode({
    'id': item.id,
    'name': item.name,
    'permissions': item.permissions,
    'appVersion': appVersion,
    'fromMarket': item.fromMarket,
    // 网络 / 下载钩子按「权限门是否生效」判断：扫码与压缩包导入的包同样受限
    'gated': item.gated,
    'headless': headless,
  });
  return '''
(function () {
  var META = $meta;
  var UI = $ui;
  var MAIN_B64 = "$code";
  var CSS_B64 = "$style";
  var root = document.getElementById('root');
  var boot = document.getElementById('boot');
  function decodeB64(s) {
    var bin = atob(s), bytes = new Uint8Array(bin.length);
    for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    return new TextDecoder('utf-8').decode(bytes);
  }
  function fail(e) {
    var text = e && (e.stack || e.message) || String(e);
    window.__antisitError = text;
    if (boot) boot.remove();
    var box = document.createElement('pre');
    box.className = 'antisit-error';
    box.textContent = UI.startFailed + '\\n\\n' + text;
    (root || document.body).appendChild(box);
    console.error('[Cordis]', e);
    if (META.headless) {
      try { call('autoRefresh.ready', { ok: false, error: text }).catch(function () {}); } catch (_) {}
    }
  }
  function fmt(s, a) {
    return String(s).replace('{0}', a == null ? '' : a);
  }
  function call(method, args) { return window.antiSIT.call(method, args); }

  // blob: URL 在页面内没有可读回的句柄，而市场拓展默认把网络连接全禁掉：
  // 在拓展代码之前接管 createObjectURL，记下 URL → Blob，下载钩子直接取。
  var BLOBS = {};
  try {
    var createObjectURL = URL.createObjectURL;
    URL.createObjectURL = function (obj) {
      var url = createObjectURL.call(URL, obj);
      try { BLOBS[url] = obj; } catch (_) {}
      return url;
    };
    var revokeObjectURL = URL.revokeObjectURL;
    URL.revokeObjectURL = function (url) {
      try { delete BLOBS[url]; } catch (_) {}
      return revokeObjectURL.call(URL, url);
    };
  } catch (_) {}

  function dataUrlBlob(url) {
    var comma = url.indexOf(',');
    if (comma < 0) return null;
    var meta = url.slice(5, comma);
    var body = url.slice(comma + 1);
    var mime = meta.split(';')[0] || 'application/octet-stream';
    try {
      if (/;base64/i.test(meta)) {
        var bin = atob(body);
        var bytes = new Uint8Array(bin.length);
        for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
        return new Blob([bytes], { type: mime });
      }
      return new Blob([decodeURIComponent(body)], { type: mime });
    } catch (_) {
      return null;
    }
  }

  // 页面内生成的下载（blob: / data:）在 WebView 里没有原生下载入口：
  // 拦下带 download 的链接，转成 ctx.files.save 交给系统「保存到」。
  // http(s) 下载由内核的 DownloadManager 监听处理，这里不碰。
  function installDownloadHook() {
    var canSave = !META.gated ||
      (META.permissions || []).indexOf('files') >= 0;
    if (!canSave || !window.AntiUI) return;
    var EXT = {
      'text/plain': '.txt', 'text/csv': '.csv', 'application/json': '.json',
      'application/pdf': '.pdf', 'application/zip': '.zip',
      'image/png': '.png', 'image/jpeg': '.jpg', 'image/gif': '.gif',
      'image/webp': '.webp', 'image/svg+xml': '.svg',
      'text/html': '.html', 'text/markdown': '.md',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': '.xlsx',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document': '.docx'
    };
    document.addEventListener('click', function (e) {
      var node = e.target;
      if (node && node.nodeType !== 1) node = node.parentElement;
      var link = node && node.closest ? node.closest('a[download]') : null;
      if (!link) return;
      var href = link.getAttribute('href') || link.href || '';
      var isBlob = href.indexOf('blob:') === 0;
      if (!isBlob && href.indexOf('data:') !== 0) return;
      e.preventDefault();
      var name = link.getAttribute('download') || UI.download;
      var blob = isBlob ? BLOBS[href] : dataUrlBlob(href);
      if (!blob) {
        window.AntiUI.toast(UI.downloadUnreadable);
        return;
      }
      if (blob.size > UI.downloadMaxBytes) {
        window.AntiUI.toast(fmt(UI.downloadTooBig, Math.round(UI.downloadMaxBytes / 1048576)));
        return;
      }
      new Promise(function (ok, fail) {
        var reader = new FileReader();
        reader.onload = function () {
          var result = String(reader.result || '');
          ok({ b64: result.split(',')[1] || '', mime: blob.type || '' });
        };
        reader.onerror = fail;
        reader.readAsDataURL(blob);
      }).then(function (data) {
        var fileName = name;
        if (fileName.indexOf('.') < 0 && EXT[data.mime]) fileName += EXT[data.mime];
        return call('files.save', { name: fileName, base64: data.b64, mime: data.mime })
          .then(function (saved) {
            if (saved) window.AntiUI.toast(fmt(UI.saved, fileName));
          });
      }).catch(function (err) {
        console.warn('[Cordis] 下载失败', err);
        window.AntiUI.toast(fmt(UI.saveFailed, err && (err.message || err)));
      });
    }, true);
  }

  // 页面栈：拓展用 ctx.ui.push() 叠自己的子页面。栈非空时系统返回键先由
  // __antiSITBack 回退一层（宿主靠 ui.backDepth 知道该不该拦），栈空了才关整页。
  var pageStack = [];
  function stackTop() { return pageStack.length ? pageStack[pageStack.length - 1] : null; }
  function stackSync() {
    try { call('ui.backDepth', { depth: pageStack.length }); } catch (_) {}
  }
  window.__antiSITBack = function () {
    var top = stackTop();
    if (!top) return false;
    pageStack.pop();
    try { top.el.remove(); } catch (_) {}
    try { top.onPop && top.onPop(); } catch (e) { console.error('[Cordis] onPop', e); }
    stackSync();
    return true;
  };

  (async function () {
    try {
      if (!window.Cordis) throw new Error(UI.runtimeMissing);
      var Context = window.Cordis.Context;
      var Service = window.Cordis.Service;
      var ctx = new Context();
      window.__antisitCtx = ctx;

      var theme = {};
      var themeChanged = false;
      // 主题 / 夜间模式切换：原生侧推完整色板，CSS 变量和 ctx.ui.theme 一起刷新。
      try {
        window.antiSIT.on('theme.change', function (next) {
          themeChanged = true;
          theme = next;
          applyTheme(next);
          try { ctx.ui.theme = next; } catch (_) {}
        });
      } catch (_) {}
      try { theme = await call('theme'); } catch (_) {}
      // 取主题期间已经收到更新的推送：以推送为准，别用旧快照覆盖
      if (!themeChanged) applyTheme(theme);

      class Ui extends Service {
        constructor(c) {
          super(c, 'ui');
          this.root = root || document.body;
          this.theme = window.__antisitTheme || theme;
          this.headless = !!META.headless;
          // 统一组件（anti_ui.js 注入）：按钮 / 卡片 / 弹层 / 空态都在这里
          this.kit = window.AntiUI || null;
        }
        toast(text) { return call('toast', { text: String(text) }); }
        close() { return call('close'); }
        /** 画二维码：原生按文本生成内联 SVG，返回 {svg, modules, dataUrl}。 */
        qr(text, options) {
          options = options || {};
          return call('ui.qr', {
            text: String(text),
            margin: options.margin,
            scale: options.scale
          });
        }
        confirm(options) { return window.AntiUI ? window.AntiUI.confirm(options) : Promise.resolve(false); }
        sheet(options) { return window.AntiUI ? window.AntiUI.sheet(options) : null; }
        // 订阅主题变化；返回取消订阅函数。AntiUI 自己会跟 CSS 变量走，不用手动重画。
        onThemeChange(fn) { return window.antiSIT.on('theme.change', fn); }

        /// 叠一层子页面：返回 { root, close }，往 root 里画自己的内容。
        /// [options.onPop] 在退回上一层后回调；系统返回键 / 左上角箭头会先退它。
        push(options) {
          options = options || {};
          var el = document.createElement('div');
          el.className = 'antisit-stack-page';
          el.style.position = 'fixed';
          el.style.inset = '0';
          el.style.overflow = 'auto';
          el.style.boxSizing = 'border-box';
          el.style.background = 'var(--antisit-bg, #fff)';
          el.style.backgroundImage = 'var(--antisit-wells, none)';
          el.style.backgroundAttachment = 'fixed';
          el.style.zIndex = String(100 + pageStack.length);
          (this.root || document.body).appendChild(el);
          var entry = {
            el: el,
            onPop: typeof options.onPop === 'function' ? options.onPop : null,
          };
          pageStack.push(entry);
          stackSync();
          return {
            root: el,
            close: function () {
              if (stackTop() !== entry) return false;
              return window.__antiSITBack();
            },
          };
        }

        /// 退回上一层；已经在最外层返回 false。
        pop() { return window.__antiSITBack(); }

        get depth() { return pageStack.length; }
        get canGoBack() { return pageStack.length > 0; }
      }
      class Storage extends Service {
        constructor(c) { super(c, 'storage'); }
        get(key) { return call('storage.get', { key: String(key) }); }
        set(key, value) { return call('storage.set', { key: String(key), value: value }); }
        remove(key) { return call('storage.remove', { key: String(key) }); }
      }
      class Card extends Service {
        constructor(c) { super(c, 'card'); }
        setName(text) { return call('card.setName', { text: String(text) }); }
        setDesc(text) { return call('card.setDesc', { text: String(text) }); }
        setIcon(text) { return call('card.setIcon', { text: String(text) }); }
      }
      class Ai extends Service {
        constructor(c) { super(c, 'ai'); }
        chat(prompt, options) {
          options = options || {};
          return call('ai.chat', {
            prompt: String(prompt),
            system: options.system,
            maxTokens: options.maxTokens
          });
        }
        chatTools(payload) { return call('ai.chatTools', payload); }
        chatToolsStream(payload) { return call('ai.chatToolsStream', payload); }
        /** 当前可选的模型（提供商内置 + 上次拉到的那份）。 */
        models() { return call('ai.models', {}); }
        /** 当前用的是哪家、哪个模型。 */
        current() { return call('ai.current', {}); }
        /** 切模型（只影响 App 侧配置，工坊自己的会话不受影响）。 */
        setModel(model) { return call('ai.setModel', { model: String(model) }); }
      }
      class Notify extends Service {
        constructor(c) { super(c, 'notify'); }
        show(payload) { return call('notify.show', payload || {}); }
        popup(payload) {
          var p = payload || {};
          return call('notify.show', {
            title: p.title, body: p.body, key: p.key, popup: true
          });
        }
        schedule(payload) { return call('notify.schedule', payload || {}); }
        cancel(key) { return call('notify.cancel', { key: String(key) }); }
        cancelAll() { return call('notify.cancelAll'); }
      }
      class Secrets extends Service {
        constructor(c) { super(c, 'secrets'); }
        get(key) { return call('secrets.get', { key: String(key) }); }
        set(key, value) {
          return call('secrets.set', { key: String(key), value: String(value) });
        }
        remove(key) { return call('secrets.remove', { key: String(key) }); }
      }
      class Net extends Service {
        constructor(c) { super(c, 'net'); }
        request(options) { return call('net.request', options || {}); }
        // 校内明文 http：market 包要在 ext.json 里声明 campus_net
        campus(options) { return call('net.campus', options || {}); }
      }
      class Clipboard extends Service {
        constructor(c) { super(c, 'clipboard'); }
        read() { return call('clipboard.read'); }
        write(text) { return call('clipboard.write', { text: String(text) }); }
      }
      class Files extends Service {
        constructor(c) { super(c, 'files'); }
        // {accept?, multiple?, encoding?} → {files: [{name, size, mime, text?/base64?}]}
        pick(options) { return call('files.pick', options || {}); }
        async received() {
          const file = await call('files.received', {});
          if (!file) return null;
          file.bytes = async () => {
            const bytes = new Uint8Array(file.size);
            for (let offset = 0; offset < bytes.length;) {
              const chunk = atob(await call('files.received', { offset }));
              if (!chunk.length) throw new Error(UI.downloadUnreadable);
              for (let i = 0; i < chunk.length; i++) bytes[offset++] = chunk.charCodeAt(i);
            }
            return bytes;
          };
          return Object.freeze(file);
        }
        // {name, text?/base64?, mime?} → true / false（用户取消）
        save(options) { return call('files.save', options || {}); }
      }
      class Login extends Service {
        constructor(c) { super(c, 'login'); }
        open(options) { return call('login.open', options || {}); }
        // 退出登录：清掉这些域在系统 CookieStore 里的 Cookie
        clear(options) { return call('login.clear', options || {}); }
      }
      class Background extends Service {
        constructor(c) { super(c, 'background'); }
        keepAlive(options) { return call('background.keepAlive', options || {}); }
      }
      class Voice extends Service {
        constructor(c) { super(c, 'voice'); }
        // 有可用识别服务且用户给了录音权限 → true；网页据此显示麦克风
        available() { return call('voice.available', {}); }
        // 开始一轮：true = 已开始，结果走 antiSIT.on('voice.result')
        start() { return call('voice.start', {}); }
        stop() { return call('voice.stop', {}); }
        cancel() { return call('voice.cancel', {}); }
      }
      class Permissions extends Service {
        constructor(c) { super(c, 'permissions'); }
        request(options) { return call('permissions.request', options || {}); }
        status(options) { return call('permissions.status', options || {}); }
      }
      class App extends Service {
        constructor(c) {
          super(c, 'app');
          this.version = META.appVersion;
          this.id = META.id;
          this.name = META.name;
          this.permissions = META.permissions || [];
        }
        close() { return call('close'); }
        /** 交给系统打开链接 / Deep Link（外部应用）。 */
        openExternal(url) {
          return call('app.openExternal', { url: String(url) });
        }
        /** 打开微信小程序：{scheme} 或 {appid, path, query?, envVersion?}；可带 urlLink 兜底。 */
        openMiniProgram(options) {
          return call('app.openMiniProgram', options || {});
        }
      }
      class Scan extends Service {
        constructor(c) { super(c, 'scan'); }
        /** 打开原生扫码页；取消返回 null，成功返回 {text}。 */
        open() { return call('scan.open', {}); }
      }
      class Camera extends Service {
        constructor(c) { super(c, 'camera'); }
        /** 拉起系统相机拍一张：{base64, mime, width, height, size}；用户取消返回 null。 */
        capture(options) { return call('camera.capture', options || {}); }
        /**
         * 原生实时取景 + 取景框：多一个 frame（框在照片里的归一化矩形）。
         * 传 `stream: true` 或 `{maxSide?, intervalMs?}` 时，取景期间通过
         * `antiSIT.on('camera.frame', fn)` 推送摆正后的灰度 JPEG 预览帧
         * `{width, height, mime, base64, seq}`；不传则只返回拍好的照片。
         */
        scan(options) { return call('camera.scan', options || {}); }
        /** 把拓展检测到的归一化四边形 TL,TR,BR,BL 实时画到取景页（`quad: null` 清空）。 */
        setGuide(options) { return call('camera.setGuide', options || {}); }
        /** 这台设备有没有可用的相机入口（没有就隐藏拍照按钮）。 */
        available() { return call('camera.available', {}); }
      }
      class Timetable extends Service {
        constructor(c) { super(c, 'timetable'); }
        /** 只读课表快照：课程 / 日程 / 作息 / 当前周。 */
        get(options) { return call('timetable.get', options || {}); }
      }
      class Ecard extends Service {
        constructor(c) { super(c, 'ecard'); }
        bills(options) { return call('ecard.bills', options || {}); }
      }
      class Campus extends Service {
        constructor(c) { super(c, 'campus'); }
        list() { return call('campus.list', {}); }
        call(name, args = {}) { return call('campus.call', { name, arguments: args }); }
      }
      class Couple extends Service {
        constructor(c) { super(c, 'couple'); }
        status() { return call('couple.status', {}); }
        invite() { return call('couple.invite', {}); }
        join(code) { return call('couple.join', { code: String(code) }); }
        sync(data) { return call('couple.sync', data ? { data: data } : {}); }
        leave() { return call('couple.leave', {}); }
      }
      class Workshop extends Service {
        constructor(c) { super(c, 'workshop'); }
        list() { return call('workshop.list'); }
        create(name) { return call('workshop.create', { name: name }); }
        deleteDraft(draftId) { return call('workshop.deleteDraft', { draftId: draftId }); }
        files(draftId) { return call('workshop.files', { draftId: draftId }); }
        read(draftId, path) { return call('workshop.read', { draftId: draftId, path: path }); }
        write(draftId, path, content, expectedVersion) {
          return call('workshop.write', {
            draftId: draftId, path: path, content: content,
            expectedVersion: expectedVersion
          });
        }
        remove(draftId, path, expectedVersion) {
          return call('workshop.delete', {
            draftId: draftId, path: path, expectedVersion: expectedVersion
          });
        }
        validate(draftId) { return call('workshop.validate', { draftId: draftId }); }
        renameDraft(draftId, name) {
          return call('workshop.renameDraft', { draftId: draftId, name: name });
        }
        install(draftId) { return call('workshop.install', { draftId: draftId }); }
        preview(draftId) { return call('workshop.preview', { draftId: draftId }); }
        publish(draftId) { return call('workshop.publish', { draftId: draftId }); }
        listConversations(draftId) {
          return call('workshop.session.list', { draftId: draftId });
        }
        createConversation(draftId, title) {
          return call('workshop.session.create', { draftId: draftId, title: title });
        }
        renameConversation(draftId, conversationId, title) {
          return call('workshop.session.rename', {
            draftId: draftId, conversationId: conversationId, title: title
          });
        }
        deleteConversation(draftId, conversationId) {
          return call('workshop.session.delete', {
            draftId: draftId, conversationId: conversationId
          });
        }
        loadSession(draftId, conversationId) {
          return call('workshop.session.get', {
            draftId: draftId, conversationId: conversationId
          });
        }
        saveSession(draftId, conversationId, data) {
          return call('workshop.session.set', {
            draftId: draftId, conversationId: conversationId, data: data
          });
        }
        listSkills() { return call('workshop.skills.list'); }
        readSkill(id) { return call('workshop.skills.read', { id: id }); }
        installSkill(name, description, content) {
          return call('workshop.skills.install', {
            name: name, description: description, content: content
          });
        }
        deleteSkill(id, userInitiated) {
          return call('workshop.skills.delete', { id: id, userInitiated: !!userInitiated });
        }
        setFullAccess(enabled) {
          return call('workshop.setFullAccess', { enabled: enabled });
        }
        // MCP 服务器：入口只由用户填 / 删 / 连，拓展页拿到的只有工具与结果
        listMcp() { return call('mcp.list'); }
        addMcp(options) { return call('mcp.add', options || {}); }
        removeMcp(id) { return call('mcp.remove', { id: id }); }
        mcpTools() { return call('mcp.tools'); }
        mcpCall(serverId, tool, args) {
          return call('mcp.call', { serverId: serverId, tool: tool, arguments: args || {} });
        }
      }
      await ctx.plugin(Ui);
      await ctx.plugin(Storage);
      await ctx.plugin(Card);
      await ctx.plugin(Ai);
      await ctx.plugin(Notify);
      await ctx.plugin(Secrets);
      await ctx.plugin(Net);
      await ctx.plugin(Clipboard);
      await ctx.plugin(Files);
      await ctx.plugin(Login);
      await ctx.plugin(Background);
      await ctx.plugin(Voice);
      await ctx.plugin(Permissions);
      await ctx.plugin(App);
      await ctx.plugin(Scan);
      await ctx.plugin(Camera);
      await ctx.plugin(Timetable);
      await ctx.plugin(Ecard);
      await ctx.plugin(Campus);
      await ctx.plugin(Couple);
      await ctx.plugin(Workshop);

      var css = decodeB64(CSS_B64);
      if (css) {
        var style = document.createElement('style');
        style.textContent = css;
        document.head.appendChild(style);
      }
      // 颜色合成：深色玻璃主题的 card 是半透明白（8%），弹层 / 卡片要铺
      // 「合成到背景之后」的实底，否则会白成一片（深色模式适配的关键）。
      function parseColor(v) {
        if (!v) return null;
        // 不用正则：Dart 字符串里的美元符号会当插值，反斜杠转义也容易踩坑
        if (v.indexOf('rgb(') === 0 || v.indexOf('rgba(') === 0) {
          var inner = v.slice(v.indexOf('(') + 1, v.indexOf(')'));
          var p = inner.split(',').map(function (x) { return parseFloat(x); });
          return { r: p[0], g: p[1], b: p[2], a: p.length > 3 ? p[3] : 1 };
        }
        if (v.charAt(0) === '#' && v.length >= 7) {
          var n = parseInt(v.slice(1, 7), 16);
          if (!isNaN(n)) {
            return { r: (n >> 16) & 255, g: (n >> 8) & 255, b: n & 255, a: 1 };
          }
        }
        return null;
      }
      function over(fg, bg) {
        var f = parseColor(fg);
        if (!f) return fg;
        var b = parseColor(bg) || { r: 255, g: 255, b: 255, a: 1 };
        var a = f.a + b.a * (1 - f.a);
        if (a <= 0) return 'transparent';
        var r = Math.round((f.r * f.a + b.r * b.a * (1 - f.a)) / a);
        var g = Math.round((f.g * f.a + b.g * b.a * (1 - f.a)) / a);
        var bl = Math.round((f.b * f.a + b.b * b.a * (1 - f.a)) / a);
        return 'rgb(' + r + ',' + g + ',' + bl + ')';
      }
      // Flutter 的 GlassWell：center 是 -1..1 的对齐坐标，radius 是「短边」的倍数；
      // CSS 用 vmin 对应短边，stops 0 → 62% 与 GlassBackground 一致。
      function wellsCss(wells) {
        if (!wells || !wells.length) return '';
        var out = [];
        for (var i = 0; i < wells.length; i++) {
          var w = wells[i];
          var x = Math.round((Number(w.x) + 1) * 50);
          var y = Math.round((Number(w.y) + 1) * 50);
          var r = Math.round(Number(w.radius) * 100);
          out.push('radial-gradient(circle ' + r + 'vmin at ' + x + '% ' + y +
            '%, ' + w.color + ', transparent 62%)');
        }
        return out.join(', ');
      }
      function px(v) {
        return typeof v === 'number' ? v + 'px' : '';
      }
      // 完整色板 → CSS 变量；夜间模式同时切 .dark / color-scheme / 场景光斑。
      function applyTheme(next) {
        if (!next) return;
        window.__antisitTheme = next;
        var doc = document.documentElement;
        function set(name, value) {
          if (value) doc.style.setProperty(name, value);
        }
        set('--antisit-bg', next.bg);
        set('--antisit-card', next.card);
        if (next.card) set('--antisit-card-solid', over(next.card, next.bg));
        set('--antisit-card-elevated', next.cardElevated);
        set('--antisit-nav-pill', next.navPill);
        set('--antisit-menu-bg', next.menuBg);
        set('--antisit-border', next.border);
        set('--antisit-border-strong', next.borderStrong);
        set('--antisit-input-fill', next.inputFill);
        set('--antisit-stripe', next.stripe);
        set('--antisit-thumb', next.thumb);
        set('--antisit-overlay', next.overlay);
        set('--antisit-shadow', next.shadow);
        set('--antisit-fg', next.textPrimary);
        set('--antisit-text-secondary', next.textSecondary);
        set('--antisit-text-muted', next.textMuted);
        set('--antisit-accent', next.accent);
        set('--antisit-accent-soft', next.accentSoft);
        set('--antisit-accent-strong', next.accentStrong);
        set('--antisit-gold', next.gold);
        set('--antisit-gold-soft', next.goldSoft);
        set('--antisit-warning', next.warning || next.gold);
        set('--antisit-warning-soft', next.warningSoft || next.goldSoft);
        set('--antisit-success', next.success);
        set('--antisit-success-soft', next.successSoft);
        set('--antisit-danger', next.danger);
        set('--antisit-danger-soft', next.dangerSoft);
        set('--antisit-on-accent', next.onAccent);
        set('--antisit-radius-card', px(next.radiusCard));
        set('--antisit-radius-control', px(next.radiusControl));
        set('--antisit-radius-button', px(next.radiusButton));
        set('--antisit-radius-dialog', px(next.radiusDialog));
        set('--antisit-radius-sheet', px(next.radiusSheet));
        set('--antisit-radius-pill', px(next.radiusPill));
        set('--antisit-theme-id', next.themeId);
        var wells = wellsCss(next.wells);
        set('--antisit-wells', wells || 'none');
        doc.classList.toggle('dark', !!next.isDark);
        doc.style.colorScheme = next.isDark ? 'dark' : 'light';
        document.body.style.backgroundColor = next.bg || '';
        document.body.style.backgroundImage = wells || 'none';
        document.body.style.backgroundAttachment = 'fixed';
        document.body.style.color = next.textPrimary || '';
      }

      installDownloadHook();

      var blob = new Blob([decodeB64(MAIN_B64)], { type: 'text/javascript' });
      var url = URL.createObjectURL(blob);
      try {
        var mod = await import(url);
        var plugin = mod.default || mod.plugin || mod;
        if (typeof plugin !== 'function' && !(plugin && typeof plugin.apply === 'function')) {
          throw new Error(UI.pluginShape);
        }
        await ctx.plugin(plugin);
      } finally {
        URL.revokeObjectURL(url);
      }
      if (boot) boot.remove();
      window.__antisitReady = true;
      if (META.headless) {
        try { call('autoRefresh.ready', { ok: true }).catch(function () {}); } catch (_) {}
      }
      window.dispatchEvent(new CustomEvent('antisit-ready'));
    } catch (e) {
      fail(e);
    }
  })();

  window.addEventListener('pagehide', function () {
    try { window.__antisitCtx && window.__antisitCtx.fiber && window.__antisitCtx.fiber.dispose(); } catch (_) {}
  });
})();
''';
}
