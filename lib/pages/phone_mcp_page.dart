import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../host_text.dart';
import '../mcp_permissions.dart';
import '../phone_mcp.dart';
import '../phone_mcp_background.dart';
import '../phone_mcp_install_prompt.dart';
import 'mcp_permissions_page.dart';

class PhoneMcpPage extends StatefulWidget {
  const PhoneMcpPage({
    super.key,
    this.port = PhoneMcp.defaultPort,
    this.backgroundSupported,
  });

  /// 测试使用 0 让系统分配空闲端口。
  final int port;

  /// 测试注入；生产环境为 null，按 Android 平台判断。
  final bool? backgroundSupported;

  @override
  State<PhoneMcpPage> createState() => _PhoneMcpPageState();
}

class _PhoneMcpPageState extends State<PhoneMcpPage> {
  static const _ttlOptions = <(Duration, String)>[
    (Duration(minutes: 15), 'phoneMcp.ttl15m'),
    (Duration(minutes: 30), 'phoneMcp.ttl30m'),
    (Duration(minutes: 60), 'phoneMcp.ttl1h'),
    (Duration(minutes: 120), 'phoneMcp.ttl2h'),
    (Duration(minutes: 180), 'phoneMcp.ttl3h'),
  ];

  late final AppLifecycleListener _lifecycle;
  late final bool _canBackground;
  McpPermissions _permissions = McpPermissions.defaults();
  PhoneMcp? _service;
  DialogRoute<bool>? _pendingWrite;

  Set<CampusWrite> get _availableWrites =>
      McpPermissions.availableWrites(PluginRegistry.I).keys.toSet();

