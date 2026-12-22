import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_selected_models.dart';

void main() {
  const scope = CourseScope(
    id: 's1',
    name: '主修选课',
    params: {'xkxnm': '2026', 'xkxqm': '12'},
  );

  SelectedCourse row({
    String id = 'TOKEN',
    String courseId = 'K001',
    String jxb = 'J1',
    String jxbmc = '数学01班',
    Map<String, String> extra = const {},
  }) => SelectedCourse(
    id: id,
    name: '高等数学',
    teacher: '张老师',
    courseId: courseId,
    sectionId: jxb,
    raw: {
      'do_jxb_id': id,
      'jxb_id': jxb,
      'kch_id': courseId,
      'jxbmc': jxbmc,
      ...extra,
    },
    enrollmentState: parseZfEnrollmentState(extra),
  );

  test('状态映射：优先明确 ztmc，其次个人课表蓝/红标记 sxbj，兼容 ztbj，未知不误判', () {
    expect(
      parseZfEnrollmentState({'ztbj': '1', 'ztmc': '已选上'}),
      CourseEnrollmentState.accepted,
    );
    expect(
      parseZfEnrollmentState({'ztbj': '0', 'ztmc': '待筛选'}),
      CourseEnrollmentState.pending,
    );
    expect(
      parseZfEnrollmentState({'ztbj': '1'}),
      CourseEnrollmentState.accepted,
    );
    expect(
      parseZfEnrollmentState({'ztbj': 'false'}),
      CourseEnrollmentState.pending,
    );
    expect(
      parseZfEnrollmentState({'ztbj': '0', 'ztmc': '已选上'}),
      CourseEnrollmentState.accepted,
    );
    expect(
      parseZfEnrollmentState({'ztmc': '已筛除'}),
      CourseEnrollmentState.rejected,
    );
    expect(parseZfEnrollmentState(const {}), CourseEnrollmentState.unknown);
    expect(
      parseZfEnrollmentState({'ztbj': '2', 'ztmc': '其他'}),
      CourseEnrollmentState.unknown,
    );
    // 真实已选行 / 个人课表：sxbj=1 为蓝色已选上，sxbj=0 为红色斜体待筛选。
    expect(
      parseZfEnrollmentState({'sxbj': '1'}),
      CourseEnrollmentState.accepted,
    );
    expect(
      parseZfEnrollmentState({'sxbj': '0'}),
      CourseEnrollmentState.pending,
    );
    expect(
      parseZfEnrollmentState({'sxbj': '1', 'ztbj': '0'}),
      CourseEnrollmentState.accepted,
      reason: '两种标记同时出现时以个人课表实际着色用的 sxbj 为准',
    );
    expect(
      parseZfEnrollmentState({'sxbj': '0', 'ztbj': '1'}),
      CourseEnrollmentState.pending,
    );
    expect(
      parseZfEnrollmentState({'sxbj': '1', 'ztmc': '待筛选'}),
      CourseEnrollmentState.pending,
      reason: '明确状态文字优先于颜色标记',
    );
    expect(
      parseZfEnrollmentState({'sxbj': '1', 'ztmc': '已筛除'}),
      CourseEnrollmentState.rejected,
    );
  });

  test('真实已选行只有 sxbj 时能区分已选上与待筛选，旧 unknown 缓存按 raw 修复', () {
    final rows = parseZfSelectedCourses({
      'tmpList': [
        {
          'do_jxb_id': 'D1',
          'jxb_id': 'J1',
          'kch_id': 'K001',
          'kcmc': '已选上的课',
          'sxbj': '1',
        },
        {
          'do_jxb_id': 'D2',
          'jxb_id': 'J2',
          'kch_id': 'K002',
          'kcmc': '待筛选的课',
          'sxbj': '0',
        },
      ],
    });
    expect(rows.map((r) => r.enrollmentState), [
      CourseEnrollmentState.accepted,
      CourseEnrollmentState.pending,
    ]);
    expect(rows.every((r) => r.canDrop), isTrue);

    final oldCache = SelectedCourse.fromJson({
      'id': 'D1',
      'name': '旧缓存里还是未知的课',
      'courseId': 'K001',
      'raw': {'do_jxb_id': 'D1', 'jxb_id': 'J1', 'sxbj': '1'},
      'enrollmentState': 'unknown',
    });
    expect(oldCache.enrollmentState, CourseEnrollmentState.accepted);

    final noEvidence = SelectedCourse.fromJson({
      'id': 'D3',
      'name': '仍无状态证据的课',
      'courseId': 'K003',
      'raw': {'do_jxb_id': 'D3'},
      'enrollmentState': 'unknown',
    });
    expect(noEvidence.enrollmentState, CourseEnrollmentState.unknown);
  });

  test('已选行解析状态并可往返序列化；未知旧缓存不乱猜', () {
    final rows = parseZfSelectedCourses({
      'tmpList': [
        {
          'do_jxb_id': 'D1',
          'jxb_id': 'J1',
          'kch_id': 'K001',
          'kcmc': '高等数学',
          'ztbj': 0,
          'ztmc': '待筛选',
        },
      ],
    });
    final pending = rows.single;
    expect(pending.enrollmentState, CourseEnrollmentState.pending);
    expect(pending.canDrop, isTrue);
    final restored = SelectedCourse.fromJson(pending.toJson());
    expect(restored.enrollmentState, CourseEnrollmentState.pending);
    expect(restored.canDrop, isTrue);
    final legacy = SelectedCourse.fromJson({
      'id': 'D',
      'name': '旧课',
      'courseId': 'K',
      'raw': {'do_jxb_id': 'D'},
    });
    expect(legacy.enrollmentState, CourseEnrollmentState.unknown);
  });

  test('筛除专门查询只认 items，忽略为 0 的 totalCount；不伪造退课凭证', () {
    final rows = parseZfScreenedOutCourses({
      'totalCount': 0,
      'totalPage': 0,
      'currentResult': 0,
      'items': [
        {
          'kch': 'K009',
          'kcmc': '体育',
          'jxbmc': '体育02班',
          'jsxx': '1009/周老师/讲师',
          'sksj': '星期三第3-4节',
          'jxdd': '东操场',
        },
        {'kch': 'K010', 'kcmc': '音乐'},
      ],
    });
    expect(rows, hasLength(2));
    expect(
      rows.every((r) => r.enrollmentState == CourseEnrollmentState.rejected),
      isTrue,
    );
    expect(rows.first.courseId, 'K009');
    expect(rows.first.teacher, '周老师');
    expect(rows.first.id, isEmpty);
    expect(rows.first.sectionJxbId, isEmpty);
    expect(rows.first.canDrop, isFalse);
    expect(parseZfScreenedOutCourses({'totalCount': 2, 'items': []}), isEmpty);
  });

  test('仅带凭证的选上/待选可退课；被筛、未知与只读降级不可退', () {
    final accepted = SelectedCourseEntry(
      scope: scope,
      course: row(extra: const {'ztbj': '1', 'ztmc': '已选上'}),
    );
    final pending = SelectedCourseEntry(
      scope: scope,
      course: row(extra: const {'ztbj': '0', 'ztmc': '待筛选'}),
    );
    final unknown = SelectedCourseEntry(scope: scope, course: row());
    final rejected = SelectedCourseEntry(
      scope: scope,
      course: const SelectedCourse(
        id: '',
        name: '被筛课程',
        teacher: '周老师',
        courseId: 'K009',
        sectionId: '',
        enrollmentState: CourseEnrollmentState.rejected,
      ),
    );
    expect(accepted.canDrop, isTrue);
    expect(pending.canDrop, isTrue);
    expect(unknown.canDrop, isFalse);
    expect(rejected.canDrop, isFalse);
    final noToken = SelectedCourseEntry(
      scope: scope,
      course: row(id: '', extra: const {'ztbj': '1'}),
    );
    expect(noToken.canDrop, isFalse);
    final noScope = SelectedCourseEntry(
      course: row(extra: const {'ztbj': '1'}),
    );
    expect(noScope.canDrop, isFalse);
  });

  test('合并去重：同教学班保留更强状态，重新选上隐藏旧筛除，证据不足则都保留', () {
    final accepted = SelectedCourseEntry(
      scope: scope,
      course: row(jxbmc: '数学01班', extra: const {'ztbj': '1', 'ztmc': '已选上'}),
    );
    final pending = SelectedCourseEntry(
      scope: scope,
      course: row(
        id: 'TOKEN-2',
        jxbmc: '数学01班',
        extra: const {'ztbj': '0', 'ztmc': '待筛选'},
      ),
    );
    final oldRejected = parseZfScreenedOutCourses({
      'items': [
        {'kch': 'K001', 'kcmc': '高等数学', 'jxbmc': ' 数学01班 '},
      ],
    }).single;
    final merged = mergeSelectedCourseEntries(
      active: [pending, accepted],
      rejected: [oldRejected],
    );
    expect(merged, hasLength(1));
    expect(merged.single.state, CourseEnrollmentState.accepted);
    expect(merged.single.course.id, 'TOKEN');

    final otherSection = parseZfScreenedOutCourses({
      'items': [
        {'kch': 'K001', 'kcmc': '高等数学', 'jxbmc': '数学02班'},
        {'kch': 'K002', 'kcmc': '大学英语'},
        {'kch': 'K002', 'kcmc': '大学英语'},
      ],
    });
    final kept = mergeSelectedCourseEntries(
      active: [accepted],
      rejected: otherSection,
    );
    expect(kept, hasLength(3));
    expect(
      kept.where((e) => e.state == CourseEnrollmentState.rejected),
      hasLength(2),
    );
    expect(
      kept.where((e) => e.state == CourseEnrollmentState.accepted),
      hasLength(1),
    );
  });

  test('状态筛选只展示已合并条目，保留全部顺序和退课资格', () {
    final accepted = SelectedCourseEntry(
      scope: scope,
      course: row(extra: const {'ztbj': '1', 'ztmc': '已选上'}),
    );
    final pending = SelectedCourseEntry(
      scope: scope,
      course: row(
        id: 'TOKEN-P',
        courseId: 'K002',
        jxb: 'J2',
        extra: const {'ztbj': '0', 'ztmc': '待筛选'},
      ),
    );
    final unknown = SelectedCourseEntry(
      scope: scope,
      course: row(id: '', courseId: 'K003', jxb: 'J3', extra: const {}),
    );
    final rejected = SelectedCourseEntry(
      course: parseZfScreenedOutCourses({
        'items': [
          {'kch': 'K004', 'kcmc': '被筛课程'},
        ],
      }).single,
    );
    final merged = mergeSelectedCourseEntries(
      active: [accepted, pending, unknown],
      rejected: [rejected.course],
    );
    expect(
      filterSelectedCourseEntries(merged, SelectedCourseStatusFilter.all),
      merged,
    );
    expect(
      filterSelectedCourseEntries(
        merged,
        SelectedCourseStatusFilter.accepted,
      ).map((e) => e.state),
      [CourseEnrollmentState.accepted],
    );
    expect(
      filterSelectedCourseEntries(
        merged,
        SelectedCourseStatusFilter.pending,
      ).single.canDrop,
      isTrue,
    );
    expect(
      filterSelectedCourseEntries(
        merged,
        SelectedCourseStatusFilter.unknown,
      ).single.state,
      CourseEnrollmentState.unknown,
    );
    final onlyRejected = filterSelectedCourseEntries(
      merged,
      SelectedCourseStatusFilter.rejected,
    );
    expect(onlyRejected, hasLength(1));
    expect(onlyRejected.single.course.name, '被筛课程');
    expect(onlyRejected.single.canDrop, isFalse);
  });
}
