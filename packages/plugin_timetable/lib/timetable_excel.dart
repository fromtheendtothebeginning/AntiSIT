import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// 读取学校排课表时面向用户说明的错误；不包含文件里的原始行内容。
class TtXlsxException implements Exception {
  TtXlsxException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Excel 中一条机房／教室占用安排。名称可能为空（表里只给教师和课程序号）。
class TtExcelEntry {
  TtExcelEntry({
    required this.sheet,
    required this.week,
    required this.weekday,
    required this.place,
    required this.teachersRaw,
    required this.courseName,
    required this.code,
    required this.count,
    required this.periodStart,
    required this.periodEnd,
    this.clockStartMin,
    this.clockEndMin,
    required this.cell,
    this.timeFromToken = false,
  });

  final String sheet;
  final int week;
  final int weekday;
  final String place;
  final String teachersRaw;
  final String courseName;
  final String code;
  final int count;
  final int periodStart; // 1 起，含
  final int periodEnd;
  final int? clockStartMin;
  final int? clockEndMin;
  final String cell;
  final bool timeFromToken;

  List<String> get teachers => teachersRaw
      .split(RegExp(r'[、,，;；\s]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  int startMin(List<String> starts, List<String> ends) {
    if (clockStartMin != null) return clockStartMin!;
    final ss = starts.map(_hm).toList();
    final i = (periodStart - 1).clamp(0, ss.length - 1);
    return _valid ? ss[i] : 0;
  }

  int endMin(List<String> starts, List<String> ends) {
    if (clockEndMin != null) return clockEndMin!;
    final ss = starts.map(_hm).toList();
    final ee = ends.map(_hm).toList();
    final i = (periodStart - 1).clamp(0, ss.length - 1);
    final j = (periodEnd - 1).clamp(i, ee.length - 1);
    return _valid ? ee[j] : 0;
  }

  bool get hasClock => clockStartMin != null && clockEndMin != null;
  bool get _valid => !hasClock || clockEndMin! > clockStartMin!;
}

class TtExcelSheet {
  TtExcelSheet({
    required this.name,
    required this.title,
    required this.week,
    required this.entries,
    required this.notes,
  });
  final String name;
  final String title;
  final int week;
  final List<TtExcelEntry> entries;
  final List<String> notes;
}

class TtExcelWorkbook {
  TtExcelWorkbook({
    required this.sheets,
    required this.skippedSheets,
    required this.notes,
  });
  final List<TtExcelSheet> sheets;
  final List<String> skippedSheets;
  final List<String> notes;

  List<TtExcelEntry> get entries => [for (final s in sheets) ...s.entries];
}

int _hm(String s) {
  final p = s.split(':');
  return (int.tryParse(p.first) ?? 0) * 60 +
      (p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
}

String _clean(v) => v.replaceAll(RegExp(r'\r\n?'), '\n').trim();

class _Cell {
  _Cell(
    this.v,
    this.anchor,
    this.minCol,
    this.maxCol,
    this.minRow,
    this.maxRow,
  );
  final String v;
  final String anchor;
  final int minCol;
  final int maxCol;
  final int minRow;
  final int maxRow;
}

int _colOf(String letters) {
  var n = 0;
  for (final c in letters.codeUnits) {
    if (c < 65 || c > 90) continue;
    n = n * 26 + c - 64;
  }
  return n - 1; // 0 起
}

({int row, int col})? _refOf(String ref) {
  final m = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(ref.trim());
  if (m == null) return null;
  return (row: int.tryParse(m.group(2)!) ?? 0, col: _colOf(m.group(1)!));
}

String _normalizePath(String target) {
  var t = target.trim().replaceAll('\\', '/');
  if (t.startsWith('/')) return t.substring(1);
  if (t.startsWith('xl/')) return t;
  return 'xl/$t';
}

/// 读取 OOXML 工作簿。只认静态单元格文本；不执行公式、不读宏。
TtExcelWorkbook readTtXlsx(
  Uint8List bytes, {
  int maxFileBytes = 10 * 1024 * 1024,
  int maxUncompressedBytes = 40 * 1024 * 1024,
  int maxEntries = 512,
  int maxSheets = 40,
  int maxCellsPerSheet = 30000,
}) {
  if (bytes.length > maxFileBytes) {
    throw TtXlsxException('文件过大，仅支持 10 MB 以内的课表');
  }
  if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4b) {
    throw TtXlsxException('不是有效的 .xlsx 文件');
  }
  Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw TtXlsxException('文件损坏、已加密或不是标准 .xlsx');
  }
  final files = <String, ArchiveFile>{};
  var total = 0;
  for (final f in zip.files) {
    if (!f.isFile) continue;
    total += f.size;
    if (zip.files.length > maxEntries || total > maxUncompressedBytes) {
      throw TtXlsxException('文件解压后过大，已停止读取');
    }
    files[f.name.replaceAll('\\', '/').toLowerCase()] = f;
  }
  String textOf(String path, {bool required = true}) {
    final f = files[path.toLowerCase()];
    if (f == null) {
      if (required) throw TtXlsxException('工作簿缺少必需部件：$path');
      return '';
    }
    try {
      final data = f.readBytes();
      if (data == null) throw const FormatException();
      return utf8.decode(data, allowMalformed: false);
    } catch (_) {
      throw TtXlsxException('工作簿内容无法读取：$path');
    }
  }

