import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'direct/course_select_parser.dart';

/// 稳定的十六进制摘要：缓存 key 里只放摘要，不把凭据/参数原文写进日志或磁盘。
String courseSelectFingerprint(Object? value) {
  final text = value is String ? value : jsonEncode(value);
  final digest = SHA256Digest().process(Uint8List.fromList(utf8.encode(text)));
  return digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// 把一个表单参数表转成与插入顺序无关的摘要。
String courseSelectParamsFingerprint(Map<String, String> params) {
  final keys = params.keys.toList()..sort();
  return courseSelectFingerprint([
    for (final k in keys) [k, params[k]],
  ]);
}

/// 抢课读接口的短时进程内缓存（不落盘）。
///
/// 写操作 `selectCourse` 不进这里；调用方在提交后调用 [clear]。命名空间变化时
/// 自动清空，避免换账号 / 换服务器 / 切模式串数据。
class CourseSelectCache {
  CourseSelectCache({
    DateTime Function()? now,
    this.scopesTtl = const Duration(seconds: 60),
    this.offersTtl = const Duration(seconds: 30),
    this.sectionsTtl = const Duration(seconds: 15),
    this.selectedTtl = const Duration(seconds: 15),
  }) : _now = now ?? DateTime.now;

  static final CourseSelectCache I = CourseSelectCache();

  final DateTime Function() _now;
  final Duration scopesTtl;
  final Duration offersTtl;
  final Duration sectionsTtl;
  final Duration selectedTtl;

  String? _namespace;
  final Map<String, _CacheEntry<List<CourseScope>>> _scopes = {};
  final Map<String, _CacheEntry<List<CourseOffer>>> _offers = {};
  final Map<String, _CacheEntry<List<CourseSection>>> _sections = {};
  final Map<String, _CacheEntry<List<SelectedCourse>>> _selected = {};

  void _activate(String namespace) {
    if (_namespace == namespace) return;
    _namespace = namespace;
    _scopes.clear();
    _offers.clear();
    _sections.clear();
    _selected.clear();
  }

  T? _read<T>(Map<String, _CacheEntry<T>> map, String key, Duration ttl) {
    final entry = map[key];
    if (entry == null) return null;
    if (_now().difference(entry.at) >= ttl) {
      map.remove(key);
      return null;
    }
    return entry.value;
  }

  void _write<T>(Map<String, _CacheEntry<T>> map, String key, T value) {
    map[key] = _CacheEntry(value, _now());
  }

  List<CourseScope>? readScopes(String namespace) {
    _activate(namespace);
    return _read(_scopes, '', scopesTtl);
  }

  void writeScopes(String namespace, List<CourseScope> value) {
    _activate(namespace);
    _write(_scopes, '', value);
  }

  List<CourseOffer>? readOffers(String namespace, String key) {
    _activate(namespace);
    return _read(_offers, key, offersTtl);
  }

  void writeOffers(String namespace, String key, List<CourseOffer> value) {
    _activate(namespace);
    _write(_offers, key, value);
  }

  List<CourseSection>? readSections(String namespace, String key) {
    _activate(namespace);
    return _read(_sections, key, sectionsTtl);
  }

  void writeSections(String namespace, String key, List<CourseSection> value) {
    _activate(namespace);
    _write(_sections, key, value);
  }

  List<SelectedCourse>? readSelected(String namespace, String key) {
    _activate(namespace);
    return _read(_selected, key, selectedTtl);
  }

  void writeSelected(String namespace, String key, List<SelectedCourse> value) {
    _activate(namespace);
    _write(_selected, key, value);
  }

  /// 清空全部抢课读缓存（写操作后 / 会话失效 / 退出登录 / 测试隔离）。
  void clear() {
    _namespace = null;
    _scopes.clear();
    _offers.clear();
    _sections.clear();
    _selected.clear();
  }
}

class _CacheEntry<T> {
  const _CacheEntry(this.value, this.at);

  final T value;
  final DateTime at;
}
