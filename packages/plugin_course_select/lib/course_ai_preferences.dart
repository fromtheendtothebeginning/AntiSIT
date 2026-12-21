import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// AI 选课助手的思考深度档位（传给提供商协议层的 reasoningEffort）。
const List<String> kCourseAiReasoningEfforts = [
  '',
  'none',
  'low',
  'medium',
  'high',
];

/// 只接受已核实的协议档位，非法/空值回退默认（空串），不把任意文本塞进请求体。
String normalizeCourseAiReasoningEffort(String raw) {
  final v = raw.trim();
  return kCourseAiReasoningEfforts.contains(v) ? v : '';
}

/// 清理用户自定义规则：裁剪首尾空白并按 Unicode 码点限制长度。
String normalizeCourseAiRules(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return '';
  final runes = t.runes;
  if (runes.length <= CourseAiPreferences.maxRulesChars) return t;
  return String.fromCharCodes(runes.take(CourseAiPreferences.maxRulesChars));
}

/// 仅保存在本机的选课 AI 偏好；不随会话删除，也不进入聊天历史正文。
class CourseAiPreferences {
  const CourseAiPreferences({this.reasoningEffort = '', this.customRules = ''});

  static const int maxRulesChars = 2000;

  final String reasoningEffort;
  final String customRules;

  bool get hasCustomRules => customRules.trim().isNotEmpty;

  CourseAiPreferences normalized() => CourseAiPreferences(
    reasoningEffort: normalizeCourseAiReasoningEffort(reasoningEffort),
    customRules: normalizeCourseAiRules(customRules),
  );

  Map<String, dynamic> toJson() {
    final n = normalized();
    return {
      'version': CourseAiPreferencesStore.version,
      'reasoningEffort': n.reasoningEffort,
      'customRules': n.customRules,
    };
  }

  factory CourseAiPreferences.fromJson(Map<String, dynamic> json) {
    if (json['version'] != CourseAiPreferencesStore.version) {
      return const CourseAiPreferences();
    }
    return CourseAiPreferences(
      reasoningEffort: normalizeCourseAiReasoningEffort(
        '${json['reasoningEffort'] ?? ''}',
      ),
      customRules: normalizeCourseAiRules('${json['customRules'] ?? ''}'),
    );
  }
}

/// 独立的版本化偏好存储：与账号缓存/会话缓存分开，换账号或清工具缓存不误删偏好。
class CourseAiPreferencesStore {
  static const String storageKey = 'course_ai.prefs.v1';
  static const int version = 1;

  static Future<CourseAiPreferences> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(storageKey);
      if (raw == null || raw.isEmpty) return const CourseAiPreferences();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const CourseAiPreferences();
      return CourseAiPreferences.fromJson(decoded.cast<String, dynamic>());
    } catch (_) {
      return const CourseAiPreferences();
    }
  }

  /// 返回是否实际写入成功；失败时调用方保留草稿并提示，不能假装已保存。
  static Future<bool> save(CourseAiPreferences prefs) async {
    try {
      final sp = await SharedPreferences.getInstance();
      return await sp.setString(storageKey, jsonEncode(prefs.toJson()));
    } catch (_) {
      return false;
    }
  }
}