  if (files.containsKey('xl/vbaproject.bin')) {
    throw TtXlsxException('不支持带宏的表格，请另存为普通 .xlsx');
  }
  XmlDocument parse(String text, String label) {
    try {
      return XmlDocument.parse(text);
    } catch (_) {
      throw TtXlsxException('表格结构损坏：$label');
    }
  }

  final wb = parse(textOf('xl/workbook.xml'), 'workbook.xml');
  final relDoc = parse(
    textOf('xl/_rels/workbook.xml.rels'),
    'workbook.xml.rels',
  );
  final rels = <String, String>{};
  for (final e in relDoc.descendants.whereType<XmlElement>()) {
    if (e.name.local != 'Relationship') continue;
    final id = e.getAttribute('Id');
    final target = e.getAttribute('Target');
    if (id != null && target != null) rels[id] = _normalizePath(target);
  }
  final sharedStrings = <String>[];
  final sstPath = files.containsKey('xl/sharedstrings.xml')
      ? 'xl/sharedStrings.xml'
      : '';
  if (sstPath.isNotEmpty) {
    final sst = parse(textOf(sstPath), 'sharedStrings.xml');
    for (final si in sst.descendants.whereType<XmlElement>()) {
      if (si.name.local != 'si') continue;
      sharedStrings.add(
        si.descendants
            .whereType<XmlElement>()
            .where((t) => t.name.local == 't')
            .map((t) => t.innerText)
            .join(),
      );
    }
  }

