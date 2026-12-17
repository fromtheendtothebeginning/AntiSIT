import 'dart:convert';

import 'package:flutter/material.dart' show Brightness, Color;

import '../core_text.dart';
import '../widgets/common.dart';
import 'plugin.dart';

/// 可发布到插件市场的主题 id：小写字母 / 数字开头，后面可跟点、下划线、连字符，
/// 3–64 位。与市场目录条目的 id 规则（`CordisManifest.idPattern`）保持一致。
final RegExp kThemeIdPattern = RegExp(r'^[a-z0-9][a-z0-9._-]{2,63}$');

/// 由 JSON 数据驱动的自定义主题——「导入主题」功能的载体。
///
/// 一份 JSON 描述浅色 / 深色两套「底色 + 面底 + 强调色 + 文字色」，颜色支持
/// `#RRGGBB` / `#AARRGGBB`；`success` / `danger` 可省略（给默认绿 / 红）。
/// 可选的 `desc` / `author` 用于市场条目与主题列表里的简介 / 作者展示。
/// 导入后持久化在注册表里，与内置主题一样出现在选择器中。
class JsonThemePlugin extends ThemePlugin {
  const JsonThemePlugin({
    required this.id,
    required this.name,
    required this.light,
    required this.dark,
    this.desc = '',
    this.author = '',
  });

  /// 从 JSON 字符串解析；格式不对抛 [FormatException]，message 是给人看的原因。
  factory JsonThemePlugin.parse(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw FormatException(coreT('theme.json.badJson', [e.message]));
    }
    if (decoded is! Map<String, dynamic>) {
      throw FormatException(coreT('theme.json.rootNotObject'));
    }
    final m = decoded;
    final name = '${m['name'] ?? ''}'.trim();
    if (name.isEmpty) throw FormatException(coreT('theme.json.noName'));
    final light = _paletteOf(m['light'], 'light');
    final dark = _paletteOf(m['dark'], 'dark');
    final id = '${m['id'] ?? ''}'.trim().isNotEmpty
        ? '${m['id']}'
        : 'custom.${name.hashCode.toRadixString(36)}';
    final desc = '${m['desc'] ?? ''}'.trim();
    final author = '${m['author'] ?? ''}'.trim();
    return JsonThemePlugin(
      id: id,
      name: name,
      light: light,
      dark: dark,
      desc: desc,
      author: author,
    );
  }

  @override
  final String id;

  @override
  final String name;

  /// 可选简介（市场条目 / 主题列表副标题）；空串时用默认文案。
  final String desc;

  /// 可选作者。
  final String author;

  /// 每档的五个基础色：bg / surface / accent / gold / text（success、danger 可选）。
  final Map<String, Color> light;
  final Map<String, Color> dark;

  /// 备份用：把主题还原成可再导入的 JSON（id 一并带上，重复导入按 id 覆盖）。
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (desc.isNotEmpty) 'desc': desc,
    if (author.isNotEmpty) 'author': author,
    'light': {for (final e in light.entries) e.key: _hex(e.value)},
    'dark': {for (final e in dark.entries) e.key: _hex(e.value)},
  };

  static Map<String, Color> _paletteOf(Object? node, String which) {
    if (node is! Map<String, dynamic>) {
      throw FormatException(coreT('theme.json.noPalette', [which]));
    }
    Color require(String key) {
      final raw = '${node[key] ?? ''}'.trim();
      final c = _colorOf(raw);
      if (c == null) {
        throw FormatException(coreT('theme.json.badColor', [which, key, raw]));
      }
      return c;
    }

    return {
      'bg': require('bg'),
      'surface': require('surface'),
      'accent': require('accent'),
      'gold': require('gold'),
      'text': require('text'),
      'success': node['success'] == null
          ? _defaultSuccess(which)
          : require('success'),
      'danger': node['danger'] == null
          ? _defaultDanger(which)
          : require('danger'),
    };
  }

  static Color _defaultSuccess(String which) =>
      which == 'dark' ? const Color(0xFF3DDC97) : const Color(0xFF1E7F46);
  static Color _defaultDanger(String which) =>
      which == 'dark' ? const Color(0xFFFF6B5E) : const Color(0xFFC3372B);

  /// `#RRGGBB` / `#AARRGGBB`（# 可省）。
  static Color? _colorOf(String raw) {
    var s = raw.replaceAll('#', '').trim();
    if (s.length == 6) s = 'FF$s';
    if (s.length != 8) return null;
    final v = int.tryParse(s, radix: 16);
    if (v == null) return null;
    return Color(v);
  }

  static String _hex(Color c) =>
      '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

  Map<String, Color> _of(Brightness b) => b == Brightness.dark ? dark : light;

  @override
  String get description =>
      desc.isEmpty ? coreT('theme.json.description') : desc;

  @override
  GlassPalette palette(Brightness brightness) {
    final p = _of(brightness);
    return GlassPalette.flat(
      isDark: brightness == Brightness.dark,
      bg: p['bg']!,
      surface: p['surface']!,
      accent: p['accent']!,
      gold: p['gold']!,
      success: p['success']!,
      danger: p['danger']!,
      text: p['text']!,
    );
  }
}
