import 'dart:io';
import 'dart:typed_data';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/timetable_excel.dart';
import 'package:plugin_timetable/timetable_excel_plan.dart';

TtExcelEntry _excelRow({
  required String code,
  String courseName = '',
  String teachers = '于万钧',
  String sheet = '第18周',
  int week = 18,
  int weekday = 0,
  String place = '二教I106',
  int periodStart = 1,
  int periodEnd = 2,
  String cell = 'A18',
}) => TtExcelEntry(
  sheet: sheet,
  week: week,
  weekday: weekday,
  place: place,
  teachersRaw: teachers,
  courseName: courseName,
  code: code,
  count: 40,
  periodStart: periodStart,
  periodEnd: periodEnd,
  cell: cell,
);

TtExcelWorkbook _excelBook(List<TtExcelEntry> entries) => TtExcelWorkbook(
  sheets: [
    TtExcelSheet(
      name: entries.first.sheet,
      title: '',
      week: entries.first.week,
      entries: entries,
      notes: const [],
    ),
  ],
  skippedSheets: const [],
  notes: const [],
);

void main() {
  SemesterTt seed() {
    final tt = SemesterTt(startDate: '2026-09-07', weekCount: 20);
    for (var d = 0; d < 5; d++) {
      tt.courses.add(
        TtCourse(
          id: 'oop-$d',
          name: '面向对象程序设计课程设计',
          place: '奉贤机房',
          teachers: '于万钧',
          day: d,
          slotStart: 0,
          slotEnd: 3,
          weekType: 'all',
          weekStart: 1,
          weekEnd: 19,
          code: '2602137',
          clazz: 'OOP-01班',
        ),
      );
    }
    return tt;
  }

  late Uint8List bytes;
  late TtExcelWorkbook wb;
  setUpAll(() {
    bytes = Uint8List.fromList(
      File('test/fixtures/timetable_excel_week18.xlsx').readAsBytesSync(),
    );
    wb = readTtXlsx(bytes);
  });

  test('解析周表、合并格与教师|序号|人数|时段，不把序号当课名', () {
    expect(wb.sheets.map((s) => s.week), [17, 18, 19]);
    expect(wb.skippedSheets, contains('说明'));
    final target = wb.entries
        .where((e) => e.week == 18 && e.teachersRaw == '于万钧')
        .toList();
    expect(target, hasLength(5));
    expect(target.every((e) => e.courseName.isEmpty), isTrue);
    expect(target.every((e) => e.code == '2602137'), isTrue);
    expect(target.every((e) => e.count == 79), isTrue);
    expect(target.every((e) => e.place == '二教I106'), isTrue);
    expect(target.map((e) => e.weekday), [0, 1, 2, 3, 4]);
    expect(target.map((e) => (e.clockStartMin, e.clockEndMin)), [
      (500, 850),
      (500, 850),
      (870, 1220),
      (870, 1220),
      (750, 940),
    ]);
  });

  test('真实序号命中时不被同教师课程或同教师其他班干扰', () {
    final tt = seed();
    for (var d = 0; d < 5; d++) {
      tt.courses.add(
        TtCourse(
          id: 'other-class-$d',
          name: '面向对象程序设计课程设计',
          place: '奉贤机房',
          teachers: '于万钧',
          day: d,
          slotStart: 2,
          slotEnd: 4,
          weekType: 'all',
          weekStart: 1,
          weekEnd: 19,
          code: '2602188',
          clazz: 'OOP-02班',
        ),
      );
    }
    tt.courses.add(
      TtCourse(
        id: 'other-course',
        name: '另一门课',
        place: '',
        teachers: '于万钧',
        day: 5,
        slotStart: 0,
        slotEnd: 1,
        weekType: 'all',
        weekStart: 1,
        weekEnd: 20,
      ),
    );
    final plan = buildTtExcelPlan(tt, wb);
    expect(plan.groups, hasLength(1));
    final g = plan.groups.single;
    expect(g.targetWeek, 18);
    expect(g.courseName, '面向对象程序设计课程设计');
    expect(g.courseTeachers, '于万钧');
    expect(g.officialCode, '2602137');
    expect(g.officialClass, 'OOP-01班');
    expect(g.variants.every((c) => c.code == '2602137'), isTrue);
    expect(g.rows, hasLength(5));
    expect(g.originals, hasLength(5));
    expect(g.originals.every((l) => l.id.startsWith('oop-')), isTrue);
    expect(g.warnings, isEmpty);
    expect(plan.ambiguous, isEmpty);
    expect(plan.ignored, isNotEmpty, reason: '全校其他教师与学生本人无关');
  });

  test('确认只停匹配教学班并沿用其真实标识，另一班第18周保持原样', () {
    final tt = seed();
    for (var d = 0; d < 5; d++) {
      tt.courses.add(
        TtCourse(
          id: 'other-class-$d',
          name: '面向对象程序设计课程设计',
          place: '奉贤机房',
          teachers: '于万钧',
          day: d,
          slotStart: 2,
          slotEnd: 4,
          weekType: 'all',
          weekStart: 1,
          weekEnd: 19,
          code: '2602188',
          clazz: 'OOP-02班',
        ),
      );
    }
    final plan = buildTtExcelPlan(tt, wb);
    final g = plan.groups.single;
    final set = buildTtExcelChanges(
      tt: tt,
      fileName: '机房课表.xlsx',
      fingerprint: 'classes',
      plan: plan,
      selectedOldKeys: g.originals.map((o) => o.lessonKey).toSet(),
      selectedRowIds: g.rows.map((e) => '${g.key}|${e.cell}').toSet(),
    );
    expect(set.changes, hasLength(5));
    expect(set.changes.every((c) => c.kind == 'replace'), isTrue);
    expect(set.changes.every((c) => c.code == '2602137'), isTrue);
    expect(set.changes.every((c) => c.clazz == 'OOP-01班'), isTrue);
    expect(set.changes.every((c) => c.excelCode == '2602137'), isTrue);
    expect(
      set.changes
          .where((c) => c.source != null)
          .every((c) => c.source!.courseId.startsWith('oop-')),
      isTrue,
    );
    tt.courseChangeGroups.add(set.group);
    tt.courseChanges.addAll(set.changes);
    final w18 = ttProjectLessons(tt).where((l) => l.week == 18).toList();
    final adjusted = w18.where((l) => l.adjusted).toList();
    expect(adjusted, hasLength(5));
    expect(adjusted.every((l) => l.code == '2602137'), isTrue);
    expect(adjusted.every((l) => l.clazz == 'OOP-01班'), isTrue);
    final other = w18.where((l) => l.code == '2602188' && !l.adjusted).toList();
    expect(other, hasLength(5));
    expect(other.every((l) => l.clazz == 'OOP-02班'), isTrue);
  });

  test('表内序号仅属于同教师其他教学班时忽略，不降级按教师匹配', () {
    final tt = seed();
    for (final c in tt.courses) {
      c.code = '2602188';
      c.clazz = 'OOP-02班';
    }
    final plan = buildTtExcelPlan(tt, wb);
    expect(plan.groups, isEmpty);
    expect(plan.ambiguous, isEmpty);
    expect(plan.ignored.where((s) => s.contains('班级标识不一致')), isNotEmpty);
  });

  test('确认后一周换日换时，其他周原课次不动，撤销可恢复', () {
    final tt = seed();
    final plan = buildTtExcelPlan(tt, wb);
    final g = plan.groups.single;
    final oldKeys = g.originals.map((o) => o.lessonKey).toSet();
    final rowIds = g.rows.map((e) => '${g.key}|${e.cell}').toSet();
    final set = buildTtExcelChanges(
      tt: tt,
      fileName: '机房课表.xlsx',
      fingerprint: 'fixture',
      plan: plan,
      selectedOldKeys: oldKeys,
      selectedRowIds: rowIds,
    );
    tt.courseChangeGroups.add(set.group);
    tt.courseChanges.addAll(set.changes);
    expect(set.changes, hasLength(5));
    expect(set.changes.every((c) => c.kind == 'replace'), isTrue);
    expect(set.changes.every((c) => c.excelCode == '2602137'), isTrue);
    final lessons = ttProjectLessons(tt);
    final w18 = lessons.where((l) => l.week == 18 && l.adjusted).toList();
    expect(w18, hasLength(5));
    expect(w18.map((l) => l.columnDay), [0, 1, 2, 3, 4]);
    expect(w18.map((l) => (l.startMin, l.endMin)), [
      (500, 850),
      (500, 850),
      (870, 1220),
      (870, 1220),
      (750, 940),
    ]);
    expect(w18.every((l) => l.place == '二教I106'), isTrue);
    expect(w18.every((l) => l.name == '面向对象程序设计课程设计'), isTrue);
    expect(w18.every((l) => l.teachers == '于万钧'), isTrue);
    for (final w in [1, 17, 19]) {
      final base = lessons.where(
        (l) => l.week == w && l.name.contains('面向对象') && !l.adjusted,
      );
      expect(base, hasLength(5), reason: '第 $w 周仍是五节原课');
      expect(base.every((l) => l.startMin == 500 && l.endMin == 710), isTrue);
    }
    // 原 JSON 无损往返。
    tt.events.add(
      TtEvent(
        id: 'e',
        name: '既有日程',
        date: '2026-12-01',
        start: '09:00',
        end: '10:00',
      ),
    );
    final back = SemesterTt.fromJson(tt.toJson());
    expect(back.courseChangeGroups.single.name, '机房课表.xlsx');
    expect(back.courseChanges, hasLength(5));
    expect(back.events.single.name, '既有日程');
    // 撤销只删调整，不反向修改基础课。
    back.courseChanges.clear();
    back.courseChangeGroups.clear();
    final restored = ttProjectLessons(
      back,
    ).where((l) => l.week == 18 && l.name.contains('面向对象')).toList();
    expect(restored, hasLength(5));
    expect(restored.every((l) => l.startMin == 500 && l.endMin == 710), isTrue);
  });

  test('周五移到更早的周一也能生效；失去原课的调整不套到别的课', () {
    final tt = seed();
    final bare = ttProjectLessons(tt);
    final fri = bare.firstWhere((l) => l.week == 18 && l.columnDay == 4);
    final monday = TimetableStore.dateOfWeekDay(tt.startDate, 18, 0);
    tt.courseChanges.add(
      TtCourseChange(
        id: 'move-earlier',
        groupId: 'manual',
        kind: 'replace',
        sourceDate: fri.dateISO,
        source: TtCourseRef.of(fri),
        targetDate: TimetableStore.iso(monday),
        startMin: 500,
        endMin: 850,
        name: fri.name,
        teachers: fri.teachers,
        place: fri.place,
      ),
    );
    final moved = ttProjectLessons(
      tt,
    ).where((l) => l.adjustmentId == 'move-earlier');
    expect(moved, hasLength(1));
    expect(moved.single.columnDay, 0);
    expect(moved.single.sourceDate, fri.dateISO);
    tt.courses.removeWhere((c) => c.id == fri.id);
    expect(
      ttProjectLessons(tt).where((l) => l.adjustmentId == 'move-earlier'),
      isEmpty,
      reason: '身份对不上就是孤儿，不改其他课程',
    );
  });

  test('表内序号可命中官方教学班标识，兼容全角、空白、前导零与多教师名单', () {
    final tt = SemesterTt(startDate: '2026-09-07', weekCount: 20);
    tt.courses.add(
      TtCourse(
        id: 'clazz-serial',
        name: '机房课程设计',
        place: '奉贤机房',
        teachers: '李四、于万钧',
        day: 0,
        slotStart: 0,
        slotEnd: 1,
        weekType: 'all',
        weekStart: 1,
        weekEnd: 19,
        clazz: '２６０２１３７',
      ),
    );
    final wb = _excelBook([_excelRow(code: ' 02602137 ', teachers: '于万钧')]);
    final plan = buildTtExcelPlan(tt, wb);
    final g = plan.groups.single;
    expect(g.officialCode, isEmpty);
    expect(g.officialClass, '２６０２１３７');
    expect(g.rows, hasLength(1));
    expect(g.originals.single.id, 'clazz-serial');
    expect(plan.ambiguous, isEmpty);
  });

  test('同一官方代码下有多个教学班：教师可区分才采用，否则歧义', () {
    SemesterTt make(String otherTeacher) {
      final tt = SemesterTt(startDate: '2026-09-07', weekCount: 20);
      tt.courses.addAll([
        TtCourse(
          id: 'a',
          name: '面向对象程序设计课程设计',
          place: '奉贤机房',
          teachers: '于万钧',
          day: 0,
          slotStart: 0,
          slotEnd: 3,
          weekType: 'all',
          weekStart: 1,
          weekEnd: 19,
          code: '2602137',
          clazz: 'OOP-01班',
        ),
        TtCourse(
          id: 'b',
          name: '面向对象程序设计课程设计',
          place: '奉贤机房',
          teachers: otherTeacher,
          day: 1,
          slotStart: 0,
          slotEnd: 3,
          weekType: 'all',
          weekStart: 1,
          weekEnd: 19,
          code: '2602137',
          clazz: 'OOP-02班',
        ),
      ]);
      return tt;
    }

    final amb = buildTtExcelPlan(make('于万钧'), wb);
    expect(amb.groups, isEmpty);
    expect(amb.ambiguous, isNotEmpty);

    final plan = buildTtExcelPlan(make('张三'), wb);
    final g = plan.groups.single;
    expect(g.officialClass, 'OOP-01班');
    expect(g.variants.single.id, 'a');
    expect(g.originals.single.id, 'a');
    expect(plan.ambiguous, isEmpty);
  });

  test('无表内序号或旧式记录：唯一才回退，多班不折叠', () {
    final tt = SemesterTt(startDate: '2026-09-07', weekCount: 20);
    for (final code in ['2602137', '2602188']) {
      tt.courses.add(
        TtCourse(
          id: 'class-$code',
          name: '面向对象程序设计课程设计',
          place: '奉贤机房',
          teachers: '于万钧',
          day: 0,
          slotStart: 0,
          slotEnd: 3,
          weekType: 'all',
          weekStart: 1,
          weekEnd: 19,
          code: code,
          clazz: 'OOP-$code班',
        ),
      );
    }
    final unnamed = _excelBook([
      _excelRow(code: '', courseName: '面向对象程序设计课程设计', teachers: '于万钧'),
    ]);
    final amb = buildTtExcelPlan(tt, unnamed);
    expect(amb.groups, isEmpty);
    expect(amb.ambiguous, isNotEmpty);

    tt.courses.removeLast();
    final one = buildTtExcelPlan(tt, unnamed);
    expect(one.groups.single.officialCode, '2602137');
    expect(one.groups.single.originals.single.id, 'class-2602137');

    final legacy = SemesterTt(startDate: '2026-09-07', weekCount: 20);
    legacy.courses.add(
      TtCourse(
        id: 'manual',
        name: '面向对象程序设计课程设计',
        place: '奉贤机房',
        teachers: '于万钧',
        day: 0,
        slotStart: 0,
        slotEnd: 3,
        weekType: 'all',
        weekStart: 1,
        weekEnd: 19,
      ),
    );
    final old = buildTtExcelPlan(legacy, wb);
    expect(old.groups.single.primary.id, 'manual');
    expect(old.groups.single.officialCode, isEmpty);
    expect(old.groups.single.originals.single.id, 'manual');
  });
}
