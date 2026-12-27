import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:campus_core/campus_core.dart';

import 'ai_text.dart';
import 'ai_vision.dart';

/// 验证码自动识别：成功返回文字，失败返回 null（调用方回退到手动输入框）。
/// 提示词与 index 后端 `campus_service._ai_solve_captcha` 一致。
Future<String?> solveCaptcha(Uint8List image) async {
  await AiVision.I.ensureLoaded();
  if (!AiVision.I.available) return null;
  try {
    final text = await AiVision.I.describeImage(
      image,
      prompt: ait('prompt.captcha'),
      timeout: Duration(
        seconds: PluginConfig.intOf('plugin_ai', 'timeouts.captcha', 30),
      ),
      // 验证码只要几个字符：关思考省时间也省 token
      thinkingOff: true,
      maxTokens: PluginConfig.intOf('plugin_ai', 'maxTokens.captcha', 512),
    );
    final cleaned = text.replaceAll(RegExp(r'^["\s]+|["\s]+$'), '');
    return cleaned.isEmpty ? null : cleaned;
  } catch (e) {
    debugPrint('[AI] 验证码识别失败，回退手动输入：$e');
    return null;
  }
}

/// 调休规则的类型 [HolidayRule] 定义在契约层（campus_core 的 ai_capability.dart）。

/// 系统提示词（与 index 后端 timetable_holiday.PARSE_SYSTEM 同义）。
String get _holidaySystem => ait('prompt.holidaySystem');

/// 从校历图片识别调休安排。日期按 [startDate]（第一周周一）与 [weekCount] 限定的学期范围校验。
Future<List<HolidayRule>> parseHolidayImage(
  Uint8List image, {
  required String startDate,
  required int weekCount,
  String mime = 'image/png',
}) async {
  final start = DateTime.tryParse(startDate);
  if (start == null) {
    throw StateError(ait('error.weekStart'));
  }
  final end = start.add(Duration(days: weekCount * 7 - 1));
  String iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  final prompt = ait('prompt.holidayUser', [iso(start), weekCount, iso(end)]);

  await AiVision.I.ensureLoaded();
  final text = await AiVision.I.describeImage(
    image,
    prompt: prompt,
    system: _holidaySystem,
    mime: mime,
    timeout: Duration(
      seconds: PluginConfig.intOf('plugin_ai', 'timeouts.holiday', 120),
    ),
    maxTokens: PluginConfig.intOf('plugin_ai', 'maxTokens.holiday', 4096),
    // 这是「照图抄日期」不是推理题：关思考，免得推理吃光 max_tokens 只剩空 content。
    thinkingOff: true,
  );

  final out = <String, HolidayRule>{};
  for (final item in extractJsonArray(text)) {
    if (item is! Map) continue;
    final d = DateTime.tryParse('${item['date']}'.trim());
    if (d == null) continue;
    final day0 = DateTime(d.year, d.month, d.day);
    if (day0.isBefore(DateTime(start.year, start.month, start.day)) ||
        day0.isAfter(DateTime(end.year, end.month, end.day))) {
      continue;
    }
    final key = iso(day0);
    if (item['type'] == 'off') {
      out[key] = HolidayRule(date: key, type: 'off');
    } else if (item['type'] == 'follow') {
      final n = int.tryParse('${item['day']}');
      if (n != null && n >= 0 && n <= 6) {
        out[key] = HolidayRule(date: key, type: 'follow', day: n);
      }
    }
  }
  final rules = out.keys.toList()..sort();
  return [for (final k in rules) out[k]!];
}

/// 从模型输出里抠出 JSON 数组（可能被 ```json 包裹或前后带解释）。供测试直接调用。
List<dynamic> extractJsonArray(String text) {
  final cleaned = text
      .replaceAll(RegExp(r'```(?:json)?', caseSensitive: false), '')
      .trim();
  final start = cleaned.indexOf('[');
  final end = cleaned.lastIndexOf(']');
  if (start < 0 || end <= start) return const [];
  try {
    final j = jsonDecode(cleaned.substring(start, end + 1));
    return j is List ? j : const [];
  } catch (_) {
    return const [];
  }
}
