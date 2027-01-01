import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import '../host_text.dart';
import '../phone_mcp.dart';
import '../phone_mcp_background.dart';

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
  static const _backgroundTtl = Duration(minutes: 60);

  final _selected = <CampusScope>{};
  late final AppLifecycleListener _lifecycle;
  late final bool _canBackground;
  PhoneMcp? _service;
  Timer? _expiry;
  DateTime? _until;
  bool _show = false;
  bool _failed = false;
  bool _notificationDenied = false;
  bool _background = false;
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

  void _onSession() {
    if (_service?.active == false) _stop();
  }

  /// 用户在常驻通知里点了停止：原生服务已开始退出，这里关闭 Dart 服务并清空授权。
  void _onNativeStop() {
    if (!mounted) return;
    if (_service == null && !_starting) return;
    _stop();
  }

  Future<void> _start() async {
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
        CampusReadApi(PluginRegistry.I, allowed: _selected),
        port: widget.port,
        ttl: background ? _backgroundTtl : PhoneMcp.defaultTtl,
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
    _selected.clear();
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
    final scopes = CampusReadApi(
      PluginRegistry.I,
      allowed: CampusScope.values.toSet(),
    ).queries.map((q) => q.scope).toSet();
    final service = _service;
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
                  Text(status, style: Theme.of(context).textTheme.titleMedium),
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
                  if (service != null) ...[
                    if (_background) ...[
                      Text(
                        ht('phoneMcp.backgroundRunning'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(ht('phoneMcp.dshgoHint')),
                      const SizedBox(height: 12),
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
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _stop,
                      child: Text(ht('phoneMcp.stop')),
                    ),
                  ] else
                    FilledButton(
                      onPressed: _starting || _selected.isEmpty ? null : _start,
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
                ],
              ),
            ),
            PageNotes(
              lines: [
                ht('phoneMcp.note'),
                ht(
                  _background ? 'phoneMcp.expiryBackground' : 'phoneMcp.expiry',
                ),
              ],
            ),
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  ListTile(
                    title: Text(
                      ht(scopes.isEmpty ? 'phoneMcp.empty' : 'phoneMcp.scopes'),
                    ),
                  ),
                  for (final scope in scopes)
                    if (service == null || _selected.contains(scope))
                      CheckboxListTile(
                        title: Text(scope.label),
                        value: _selected.contains(scope),
                        onChanged: service != null || _starting
                            ? null
                            : (checked) => setState(() {
                                if (checked == true) {
                                  _selected.add(scope);
                                } else {
                                  _selected.remove(scope);
                                }
                              }),
                      ),
                ],
              ),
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
