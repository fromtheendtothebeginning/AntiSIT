import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import '../host_text.dart';
import '../phone_mcp.dart';

class PhoneMcpPage extends StatefulWidget {
  const PhoneMcpPage({super.key, this.port = PhoneMcp.defaultPort});

  /// 测试使用 0 让系统分配空闲端口。
  final int port;

  @override
  State<PhoneMcpPage> createState() => _PhoneMcpPageState();
}

class _PhoneMcpPageState extends State<PhoneMcpPage> {
  final _selected = <CampusScope>{};
  late final AppLifecycleListener _lifecycle;
  PhoneMcp? _service;
  Timer? _expiry;
  DateTime? _until;
  bool _show = false;
  bool _failed = false;
  bool _starting = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _stop();
      },
    );
    AppState.I.addListener(_onSession);
    PluginRegistry.I.addListener(_stop);
  }

  void _onSession() {
    if (_service?.active == false) _stop();
  }

  Future<void> _start() async {
    final generation = ++_generation;
    setState(() {
      _failed = false;
      _starting = true;
    });
    try {
      final service = await PhoneMcp.start(
        CampusReadApi(PluginRegistry.I, allowed: _selected),
        port: widget.port,
      );
      if (!mounted || generation != _generation || !service.active) {
        await service.close();
        return;
      }
      const ttl = Duration(minutes: 15);
      _expiry = Timer(ttl, _stop);
      setState(() {
        _service = service;
        _until = DateTime.now().add(ttl);
      });
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _failed = true);
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _starting = false);
      }
    }
  }

  void _release() {
    ++_generation;
    _expiry?.cancel();
    unawaited(_service?.close());
    _service = null;
    _starting = false;
    _show = false;
    _selected.clear();
  }

  void _stop() => setState(_release);

  @override
  void dispose() {
    _lifecycle.dispose();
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
                      ht('phoneMcp.failed'),
                      style: TextStyle(color: SemColors.danger),
                    ),
                  const SizedBox(height: 12),
                  if (service != null) ...[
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
                ],
              ),
            ),
            PageNotes(lines: [ht('phoneMcp.note'), ht('phoneMcp.expiry')]),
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