  Future<bool> _confirmWrite(CampusWrite action, String summary) async {
    if (!mounted ||
        _service?.active != true ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final label = ht('mcpPermissions.${action.name}');
    final route = DialogRoute<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(ht('mcpPermissions.confirm', [label])),
        scrollable: true,
        content: Text(summary),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ht('common.cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (WidgetsBinding.instance.lifecycleState ==
                      AppLifecycleState.resumed &&
                  ModalRoute.of(ctx)?.isCurrent == true) {
                Navigator.pop(ctx, true);
              }
            },
            child: Text(label),
          ),
        ],
      ),
    );
    _pendingWrite = route;
    final timer = Timer(const Duration(seconds: 60), () {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
    try {
      return await Navigator.of(context).push(route) == true;
    } finally {
      timer.cancel();
      if (identical(_pendingWrite, route)) _pendingWrite = null;
    }
  }

  Timer? _expiry;
  DateTime? _until;
  bool _show = false;
  bool _failed = false;
  bool _notificationDenied = false;
  bool _background = false;
  Duration _selectedTtl = const Duration(minutes: 60);
  bool _requestingNotification = false;
  bool _starting = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _canBackground = widget.backgroundSupported ?? PhoneMcpBackground.supported;
    if (_canBackground) PhoneMcpBackground.attach(_onNativeStop);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed) return;
        // 只有已经启动的后台会话允许继续；申请通知权限时系统弹窗会让页面短暂
        // inactive，不能把这次启动取消掉。普通模式或真正切到后台时一律停止。
        if (_canBackground &&
            _background &&
            (_service != null || _requestingNotification)) {
          return;
        }
        _stop();
      },
    );
    AppState.I.addListener(_onSession);
    PluginRegistry.I.addListener(_stop);
  }

  Set<CampusScope> _availableScopes() => CampusReadApi(
    PluginRegistry.I,
    allowed: CampusScope.values.toSet(),
  ).queries.map((q) => q.scope).toSet();

  void _onSession() {
    if (_service?.active == false) _stop();
  }

  /// 用户在常驻通知里点了停止：原生服务已开始退出，这里关闭 Dart 服务并清空授权。
  void _onNativeStop() {
    if (!mounted) return;
    if (_service == null && !_starting) return;
    _stop();
  }

  Future<void> _openPermissions(Set<CampusScope> available) async {
    final next = await Navigator.of(context).push<McpPermissions>(
      MaterialPageRoute(
        builder: (_) => McpPermissionsPage(
          available: available,
          initial: _permissions,
          availableWrites: _availableWrites,
          locked: _service != null || _starting,
        ),
      ),
    );
    if (!mounted || next == null) return;
    setState(() => _permissions = next);
  }

  Future<void> _copyInstallPrompt() async {
    var version = '';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      // 本地开发环境可能没有包版本，提示从本地导入。
    }
    await Clipboard.setData(
      ClipboardData(text: dshGoPluginInstallPrompt(version)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ht('phoneMcp.copyInstallPromptDone'))),
    );
  }

  Future<void> _copyPairingConfig() async {
    final service = _service;
    if (service == null) return;
    await Clipboard.setData(
      ClipboardData(
        text: dshGoPairingConfig(
          endpoint: service.endpoint.toString(),
          token: service.token,
        ),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(ht('phoneMcp.copyPairingDone'))));
  }

  Future<void> _start() async {
    final available = _availableScopes();
    if (!available.any(_permissions.read.contains) &&
        !_availableWrites.any(_permissions.write.contains)) {
      return;
    }
    final generation = ++_generation;
    setState(() {
      _failed = false;
      _notificationDenied = false;
      _starting = true;
    });
    var background = false;
    PhoneMcp? service;
    try {
      background = _canBackground && _background;
      if (background) {
        _requestingNotification = true;
        final granted = await PhoneMcpBackground.ensureNotificationPermission();
        if (!mounted || generation != _generation) return;
        if (!granted) {
          setState(() {
            _failed = true;
            _notificationDenied = true;
          });
          return;
        }
      }
      service = await PhoneMcp.start(
        CampusReadApi(PluginRegistry.I, allowed: _permissions.read),
        port: widget.port,
        write: _permissions.write,
        confirm: _confirmWrite,
        ttl: background ? _selectedTtl : PhoneMcp.defaultTtl,
      );
      if (background) {
        try {
          await PhoneMcpBackground.start(expiresAt: service.expiresAt);
        } catch (_) {
          await service.close();
          service = null;
          if (mounted && generation == _generation) {
            setState(() => _failed = true);
          }
          return;
        }
      }
      if (!mounted || generation != _generation || !service.active) {
        await service.close();
        if (background) await PhoneMcpBackground.stop();
        return;
      }
      final expiresAt = service.expiresAt;
      _expiry = Timer(expiresAt.difference(DateTime.now()), _stop);
      setState(() {
        _service = service;
        _until = expiresAt;
      });
    } catch (_) {
      if (service != null) {
        await service.close();
        service = null;
      }
      if (background) await PhoneMcpBackground.stop();
      if (mounted && generation == _generation) setState(() => _failed = true);
    } finally {
      if (generation == _generation) _requestingNotification = false;
      if (mounted && generation == _generation) {
        setState(() => _starting = false);
      }
    }
  }

  void _release() {
    ++_generation;
    final route = _pendingWrite;
    _pendingWrite = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
    _expiry?.cancel();
    _expiry = null;
    final wasBackground = _background;
    final hadSession = _service != null || _starting;
    unawaited(_service?.close());
    _service = null;
    _starting = false;
    _requestingNotification = false;
    _show = false;
    _background = false;
    _until = null;
    _permissions = McpPermissions.defaults();
    if (_canBackground && wasBackground && hadSession) {
      unawaited(PhoneMcpBackground.stop());
    }
  }

  void _stop() => setState(_release);

  @override
  void dispose() {
    _lifecycle.dispose();
    if (_canBackground) PhoneMcpBackground.detach(_onNativeStop);
    AppState.I.removeListener(_onSession);
    PluginRegistry.I.removeListener(_stop);
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inset = glassTopInset(context);
    final available = _availableScopes();
    final selectedAvailable = available.where(_permissions.read.contains);
    final writable = _availableWrites;
    final selectedWrites = writable.intersection(_permissions.write);
    final noneSelected = selectedAvailable.isEmpty && selectedWrites.isEmpty;
    final noneAvailable = available.isEmpty && writable.isEmpty;
    final service = _service;
    final theme = Theme.of(context);
    final status = service != null
        ? ht('phoneMcp.running', [
            TimeOfDay.fromDateTime(_until!).format(context),
          ])
        : ht(_starting ? 'phoneMcp.starting' : 'phoneMcp.idle');
    return Scaffold(
      extendBodyBehindAppBar: glassTopBarEnabled,
      appBar: glassAppBar(context, title: Text(ht('phoneMcp.title'))),
      body: GlassFadedBody(
        barHeight: inset,
        child: ListView(
          padding: EdgeInsets.fromLTRB(12, inset + 4, 12, 32),
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(status, style: theme.textTheme.titleMedium),
                  if (AppState.I.demo) Text(ht('phoneMcp.demo')),
                  if (_failed)
                    Text(
                      ht(
                        _notificationDenied
                            ? 'phoneMcp.notificationDenied'
                            : 'phoneMcp.failed',
                      ),
                      style: TextStyle(color: SemColors.danger),
                    ),
                  const SizedBox(height: 12),
                  if (service != null)
                    OutlinedButton(
                      onPressed: _stop,
                      child: Text(ht('phoneMcp.stop')),
                    )
                  else
                    FilledButton(
                      onPressed: _starting || noneSelected ? null : _start,
                      child: Text(ht('phoneMcp.start')),
                    ),
                  if (_canBackground && service == null)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(ht('phoneMcp.background')),
                      subtitle: Text(ht('phoneMcp.backgroundDesc')),
                      value: _background,
                      onChanged: _starting
                          ? null
                          : (value) => setState(() => _background = value),
                    ),
                  if (_canBackground && service == null && _background) ...[
                    const SizedBox(height: 4),
                    Text(
                      ht('phoneMcp.duration'),
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final option in _ttlOptions)
                          ChoiceChip(
                            label: Text(ht(option.$2)),
                            selected: _selectedTtl == option.$1,
                            onSelected: _starting
                                ? null
                                : (_) =>
                                      setState(() => _selectedTtl = option.$1),
                          ),
                      ],
                    ),
                  ],
                  if (service == null && noneAvailable)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        ht('phoneMcp.permissionsNoneAvailable'),
                        style: TextStyle(color: SemColors.danger),
                      ),
                    )
                  else if (service == null && noneSelected && !noneAvailable)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        ht('phoneMcp.noReadSelected'),
                        style: TextStyle(color: SemColors.danger),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    ht('phoneMcp.dshgoPluginTitle'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(ht('phoneMcp.dshgoPluginDesc')),
                  const SizedBox(height: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (service != null) ...[
                        FilledButton.icon(
                          onPressed: _copyPairingConfig,
                          icon: const Icon(Icons.link_outlined),
                          label: Text(ht('phoneMcp.copyPairing')),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _copyInstallPrompt,
                          icon: const Icon(Icons.copy_all_outlined),
                          label: Text(ht('phoneMcp.copyInstallPrompt')),
                        ),
                      ] else
                        FilledButton.icon(
                          onPressed: _copyInstallPrompt,
                          icon: const Icon(Icons.copy_all_outlined),
                          label: Text(ht('phoneMcp.copyInstallPrompt')),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: const Icon(Icons.verified_user_outlined),
                title: Text(ht('mcpPermissions.title')),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(
                      ht('phoneMcp.permissionsReadSummary', [
                        '${selectedAvailable.length}',
                        '${available.length}',
                      ]),
                    ),
                    Text(
                      ht('phoneMcp.permissionsWriteSummary', [
                        selectedWrites.length,
                        writable.length,
                      ]),
                    ),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _starting ? null : () => _openPermissions(available),
              ),
            ),
            if (service != null) ...[
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      ht('phoneMcp.manualInfoTitle'),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    if (_background) ...[
                      Text(
                        ht('phoneMcp.backgroundRunning'),
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                    ] else
                      _field(
                        'adb',
                        'adb forward tcp:${service.endpoint.port} tcp:${service.endpoint.port}',
                      ),
                    _field('endpoint', service.endpoint.toString()),
                    Row(
                      children: [
                        Expanded(child: Text(ht('phoneMcp.token'))),
                        IconButton(
                          tooltip: ht(
                            _show ? 'phoneMcp.hide' : 'phoneMcp.show',
                          ),
                          onPressed: () => setState(() => _show = !_show),
                          icon: Icon(
                            _show
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                        ),
                      ],
                    ),
                    if (_show)
                      SelectableText(
                        service.token,
                        style: const TextStyle(fontFamily: 'monospace'),
                      ),
                  ],
                ),
              ),
            ],
            PageNotes(
              lines: [
                ht('phoneMcp.note'),
                ht(
                  _background ? 'phoneMcp.expiryBackground' : 'phoneMcp.expiry',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ht('phoneMcp.$label'),
          style: Theme.of(context).textTheme.labelMedium,
        ),
        SelectableText(value, style: const TextStyle(fontFamily: 'monospace')),
      ],
    ),
  );
}
