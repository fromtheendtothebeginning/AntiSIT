import 'package:campus_service/android_startup_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// 截获发给 Android 的过滤条件，不能等拿到整份 Map 再在 Dart 端删大字段。
class _CapturePreferences extends AndroidStartupPreferences {
  final filters = <PreferencesFilter>[];

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    filters.add(parameters.filter);
    return {};
  }
}

void main() {
  setUp(() {
    final platform = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'flutter.tool_page_cache_v1_course_select.scope.v1.k': '{}',
          'flutter.tool_page_cache_v1_score': '{}',
          'flutter.boot_animation': false,
          'flutter.campus_timetable': '{}',
          'flutter.tool_cache_score': '{}',
          'flutter.class_reminder_on': true,
          'native_setting': 'unused',
        });
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = platform);
  });

  test('前台和后台首次读取都只向 Android 请求普通设置及首屏数据', () async {
    for (final store in [_CapturePreferences(), _CapturePreferences()]) {
      await store.getAll();
      final filter = store.filters.single;
      expect(filter.prefix, 'flutter.');
      expect(filter.allowList, {
        'flutter.boot_animation',
        'flutter.campus_timetable',
        'flutter.tool_cache_score',
        'flutter.class_reminder_on',
      });
    }
  });

  test('重新加载时重新取键名，不能遗漏后来写入的设置', () async {
    final store = _CapturePreferences();
    await store.getAll();
    final prefs = SharedPreferencesAsync();
    await prefs.setString('flutter.new_setting', 'new');
    await prefs.remove('flutter.campus_timetable');
    await store.getAll();
    expect(store.filters.last.allowList, contains('flutter.new_setting'));
    expect(
      store.filters.last.allowList,
      isNot(contains('flutter.campus_timetable')),
    );
  });

  test('只有旧工具页数据也必须传空集合，不能回退到原生全量读取', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'flutter.tool_page_cache_v1_demo': '{}',
        });
    final store = _CapturePreferences();
    await store.getAll();
    expect(store.filters.single.allowList, isEmpty);
  });
}
