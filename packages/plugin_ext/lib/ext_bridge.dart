import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:campus_core/campus_core.dart';

import 'cordis_bundle.dart';
import 'ext_app_launch.dart';
import 'ext_bridge_ai.dart';
import 'ext_bridge_args.dart';
import 'ext_bridge_consent.dart';
import 'ext_bridge_notifications.dart';
import 'ext_bridge_theme.dart';
import 'ext_bridge_workshop.dart';
import 'ext_camera.dart';
import 'ext_couple.dart';
import 'ext_files.dart';
import 'ext_icon.dart';
import 'ext_net.dart';
import 'ext_permissions.dart';
import 'ext_qr.dart';
import 'ext_secrets.dart';
import 'ext_voice.dart';
import 'extension_item.dart';
import 'extension_store.dart';
import 'workshop/workshop_store.dart';
import 'ext_text.dart';

/// 拓展网页能用的接口（方法表见 `docs/extensions.md`，网页侧统一 `antiSIT.call(...)`）。
///
/// 每个拓展一个实例：绑定自己的 [extId]（数据互相隔离）与打开网页那个 [context]。
/// 校园查询按数据类型授权，只返回选定字段。学号、校园凭据和支付码不开放。
class ExtBridge extends WebBridge {
  ExtBridge({
    required this.extId,
    required this.context,
    this.item,
    this.headless = false,
    this.received,
    ExtensionStore? store,
    WorkshopStore? workshop,
  }) : store = store ?? ExtensionStore.I,
       workshop = workshop ?? WorkshopStore();

  /// 官方「拓展工坊」的固定 id（市场包）：`workshop.*` 只给它用。
  static const String workshopExtId = 'anticraft.workshop';

  final ({String handler, ShareAttachment file})? received;
  final String extId;
  final BuildContext context;

  /// 这条拓展（权限门按它判断）。传 null / 非市场来源 = 全量放行。
  final ExtensionItem? item;
  final ExtensionStore store;

  /// 无页面后台刷新：不弹任何界面、不弹运行时授权框、不启动前台保活。
  final bool headless;

  /// 隐藏页启动脚本在 apply() 完成后调 `autoRefresh.ready`。
  final Completer<void> _ready = Completer<void>();
  Future<void> get ready => _ready.future;

  /// headless 下不允许的界面 / 外部副作用接口（由拓展在正常页面里才能调）。
  static const Set<String> _headlessBlocked = {
    'scan.open',
    'camera.capture',
    'camera.scan',
    'camera.available',
    'app.openExternal',
    'app.openMiniProgram',
    'login.open',
    'login.clear',
    'clipboard.read',
    'clipboard.write',
    'files.received',
    'files.pick',
    'files.save',
    'voice.start',
    'voice.stop',
    'voice.cancel',
    'voice.available',
    'ai.chat',
    'ai.chatTools',
    'ai.chatToolsStream',
    'ai.models',
    'ai.current',
    'ai.setModel',
    'couple.status',
    'couple.invite',
    'couple.join',
    'couple.sync',
    'couple.leave',
  };

  /// 工坊草稿工作区（只有 [workshopExtId] 能碰）。
  final WorkshopStore workshop;

  /// 官方的那个工坊（内置或官方目录装的）；第三方源 / 扫码顶着同一个 id 也不算。
  bool get _isWorkshop =>
      extId == workshopExtId && item?.id == extId && item?.official == true;

  /// 内核 → 网页的下行通道（流式 AI 增量、主题切换用）；页面关掉后为 null。
  WebBridgeEventSink? _events;

  /// 最近一次推给网页的主题 JSON：色板对象变了但实际值没变时不再发。
  String _lastThemeJson = '';
  bool _themeEmitScheduled = false;

  /// 网页页面栈深度变化时通知内核（系统返回键先回退栈内页面）。
  void Function(bool canGoBack)? _backGuard;

  late final ExtNotificationChannel _notify = ExtNotificationChannel(
    context: context,
    extId: extId,
    item: item,
    headless: headless,
  );
  late final ExtPermissionChannel _permissions = ExtPermissionChannel(
    context: context,
    extId: extId,
    item: item,
    headless: headless,
  );
  late final ExtAiChannel _ai = ExtAiChannel(events: () => _events);
  late final ExtVoiceChannel _voice = ExtVoiceChannel(events: () => _events);
  late final WorkshopChannel _workshop = WorkshopChannel(
    store: store,
    workshop: workshop,
    context: context,
  );
  late final ExtCoupleChannel _couple = ExtCoupleChannel(extId: extId);

