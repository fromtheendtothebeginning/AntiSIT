import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'package:campus_core/campus_core.dart';

import '../host_text.dart';

/// 「我的」页顶部身份卡：登录后可自定义显示名称与头像。
///
/// 名称 / 头像都只存本机（[AppState.displayName] / [AppState.avatarPath]）：
/// 头像文件拷进应用文档目录，退出登录也不清；备份时跳过文件路径。
class ProfileIdentityCard extends StatelessWidget {
  const ProfileIdentityCard({super.key, required this.st});

  final AppState st;

  String get _modeLabel => st.direct
      ? ht('profile.modeDirect', [st.school.name])
      : ht('profile.modeServer');

  bool get _hasName => st.displayName?.trim().isNotEmpty ?? false;

  String get _name => _hasName ? st.displayName!.trim() : _modeLabel;

  @override
  Widget build(BuildContext context) {
    // 自己听 AppState：改名 / 换头像后立即重绘（不必依赖外层页面顺手重建）。
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) => _buildCard(context),
    );
  }

  Widget _buildCard(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          _Avatar(st: st, onTap: () => showProfileAvatarSheet(context)),
          const SizedBox(width: 14),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => editProfileDisplayName(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: SemColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.edit_outlined,
                          size: 15,
                          color: SemColors.textMuted,
                        ),
                      ],
                    ),
                    // 自定义名称会盖掉模式文案，这里补一行小字，别丢「现在是什么模式」。
                    if (_hasName) ...[
                      const SizedBox(height: 4),
                      Text(
                        _modeLabel,
                        style: TextStyle(
                          fontSize: 12,
                          color: SemColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.st, required this.onTap});

  final AppState st;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final path = st.avatarPath;
    final hasFile = path != null && File(path).existsSync();
    final initial = _initial();
    // 头像只画 56 逻辑像素：按屏幕像素密度解码，不把整张原图读进内存。
    final avatarPx = (56 * MediaQuery.devicePixelRatioOf(context)).round();
    final fallback = initial != null
        ? Text(
            initial,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: SemColors.accent,
            ),
          )
        : Icon(Icons.person_outline, size: 30, color: SemColors.accent);
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 56,
            height: 56,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: SemColors.accentSoft,
            ),
            child: hasFile
                ? Image.file(
                    File(path),
                    width: 56,
                    height: 56,
                    cacheWidth: avatarPx,
                    cacheHeight: avatarPx,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Center(child: fallback),
                  )
                : Center(child: fallback),
          ),
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: SemColors.card,
                border: Border.all(color: SemColors.border),
              ),
              child: Icon(
                Icons.photo_camera_outlined,
                size: 12,
                color: SemColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 没有自定义头像时的首字母：先自定义名称，再直连模式的学校名，服务器模式用人像图标。
  String? _initial() {
    final name = st.displayName?.trim();
    if (name != null && name.isNotEmpty) {
      return name.characters.first.toUpperCase();
    }
    if (st.direct && st.school.name.isNotEmpty) {
      return st.school.name.characters.first.toUpperCase();
    }
    return null;
  }
}

/// 改显示名称。留空 / 全空白 = 恢复默认模式文案。
Future<void> editProfileDisplayName(BuildContext context) async {
  final text = await showDialog<String>(
    context: context,
    builder: (_) => const _NameDialog(),
  );
  if (text == null) return;
  await AppState.I.setDisplayName(text);
}

/// 改名弹窗：controller 由弹窗自己持有，等路由真正销毁时才 dispose
/// （在 showDialog 返回后立刻 dispose，退出动画里 TextField 还在重建，会用到已销毁的 controller）。
class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: AppState.I.displayName ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(ht('profile.editName')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 20,
        decoration: InputDecoration(hintText: ht('profile.nameHint')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(ht('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(ht('common.save')),
        ),
      ],
    );
  }
}

/// 头像操作弹层：从相册选 / 恢复默认（没有自定义头像时不显示恢复项）。
Future<void> showProfileAvatarSheet(BuildContext context) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                ht('profile.avatarSheetTitle'),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(ht('profile.avatarPick')),
            onTap: () => Navigator.pop(ctx, 'pick'),
          ),
          if (AppState.I.avatarPath != null)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(ht('profile.avatarReset')),
              onTap: () => Navigator.pop(ctx, 'reset'),
            ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  if (action == 'pick') {
    await pickProfileAvatar(context);
  } else if (action == 'reset') {
    await clearProfileAvatar();
  }
}

/// 相册选图 → 压缩后拷进应用文档目录 → 写 [AppState.avatarPath]（旧文件随后删除）。
Future<void> pickProfileAvatar(BuildContext context) async {
  try {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 88,
    );
    if (picked == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final ext = picked.path.contains('.')
        ? picked.path.substring(picked.path.lastIndexOf('.'))
        : '.jpg';
    // 带时间戳：同名文件会让 Flutter 的图片缓存继续显示旧头像。
    final target = File(
      '${dir.path}/profile_avatar_${DateTime.now().millisecondsSinceEpoch}$ext',
    );
    await File(picked.path).copy(target.path);
    final old = AppState.I.avatarPath;
    await AppState.I.setAvatarPath(target.path);
    if (old != null && old != target.path) {
      try {
        final f = File(old);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ht('profile.avatarFailed', ['$e'])),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// 恢复默认头像：删掉本机副本并清空路径。
Future<void> clearProfileAvatar() async {
  final old = AppState.I.avatarPath;
  await AppState.I.setAvatarPath(null);
  if (old == null) return;
  try {
    final f = File(old);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}
