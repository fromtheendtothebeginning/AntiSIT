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

  void _save() {
    if (widget.locked) return;
    Navigator.of(
      context,
    ).pop(widget.initial.copyWith(read: _selected, write: _writes));
  }

  @override
  Widget build(BuildContext context) {
    final inset = glassTopInset(context);
    final ordered = CampusScope.values
        .where(widget.available.contains)
        .toList(growable: false);
    final theme = Theme.of(context);
    return Scaffold(
      extendBodyBehindAppBar: glassTopBarEnabled,
      appBar: glassAppBar(context, title: Text(ht('mcpPermissions.title'))),
      body: GlassFadedBody(
        barHeight: inset,
        child: ListView(
          padding: EdgeInsets.fromLTRB(12, inset + 4, 12, 32),
          children: [
            if (widget.locked) ...[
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
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            ht('mcpPermissions.readOnly'),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: widget.locked || ordered.isEmpty
                              ? null
                              : _toggleAll,
                          child: Text(
                            ht(
                              _allSelected
                                  ? 'mcpPermissions.clearAll'
                                  : 'mcpPermissions.selectAll',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (ordered.isEmpty)
                    ListTile(title: Text(ht('mcpPermissions.empty')))
                  else
                    for (final scope in ordered)
                      CheckboxListTile(
                        title: Text(scope.label),
                        value: _selected.contains(scope),
                        onChanged: widget.locked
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
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    ht('mcpPermissions.writeOnly'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ht(
                      widget.availableWrites.isEmpty
                          ? 'mcpPermissions.writeUnavailable'
                          : 'mcpPermissions.writeNotice',
                    ),
                  ),
                  for (final action in CampusWrite.values.where(
                    widget.availableWrites.contains,
                  ))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(ht('mcpPermissions.${action.name}')),
                      value: _writes.contains(action),
                      onChanged: widget.locked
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
            if (!widget.locked) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _save,
                child: Text(ht('mcpPermissions.done')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