  @override
  void attachEventSink(WebBridgeEventSink? sink) {
    _events = sink;
    SemColors.palette.removeListener(_onPaletteChanged);
    if (sink == null) {
      // 页面关掉：把 MCP 的 HTTP 连接也关掉，别让 socket 挂在那儿
      _workshop.closeClients();
      // 情侣课表的局域网服务 / UDP 发现口也一起收掉
      _couple.dispose();
      return;
    }
    // 页面启动时自己会取一次 theme；这里只记下基准，避免立刻重复推一遍
    _lastThemeJson = jsonEncode(extensionThemeJson());
    SemColors.palette.addListener(_onPaletteChanged);
  }

  /// 主题 / 夜间模式切换：把完整色板推给网页（AntiUI 的 CSS 变量跟着刷新）。
  /// 合并到微任务里，拖动外观滑块时不会一帧推好几次。
  void _onPaletteChanged() {
    if (_events == null || _themeEmitScheduled) return;
    _themeEmitScheduled = true;
    scheduleMicrotask(() {
      _themeEmitScheduled = false;
      final sink = _events;
      if (sink == null) return;
      final theme = extensionThemeJson();
      final json = jsonEncode(theme);
      if (json == _lastThemeJson) return;
      _lastThemeJson = json;
      sink.emit('theme.change', theme);
    });
  }

  @override
  void attachBackGuard(void Function(bool canGoBack)? guard) {
    _backGuard = guard;
  }

