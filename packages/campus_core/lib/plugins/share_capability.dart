import 'package:flutter/material.dart';

import 'capability.dart';

enum AttachmentKind { image, xlsx, other }

/// 私有副本仅在接收页及其子页面存续期间有效。
class ShareAttachment {
  const ShareAttachment({
    required this.path,
    required this.displayName,
    required this.mime,
    required this.size,
    this.kind = AttachmentKind.other,
  });
  final String path;
  final String displayName;
  final String mime;
  final int size;
  final AttachmentKind kind;
}

class ShareAction {
  const ShareAction({
    required this.title,
    required this.source,
    required this.icon,
    required this.open,
    this.subtitle = '',
  });
  final String title, source, subtitle;
  final IconData icon;
  final Future<void> Function(BuildContext) open;
}

abstract interface class ShareCapability implements PluginCapability {
  Future<List<ShareAction>> actions(ShareAttachment file);
}
