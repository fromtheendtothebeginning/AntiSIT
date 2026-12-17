import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import '../extension_item.dart';
import '../ext_icon.dart';
import '../ext_permissions.dart';
import 'market_entry.dart';
import '../ext_text.dart';

/// 市场里一条拓展的卡片：图标、名称 / 版本 / 角标、简介、操作按钮。
class MarketEntryCard extends StatelessWidget {
  const MarketEntryCard({
    super.key,
    required this.entry,
    required this.installed,
    required this.update,
    required this.needsApp,
    required this.focused,
    required this.busy,
    required this.onOpen,
    required this.onInstall,
    required this.onUninstall,
    required this.applied,
  });

  final MarketEntry entry;

  /// 本机是否已装（拓展看清单 / 网址看清单 / 主题看主题安装记录）。
  final bool installed;

  /// 主题条目当前是不是正在生效的主题（「应用」按钮据此显示「使用中」）。
  final bool applied;
  final bool update;
  final bool needsApp;
  final bool focused;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onInstall;
  final VoidCallback onUninstall;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    // 主题使用中时整卡不再响应点击（按钮也禁用）；其余已装状态点卡片即打开 / 应用。
    final canOpen = installed && !(e.isTheme && applied);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        onTap: canOpen ? onOpen : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExtIcon(item: _entryAsItem(e)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              e.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          if (e.version.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              'v${e.version}',
                              style: TextStyle(
                                fontSize: 11,
                                color: SemColors.textMuted,
                              ),
                            ),
                          ],
                          if (update) ...[
                            const SizedBox(width: 6),
                            Capsule(
                              etx('ext.market.tile.hasUpdate'),
                              color: SemColors.accent,
                            ),
                          ],
                          if (focused) ...[
                            const SizedBox(width: 6),
                            Capsule(
                              etx('ext.market.tile.located'),
                              color: SemColors.warning,
                            ),
                          ],
                        ],
                      ),
                      SizedBox(height: 3),
                      Text(
                        e.desc,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          color: SemColors.textSecondary,
                        ),
                      ),
                      SizedBox(height: 5),
                      Text(
                        [
                          if (e.author.isNotEmpty) e.author,
                          e.category,
                          if (e.isWeb) etx('ext.market.tile.webType'),
                          if (e.isTheme) etx('ext.market.tile.themeType'),
                          if (!e.official) etx('ext.market.tile.thirdParty'),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: SemColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (needsApp)
                  Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Text(
                      etx('ext.market.tile.needNewerApp', [e.minAppVersion]),
                      style: TextStyle(fontSize: 11.5, color: SemColors.danger),
                    ),
                  ),
                if (installed && !update)
                  IconButton(
                    tooltip: etx('ext.market.tile.uninstall'),
                    visualDensity: VisualDensity.compact,
                    onPressed: onUninstall,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: SemColors.textMuted,
                    ),
                  ),
                if (installed && !update) SizedBox(width: 6),
                if (installed && !update)
                  OutlinedButton(
                    onPressed: e.isTheme && applied ? null : onOpen,
                    child: Text(
                      e.isTheme
                          ? (applied
                                ? etx('ext.market.tile.applied')
                                : etx('ext.market.tile.apply'))
                          : etx('ext.market.tile.open'),
                    ),
                  )
                else if (needsApp)
                  FilledButton(
                    onPressed: null,
                    child: Text(etx('ext.market.view.cannotInstall')),
                  )
                else
                  FilledButton(
                    onPressed: busy ? null : onInstall,
                    child: Text(
                      update ? etx('common.update') : etx('common.install'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 市场目录拉不到时的错误卡（带重试）。
class MarketErrorBox extends StatelessWidget {
  const MarketErrorBox({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etx('ext.market.tile.catalogUnavailable'),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              color: SemColors.danger,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: TextStyle(
              fontSize: 12,
              color: SemColors.textSecondary,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              onPressed: onRetry,
              child: Text(etx('common.retry')),
            ),
          ),
        ],
      ),
    ),
  );
}