  @override
  Future<Object?> call(String method, Object? args) async {
    _checkPermission(method);
    if (method == 'autoRefresh.ready') {
      if (!_ready.isCompleted) _ready.complete();
      return true;
    }
    if (headless && _headlessBlocked.contains(method)) {
      throw ArgumentError('headless 模式不能调用 $method');
    }
    if (method.startsWith('workshop.') || method.startsWith('mcp.')) {
      if (headless) throw ArgumentError('headless 模式不能调用 $method');
      if (!_isWorkshop) {
        throw ArgumentError(etx('ext.bridge.workshopOnly'));
      }
      // 预览要用本桥接再开一个页面，留在桥内（避免反向依赖）。
      if (method == 'workshop.preview') return _workshopPreview(args);
      return _workshop.call(method, args);
    }
    switch (method) {
      case 'theme':
        return extensionThemeJson();
      case 'toast':
        if (headless) return true;
        _toast(args);
        return true;
      case 'close':
        if (headless) return true;
        if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
        return true;
      case 'card.setName':
        return _setCard(args, field: 'name');
      case 'card.setDesc':
        return _setCard(args, field: 'desc');
      case 'card.setIcon':
        return _setCard(args, field: 'icon');
      case 'ui.backDepth':
        if (headless) return true;
        return _backDepth(args);
      // 拓展页里画二维码（配对码 / 分享链接）：只返回内联 SVG，不联网
      case 'ui.qr':
        return ExtQr.render(args);
      // 跳到外部应用 / 微信小程序：系统解析 URI，拓展拿不到包名与组件
      case 'app.openExternal':
        return ExtAppLaunch.openExternal(args);
      case 'app.openMiniProgram':
        return ExtAppLaunch.openMiniProgram(args);
      // 调起原生相机扫码页，把二维码原文交给拓展（情侣课表配对等）
      case 'scan.open':
        return _openScan();
      // 调起系统相机拍一张，压缩后的 JPEG 交给拓展（扫描件：自动裁边 + 导出 PDF）
      // 摄像头插件在「插件管理」里停用后，所有 ctx.camera.* 都不可用（和扫一扫共用同一开关）。
      case 'camera.capture':
        _ensureCameraEnabled();
        return ExtCameraService.I.capture(args);
      // 原生实时取景 + 取景框：拍完把框在照片里的归一化矩形一起带回（扫描件用）；
      // stream 开启时把预览帧经 camera.frame 事件推给拓展，拓展再 setGuide 回来。
      case 'camera.scan':
        _ensureCameraEnabled();
        return ExtCameraService.I.scan(
          args,
          onFrame: (frame) => _events?.emit('camera.frame', frame),
        );
      // 拓展检测到的纸边四边形实时画回取景页（null 清空）
      case 'camera.setGuide':
        if (!_cameraEnabled()) return false;
        return ExtCameraService.I.setGuide(args);
      // 有没有可用的相机入口：拓展据此决定要不要显示「拍照」
      case 'camera.available':
        if (!_cameraEnabled()) return false;
        return ExtCameraService.I.available();
      case 'timetable.get':
        return _campusCall(CampusQuery.timetable.tool, args);
      case 'ecard.bills':
        return _campusCall(CampusQuery.bills.tool, args);
      case 'campus.list':
        return [for (final q in _campus.queries) q.describe()];
      case 'campus.call':
        if (args is! Map ||
            args['name'] is! String ||
            args.keys.any((k) => k != 'name' && k != 'arguments')) {
          throw const CampusReadError('invalid_arguments');
        }
        return _campusCall(args['name'] as String, args['arguments']);
      // 情侣课表配对：同一 Wi-Fi / 热点下设备直连，只传课表快照
      case 'couple.status':
      case 'couple.invite':
      case 'couple.join':
      case 'couple.sync':
      case 'couple.leave':
        return _couple.call(method, args);
      case 'notify.show':
        return _notify.show(args);
      case 'notify.schedule':
        return _notify.schedule(args);
      case 'notify.cancel':
        return _notify.cancel(args);
      case 'notify.cancelAll':
        return _notify.cancelAll();
      // 运行时授权：拓展可以显式申请 / 查询（弹窗通知、剪贴板、后台、某域名）
      case 'permissions.request':
        return _permissions.request(args);
      case 'permissions.status':
        return _permissions.status(args);
      case 'storage.get':
        return store.dataGet(extId, extArgKey(args));
      case 'storage.set':
        if (args is! Map) throw ArgumentError(etx('ext.bridge.storageSetArgs'));
        await store.dataSet(extId, extArgKey(args), args['value']);
        return true;
      case 'storage.remove':
        await store.dataRemove(extId, extArgKey(args));
        return true;
      // 加密凭据（Keystore）：Cookie / Token 这类值不要放明文的 storage
      case 'secrets.get':
        return ExtSecrets.get(extId, extSecretKey(args));
      case 'secrets.set':
        if (args is! Map) throw ArgumentError(etx('ext.bridge.secretsSetArgs'));
        await ExtSecrets.set(
          extId,
          extSecretKey(args),
          '${args['value'] ?? ''}',
        );
        return true;
      case 'secrets.remove':
        await ExtSecrets.remove(extId, extSecretKey(args));
        return true;
      // 原生 HTTPS 代理：不受 CORS 限制，可带 Cookie / Authorization 头
      case 'net.request':
        if (args is! Map) throw ArgumentError(etx('ext.bridge.netRequestArgs'));
        return ExtNetService.I.request(
          Map<String, Object?>.from(args),
          onHost: (host) =>
              _ensureConsent('net.host:$host', allowPrompt: !headless),
        );
      // 校内明文 http：教学站点多是 http://10.x / 210.x，默认通道一律拒
      case 'net.campus':
        if (args is! Map) throw ArgumentError(etx('ext.bridge.netCampusArgs'));
        final campusArgs = Map<String, Object?>.from(args);
        // 代理只能由 App 按自己管理的校园隧道注入；拓展自带代理会绕过宿主出口策略
        if ('${campusArgs.remove('proxy') ?? ''}'.trim().isNotEmpty) {
          throw ArgumentError(etx('ext.bridge.netCampusProxyForbidden'));
        }
        final proxy = await campusProxyUrl();
        return ExtNetService.I.campusRequest(
          campusArgs,
          proxyUrl: proxy,
          onHost: (host) =>
              _ensureConsent('net.host:$host', allowPrompt: !headless),
        );
      // 剪贴板：读要逐次授权，写只要求静态 clipboard 权限
      case 'clipboard.read':
        await _ensureConsent('clipboard.read');
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        return data?.text ?? '';
      case 'clipboard.write':
        final text = args is Map ? '${args['text'] ?? ''}' : '';
        await Clipboard.setData(ClipboardData(text: text));
        return true;
      // 文件：只通过系统选择器拿 / 存用户明确选中的文件，不暴露任意路径
      case 'files.received':
        final input = received;
        if (input == null || item?.isCordis != true) return null;
        final file = input.file;
        // 分块跨 WebView 传输，避免大附件产生多份完整的 Base64 副本。
        final offset = args is Map ? args['offset'] : null;
        if (offset == null) {
          return {
            'handler': input.handler,
            'name': file.displayName,
            'mime': file.mime,
            'size': file.size,
          };
        }
        if (offset is! int || offset < 0 || offset >= file.size) {
          throw ArgumentError('offset');
        }
        final reader = await File(file.path).open();
        try {
          await reader.setPosition(offset);
          final bytes = await reader.read(192 * 1024);
          if (bytes.isEmpty) throw StateError('文件读取失败');
          return base64Encode(bytes);
        } finally {
          await reader.close();
        }
      case 'files.pick':
        return ExtFilesService.I.pick(args);
      case 'files.save':
        return ExtFilesService.I.save(args);
      // 通用登录页：用户可见地登录，只返回声明域名的 Cookie
      case 'login.open':
        return loginOpen(
          context: context,
          extId: extId,
          item: item,
          args: args,
        );
      // 退出登录：清掉 WebView CookieStore 里这些域的 Cookie
      case 'login.clear':
        return loginClear(
          context: context,
          extId: extId,
          item: item,
          args: args,
        );
      // 后台保活：前台服务 + 常驻通知（插件页自己的定时器继续跑）
      case 'background.keepAlive':
        if (headless) return true;
        return backgroundKeepAlive(
          context: context,
          extId: extId,
          item: item,
          args: args,
        );
      case 'ai.chat':
        return _ai.chat(args);
      case 'ai.chatTools':
        return _ai.chatTools(args);
      case 'ai.chatToolsStream':
        return _ai.chatToolsStream(args);
      case 'ai.models':
        return _ai.models(args);
      case 'voice.start':
        return _voice.start(args);
      case 'voice.stop':
        return _voice.stop(args);
      case 'voice.cancel':
        return _voice.cancel(args);
      case 'voice.available':
        return _voice.available(args);
      case 'ai.current':
        return _ai.current(args);
      case 'ai.setModel':
        // 换模型是改用户全局配置的副作用操作：只允许官方「拓展工坊」调。
        if (!_isWorkshop) {
          throw ArgumentError(etx('ext.bridge.aiSetModelOnly'));
        }
        return _ai.setModel(args);
      default:
        throw ArgumentError(etx('ext.bridge.unknownMethod', [method]));
    }
  }

