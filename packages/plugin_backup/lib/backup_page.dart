import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:campus_core/campus_core.dart';

import 'backup_service.dart';
import 'backup_text.dart';

/// 备份与恢复：导出课表 / 设置 / 学校档案 / 插件偏好为 JSON，重装或换机后导入。
/// 账号密码、登录 token、直连 Cookie、AI Key 在 SecureStore，不进入备份；拓展及其数据也不备份。
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool _busy = false;
  String? _note;

  /// 导出：移动端走系统分享，桌面端走「另存为」。
  Future<void> _export() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final json = await BackupService.buildJson();
      final name = BackupService.fileName();
      if (AppState.siteDemo) {
        await XFile.fromData(
          utf8.encode(json),
          name: name,
          mimeType: 'application/json',
        ).saveTo(name);
        if (mounted) setState(() => _note = bk('page.exportedNote', [name]));
      } else if (Platform.isAndroid || Platform.isIOS) {
        // 移动端没有通用的「另存为」：写临时文件后交给系统分享面板。
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$name');
        await file.writeAsString(json, flush: true);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: 'application/json')],
            subject: bk('page.shareSubject'),
          ),
        );
        if (mounted) {
          setState(() => _note = bk('page.sharedNote', [name]));
        }
      } else {
        final loc = await getSaveLocation(
          suggestedName: name,
          acceptedTypeGroups: [
            XTypeGroup(label: bk('page.typeGroup'), extensions: ['json']),
          ],
        );
        if (loc == null) return;
        await File(loc.path).writeAsString(json, flush: true);
        if (mounted) {
          setState(() => _note = bk('page.exportedNote', [loc.path]));
        }
      }
    } catch (e) {
      if (mounted) showErr(context, e, title: bk('page.exportFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 导入：选文件 → 校验 → 二次确认 → 覆盖应用，最后整壳重建。
  Future<void> _import() async {
    XFile? picked;
    try {
      picked = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(
            label: bk('page.typeGroup'),
            extensions: ['json'],
            mimeTypes: ['application/json'],
          ),
        ],
      );
    } catch (e) {
      if (mounted) showErr(context, e, title: bk('page.pickerFailed'));
      return;
    }
    if (picked == null) return;

    BackupPreview preview;
    try {
      final bytes = await picked.readAsBytes();
      if (bytes.length > BackupService.maxBytes) {
        throw FormatException(bk('page.tooLarge', [BackupService.maxImportMb]));
      }
      preview = BackupService.parse(utf8.decode(bytes));
    } catch (e) {
      if (mounted) showErr(context, e, title: bk('page.unreadable'));
      return;
    }

    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(bk('page.confirmTitle')),
        content: Text(
          bk('page.confirmBody', [preview.summary]),
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(bk('page.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(bk('page.overwrite')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await BackupService.apply(preview);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(bk('page.doneTitle')),
          content: Text(
            bk('page.doneBody'),
            style: const TextStyle(height: 1.6),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(bk('page.backHome')),
            ),
          ],
        ),
      );
      if (!mounted) return;
      // 旧页面还握着导入前的课表 / 主题，整壳重建一次最干净。
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => hostShellBuilder()),
        (_) => false,
      );
    } catch (e) {
      if (mounted) showErr(context, e, title: bk('page.importFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：顶栏样式开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 先算顶栏留白：body 里的 MediaQuery 已扣掉状态栏。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(bk('page.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 4 + topInset, 12, 24),
              children: [
                if (_busy) ...[
                  const LinearProgressIndicator(minHeight: 2),
                  const SizedBox(height: 8),
                ],
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      ListTile(
                        enabled: !_busy,
                        leading: const Icon(Icons.upload_file_rounded),
                        title: Text(bk('page.export')),
                        subtitle: Text(
                          bk('page.exportSubtitle'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy ? null : _export,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        enabled: !_busy,
                        leading: const Icon(Icons.download_rounded),
                        title: Text(bk('page.import')),
                        subtitle: Text(
                          bk('page.importSubtitle'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy ? null : _import,
                      ),
                    ],
                  ),
                ),
                if (_note != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _note!,
                    style: TextStyle(
                      fontSize: 12,
                      color: SemColors.textMuted,
                      height: 1.5,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                PageNotes(
                  lines: [
                    bk('page.notes.plain'),
                    bk('page.notes.extensions'),
                    bk('page.notes.overwrite'),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