  final sheets = <TtExcelSheet>[];
  final skipped = <String>[];
  final notes = <String>[];
  var sheetCount = 0;
  for (final sheet in wb.descendants.whereType<XmlElement>()) {
    if (sheet.name.local != 'sheet') continue;
    sheetCount++;
    if (sheetCount > maxSheets) throw TtXlsxException('工作表过多，已停止读取');
    final name = sheet.getAttribute('name')?.trim() ?? '';
    final state = sheet.getAttribute('state') ?? 'visible';
    final rid = sheet.attributes
        .where((a) => a.name.local == 'id' && a.name.prefix == 'r')
        .map((a) => a.value)
        .firstOrNull;
    final path = rid == null ? null : rels[rid];
    if (state == 'hidden' || state == 'veryHidden') {
      skipped.add('$name（隐藏表）');
      continue;
    }
    final weekMatch = RegExp(r'^第\s*(\d+)\s*周$').firstMatch(name);
    if (weekMatch == null) {
      skipped.add(name.isEmpty ? '未命名工作表' : name);
      continue;
    }
    final week = int.parse(weekMatch.group(1)!);
    if (week < 1 ||
        week > 60 ||
        path == null ||
        !files.containsKey(path.toLowerCase())) {
      skipped.add('$name（结构不完整）');
      continue;
    }
    final doc = parse(textOf(path), name);
    final cells = <String, _Cell>{};
    final merges = <String, (int, int, int, int, String)>{}; // anchor -> range
    for (final m in doc.descendants.whereType<XmlElement>()) {
      if (m.name.local != 'mergeCell') continue;
      final ref = m.getAttribute('ref');
      if (ref == null) continue;
      final p = ref.split(':');
      final a = p.isNotEmpty ? _refOf(p[0]) : null;
      final b = p.length > 1 ? _refOf(p[1]) : a;
      if (a == null || b == null) continue;
      final anchor =
          '${String.fromCharCode(65 + (a.col ~/ 26).clamp(0, 25))}${String.fromCharCode(65 + a.col % 26)}${a.row}';
      merges[anchor] = (a.row, a.col, b.row, b.col, ref);
    }
    var cellCount = 0;
    for (final row in doc.descendants.whereType<XmlElement>()) {
      if (row.name.local != 'row') continue;
      for (final c in row.children.whereType<XmlElement>()) {
        if (c.name.local != 'c') continue;
        cellCount++;
        if (cellCount > maxCellsPerSheet) {
          throw TtXlsxException('$name：单元格过多，已停止读取');
        }
        final ref = c.getAttribute('r') ?? '';
        final pos = _refOf(ref);
        if (pos == null) continue;
        final t = c.getAttribute('t');
        String? v;
        if (t == 'inlineStr') {
          v = c.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local == 't')
              .map((e) => e.innerText)
              .join();
        } else {
          final ve = c.children
              .whereType<XmlElement>()
              .where((e) => e.name.local == 'v')
              .firstOrNull;
          final raw = ve?.innerText;
          if (raw != null) {
            if (t == 's') {
              final i = int.tryParse(raw);
              v = i != null && i >= 0 && i < sharedStrings.length
                  ? sharedStrings[i]
                  : null;
            } else if (t == 'b') {
              v = raw == '1' ? 'TRUE' : 'FALSE';
            } else {
              v = raw.endsWith('.0') && double.tryParse(raw) != null
                  ? raw.substring(0, raw.length - 2)
                  : raw;
            }
          }
        }
        if (v == null) continue;
        final clean = _clean(v);
        if (clean.isEmpty) continue;
        var minR = pos.row, maxR = pos.row, minC = pos.col, maxC = pos.col;
        var anchor = ref;
        for (final entry in merges.entries) {
          final (r, c0, r2, c2, _) = entry.value;
          if (pos.row < r || pos.row > r2 || pos.col < c0 || pos.col > c2) {
            continue;
          }
          minR = r;
          maxR = r2;
          minC = c0;
          maxC = c2;
          anchor = entry.key;
          break;
        }
        cells['${pos.row}:${pos.col}'] = _Cell(
          clean,
          anchor,
          minC,
          maxC,
          minR,
          maxR,
        );
      }
    }

    // 把横向合并/实际值复制到覆盖列；读取时只看锚点，避免重复算课。
    _Cell? at(int r, int c) => cells['$r:$c'];
    String? weekdayOf(String v) {
      final s = v.replaceAll(RegExp(r'\s+'), '');
      const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
      for (var i = 0; i < names.length; i++) {
        if (s == names[i] || s == '星期${names[i].substring(1)}') return '$i';
      }
      return null;
    }

    var headerRow = 0;
    final days = <(int from, int to, int day)>{};
    for (var r = 1; r <= 12 && headerRow == 0; r++) {
      final rowCells = cells.values
          .where((c) => c.minRow == r && c.anchor.endsWith('$r'))
          .toList();
      final found = <(int, int, int)>{};
      final seen = <String>{};
      for (final c in rowCells) {
        if (!seen.add(c.anchor)) continue;
        final d = weekdayOf(c.v);
        if (d != null) found.add((c.minCol, c.maxCol, int.parse(d)));
      }
      if (found.length >= 3) {
        headerRow = r;
        days.addAll(found);
      }
    }
    if (headerRow == 0) {
      skipped.add('$name（未找到星期表头）');
      continue;
    }
    final dayList = days.toList()..sort((a, b) => a.$1.compareTo(b.$1));

    var periodRow = 0;
    final periodText = <int, (int start, int end)>{};
    for (var r = headerRow + 1; r <= headerRow + 4 && r <= 12; r++) {
      final rowCells = cells.values
          .where((c) => c.minRow == r && c.maxRow == r)
          .toList();
      final seen = <String>{};
      final found = <int, (int, int)>{};
      for (final c in rowCells) {
        if (!seen.add(c.anchor)) continue;
        final m = RegExp(
          r'^(\d+)\s*[-–—~～至]\s*(\d+)\s*节$',
        ).firstMatch(c.v.replaceAll(RegExp(r'\s+'), ''));
        if (m == null) continue;
        final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
        if (a < 1 || b < a || b > 20) continue;
        for (var col = c.minCol; col <= c.maxCol; col++) {
          found[col] = (a, b);
        }
      }
      if (found.length >= 5) {
        periodRow = r;
        periodText.addAll(found);
        break;
      }
    }
    if (periodRow == 0) {
      skipped.add('$name（未找到节次表头）');
      continue;
    }

