import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'extension_item.dart';
import 'ext_text.dart';

/// 单条拓展的操作菜单：返回用户选的项（detail / consent / edit / delete / demo-downgrade）。
Future<String?> showExtensionItemMenu(
  BuildContext context,
  ExtensionItem e, {
  required bool builtin,
  required bool demo,
}) => showModalBottomSheet<String>(
  context: context,
  builder: (ctx) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: Icon(Icons.info_outline),
          title: Text(etx('ext.dialog.detailTitle')),
          subtitle: Text(
            builtin
                ? etx('ext.dialog.detailSubtitleBuiltin')
                : etx('ext.dialog.detailSubtitleReadOnly'),
            style: TextStyle(fontSize: 12),
          ),
          onTap: () => Navigator.pop(ctx, 'detail'),
        ),
        ListTile(
          leading: Icon(Icons.verified_user_outlined),
          title: Text(etx('ext.dialog.permissionTitle')),
          subtitle: Text(
            etx('ext.dialog.permissionSubtitle'),
            style: TextStyle(fontSize: 12),
          ),
          onTap: () => Navigator.pop(ctx, 'consent'),
        ),
        if (demo && e.id == 'demo-note') ...[
          ListTile(
            leading: Icon(Icons.restart_alt_rounded),
            title: Text(etx('ext.dialog.demoDowngradeTitle')),
            subtitle: Text(
              etx('ext.dialog.demoDowngradeSubtitle'),
              style: TextStyle(fontSize: 12),
            ),
            onTap: () => Navigator.pop(ctx, 'demo-downgrade'),
          ),
        ],
        if (!builtin) ...[
          ListTile(
            leading: Icon(Icons.edit_outlined),
            title: Text(etx('ext.dialog.editTitle')),
            onTap: () => Navigator.pop(ctx, 'edit'),
          ),
          ListTile(
            leading: Icon(Icons.link_off_rounded, color: SemColors.danger),
            title: Text(
              etx('common.delete'),
              style: TextStyle(color: SemColors.danger),
            ),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ],
      ],
    ),
  ),
);

/// 添加 / 编辑 / 详情弹窗：输入控制器归它的 State 管——弹窗退场动画期间控件还在
/// 重建，在外面 await 完就 dispose 会撞上「用了已释放的控制器」。
class ExtensionEditDialog extends StatefulWidget {
  const ExtensionEditDialog({
    super.key,
    this.item,
    required this.isNew,
    this.readOnly = false,
  });

  final ExtensionItem? item;
  final bool isNew;

  /// 内置拓展的详情（只看不改）。
  final bool readOnly;

  @override
  State<ExtensionEditDialog> createState() => _ExtensionEditDialogState();
}

