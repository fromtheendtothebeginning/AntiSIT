import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

class ShareReceivePage extends StatefulWidget {
  const ShareReceivePage({super.key, required this.file});
  final ShareAttachment file;

  @override
  State<ShareReceivePage> createState() => _ShareReceivePageState();
}

class _ShareReceivePageState extends State<ShareReceivePage> {
  late final _extensions =
      PluginRegistry.I
          .capability<ShareCapability>(PluginIds.ext)
          ?.actions(widget.file) ??
      Future.value(<ShareAction>[]);
  bool busy = false;

  ShareAction? get adjustment {
    final file = widget.file;
    final tt = PluginRegistry.I.capability<TimetableCapability>(
      PluginIds.timetable,
    );
    if (tt == null || file.kind == AttachmentKind.other) return null;
    final image = file.kind == AttachmentKind.image;
    return ShareAction(
      title: '课表调整',
      source: 'AntiSIT',
      icon: Icons.calendar_month_outlined,
      subtitle: image ? 'AI 识别校历图片' : '导入 Excel 周课表',
      open: (context) => tt.openAdjustment(
        context,
        intake: TimetableIntake(
          path: file.path,
          displayName: file.displayName,
          mime: file.mime,
          kind: image
              ? TimetableIntakeKind.image
              : TimetableIntakeKind.spreadsheet,
        ),
      ),
    );
  }

  Future<void> run(ShareAction action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action.open(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is StateError ? e.message : '打开失败，请重试')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget tile(ShareAction action, {bool extension = false}) => Card(
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: CircleAvatar(child: Icon(action.icon)),
      title: Text(action.title),
      subtitle: Text(
        [
          if (extension) '拓展 · ${action.source}',
          if (action.subtitle.isNotEmpty) action.subtitle,
        ].join('\n'),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: busy ? null : () => run(action),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final builtin = adjustment;
    final theme = Theme.of(context);
    final size = file.size < 1024
        ? '${file.size} B'
        : file.size < 1048576
        ? '${(file.size / 1024).toStringAsFixed(1)} KB'
        : '${(file.size / 1048576).toStringAsFixed(1)} MB';
    return Scaffold(
      appBar: AppBar(title: const Text('接收文件')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              children: [
                Icon(
                  switch (file.kind) {
                    AttachmentKind.image => Icons.image_outlined,
                    AttachmentKind.xlsx => Icons.table_chart_outlined,
                    _ => Icons.insert_drive_file_outlined,
                  },
                  size: 52,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  file.displayName,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  size,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 32),
                Text('选择处理方式', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                if (builtin != null) tile(builtin),
                FutureBuilder<List<ShareAction>>(
                  future: _extensions,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    if (snapshot.hasError) return const Text('拓展加载失败');
                    final actions = snapshot.data!;
                    if (actions.isEmpty && builtin == null) {
                      return const Text('暂无可处理此文件的应用功能或拓展');
                    }
                    return Column(
                      children: [
                        for (final action in actions)
                          tile(action, extension: true),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