    // 时段带（如“课设早班（8:20-14:10）”）只作缺省时间；它仅覆盖部分列。
    final bands = <int, (int, int)>{};
    for (var r = periodRow + 1; r <= periodRow + 2; r++) {
      final rowCells = cells.values
          .where((c) => c.minRow == r && c.maxRow == r)
          .toList();
      final seen = <String>{};
      for (final c in rowCells) {
        if (!seen.add(c.anchor)) continue;
        final m = RegExp(
          r'(d{1,2})[:：](d{2})s*[-–—~～至]s*(d{1,2})[:：](d{2})',
        ).firstMatch(c.v);
        if (m == null || c.v.contains('|') || c.v.contains('｜')) continue;
        final a = int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
        final b = int.parse(m.group(3)!) * 60 + int.parse(m.group(4)!);
        if (a < 0 || b <= a || b > 23 * 60 + 59) continue;
        for (var col = c.minCol; col <= c.maxCol; col++) {
          bands[col] = (a, b);
        }
      }
      if (bands.isNotEmpty) break;
    }

    final entries = <TtExcelEntry>[];
    final sheetNotes = <String>[];
    // 每个教室锚点只处理一次；按数据行向下。
    final handled = <String>{};
    for (var r = headerRow + 1; r <= 2000; r++) {
      final rowHas = cells.values.any(
        (c) => c.minRow == r || c.maxRow == r || c.minRow == r,
      );
      if (!rowHas) continue;
      // 地点：本行或向上最近的教室列值。
      String room = '';
      String building = '';
      for (var rr = r; rr >= headerRow + 1 && room.isEmpty; rr--) {
        final seen = <String>{};
        for (final c in cells.values.where(
          (c) => c.minRow == rr && c.maxRow == rr && c.minCol <= 1,
        )) {
          if (!seen.add(c.anchor)) continue;
          final s = c.v.split('\n').first.trim();
          if (s.isEmpty || s.contains('|')) continue;
          if (c.minCol <= 0) building = s;
          if (c.minCol <= 1) room = s;
        }
      }
      for (var rr = r; rr >= headerRow + 1 && building.isEmpty; rr--) {
        final hit = cells.values
            .where(
              (c) =>
                  c.minRow == rr &&
                  c.maxRow == rr &&
                  c.minCol == 0 &&
                  !c.v.contains('|'),
            )
            .firstOrNull;
        if (hit != null) building = hit.v.split('\n').first.trim();
      }
      var place = room.replaceAll(RegExp(r'[\s　]*(?:[（(]\d+座[）)])'), '').trim();
      if (place.isEmpty) continue;
      if (building.isNotEmpty && !place.startsWith(building)) {
        place = '$building$place';
      }

      for (final (from, to, dayIndex) in dayList) {
        final rowSegs = <(String, int, int, String)>[];
        for (var col = from; col <= to; col++) {
          final c = at(r, col);
          if (c == null) continue;
          if (!c.v.contains('|') && !c.v.contains('｜')) continue;
          if (!c.anchor.endsWith('$r') && c.minRow != r) continue;
          final ref = c.anchor;
          if (handled.contains('$r|$ref')) continue;
          rowSegs.add((c.v, c.minCol, c.maxCol, ref));
        }
        // 实表中一格课程常横跨相邻未合并的三列且重复同一文本，合成一节。
        final coalesced = <(String, int, int, String)>[];
        for (final seg in rowSegs) {
          if (coalesced.isNotEmpty &&
              coalesced.last.$1 == seg.$1 &&
              seg.$2 <= coalesced.last.$3 + 1) {
            final prev = coalesced.removeLast();
            coalesced.add((prev.$1, prev.$2, seg.$3, prev.$4));
          } else {
            coalesced.add(seg);
          }
        }
        for (final (raw, c0, c1, anchor) in coalesced) {
          if (!handled.add('$r|$anchor')) continue;
          final parsed = _parseCell(raw);
          if (parsed == null) {
            sheetNotes.add('$name $anchor：无法识别课程格，已跳过');
            continue;
          }
          // 仅合并格锚点或同文本合并后的覆盖列决定时间。
          // 显式时刻 > 格内节次 > 时段带 > 表头节次。
          int? cs, ce;
          var fromToken = false;
          final tok = parsed[_time]!;
          final cm = RegExp(
            r'(\d{1,2})[:：](\d{2})\s*[-–—~～至]\s*(\d{1,2})[:：](\d{2})',
          ).firstMatch(tok);
          final pm = RegExp(r'(\d+)\s*[-–—~～至]\s*(\d+)\s*节').firstMatch(tok);
          var pStart = 99, pEnd = 0;
          for (var col = c0; col <= c1; col++) {
            final p = periodText[col];
            if (p != null) {
              if (p.$1 < pStart) pStart = p.$1;
              if (p.$2 > pEnd) pEnd = p.$2;
            }
          }
          if (cm != null) {
            cs = int.parse(cm.group(1)!) * 60 + int.parse(cm.group(2)!);
            ce = int.parse(cm.group(3)!) * 60 + int.parse(cm.group(4)!);
            fromToken = true;
          } else if (pm != null) {
            pStart = int.parse(pm.group(1)!);
            pEnd = int.parse(pm.group(2)!);
          } else {
            final b = bands[c0];
            var same = b != null;
            for (var col = c0 + 1; col <= c1 && same; col++) {
              same = bands[col] == b;
            }
            if (same) {
              cs = b!.$1;
              ce = b.$2;
              fromToken = true;
            }
          }
          if (pStart > pEnd) {
            sheetNotes.add('$name $anchor：缺少节次信息，已跳过');
            continue;
          }
          if (cs != null && (ce == null || ce <= cs || ce > 23 * 60 + 59)) {
            sheetNotes.add('$name $anchor：时间安排无效，已跳过');
            continue;
          }
          entries.add(
            TtExcelEntry(
              sheet: name,
              week: week,
              weekday: dayIndex,
              place: place,
              teachersRaw: parsed[_teachers]!,
              courseName: parsed[_name]!,
              code: parsed[_code]!,
              count: int.tryParse(parsed[_count]!.replaceAll('人', '')) ?? 0,
              periodStart: pStart.clamp(1, 20),
              periodEnd: pEnd.clamp(1, 20),
              clockStartMin: cs,
              clockEndMin: ce,
              cell: anchor,
              timeFromToken: fromToken,
            ),
          );
        }
      }
    }
    final titleCell = cells['1:0']?.v ?? '';
    sheets.add(
      TtExcelSheet(
        name: name,
        title: titleCell.split('\n').first,
        week: week,
        entries: entries,
        notes: sheetNotes,
      ),
    );
    notes.addAll(sheetNotes);
  }
  if (sheets.isEmpty) {
    throw TtXlsxException('没有找到「第N周」课程表，请确认选择的是机房或课程安排表');
  }
  sheets.sort((a, b) => a.week.compareTo(b.week));
  return TtExcelWorkbook(sheets: sheets, skippedSheets: skipped, notes: notes);
}

const _time = 'time';
const _teachers = 'teachers';
const _name = 'name';
const _code = 'code';
const _count = 'count';

Map<String, String>? _parseCell(String raw) {
  final parts = raw
      .split(RegExp(r'[|｜]'))
      .map((s) => s.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((s) => s.isNotEmpty)
      .toList();
  if (parts.length < 2) return null;
  var time = '';
  if (parts.length >= 4 &&
      RegExp(r'[:：]|\d+\s*[-–—~～至]\s*\d+\s*节').hasMatch(parts.last)) {
    time = parts.removeLast();
  }
  if (parts.length < 2 || parts.length > 3) return null;
  final a = parts[0];
  final b = parts.length > 1 ? parts[1] : '';
  final c = parts.length > 2 ? parts[2] : '';
  final secondIsCode = RegExp(r'^\d{4,}$').hasMatch(b);
  if (secondIsCode) {
    // 教师|课程序号|人数，课名不在表里。
    return {_time: time, _teachers: a, _name: '', _code: b, _count: c};
  }
  return {_time: time, _teachers: b, _name: a, _code: '', _count: c};
}
