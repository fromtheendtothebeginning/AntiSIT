import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_text.dart';

/// 一天中的分钟 → 'HH:mm'。
String icsHhmm(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

/// 解析结果 → 可导入的日程：学期范围外丢掉，与已有日程重复的丢掉，并给出跳过原因。
({List<TtEvent> items, String summary}) planIcsImport(
  List<IcsEvent> parsed,
  SemesterTt tt,
) {
  final start = DateTime.tryParse(tt.startDate);
  final end = start?.add(Duration(days: tt.weekCount.clamp(1, 40) * 7));
  // 去重键走 TtEvent.dedupeKey：老数据（date 空 = 每周）也算得出来，重复日程带重复类型。
  final keys = {for (final e in tt.events) e.dedupeKey};
  final items = <TtEvent>[];
  var outside = 0, dup = 0, simplified = 0;
  for (final e in parsed) {
    if (e.simplified) simplified++;
    final d = e.date;
    if (d != null &&
        start != null &&
        end != null &&
        (d.isBefore(start) || !d.isBefore(end))) {
      outside++;
      continue;
    }
    final date = d == null ? '' : TimetableStore.iso(d);
    final start2 = icsHhmm(e.startMin);
    final end2 = icsHhmm(e.endMin);
    final name = e.summary.trim().isEmpty
        ? tts('icsImport.unnamed')
        : e.summary.trim();
    final ev = TtEvent(
      id: TimetableStore.genId(),
      name: name,
      place: e.location,
      date: date,
      day: e.weekday,
      start: start2,
      end: end2,
      note: [
        if (e.allDay) tts('icsImport.allDay'),
        if (e.description.isNotEmpty) e.description,
      ].join('\n'),
      // 重复日程：保留原文件的重复规则与起止，落成课表里的重复日程。
      repeat: d == null ? e.repeat : TtEvent.repeatNone,
      repeatStart: d == null ? e.repeatStart : '',
      repeatEnd: d == null ? e.repeatEnd : '',
    );
    if (!keys.add(ev.dedupeKey)) {
      dup++;
      continue;
    }
    items.add(ev);
  }
  final extras = [
    if (outside > 0) tts('icsImport.outside', [outside]),
    if (dup > 0) tts('icsImport.dup', [dup]),
    if (simplified > 0) tts('icsImport.simplified', [simplified]),
  ];
  return (
    items: items,
    summary: [
      tts('icsImport.total', [parsed.length]),
      if (items.isNotEmpty)
        tts('icsImport.willImport', [items.length])
      else
        tts('icsImport.nothing'),
      if (extras.isNotEmpty) tts('icsImport.skipped', [extras.join('；')]),
      tts('icsImport.note'),
    ].join('\n'),
  );
}

/// 写临时文件再交给系统分享（Android / iOS 上是存文件 / 发给别人 / 导入日历）。
Future<void> shareIcsFile(String text, String fileName) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(utf8.encode(text)); // .ics 用 UTF-8
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'text/calendar')],
      subject: tts('icsExport.calendarName'),
    ),
  );
}

/// 复制文本到剪贴板；失败返回 false。
Future<bool> copyTextToClipboard(String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  } catch (_) {
    return false;
  }
}