/// 主题条目的安装 / 更新确认框：摊开来源、版本、简介，并说明主题不含代码。
Future<bool?> showThemeInstallDialog(
  BuildContext context,
  MarketEntry e, {
  required bool update,
  required String? installedVersion,
  required String thirdPartyLabel,
}) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        update
            ? etx('ext.market.tile.updateThemeTitle', [e.name])
            : etx('ext.market.tile.installThemeTitle', [e.name]),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kv(
              etx('ext.market.tile.sourceLabel'),
              e.official
                  ? etx('ext.market.tile.marketSource', [
                      e.author.isEmpty
                          ? etx('ext.market.tile.anonymous')
                          : e.author,
                    ])
                  : etx('ext.market.tile.thirdPartySource', [thirdPartyLabel]),
            ),
            if (e.version.isNotEmpty)
              _kv(
                etx('ext.market.tile.versionLabel'),
                update ? '$installedVersion → ${e.version}' : e.version,
              ),
            if (e.size > 0)
              _kv(etx('ext.market.tile.sizeLabel'), formatMarketBytes(e.size)),
            _kv(etx('ext.market.tile.categoryLabel'), e.category),
            if (e.desc.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(e.desc, style: const TextStyle(fontSize: 12.5, height: 1.6)),
            ],
            const SizedBox(height: 12),
            Text(
              etx('ext.market.tile.themeNote'),
              style: TextStyle(
                fontSize: 12,
                color: SemColors.textSecondary,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 8),
            if (!e.official) ...[
              Text(
                etx('ext.market.tile.thirdPartyNote'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: SemColors.danger,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              etx(
                update
                    ? 'ext.market.tile.themeUpdateNote'
                    : 'ext.market.tile.themeVerifyNote',
              ),
              style: TextStyle(
                fontSize: 11.5,
                color: SemColors.textMuted,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(etx('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(update ? etx('common.update') : etx('common.install')),
        ),
      ],
    ),
  );
}

/// 单个第三方源出错时的提示卡（带重试）。
class MarketSourceErrorBox extends StatelessWidget {
  const MarketSourceErrorBox({
    super.key,
    required this.label,
    required this.message,
    required this.onRetry,
  });

  final String label;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: 8),
    child: AppCard(
      padding: EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 16, color: SemColors.danger),
          SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  etx('ext.market.tile.sourceUnavailable', [label]),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: SemColors.danger,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: SemColors.textSecondary,
                    height: 1.6,
                  ),
                ),
                SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onRetry,
                    child: Text(
                      etx('common.retry'),
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// 「N 个拓展有新版 + 全部更新」横幅：只在有可更新条目时出现。
class MarketUpdateBanner extends StatelessWidget {
  const MarketUpdateBanner({
    super.key,
    required this.count,
    required this.busy,
    required this.onUpdateAll,
  });

  final int count;
  final bool busy;
  final VoidCallback onUpdateAll;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(12, 6, 6, 6),
    decoration: BoxDecoration(
      color: SemColors.accent.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: SemColors.accent.withValues(alpha: 0.3)),
    ),
    child: Row(
      children: [
        Icon(
          Icons.system_update_alt_rounded,
          size: 18,
          color: SemColors.accent,
        ),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            etx('ext.market.tile.updatesAvailable', [count]),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
        FilledButton.tonal(
          onPressed: busy ? null : onUpdateAll,
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.symmetric(horizontal: 12),
          ),
          child: Text(
            etx('ext.market.tile.updateAll'),
            style: TextStyle(fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

/// 一行灰字提示（例如在用缓存目录）。
class MarketNoteBox extends StatelessWidget {
  const MarketNoteBox({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text(
      text,
      style: TextStyle(fontSize: 11.5, color: SemColors.textMuted, height: 1.6),
    ),
  );
}

/// 过滤后没有条目时的空态。
class MarketEmpty extends StatelessWidget {
  const MarketEmpty({super.key, required this.catalogEmpty});

  /// 整个目录都空（而不是当前过滤没命中）。
  final bool catalogEmpty;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 20, 12, 24),
    child: Center(
      child: Text(
        catalogEmpty
            ? etx('ext.market.tile.emptyCatalog')
            : etx('ext.market.tile.emptySearch'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: SemColors.textMuted, height: 1.7),
      ),
    ),
  );
}

/// 装 / 更新之前的确认框：把来源、版本、大小和敏感权限摊开。
Future<bool?> showMarketInstallDialog(
  BuildContext context,
  MarketEntry e, {
  required bool update,
  required String? installedVersion,
  required String thirdPartyLabel,
  List<String> dependencies = const [],
}) {
  final perms = describeSensitivePermissions(e.permissions);
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        update
            ? etx('ext.market.tile.updateTitle', [e.name])
            : etx('ext.market.tile.installTitle', [e.name]),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kv(
              etx('ext.market.tile.sourceLabel'),
              e.official
                  ? etx('ext.market.tile.marketSource', [
                      e.author.isEmpty
                          ? etx('ext.market.tile.anonymous')
                          : e.author,
                    ])
                  : etx('ext.market.tile.thirdPartySource', [thirdPartyLabel]),
            ),
            if (e.version.isNotEmpty)
              _kv(
                etx('ext.market.tile.versionLabel'),
                update ? '$installedVersion → ${e.version}' : e.version,
              ),
            if (e.isBundle && e.size > 0)
              _kv(etx('ext.market.tile.sizeLabel'), formatMarketBytes(e.size)),
            _kv(etx('ext.market.tile.categoryLabel'), e.category),
            if (e.desc.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(e.desc, style: const TextStyle(fontSize: 12.5, height: 1.6)),
            ],
            if (dependencies.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                etx('ext.market.tile.depPlugins'),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
              const SizedBox(height: 4),
              for (final name in dependencies)
                Text(
                  '· $name',
                  style: TextStyle(
                    fontSize: 12,
                    color: SemColors.textSecondary,
                  ),
                ),
            ],
            const SizedBox(height: 12),
            Text(
              etx('ext.market.tile.interfaces'),
              style: TextStyle(fontSize: 12, color: SemColors.textMuted),
            ),
            const SizedBox(height: 6),
            if (perms.isEmpty)
              Text(
                etx('ext.market.tile.interfaceNote'),
                style: TextStyle(
                  fontSize: 12,
                  color: SemColors.textSecondary,
                  height: 1.6,
                ),
              )
            else
              for (final p in perms)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '· $p',
                    style: TextStyle(
                      fontSize: 12,
                      color: SemColors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ),
            const SizedBox(height: 10),
            if (!e.official) ...[
              Text(
                etx('ext.market.tile.thirdPartyNote'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: SemColors.danger,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              e.isBundle
                  ? (update
                        ? etx('ext.market.tile.updateDataNote')
                        : etx('ext.market.tile.verifiedNote'))
                  : etx('ext.market.tile.webNote'),
              style: TextStyle(
                fontSize: 11.5,
                color: SemColors.textMuted,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(etx('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(update ? etx('common.update') : etx('common.install')),
        ),
      ],
    ),
  );
}

/// 市场条目画成卡片图标要的样子（本地包没有 favicon 可抓，所以 bundled 留空）。
ExtensionItem _entryAsItem(MarketEntry e) => ExtensionItem(
  id: e.id,
  name: e.name,
  url: e.url,
  icon: e.icon,
  // bundle 条目的 url 是空的（真正的地址在 base + zip），标成 bundled
  // 图标就走 emoji / 首字，不会去抓站点图标
  bundled: e.isBundle || e.isTheme,
);

Widget _kv(String k, String v) => Padding(
  padding: const EdgeInsets.only(bottom: 4),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 44,
        child: Text(
          k,
          style: TextStyle(fontSize: 12, color: SemColors.textMuted),
        ),
      ),
      Expanded(
        child: Text(v, style: const TextStyle(fontSize: 12.5, height: 1.5)),
      ),
    ],
  ),
);

/// 文件大小，例如 `1.2 MB`。
String formatMarketBytes(int bytes) => bytes < 1024
    ? '$bytes B'
    : bytes < 1024 * 1024
    ? '${(bytes / 1024).toStringAsFixed(1)} KB'
    : '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';

/// 相对时间，例如 `3 分钟前`。
String formatMarketWhen(DateTime? t) {
  if (t == null) return etx('ext.market.tile.timeUnknown');
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return etx('ext.market.tile.justNow');
  if (d.inHours < 1) return etx('ext.market.tile.minutesAgo', [d.inMinutes]);
  if (d.inDays < 1) return etx('ext.market.tile.hoursAgo', [d.inHours]);
  return etx('ext.market.tile.daysAgo', [d.inDays]);
}

/// 把异常压成一行短提示（最多 120 字）。
String shortMarketError(Object e) {
  final s = '$e'
      .replaceFirst('Exception: ', '')
      .replaceFirst('Bad state: ', '');
  return s.length > 120 ? '${s.substring(0, 120)}…' : s;
}