  // 新增的校园权限连本地书签也必须显式声明。保留原课表接口的权限规则。
  CampusReadApi get _campus => CampusReadApi(
    PluginRegistry.I,
    allowed: CampusScope.values.where((scope) {
      final declared = item?.permissions.contains(scope.permission) == true;
      if (scope == CampusScope.timetable) {
        return item?.gated != true || declared;
      }
      return !headless && declared;
    }).toSet(),
  );

  Future<Object?> _campusCall(String name, Object? args) => _campus.call(
    name,
    args,
    authorize: (scope) async {
      if (scope == CampusScope.timetable) return;
      if (!context.mounted) throw const CampusReadError('unavailable');
      await _ensureConsent('campus.${scope.permission}');
      if (!context.mounted) throw const CampusReadError('unavailable');
    },
  );

  /// 权限门：**别人写的包**按清单里声明的权限放行，没声明就报错回网页。
  ///
  /// 生效来源：市场装的（[ExtensionItem.fromMarket]）、扫码安装 / 导入压缩包这类
  /// 「别人给的包」（[ExtensionItem.permissionsEnforced]）。只有用户自己手动填网址
  /// 加的远程书签仍全量放行（内容是他自己选的，且没有可读的清单可声明）。
  /// 早先这里只看 `fromMarket`，于是扫码装的拓展权限门完全失效——安装弹窗列的
  /// 权限一条都没执行，比不列更误导。
  void _checkPermission(String method) {
    final it = item;
    if (it == null || !it.gated) return;
    final need = kMethodPermissions[method];
    if (need == null) return;
    if (!it.permissions.contains(need)) {
      throw ArgumentError(
        etx('ext.bridge.noPermission', [kPermissionLabels[need] ?? need, need]),
      );
    }
  }

  Future<void> _ensureConsent(String capability, {bool allowPrompt = true}) =>
      ensureExtConsent(
        context: context,
        extId: extId,
        item: item,
        capability: capability,
        allowPrompt: allowPrompt,
      );

  /// 摄像头插件是否启用：能力注册表按插件 id 判断，停用（或被 EXCLUDE_CAMERA 编译掉）都返回 null。
  bool _cameraEnabled() =>
      PluginRegistry.I.capability<CameraCapability>(PluginIds.camera) != null;

