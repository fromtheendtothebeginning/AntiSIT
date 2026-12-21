import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_ai_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('偏好默认值、档位白名单与规则规范化', () {
    const empty = CourseAiPreferences();
    expect(empty.reasoningEffort, '');
    expect(empty.customRules, '');
    expect(empty.hasCustomRules, isFalse);
    for (final effort in kCourseAiReasoningEfforts) {
      expect(normalizeCourseAiReasoningEffort(effort), effort);
    }
    expect(normalizeCourseAiReasoningEffort(' HIGH '), '');
    expect(normalizeCourseAiReasoningEffort('auto'), '');
    final rules = normalizeCourseAiRules('  第一行\n  第二行  ');
    expect(rules, '第一行\n  第二行');
    final huge = '😀' * (CourseAiPreferences.maxRulesChars + 10);
    final clipped = normalizeCourseAiRules('  $huge  ');
    expect(clipped.runes.length, CourseAiPreferences.maxRulesChars);
    expect(clipped.runes.every((r) => r == 0x1F600), isTrue);
  });

  test('偏好保存后恢复，非法字段与损坏数据回退', () async {
    const prefs = CourseAiPreferences(
      reasoningEffort: 'high',
      customRules: '优先上午的课\n避开张老师',
    );
    expect(await CourseAiPreferencesStore.save(prefs), isTrue);
    final loaded = await CourseAiPreferencesStore.load();
    expect(loaded.reasoningEffort, 'high');
    expect(loaded.customRules, '优先上午的课\n避开张老师');

    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      CourseAiPreferencesStore.storageKey,
      jsonEncode({
        'version': CourseAiPreferencesStore.version,
        'reasoningEffort': 'extreme',
        'customRules': '  保留规则  ',
      }),
    );
    final sanitized = await CourseAiPreferencesStore.load();
    expect(sanitized.reasoningEffort, '');
    expect(sanitized.customRules, '保留规则');

    await sp.setString(
      CourseAiPreferencesStore.storageKey,
      jsonEncode({
        'version': 999,
        'reasoningEffort': 'high',
        'customRules': 'x',
      }),
    );
    expect((await CourseAiPreferencesStore.load()).reasoningEffort, '');
    expect((await CourseAiPreferencesStore.load()).customRules, '');

    await sp.setString(CourseAiPreferencesStore.storageKey, '{broken');
    final corrupt = await CourseAiPreferencesStore.load();
    expect(corrupt.reasoningEffort, '');
    expect(corrupt.customRules, '');
  });

  test('偏好经 ToolPageCache 清理后仍独立保留', () async {
    await CourseAiPreferencesStore.save(
      const CourseAiPreferences(reasoningEffort: 'medium', customRules: '规则'),
    );
    await SharedPreferences.getInstance();
    final keys = (await SharedPreferences.getInstance()).getKeys();
    expect(keys, contains(CourseAiPreferencesStore.storageKey));
    expect(
      keys.where(
        (k) => k.startsWith('tool_page_cache_v1_') && k.contains('prefs'),
      ),
      isEmpty,
    );
    await ToolPageCache.clearAll();
    final afterClear = await CourseAiPreferencesStore.load();
    expect(afterClear.reasoningEffort, 'medium');
    expect(afterClear.customRules, '规则');
  });
}