class _ExtensionEditDialogState extends State<ExtensionEditDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.item?.name ?? '',
  );
  late final TextEditingController _url = TextEditingController(
    text: widget.item?.bundled == true ? '' : widget.item?.url ?? '',
  );
  late final TextEditingController _desc = TextEditingController(
    text: widget.item?.desc ?? '',
  );
  late final TextEditingController _icon = TextEditingController(
    text: widget.item?.icon ?? '',
  );
  String? _error;

  bool get _bundled => widget.item?.bundled == true;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _desc.dispose();
    _icon.dispose();
    super.dispose();
  }

  void _submit() {
    final url = _bundled
        ? widget.item!.url
        : ExtensionItem.normalizeUrl(_url.text);
    if (url == null) {
      setState(() => _error = etx('ext.dialog.urlInvalid'));
      return;
    }
    final name = _name.text.trim();
    final desc = _desc.text.trim();
    final icon = _icon.text.trim();
    // 编辑既有条目一律走 copyWith：市场字段（版本 / 哈希 / 权限 / 来源）不能丢，
    // 丢了既看不到更新，权限门也会跟着失效。
    final base =
        widget.item ??
        ExtensionItem(
          id: ExtensionItem.newId(),
          name: '',
          url: url,
          bundled: _bundled,
        );
    Navigator.pop(
      context,
      base.copyWith(
        name: name.isEmpty
            ? (base.name.isNotEmpty
                  ? base.name
                  : (_bundled
                        ? etx('ext.item.localName')
                        : Uri.parse(url).host))
            : name,
        url: url,
        desc: desc,
        icon: icon,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ro = widget.readOnly;
    return AlertDialog(
      title: Text(
        ro
            ? etx('ext.dialog.detailTitleLong')
            : widget.isNew
            ? etx('ext.page.addTitle')
            : etx('ext.dialog.editTitleLong'),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ro)
              Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  _bundled
                      ? etx('ext.dialog.entryBundled')
                      : etx('ext.dialog.entryBuiltin'),
                  style: TextStyle(fontSize: 12, color: SemColors.textMuted),
                ),
              ),
            TextField(
              controller: _name,
              enabled: !ro,
              autofocus: !ro,
              decoration: InputDecoration(
                labelText: etx('ext.dialog.nameLabel'),
                hintText: etx('ext.dialog.nameHint'),
              ),
            ),
            SizedBox(height: 10),
            if (_bundled)
              // 压缩包导入的：入口是解压出来的本地文件，改它没意义
              TextField(
                enabled: false,
                controller: TextEditingController(text: widget.item!.url),
                decoration: InputDecoration(
                  labelText: etx('ext.dialog.entryLabel'),
                  helperText: etx('ext.dialog.entryHint'),
                ),
              )
            else
              TextField(
                controller: _url,
                enabled: !ro,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: etx('ext.dialog.urlLabel'),
                  hintText: 'https://example.com/app',
                ),
              ),
            SizedBox(height: 10),
            TextField(
              controller: _desc,
              enabled: !ro,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: etx('ext.dialog.descLabel'),
                hintText: etx('ext.dialog.descHint'),
              ),
            ),
            SizedBox(height: 10),
            TextField(
              controller: _icon,
              enabled: !ro,
              decoration: InputDecoration(
                labelText: etx('ext.dialog.iconLabel'),
                hintText: etx('ext.dialog.iconHint'),
              ),
            ),
            if (_error != null) ...[
              SizedBox(height: 4),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12,
                  color: SemColors.danger,
                  height: 1.5,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(ro ? etx('common.close') : etx('common.cancel')),
        ),
        if (!ro)
          FilledButton(
            onPressed: _submit,
            child: Text(widget.isNew ? etx('common.add') : etx('common.save')),
          ),
      ],
    );
  }
}

/// 导入弹窗：粘贴一份拓展 JSON（单条或数组），解析通过就把整批返回给调用方。
Future<List<ExtensionItem>?> showExtensionImportDialog(BuildContext context) =>
    showDialog<List<ExtensionItem>>(
      context: context,
      builder: (_) => ExtensionImportDialog(),
    );

/// 粘贴一份拓展 JSON（单条或数组），解析通过就把整批返回给调用方。
class ExtensionImportDialog extends StatefulWidget {
  const ExtensionImportDialog({super.key});

  @override
  State<ExtensionImportDialog> createState() => _ExtensionImportDialogState();
}

class _ExtensionImportDialogState extends State<ExtensionImportDialog> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      Navigator.pop(context, ExtensionItem.parseImported(_text.text));
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(etx('ext.dialog.importTitle')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etx('ext.dialog.importHint'), style: TextStyle(fontSize: 12.5)),
          SizedBox(height: 10),
          TextField(
            controller: _text,
            maxLines: 6,
            autofocus: true,
            style: TextStyle(fontSize: 12, height: 1.5),
            decoration: InputDecoration(
              hintText: etx('ext.dialog.importSample'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: SemColors.danger,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(etx('common.cancel')),
      ),
      FilledButton(onPressed: _submit, child: Text(etx('common.import'))),
    ],
  );
}

/// 下载失败：把异常包一层再从进度框带回来（失败和结果走同一个返回值）。
class ExtensionDownloadFailure {
  const ExtensionDownloadFailure(this.error);

  final Object error;
}

/// 不可取消的下载进度框：任务完成 / 失败时自己关掉，并把结果交给调用方。
class ExtensionDownloadDialog<T> extends StatefulWidget {
  const ExtensionDownloadDialog({
    super.key,
    required this.label,
    required this.task,
  });

  final String label;
  final Future<T> Function() task;

  @override
  State<ExtensionDownloadDialog<T>> createState() =>
      _ExtensionDownloadDialogState<T>();
}

class _ExtensionDownloadDialogState<T>
    extends State<ExtensionDownloadDialog<T>> {
  @override
  void initState() {
    super.initState();
    Future<T>.microtask(widget.task)
        .then((value) {
          if (mounted) Navigator.of(context).pop<Object?>(value);
        })
        .catchError((Object e, StackTrace _) {
          if (mounted) {
            Navigator.of(context).pop<Object?>(ExtensionDownloadFailure(e));
          }
        });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
      content: Row(
        children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(widget.label, style: const TextStyle(fontSize: 13.5)),
          ),
        ],
      ),
    ),
  );
}
