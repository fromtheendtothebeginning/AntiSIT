import 'dart:async';

import 'package:campus_core/campus_core.dart';

import 'course_select_models.dart';

/// 抢课页与预览课表的落盘缓存（SharedPreferences，经 ToolPageCache）。
///
/// 与 ApiClient 的短时内存缓存分工：这里保存上一次成功结果，页面先展示
/// 再后台刷新；数据损坏或版本不符一律按无缓存处理。
const int _courseCacheVersion = 1;

String _namespaceKey() =>
    courseSelectFingerprint(ApiClient.I.courseSelectCacheNamespace);

String _cacheKey(String kind, [String? suffix]) {
  final base = 'course_select.$kind.v$_courseCacheVersion.${_namespaceKey()}';
  return suffix == null ? base : '$base.$suffix';
}

/// 合并扫描中的连续变更，切到后台或离开页面时立即提交余下结果。
class PersistentSectionConflicts {
  final _key = _cacheKey('sectionConflicts');
  final _epoch = AppState.I.sessionEpoch;
  late final cache = SectionConflictCache(onMiss: _schedule);
  Timer? _timer;

  bool get _current =>
      !AppState.I.demo &&
      _epoch == AppState.I.sessionEpoch &&
      _key == _cacheKey('sectionConflicts');

  Future<void> restore() async {
    if (!_current) return;
    final saved = await ToolPageCache.read(_key);
    if (_current) cache.restore(saved);
  }

  void _schedule() {
    _timer ??= Timer(const Duration(milliseconds: 500), flush);
  }

  Future<void> flush() async {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    if (!_current) return;
    final value = cache.snapshot();
    if ((value['rows'] as List).isEmpty) return;
    await CourseSelectPageCache._enqueue(() async {
      if (_current) await ToolPageCache.write(_key, value);
    });
  }
}

class CachedCourseScopes {
  const CachedCourseScopes({required this.scopes, required this.scopeIndex});

  final List<CourseScope> scopes;
  final int scopeIndex;

  Map<String, dynamic> toJson() => {
    'scopes': [for (final s in scopes) s.toJson()],
    'scopeIndex': scopeIndex,
  };

  static CachedCourseScopes? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = raw.cast<String, dynamic>();
    final list = json['scopes'];
    if (list is! List) return null;
    final scopes = <CourseScope>[];
    for (final item in list) {
      if (item is! Map) return null;
      scopes.add(CourseScope.fromJson(item.cast<String, dynamic>()));
    }
    return CachedCourseScopes(
      scopes: List.unmodifiable(scopes),
      scopeIndex: asInt(json['scopeIndex']) ?? 0,
    );
  }
}

class CachedScopeView {
  const CachedScopeView({required this.offers, this.expanded, this.sections});

  final List<CourseOffer> offers;
  final String? expanded;

  /// 仅保存展开课程的教学班；null 表示没有可恢复的展开内容。
  final List<CourseSection>? sections;

  Map<String, dynamic> toJson() => {
    'offers': [for (final o in offers) o.toJson()],
    'expanded': expanded,
    'sections': sections == null
        ? null
        : [for (final s in sections!) s.toJson()],
  };

  static CachedScopeView? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = raw.cast<String, dynamic>();
    // 旧版只缓存了前几页时 hasMore 为 true；不能当完整结果恢复给筛选使用。
    if (json['hasMore'] == true) return null;
    final offersRaw = json['offers'];
    if (offersRaw is! List) return null;
    final offers = <CourseOffer>[];
    for (final item in offersRaw) {
      if (item is! Map) return null;
      offers.add(CourseOffer.fromJson(item.cast<String, dynamic>()));
    }
    final sectionsRaw = json['sections'];
    List<CourseSection>? sections;
    if (sectionsRaw is List) {
      sections = <CourseSection>[];
      for (final item in sectionsRaw) {
        if (item is! Map) return null;
        sections.add(CourseSection.fromJson(item.cast<String, dynamic>()));
      }
    }
    final expandedRaw = json['expanded'];
    final expanded = expandedRaw is String && expandedRaw.trim().isNotEmpty
        ? expandedRaw
        : null;
    return CachedScopeView(
      offers: List.unmodifiable(offers),
      expanded: expanded,
      sections: sections == null ? null : List.unmodifiable(sections),
    );
  }
}

class CourseSelectPageCache {
  CourseSelectPageCache._();

  static Future<void> _queue = Future.value();

  static bool get _enabled => !AppState.I.demo;

  static Future<void> _enqueue(Future<void> Function() action) {
    // 上一笔写入若因页面销毁/测试环境而永远不完成，不能拖死后续缓存写入。
    final previous = _queue.timeout(
      const Duration(seconds: 2),
      onTimeout: () {},
    );
    final next = previous.then((_) => action());
    _queue = next.catchError((_) {});
    return next;
  }

  static Future<void> _write(String key, Map<String, dynamic> value) {
    if (!_enabled) return Future.value();
    return _enqueue(() async {
      if (!_enabled) return;
      await ToolPageCache.write(key, value);
    });
  }

  static Future<CachedCourseScopes?> readScopes() async {
    if (!_enabled) return null;
    try {
      return CachedCourseScopes.fromJson(
        await ToolPageCache.read(_cacheKey('scopes')),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeScopes(CachedCourseScopes value) =>
      _write(_cacheKey('scopes'), value.toJson());

  static Future<CachedScopeView?> readScopeView(CourseScope scope) async {
    if (!_enabled) return null;
    try {
      return CachedScopeView.fromJson(
        await ToolPageCache.read(
          _cacheKey('scope', courseScopeCacheKey(scope)),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeScopeView(
    CourseScope scope,
    CachedScopeView value,
  ) => _write(_cacheKey('scope', courseScopeCacheKey(scope)), value.toJson());

  static Future<Map<String, List<SelectedCourse>>?> readSelected() async {
    if (!_enabled) return null;
    try {
      final raw = await ToolPageCache.read(_cacheKey('selected'));
      if (raw == null) return null;
      final mapRaw = raw['byScope'];
      if (mapRaw is! Map) return null;
      final out = <String, List<SelectedCourse>>{};
      for (final entry in mapRaw.entries) {
        final listRaw = entry.value;
        if (listRaw is! List) return null;
        final list = <SelectedCourse>[];
        for (final item in listRaw) {
          if (item is! Map) return null;
          list.add(SelectedCourse.fromJson(item.cast<String, dynamic>()));
        }
        out['${entry.key}'] = List.unmodifiable(list);
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeSelected(
    Map<String, List<SelectedCourse>> byScope,
  ) => _write(_cacheKey('selected'), {
    'byScope': {
      for (final entry in byScope.entries)
        entry.key: [for (final c in entry.value) c.toJson()],
    },
  });

  static Future<TimetablePreviewData?> readPreview() async {
    if (!_enabled) return null;
    try {
      final raw = await ToolPageCache.read(_cacheKey('preview'));
      final data = raw?['data'];
      // 预览数据结构升级（可读课程代码/逐时段地点/归组 key）后，旧预览缓存直接作废，
      // 由已选缓存或一次刷新重建；已选缓存格式不变。
      if (raw?['v'] != 2 || data is! Map) return null;
      return TimetablePreviewData.fromJson(data.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  static Future<void> writePreview(TimetablePreviewData data) =>
      _write(_cacheKey('preview'), {'v': 2, 'data': data.toJson()});
}
