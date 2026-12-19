import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';

void main() {
  group('上课时间解析', () {
    test('解析星期、连堂和周次范围', () {
      final ms = parseCourseMeetings('周一第1,2节{第1-16周}');
      expect(ms, hasLength(1));
      expect(ms.first.day, 0);
      expect(ms.first.startSlot, 0);
      expect(ms.first.endSlot, 1);
      expect(ms.first.weeks, {for (var w = 1; w <= 16; w++) w});
      expect(ms.first.weeksInferred, isFalse);
    });

    test('解析不连续周次与多个时段', () {
      final ms = parseCourseMeetings('周一 1-2节{第1-8,10-16周}；周三 3-4节');
      expect(ms, hasLength(2));
      expect(ms.first.weeks.length, 15);
      expect(ms.first.weeks.contains(9), isFalse);
      expect(ms.last.day, 2);
      expect(ms.last.startSlot, 2);
      expect(ms.last.endSlot, 3);
      expect(ms.last.weeksInferred, isTrue);
    });

    test('单双周过滤', () {
      final odd = parseCourseMeetings('周三3-4节(单周)').first;
      final even = parseCourseMeetings('周三3-4节{第2-8周}(双周)').first;
      expect(odd.weeks.every((w) => w.isOdd), isTrue);
      expect(even.weeks, {2, 4, 6, 8});
    });

    test('SIT 实际格式：单个周次附带的 (单)/(双) 只作用于该段', () {
      final mixed = parseCourseMeetings('星期三第5-6节{3-15周(单),16周}').single;
      expect(mixed.day, 2);
      expect(mixed.startSlot, 4);
      expect(mixed.endSlot, 5);
      expect(mixed.weeks, {3, 5, 7, 9, 11, 13, 15, 16});
      expect(mixed.weeksInferred, isFalse);

      final odd = parseCourseMeetings('星期四第3-4节{1-3周(单)}').single;
      expect(odd.day, 3);
      expect(odd.weeks, {1, 3});
    });

    test('解析失败或节次越界不抛异常', () {
      expect(parseCourseMeetings('时间待定'), isEmpty);
      expect(parseCourseMeetings('周一 12-15节'), isEmpty);
      expect(parseCourseMeetings(''), isEmpty);
    });
  });

  group('冲突与计划校验', () {
    CoursePlanEntry entry(String key, {required CoursePlanKind kind}) {
      final sid = key.replaceAll('selected:', '').replaceAll('target:', '');
      return CoursePlanEntry(
        key: key,
        scopeId: 's1',
        offerId: 'offer-$sid',
        sectionId: 'sec-$sid',
        name: key.split(':').last,
        kind: kind,
        rawTime: key.contains('w17') ? '周一1-2节{第17-18周}' : '周一1-2节{第1-16周}',
        meetings: parseCourseMeetings(
          key.contains('w17') ? '周一1-2节{第17-18周}' : '周一1-2节{第1-16周}',
        ),
      );
    }

    test('同一天、节次重叠且有公共周才算冲突', () {
      final a = entry('selected:高数', kind: CoursePlanKind.selected);
      final b = entry('target:线代', kind: CoursePlanKind.target);
      final c = entry('target:w17', kind: CoursePlanKind.target);
      expect(findCourseConflicts([a, b]), hasLength(1));
      expect(findCourseConflicts([a, c]), isEmpty);
    });

    test('校验会挡住冲突、重复教学班和已选中的目标', () {
      final a = entry('selected:高数', kind: CoursePlanKind.selected);
      final conflict = entry('target:线代', kind: CoursePlanKind.target);
      final v = validateCoursePlan([a, conflict]);
      expect(v.ok, isFalse);
      expect(v.errors.join(), contains('时间冲突'));

      final already = entry('target:高数', kind: CoursePlanKind.target);
      expect(validateCoursePlan([a, already]).ok, isFalse);

      final other = entry('target:物理', kind: CoursePlanKind.target);
      final dup = entry('target:物理', kind: CoursePlanKind.target);
      final dv = validateCoursePlan([other, dup]);
      expect(dv.ok, isFalse);
      expect(dv.errors.join(), contains('重复'));
    });

    test('已选/同课程匹配：课程 id 优先，缺 id 按名称，跨轮次也拦截', () {
      CoursePlanEntry make(
        String offerId,
        String sectionId,
        String name, {
        String scopeId = 's1',
        CoursePlanKind kind = CoursePlanKind.target,
      }) => CoursePlanEntry(
        key: '${kind.name}:$scopeId|$offerId|$sectionId|$name',
        scopeId: scopeId,
        offerId: offerId,
        sectionId: sectionId,
        name: name,
        kind: kind,
      );
      final selected = make('O1', 'S1', '高等数学', kind: CoursePlanKind.selected);
      final otherSection = make('O1', 'S2', '高等数学', scopeId: 's2');
      expect(sameCoursePlanSection(selected, otherSection), isFalse);
      expect(sameCoursePlanCourse(selected, otherSection), isTrue);
      expect(matchSelectedCourse([selected], otherSection), same(selected));
      expect(
        validateCoursePlan([selected, otherSection]).errors.join(),
        contains('同一门课程的其他教学班'),
      );

      final sameSection = make('O2', 'S1', '大学物理', scopeId: 's3');
      expect(sameCoursePlanCourse(selected, sameSection), isTrue);

      final namedSelected = make(
        '',
        'SA',
        '高等  数学',
        kind: CoursePlanKind.selected,
      );
      final namedTarget = make('', 'SB', ' 高等 数学 ', scopeId: 's4');
      expect(sameCoursePlanCourse(namedSelected, namedTarget), isTrue);

      final different = make('O3', 'S3', '高等数学');
      expect(sameCoursePlanCourse(selected, different), isFalse);
      expect(matchSelectedCourse([selected], different), isNull);
    });
  });

  group('预览数据', () {
    test('只保留周次并计算最大周数，未知周次给出推算标记', () {
      final a = CoursePlanEntry(
        key: 'selected:a',
        scopeId: 's',
        offerId: 'o1',
        sectionId: 'sec1',
        name: '高数',
        kind: CoursePlanKind.selected,
        rawTime: '周一1-2节{第1-16周}',
        meetings: parseCourseMeetings('周一1-2节{第1-16周}'),
      );
      final b = CoursePlanEntry(
        key: 'target:b',
        scopeId: 's',
        offerId: 'o2',
        sectionId: 'sec2',
        name: '体育',
        kind: CoursePlanKind.target,
        rawTime: '周三3-4节',
        meetings: parseCourseMeetings('周三3-4节'),
      );
      final data = buildTimetablePreview([a, b]);
      expect(data.courses, hasLength(2));
      expect(data.weekCount, 20);
      expect(data.inferredWeeks, isTrue);
      expect(data.courses.last.name, '体育');
      expect(data.courses.last.weeks.length, 20);
    });

    test('课程代码取可读 kch，多时段地点按顺序对齐且保留归组 key', () {
      const scope = CourseScope(id: 's1', name: '主修', params: {});
      const selected = SelectedCourse(
        id: '2650887',
        name: '计算机组成原理',
        teacher: '林捷',
        courseId: '385F94B64B058BEFE065E2219BB20201',
        sectionId: 'JXB-1',
        time: '星期一第7-8节{1-12周}；星期四第7-8节{1-12周}',
        location: '二教F107；二教F102',
        raw: {'kch': 'B2180022', 'kch_id': '385F94B64B058BEFE065E2219BB20201'},
      );
      final entry = selectedPlanEntry(scope, selected);
      expect(entry.code, 'B2180022');
      expect(entry.offerId, '385F94B64B058BEFE065E2219BB20201');
      final data = buildTimetablePreview([entry]);
      expect(data.courses, hasLength(2));
      for (final c in data.courses) {
        expect(c.code, 'B2180022');
        expect(c.courseKey, entry.key);
      }
      expect(data.courses.map((c) => c.day).toList(), [0, 3]);
      expect(data.courses.map((c) => c.place).toList(), ['二教F107', '二教F102']);
      expect(data.courses.first.startSlot, 6);
      expect(data.courses.first.endSlot, 7);
      expect(data.courses.first.weeks, {for (var w = 1; w <= 12; w++) w});
    });

    test('只有 GUID 内部 ID 时不展示成课程代码，目标课程也从 kch 取码', () {
      const scope = CourseScope(id: 's1', name: '通识', params: {});
      const offer = CourseOffer(
        id: '385F94B64B058BEFE065E2219BB20201',
        name: '通识课',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: 60,
        selected: 1,
        scopeId: 's1',
        raw: {'kch': 'G1001'},
      );
      const section = CourseSection(
        id: 'JXB-1',
        courseId: '385F94B64B058BEFE065E2219BB20201',
        name: '01班',
        teacher: '',
        time: '周三5-6节',
        location: 'B202',
        capacity: 60,
        selected: 1,
        raw: {},
      );
      final entry = targetPlanEntry(scope, offer, section);
      expect(entry.code, 'G1001');
      final data = buildTimetablePreview([entry]);
      expect(data.courses.single.code, 'G1001');
      final guidOnly = buildTimetablePreview([
        CoursePlanEntry(
          key: 'target:guid',
          scopeId: 's1',
          offerId: '385F94B64B058BEFE065E2219BB20201',
          sectionId: 'JXB-2',
          name: '毛概',
          rawTime: '周三5-6节',
          meetings: parseCourseMeetings('周三5-6节'),
        ),
      ]);
      expect(guidOnly.courses.single.code, isEmpty);
    });

    test('地点分段数与时段数不一致时保守显示整段，空地点保持为空', () {
      expect(previewMeetingPlaces('A；B', 2), ['A', 'B']);
      expect(previewMeetingPlaces('A；B；C', 2), ['A；B；C', 'A；B；C']);
      expect(previewMeetingPlaces('A', 2), ['A', 'A']);
      expect(previewMeetingPlaces('', 2), ['', '']);
    });
  });
}