  void _ensureCameraEnabled() {
    if (!_cameraEnabled()) {
      throw ArgumentError(etx('ext.bridge.cameraDisabled'));
    }
  }

  /// 打开原生扫一扫页（相机 / 相册识码），识到第一枚就关页把原文带回。
  /// 扫码插件没装或被停用时按「不可用」报错，不让页面停在无反馈的等待里。
  Future<Object?> _openScan() async {
    final scan = PluginRegistry.I.capability<ScanCapability>(PluginIds.scan);
    if (scan == null) throw ArgumentError(etx('ext.bridge.scanUnavailable'));
    final outcome = await scan.open(context, mode: ScanMode.capture);
    if (outcome is ScanTextOutcome) return {'text': outcome.raw};
    return null;
  }

  /// 页面栈深度同步：网页执行 `ctx.ui.push` / `pop` 后告诉我们还剩几层。
  Object? _backDepth(Object? args) {
    final raw = args is Map ? args['depth'] : null;
    final depth = raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0;
    _backGuard?.call(depth > 0);
    return true;
  }

  /// 改自己卡片上的一个字段（名称 / 简介 / 图标），改完落盘，回到列表即可见。
  /// 校验不过直接报错，不静默截断。
  Future<Object?> _setCard(Object? args, {required String field}) async {
    if (args is! Map) {
      throw ArgumentError(etx('ext.bridge.cardSetArgs', [field]));
    }
    final text = '${args['text'] ?? ''}'.trim();
    if (field == 'name') {
      if (text.isEmpty) throw ArgumentError(etx('ext.bridge.emptyName'));
      if (text.length > ExtensionItem.nameMaxLength) {
        throw ArgumentError(
          etx('ext.bridge.nameMax', [ExtensionItem.nameMaxLength]),
        );
      }
    } else if (field == 'icon') {
      // 图片网址 / 镂空图标不受「几个字」的限制，这里只给个长度上限
      final isLine = text.startsWith('line:');
      if (isLine && !ExtIcon.lineIcons.containsKey(text.substring(5))) {
        throw ArgumentError(
          etx('ext.bridge.unknownIcon', [
            text.substring(5),
            ExtIcon.lineIcons.keys.join(' / '),
          ]),
        );
      }
      if (text.length >
          (isHttpUrl(text) || isLine ? 300 : ExtensionItem.iconTextMaxLength)) {
        throw ArgumentError(
          isHttpUrl(text) || isLine
              ? etx('ext.bridge.iconValueTooLong')
              : etx('ext.bridge.iconMax', [ExtensionItem.iconTextMaxLength]),
        );
      }
    } else if (text.length > ExtensionItem.descMaxLength) {
      throw ArgumentError(
        etx('ext.bridge.descMax', [ExtensionItem.descMaxLength]),
      );
    }
    final ok = await store.setCard(
      extId,
      name: field == 'name' ? text : null,
      desc: field == 'desc' ? text : null,
      icon: field == 'icon' ? text : null,
    );
    if (!ok) throw ArgumentError(etx('ext.bridge.notInList'));
    return true;
  }

  /// 预览草稿：用本桥接给草稿开一个临时页面。
  Future<Object?> _workshopPreview(Object? args) async {
    final a = args is Map
        ? Map<String, Object?>.from(args)
        : <String, Object?>{};
    final draft = await workshop.load(extArgString(a, 'draftId'));
    if (draft == null) throw ArgumentError(etx('ext.bridge.missingManifest'));
    final kernel = PluginRegistry.I.capability<WebViewCapability>(
      PluginIds.webview,
    );
    if (kernel == null || !kernel.available) {
      throw ArgumentError(etx('ext.bridge.noWebview'));
    }
    final item = workshop.itemOf(draft);
    final page = await CordisBundleLoader.load(
      item,
      appVersion: await ExtensionItem.appVersionLoader(),
    );
    if (context.mounted) {
      unawaited(
        kernel.openPage(
          context,
          html: page.html,
          title: etx('ext.bridge.previewTitle', [draft.manifest.name]),
          bridge: ExtBridge(extId: draft.id, context: context, item: item),
        ),
      );
    }
    return {'ok': true};
  }

  void _toast(Object? args) {
    if (!context.mounted) return;
    final text = args is Map ? '${args['text'] ?? ''}' : '$args';
    if (text.trim().isEmpty) return;
    // 先收掉上一条：连点几下不会把一串提示排队堆在底部，盖住网页自己的输入区
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: const TextStyle(fontSize: 13)),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}
