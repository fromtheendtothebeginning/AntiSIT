import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import '../host_text.dart';
import '../mcp_permissions.dart';

/// 二级页面：分别选择本次连接的读取和写入权限。
class McpPermissionsPage extends StatefulWidget {
  const McpPermissionsPage({
    super.key,
    required this.available,
    required this.initial,
    this.locked = false,
    this.availableWrites = const {},
  });

  /// 当前启用插件实际提供的只读范围。
  final Set<CampusScope> available;
  final McpPermissions initial;
  final Set<CampusWrite> availableWrites;

  /// 连接已开启或正在启动时只可查看，不能修改权限。
  final bool locked;

  @override
  State<McpPermissionsPage> createState() => _McpPermissionsPageState();
}

class _McpPermissionsPageState extends State<McpPermissionsPage> {
  late final Set<CampusScope> _selected;
  late final Set<CampusWrite> _writes;

  @override
  void initState() {
    super.initState();
    _selected = {...widget.initial.read};
    _writes = widget.initial.write.intersection(widget.availableWrites);
  }

  bool get _allSelected =>
      widget.available.isNotEmpty && widget.available.every(_selected.contains);

  bool get _allWritesSelected =>
      widget.availableWrites.isNotEmpty &&
      widget.availableWrites.every(_writes.contains);

  void _toggleAll() {
    if (widget.locked || widget.available.isEmpty) return;
    setState(() {
      if (_allSelected) {
        _selected.removeAll(widget.available);
      } else {
        _selected.addAll(widget.available);
      }
    });
  }

  void _toggleAllWrites() {
    if (widget.locked || widget.availableWrites.isEmpty) return;
    setState(() {
      if (_allWritesSelected) {
        _writes.removeAll(widget.availableWrites);
      } else {
        _writes.addAll(widget.availableWrites);
      }
    });
  }

  void _save() {
    if (widget.locked) return;
    Navigator.of(
      context,
    ).pop(widget.initial.copyWith(read: _selected, write: _writes));
  }

  /// 卡片标题行：左侧标题，右侧全选 / 取消全选；没有可用项或锁定时按钮禁用。
  Widget _header(
    String title, {
    required bool all,
    VoidCallback? onToggleAll,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        TextButton(
          onPressed: onToggleAll,
          child: Text(
            ht(all ? 'mcpPermissions.clearAll' : 'mcpPermissions.selectAll'),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final inset = glassTopInset(context);
    final ordered = CampusScope.values
        .where(widget.available.contains)
        .toList(growable: false);
    final writes = CampusWrite.values.where(widget.availableWrites.contains);
    final theme = Theme.of(context);
    final locked = widget.locked;
    // 悬浮「完成」底栏：留白要在建 Scaffold 之前算（body 里的 MediaQuery 已被扣过一遍）。
    final bottomInset = locked ? 0.0 : glassBottomInset(context);
    return Scaffold(
      extendBodyBehindAppBar: glassTopBarEnabled,
      extendBody: !locked && glassBottomBarEnabled,
      appBar: glassAppBar(context, title: Text(ht('mcpPermissions.title'))),
      body: GlassFadedBody(
        barHeight: inset,
        child: ListView(
          padding: EdgeInsets.fromLTRB(12, inset + 4, 12, 32 + bottomInset),
          children: [
            if (locked) ...[
              AppCard(
                child: Row(
                  children: [
                    Icon(Icons.lock_outline, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(child: Text(ht('mcpPermissions.locked'))),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            AppCard(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(
                    ht('mcpPermissions.writeOnly'),
                    all: _allWritesSelected,
                    onToggleAll: locked || writes.isEmpty
                        ? null
                        : _toggleAllWrites,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    child: Text(
                      ht(
                        writes.isEmpty
                            ? 'mcpPermissions.writeUnavailable'
                            : 'mcpPermissions.writeNotice',
                      ),
                    ),
                  ),
                  for (final action in writes)
                    CheckboxListTile(
                      title: Text(ht('mcpPermissions.${action.name}')),
                      value: _writes.contains(action),
                      onChanged: locked
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                _writes.add(action);
                              } else {
                                _writes.remove(action);
                              }
                            }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(
                    ht('mcpPermissions.readOnly'),
                    all: _allSelected,
                    onToggleAll: locked || ordered.isEmpty ? null : _toggleAll,
                  ),
                  if (ordered.isEmpty)
                    ListTile(title: Text(ht('mcpPermissions.empty')))
                  else
                    for (final scope in ordered)
                      CheckboxListTile(
                        title: Text(scope.label),
                        value: _selected.contains(scope),
                        onChanged: locked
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
      bottomNavigationBar: locked
          ? null
          : glassBottomBar(
              context,
              child: FilledButton(
                onPressed: _save,
                child: Text(ht('mcpPermissions.done')),
              ),
            ),
    );
  }
}
