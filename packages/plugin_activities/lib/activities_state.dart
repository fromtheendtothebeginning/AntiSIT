import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'activities_text.dart';

/// 报名窗口状态：按本机时间对 bm_start / bm_end 判断。
enum ActivityState { signing, upcoming, ended }

/// 报名按钮的不可报名状态：学校已明确给出原因（名额满 / 资格不符）。
enum SignupBlock { full, ineligible }

/// 活动快照的报名窗口状态。
ActivityState activityStateOf(Map<String, dynamic> a) {
  DateTime? p(dynamic s) {
    final str = s?.toString() ?? '';
    return str.isEmpty ? null : DateTime.tryParse(str.replaceAll(' ', 'T'));
  }

  final now = DateTime.now();
  final bs = p(a['bm_start']);
  final be = p(a['bm_end']);
  if (bs != null && now.isBefore(bs)) return ActivityState.upcoming;
  if (be != null && now.isAfter(be)) return ActivityState.ended;
  return ActivityState.signing;
}

/// 状态的展示文案。
String activityStateText(ActivityState s) => switch (s) {
  ActivityState.signing => act('state.signingUp'),
  ActivityState.upcoming => act('state.signupSoon'),
  ActivityState.ended => act('state.ended'),
};

/// 状态的展示颜色。
Color activityStateColor(ActivityState s) => switch (s) {
  ActivityState.signing => SemColors.success,
  ActivityState.upcoming => SemColors.accent,
  ActivityState.ended => SemColors.textMuted,
};

/// 卡片状态胶囊文案：报名中且名额已满时显示「已人满」。
String marketStateText(Map<String, dynamic> a) {
  final st = activityStateOf(a);
  return st == ActivityState.signing && isFullSignup(a)
      ? act('state.full')
      : activityStateText(st);
}

/// 卡片状态胶囊颜色。
Color marketStateColor(Map<String, dynamic> a) {
  final st = activityStateOf(a);
  return st == ActivityState.signing && isFullSignup(a)
      ? SemColors.danger
      : activityStateColor(st);
}

/// 校区胶囊文字；「未标注」（学校没写校区）返回空串，调用方据此不画胶囊。
String campusTagOf(Map a) {
  final c = '${a['campus'] ?? ''}'.trim();
  // 「未标注」是学校原文字段值，不是界面文案：这里照原文比对，别跟着翻译走。
  return c.isEmpty || c == '未标注' || c == 'null' ? '' : c;
}

/// 「大类 · 小类」：缺哪项就不显示哪项，两个都没有返回空串（不画这一行）。
String categoryTextOf(Map a) => [
  '${a['dlmc'] ?? ''}'.trim(),
  '${a['lbmc'] ?? ''}'.trim(),
].where((s) => s.isNotEmpty && s != 'null').join(' · ');

/// 活动时间的短展示：取「MM-DD HH:MM」，短于 16 位时原样返回。
String shortTimeText(Object? s) {
  final str = '$s';
  return str.length >= 16 ? str.substring(5, 16) : str;
}

/// 学校报名失败文案 → 按钮状态。识别不出返回 null（保持原来的错误弹窗）。
SignupBlock? signupBlockOfError(String msg) {
  // 学校给的拒绝原因只有中文原文，这里按关键词归类（词表在 assets/i18n/zh.json）。
  if (RegExp(act('state.fullPattern')).hasMatch(msg)) return SignupBlock.full;
  if (RegExp(act('state.eligiblePattern')).hasMatch(msg)) return SignupBlock.ineligible;
  return null;
}
