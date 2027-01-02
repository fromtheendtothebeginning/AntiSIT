import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'cordis_bundle.dart';
import 'ext_open.dart';
import 'extension_store.dart';

class ExtShareCapability implements ShareCapability {
  const ExtShareCapability();

  @override
  Future<List<ShareAction>> actions(ShareAttachment file) async {
    final store = ExtensionStore.I;
    if (!store.loaded) await store.load();
    final actions = <ShareAction>[];
    for (final item in store.items) {
      if (!item.isCordis || !item.permissions.contains('files')) continue;
      try {
        final dir = File(item.url).parent;
        final json = File(p.join(dir.path, 'ext.json'));
        if (await json.length() > 512 * 1024) continue;
        final manifest = CordisManifest.parse(
          jsonDecode(await json.readAsString()),
        );
        if (manifest.id != item.id ||
            !manifest.permissions.contains('files') ||
            p.normalize(p.join(dir.path, manifest.main)) !=
                p.normalize(item.url)) {
          continue;
        }
        for (final handler in manifest.fileHandlers.where(
          (h) => h.matches(file),
        )) {
          actions.add(
            ShareAction(
              title: handler.title,
              subtitle: handler.subtitle,
              source: item.name,
              icon: switch (handler.icon) {
                'image' => Icons.image_outlined,
                'table' => Icons.table_chart_outlined,
                'document' => Icons.description_outlined,
                'calendar' => Icons.calendar_month_outlined,
                _ => Icons.extension_outlined,
              },
              open: (context) async {
                if (!store.items.contains(item)) {
                  throw StateError('拓展已变更，请重新分享');
                }
                await openExtension(
                  context,
                  item,
                  received: (handler: handler.id, file: file),
                  onMessage: (message) => throw StateError(message),
                );
              },
            ),
          );
        }
      } on FormatException {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    return actions;
  }
}
