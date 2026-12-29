import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/timetable_excel.dart';
import 'package:plugin_timetable/timetable_excel_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 旧版 Excel 匹配按教师合并了多个班级，已经确认的错配调整还会留在本机/云端。
/// 更新后必须能识别并移除这些调整，恢复原课，而不能把新课盖到别的课上。
void main() {
  TtCourse course({
    required String id,
    required String name,
    required String place,
    required String teachers,
    required String code,
    required String clazz,
    required int day,
    required int slotStart,
    int weekEnd = 19,
  }) => TtCourse(
    id: id,
    name: name,
    place: place,
    teachers: teachers,
    day: day,
    slotStart: slotStart,
    slotEnd: slotStart + 1,
    weekType: 'all',
    weekStart: 1,
    weekEnd: weekEnd,
    code: code,
    clazz: clazz,
  );

  SemesterTt realClasses() {
    final tt = SemesterTt(startDate: '2026-09-07', weekCount: 20);
    tt.courses.addAll([
      course(
        id: 'en',
        name: '英文报刊阅读',
        place: '五科A329',
        teachers: '葛娜娜',
        code: 'S1110013',
        clazz: '2601449',
        day: 3,
        slotStart: 0,
        weekEnd: 16,
      ),
      course(
        id: 'pe',
        name: '体育3网球（男）',
        place: '西网球场',
        teachers: '王国栋',
        code: 'S1230125',
        clazz: '2603097',
        day: 1,
        slotStart: 0,
        weekEnd: 16,
      ),
    ]);
    return tt;
  }

  TtCourseChange staleChange(
    TtCourse original, {
    String excelCode = '2601999',
    String? targetCode,
    String? targetClazz,
  }) => TtCourseChange(
    id: 'legacy-wrong',
    groupId: 'legacy-excel',
    kind: 'replace',
    sourceDate: '2026-10-01',
    source: TtCourseRef.of(original),
    targetDate: '2026-09-08',
    startMin: 500,
    endMin: 850,
    name: original.name,
    teachers: original.teachers,
    place: '五科A329',
    code: targetCode ?? original.code,
    clazz: targetClazz ?? original.clazz,
    excelCode: excelCode,
  );

  TtExcelWorkbook book(List<TtExcelEntry> entries) => TtExcelWorkbook(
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

  TtExcelEntry row({
    required String code,
    int week = 18,
    int weekday = 0,
    String cell = 'A1',
  }) => TtExcelEntry(
    sheet: '第$week周',
    week: week,
    weekday: weekday,
    place: '二教I106',
    teachersRaw: '于万钧',
    courseName: '',
    code: code,
    count: 40,
    periodStart: 1,
    periodEnd: 2,
    cell: cell,
  );

  test('旧版留下错班的新安排：不再投影到别的课旁边，清理只删调整并恢复原课', () {
    final tt = realClasses();
    final original = ttProjectLessons(
      tt,
    ).singleWhere((l) => l.id == 'en' && l.week == 16);
    tt.courseChangeGroups.add(
      TtCourseChangeGroup(
        id: 'legacy-excel',
        name: '旧版误配.xlsx',
        source: 'excel',
      ),
    );
    tt.courseChanges.add(staleChange(original));
    final ch = tt.courseChanges.single;
    // 新安排自称是英文课的同一个班，但表内序号 2601999 既不是它的官方代码，
    // 也不是它的教学班标识；旧版只凭教师相同就套到了英文课上。
    expect(ttExcelChangeTrusted(tt, ch), isFalse);
    final shown = ttProjectLessons(tt);
    expect(shown.where((l) => l.adjusted), isEmpty);
    final english = shown.where((l) => l.name == '英文报刊阅读').toList();
    expect(english.every((l) => l.id == 'en' && l.columnDay == 3), isTrue);
    expect(english.where((l) => l.week == 1), hasLength(1));
    expect(
      shown
          .where((l) => l.name.startsWith('体育'))
          .every((l) => l.columnDay == 1),
      isTrue,
    );
    expect(ttDropMismatchedExcelChanges(tt), 1);
    expect(tt.courseChanges, isEmpty);
    expect(tt.courseChangeGroups, isEmpty);
    expect(tt.courses, hasLength(2), reason: '基础课不能被迁移误删');
    expect(ttProjectLessons(tt).where((l) => l.week == 1), hasLength(2));
  });

  test('目标班级正确但原课次快照来自另一个班：视为错配，不压原班也不加错班新课', () {
    final tt = realClasses();
    final wrongSource = ttProjectLessons(
      tt,
    ).singleWhere((l) => l.id == 'pe' && l.week == 16);
    final en = tt.courses.singleWhere((c) => c.id == 'en');
    tt.courseChanges.add(
      staleChange(
        wrongSource,
        excelCode: '2601449',
        targetCode: en.code,
        targetClazz: en.clazz,
      ),
    );
    expect(ttExcelChangeTrusted(tt, tt.courseChanges.single), isFalse);
    expect(ttProjectLessons(tt).where((l) => l.adjusted), isEmpty);
    expect(ttProjectLessons(tt).where((l) => l.week == 1), hasLength(2));
    expect(ttDropMismatchedExcelChanges(tt), 1);
    expect(tt.courseChanges, isEmpty);
  });

  test('新版按官方代码＋教学班序号匹配：保留正确调整，不碰同教师其他班与手工作业记录', () {
    final tt = SemesterTt(startDate: '2026-09-07', weekCount: 20);
    tt.courses.addAll([
      course(
        id: 'oop-01',
        name: '面向对象程序设计课程设计',
        place: '奉贤机房',
        teachers: '于万钧',
        code: 'B7180078',
        clazz: '2602137',
        day: 0,
        slotStart: 0,
      ),
      course(
        id: 'oop-02',
        name: '面向对象程序设计课程设计',
        place: '奉贤机房',
        teachers: '于万钧',
        code: 'B7180078',
        clazz: '2602188',
        day: 1,
        slotStart: 2,
      ),
    ]);
    final manual = TtCourseChange(
      id: 'manual-add',
      groupId: 'manual',
      kind: 'add',
      sourceDate: '',
      targetDate: '2026-09-12',
      startMin: 540,
      endMin: 650,
      name: '手写日程',
    );
    tt.courseChanges.add(manual);
    final wb = book([row(code: '2602137')]);
    final plan = buildTtExcelPlan(tt, wb);
    expect(plan.ambiguous, isEmpty);
    final g = plan.groups.single;
    expect(g.officialCode, 'B7180078');
    expect(g.officialClass, '2602137');
    expect(g.variants.map((c) => c.id), ['oop-01']);
    expect(g.originals.single.id, 'oop-01');
    final set = buildTtExcelChanges(
      tt: tt,
      fileName: '机房课表.xlsx',
      fingerprint: 'valid',
      plan: plan,
      selectedOldKeys: g.originals.map((o) => o.lessonKey).toSet(),
      selectedRowIds: g.rows.map((e) => '${g.key}|${e.cell}').toSet(),
    );
    tt.courseChangeGroups.add(set.group);
    tt.courseChanges.addAll(set.changes);
    expect(set.changes.single.code, 'B7180078');
    expect(set.changes.single.clazz, '2602137');
    expect(set.changes.single.excelCode, '2602137');
    expect(ttExcelChangeTrusted(tt, set.changes.single), isTrue);
    expect(ttExcelChangeTrusted(tt, manual), isTrue);
    expect(ttDropMismatchedExcelChanges(tt), 0);
    expect(tt.courseChanges, hasLength(2));
    final w18 = ttProjectLessons(tt).where((l) => l.week == 18).toList();
    final adjusted = w18.where((l) => l.adjusted).toList();
    expect(adjusted.map((l) => l.adjustmentId), [set.changes.single.id]);
    expect(adjusted.single.code, 'B7180078');
    expect(adjusted.single.clazz, '2602137');
    expect(
      w18.where((l) => l.id == 'oop-02'),
      hasLength(1),
      reason: '同教师另一班原课保留',
    );
    final back = SemesterTt.fromJson(tt.toJson());
    expect(ttDropMismatchedExcelChanges(back), 0);
    expect(back.courseChanges, hasLength(2));
  });

  test('载入旧本机数据时自动清理错配调整、恢复原课并把修复落盘', () async {
    final tt = realClasses();
    final original = ttProjectLessons(
      tt,
    ).singleWhere((l) => l.id == 'en' && l.week == 16);
    tt.courseChangeGroups.add(
      TtCourseChangeGroup(
        id: 'legacy-excel',
        name: '旧版误配.xlsx',
        source: 'excel',
      ),
    );
    tt.courseChanges.add(staleChange(original));
    final raw = jsonEncode({
      'version': 1,
      'nj': null,
      'active': '2026-3',
      'semesters': {'2026-3': tt.toJson()},
      'updatedAt': 100,
    });
    SharedPreferences.setMockInitialValues({'campus_timetable': raw});
    TimetableStore.instance.resetForImport();
    await TimetableStore.instance.load();
    expect(TimetableStore.instance.loaded, isTrue);
    final stored = TimetableStore.instance.semesters['2026-3']!;
    expect(stored.courseChanges, isEmpty);
    expect(stored.courseChangeGroups, isEmpty);
    expect(stored.courses, hasLength(2));
    final shown = ttProjectLessons(stored);
    expect(shown.where((l) => l.adjusted), isEmpty);
    expect(shown.where((l) => l.id == 'en' && l.week == 16), hasLength(1));
    final sp = await SharedPreferences.getInstance();
    final saved =
        jsonDecode(sp.getString('campus_timetable')!) as Map<String, dynamic>;
    final savedTt =
        (saved['semesters'] as Map)['2026-3'] as Map<String, dynamic>;
    expect(
      (savedTt['courseChanges'] as List?) ?? const [],
      isEmpty,
      reason: '不能每次冷启动都重复清理',
    );
    expect((savedTt['courseChangeGroups'] as List?) ?? const [], isEmpty);
    expect((savedTt['courses'] as List), hasLength(2));
    expect(saved['updatedAt'], 100);
  });
}
