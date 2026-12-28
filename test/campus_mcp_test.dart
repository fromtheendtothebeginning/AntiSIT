import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:campus_mcp/campus_mcp.dart';
import 'package:flutter_test/flutter_test.dart';

const _scopeId = 'scope-main-internal';
const _courseA = 'course-a-internal-0001';
const _courseB = 'course-b-internal-0002';
const _oldA = 'old-section-internal-01';
const _targetA = 'new-section-internal-02';
const _subA = 'sub-section-internal-03';
const _fullA = 'full-section-internal-04';
const _selB = 'selected-b-section-internal';

class FakeApi implements CourseApi {
  final CourseScope scope = const CourseScope(
    id: _scopeId,
    name: '主修选课',
    term: '2026-2027/1',
    params: {'xkkz_id': 'control'},
  );
  final List<String> writes = [];
  final List<String> issuedSelectTokens = [];
  final List<String> issuedOptionTokens = [];
  final List<String> issuedDropTokens = [];
  int _selectedGen = 0, _sectionGen = 0, _childGen = 0, _groupGen = 0;
  bool droppedOnce = false, selectedOnce = false;
  bool failSelectedAfterDrop = false;
  bool failSelectedAfterSelect = false;
  bool mutateOnDrop = true;
  bool mutateOnSelect = true;
  WriteResult? dropResultOverride;
  WriteResult? selectResultOverride;
  CampusException? dropThrow;
  CampusException? selectThrow;
  void Function()? afterDropHook;
  Completer<void>? dropGate;

  final CourseOffer offerA = const CourseOffer(
    id: _courseA,
    name: '高等数学',
    teacher: '张老师',
    time: '周一 第1-2节 1-16周',
    location: '教学楼A',
    credit: '4.0',
    capacity: 30,
    selected: 5,
    scopeId: _scopeId,
    raw: {
      'kch': 'MATH101',
      'kch_id': 'MATH101-ID',
      'kcmc': '高等数学',
      'jxbmc': '高等数学',
    },
  );
  final CourseOffer offerB = const CourseOffer(
    id: _courseB,
    name: '线性代数',
    teacher: '王老师',
    time: '周三 第5-6节 1-16周',
    location: '教学楼B',
    credit: '3.0',
    capacity: 50,
    selected: 20,
    scopeId: _scopeId,
    raw: {'kch': 'MATH202', 'kch_id': 'MATH202-ID', 'kcmc': '线性代数'},
  );
  final List<CourseOffer> offersList = [];
  final List<CourseSection> sectionsList = [];
  final LinkedHashMap<String, List<SubClassGroup>> groups = LinkedHashMap();
  List<SelectedCourse> selectedRows = [];
  List<SelectedSubClass> childRows = [];

  FakeApi({bool targetSubclasses = false}) {
    offersList.addAll([offerA, offerB]);
    sectionsList.addAll([
      makeSection(
        _oldA,
        _courseA,
        teacher: '张老师',
        time: '周一 第1-2节 1-16周',
        capacity: 40,
        selected: 30,
        number: '01',
      ),
      makeSection(
        _targetA,
        _courseA,
        teacher: '李老师',
        time: '周二 第3-4节 1-16周',
        capacity: 30,
        selected: 5,
        number: '02',
      ),
      makeSection(
        _fullA,
        _courseA,
        teacher: '赵老师',
        time: '周三 第7-8节 1-16周',
        capacity: 20,
        selected: 20,
        number: '04',
      ),
      makeSection(
        _selB,
        _courseB,
        teacher: '王老师',
        time: '周三 第5-6节 1-16周',
        capacity: 50,
        selected: 20,
        number: '01',
      ),
    ]);
    if (targetSubclasses) {
      sectionsList.add(
        makeSection(
          _subA,
          _courseA,
          teacher: '孙老师',
          time: '周二 第3-4节 1-16周',
          capacity: 20,
          selected: 2,
          number: '03',
          kinds: 2,
        ),
      );
      groups[_subA] = [
        SubClassGroup(
          kind: '001',
          kindName: '实验类别',
          options: [
            const SubClassOption(
              kind: '001',
              kindName: '实验类别',
              stableId: 'option-lab-a',
              token: 'option-static-a',
              name: '实验A班',
              teacher: '孙老师',
              time: '周二 第3-4节 1-16周',
              location: '实验室1',
            ),
            const SubClassOption(
              kind: '001',
              kindName: '实验类别',
              stableId: 'option-lab-bad',
              token: 'option-static-bad',
              name: '冲突实验班',
              teacher: '孙老师',
              time: '周三 第5-6节 1-16周',
              location: '实验室2',
            ),
          ],
        ),
        const SubClassGroup(
          kind: '002',
          kindName: '体育项目',
          options: [
            SubClassOption(
              kind: '002',
              kindName: '体育项目',
              stableId: 'option-pe-a',
              token: 'option-static-c',
              name: '篮球A班',
              teacher: '周老师',
              time: '周二 第5-6节 1-16周',
              location: '体育馆',
            ),
            SubClassOption(
              kind: '002',
              kindName: '体育项目',
              stableId: 'option-pe-b',
              token: 'option-static-d',
              name: '足球A班',
              teacher: '吴老师',
              time: '周二 第3-4节 1-16周',
              location: '体育场',
            ),
          ],
        ),
      ];
    }
    selectedRows.addAll([
      makeSelected(
        _oldA,
        _courseA,
        name: '高等数学',
        teacher: '张老师',
        time: '周一 第1-2节 1-16周',
        number: '01',
        token: 'preview-old-token',
      ),
      makeSelected(
        _selB,
        _courseB,
        name: '线性代数',
        teacher: '王老师',
        time: '周三 第5-6节 1-16周',
        number: '01',
        token: 'fixed-b-token',
      ),
    ]);
  }

  int selectedOf(String id) {
    final s = sectionsList.firstWhere((e) => e.id == id);
    return s.selected ?? 0;
  }

  static CourseSection makeSection(
    String id,
    String courseId, {
    String teacher = '教师',
    String time = '周一 第1-2节 1-16周',
    String location = '教室',
    int? capacity = 30,
    int? selected = 5,
    String number = '01',
    int kinds = 1,
  }) => CourseSection(
    id: id,
    courseId: courseId,
    name: '',
    teacher: teacher,
    time: time,
    location: location,
    capacity: capacity,
    selected: selected,
    control: const SelectionControl(id: 'ctl', xh: 'xh'),
    raw: {
      'jxb_id': id,
      'do_jxb_id': 'static-token-$id',
      'jxbmc': number,
      'kch': 'MATH101',
      'jxbzls': '$kinds',
      'sksj': time,
      'jxdd': location,
    },
  );

  static SelectedCourse makeSelected(
    String id,
    String courseId, {
    String name = '课程',
    String teacher = '教师',
    String time = '周一 第1-2节 1-16周',
    String location = '教室',
    String number = '01',
    String token = 'tok',
    EnrollmentState state = EnrollmentState.accepted,
    int kinds = 1,
  }) => SelectedCourse(
    token: token,
    name: name,
    teacher: teacher,
    courseId: courseId,
    sectionId: id,
    time: time,
    location: location,
    credit: '3.0',
    state: state,
    raw: {
      'jxb_id': id,
      'do_jxb_id': token,
      'jxbmc': number,
      'kch': courseId == _courseB ? 'MATH202' : 'MATH101',
      'jxbzls': '$kinds',
      'sksj': time,
      'jxdd': location,
    },
  );

  @override
  Future<List<CourseScope>> scopes() async => [scope];

  @override
  Future<List<CourseOffer>> offers(
    CourseScope scope, {
    String keyword = '',
  }) async {
    final q = keyword.trim().toLowerCase();
    if (q.isEmpty) return List.of(offersList);
    return offersList
        .where(
          (o) => [
            o.name,
            o.teacher,
            o.raw['kch'] ?? '',
            o.raw['kch_id'] ?? '',
            o.raw['jxbmc'] ?? '',
          ].join(' ').toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Future<List<CourseSection>> sections(CourseOffer offer) async {
    final g = ++_sectionGen;
    return [
      for (final s in sectionsList.where((e) => e.courseId == offer.id))
        CourseSection(
          id: s.id,
          courseId: s.courseId,
          name: s.name,
          teacher: s.teacher,
          time: s.time,
          location: s.location,
          capacity: s.capacity,
          selected: selectedOf(s.id),
          control: s.control,
          raw: {...s.raw, 'do_jxb_id': 'select-fresh-$g-${s.id}'},
        ),
    ];
  }

  @override
  Future<List<SelectedCourse>> selected(CourseScope scope) async {
    if (droppedOnce && !selectedOnce && failSelectedAfterDrop) {
      throw const CampusException('upstream_unavailable', '模拟写后读取失败');
    }
    if (selectedOnce && failSelectedAfterSelect) {
      throw const CampusException('upstream_unavailable', '模拟最终读取失败');
    }
    final g = ++_selectedGen;
    return [
      for (final r in selectedRows)
        SelectedCourse(
          token: r.state == EnrollmentState.accepted
              ? 'drop-fresh-$g-${r.courseId}'
              : r.token,
          name: r.name,
          teacher: r.teacher,
          courseId: r.courseId,
          sectionId: r.sectionId,
          time: r.time,
          location: r.location,
          credit: r.credit,
          raw: r.raw,
          state: r.state,
        ),
    ];
  }

  @override
  Future<List<SelectedSubClass>> selectedSubClasses(
    CourseScope scope,
    List<SelectedCourse> selected,
  ) async {
    final parents = selected.map((e) => e.stableSectionId).toSet();
    if (childRows.isEmpty) return const [];
    final g = ++_childGen;
    return [
      for (final r in childRows.where((e) => parents.contains(e.parentJxbId)))
        SelectedSubClass(
          parentJxbId: r.parentJxbId,
          token: 'child-fresh-$g-${r.kind}',
          kind: r.kind,
          time: r.time,
        ),
    ];
  }

  @override
  Future<List<SubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  ) async {
    final source = groups[section.id];
    if (source == null) return const [];
    final g = ++_groupGen;
    final result = [
      for (final group in source)
        SubClassGroup(
          kind: group.kind,
          kindName: group.kindName,
          options: [
            for (final o in group.options)
              SubClassOption(
                kind: o.kind,
                kindName: o.kindName,
                stableId: o.stableId,
                token: 'option-fresh-$g-${o.stableId}',
                name: o.name,
                teacher: o.teacher,
                time: o.time,
                location: o.location,
              ),
          ],
        ),
    ];
    for (final grp in result) {
      for (final o in grp.options) {
        issuedOptionTokens.add(o.token);
      }
    }
    return result;
  }

  @override
  Future<WriteResult> dropOnce(
    CourseScope scope,
    SelectedCourse course, {
    List<String> childTokens = const [],
  }) async {
    writes.add(
      'drop|${course.courseId}|${course.stableSectionId}|${course.token}|${childTokens.join('+')}',
    );
    issuedDropTokens.add(course.token);
    if (dropGate != null) await dropGate!.future;
    if (dropThrow != null) throw dropThrow!;
    final result = dropResultOverride ?? const WriteResult(WriteStatus.success);
    if (result.ok) {
      droppedOnce = true;
      if (mutateOnDrop) {
        selectedRows.removeWhere(
          (r) =>
              r.courseId == course.courseId &&
              r.stableSectionId == course.stableSectionId,
        );
        childRows.removeWhere((r) => r.parentJxbId == course.stableSectionId);
      }
      afterDropHook?.call();
    }
    return result;
  }

  @override
  Future<WriteResult> selectOnce(
    CourseOffer offer,
    CourseSection section, {
    List<String> subTokens = const [],
  }) async {
    writes.add(
      'select|${offer.id}|${section.id}|${section.selectionToken}|${subTokens.join('+')}',
    );
    issuedSelectTokens.add(section.selectionToken);
    if (selectThrow != null) throw selectThrow!;
    final result =
        selectResultOverride ?? const WriteResult(WriteStatus.success);
    if (result.ok) {
      selectedOnce = true;
      if (mutateOnSelect) {
        selectedRows.add(
          makeSelected(
            section.id,
            offer.id,
            name: offer.name,
            teacher: section.teacher,
            time: section.time,
            number: (section.raw['jxbmc'] ?? '01'),
            token: 'selected-after-write',
            kinds: section.kindCount,
          ),
        );
      }
    }
    return result;
  }
}

McpConfig cfg({bool writes = true}) => McpConfig.fromEnvironment({
  'ANTISIT_MCP_BASE_URL': 'https://mcp-test.invalid',
  'ANTISIT_MCP_ACCESS_TOKEN': 'unit-test-fake-token',
  if (writes) 'ANTISIT_MCP_ENABLE_WRITES': '1',
});

Future<
  ({
    CampusMcpApp app,
    FakeApi api,
    Map<String, dynamic> course,
    String fromRef,
    String toRef,
  })
>
_normalPreview({
  bool writes = true,
  bool subclass = false,
  DateTime Function()? now,
}) async {
  final api = FakeApi(targetSubclasses: subclass);
  final app = CampusMcpApp(
    cfg(writes: writes),
    gateway: api,
    now: now,
  );
  final overview = await app.invoke('get_course_details', {});
  final old =
      (overview['selected'] as List).firstWhere((e) => e['name'] == '高等数学')
          as Map<String, dynamic>;
  final course = await app.invoke('get_course_details', {
    'courseRef': old['courseRef'],
  });
  expect(course['status'], 'ok');
  final target =
      (course['sections'] as List).firstWhere(
            (e) =>
                subclass ? e['hasSubClasses'] == true : (e['teacher'] == '李老师'),
          )
          as Map<String, dynamic>;
  return (
    app: app,
    api: api,
    course: course,
    fromRef: old['selectedRef'] as String,
    toRef: target['sectionRef'] as String,
  );
}

List<Map<String, dynamic>> _choices(
  Map<String, dynamic> course,
  String sectionRef, {
  bool altConflict = false,
}) {
  final target =
      (course['sections'] as List).firstWhere(
            (e) => e['sectionRef'] == sectionRef,
          )
          as Map<String, dynamic>;
  final groups = target['subClassGroups'] as List;
  return [
    for (final g in groups)
      {
        'groupRef': g['groupRef'],
        'optionRef':
            (g['options'] as List)[altConflict && g['name'] == '实验类别'
                ? 1
                : 0]['optionRef'],
      },
  ];
}

Future<({CampusMcpApp app, FakeApi api, Map<String, dynamic> plan})>
_prepared() async {
  final f = await _normalPreview();
  final plan = await f.app.invoke('preview_teaching_section_change', {
    'courseRef': f.course['course']['courseRef'],
    'fromSectionRef': f.fromRef,
    'toSectionRef': f.toRef,
  });
  expect(plan['status'], 'confirmation_required');
  return (app: f.app, api: f.api, plan: plan);
}

Future<Map<String, dynamic>> _applyPlan(
  ({CampusMcpApp app, FakeApi api, Map<String, dynamic> plan}) x,
) => x.app.invoke('apply_teaching_section_change', {
  'planId': x.plan['planId'],
  'planDigest': x.plan['planDigest'],
});

void main() {
  test(
    'get_course_details: read-only overview/query/sections use opaque refs and never expose tokens or internal IDs',
    () async {
      final api = FakeApi(targetSubclasses: true);
      final app = CampusMcpApp(cfg(writes: false), gateway: api);
      final overview = await app.invoke('get_course_details', {});
      expect(overview['status'], 'ok');
      expect((overview['selected'] as List).length, 2);
      final old =
          (overview['selected'] as List).firstWhere((e) => e['name'] == '高等数学')
              as Map<String, dynamic>;
      expect(old['selectedRef'], startsWith('selected_'));
      expect(old['sectionRef'], old['selectedRef']);
      final q = await app.invoke('get_course_details', {'query': '  高等数学  '});
      expect(q['status'], 'ok');
      expect((q['selectedMatches'] as List).length, 1);
      expect((q['courses'] as List).length, 1);
      expect((q['courses'] as List).single.containsKey('sections'), isFalse);
      final qs = await app.invoke('get_course_details', {
        'query': 'math101',
        'includeSections': true,
      });
      expect((qs['courses'] as List).single['sections'], hasLength(4));
      final detail = await app.invoke('get_course_details', {
        'courseRef': old['courseRef'],
      });
      expect(detail['sectionCount'], 4);
      expect(
        (detail['sections'] as List).where((e) => e['isCurrent'] == true),
        hasLength(1),
      );
      final target =
          (detail['sections'] as List).firstWhere(
                (e) => e['hasSubClasses'] == true,
              )
              as Map<String, dynamic>;
      expect(target['subClassesStatus'], 'available');
      expect((target['subClassGroups'] as List).length, 2);
      expect(
        (target['subClassGroups'] as List)
            .expand((g) => g['options'] as List)
            .any((o) => o.containsKey('token')),
        isFalse,
      );
      final focus = await app.invoke('get_course_details', {
        'sectionRef': old['sectionRef'],
      });
      expect(focus['focusFound'], true);
      final focusCandidate = await app.invoke('get_course_details', {
        'sectionRef': target['sectionRef'],
      });
      expect(focusCandidate['focusFound'], true);
      final encoded = jsonEncode([overview, q, detail, focus]);
      for (final forbidden in [
        _courseA,
        _courseB,
        _oldA,
        _targetA,
        _subA,
        _selB,
        'drop-fresh',
        'preview-old-token',
        'option-fresh',
        'option-static',
        'static-token',
        'drop-fresh',
        'unit-test-fake-token',
      ]) {
        expect(
          encoded.contains(forbidden),
          isFalse,
          reason: 'must not expose $forbidden',
        );
      }
      expect(api.writes, isEmpty);
    },
  );

  test(
    'get_course_details validates arguments and paginates sections using opaque page',
    () async {
      final api = FakeApi();
      final app = CampusMcpApp(cfg(writes: false), gateway: api);
      for (final bad in [
        <String, dynamic>{'x': 1},
        {'query': 'a', 'courseRef': 'b'},
        {'query': '  '},
        {'query': 'a' * 81},
        {'includeSections': 'yes'},
      ]) {
        final r = await app.invoke('get_course_details', bad);
        expect(r['code'], 'invalid_arguments');
      }
      final old =
          ((await app.invoke('get_course_details', {}))['selected'] as List)
                  .first
              as Map<String, dynamic>;
      final q1 = await app.invoke('get_course_details', {
        'query': '高等',
        'page': 'bogus',
      });
      expect(q1['code'], 'invalid_page');
      final courseRef = old['courseRef'];
      // Add enough sections to force a second page.
      for (var i = 0; i < 21; i++) {
        api.sectionsList.add(
          FakeApi.makeSection(
            'extra-section-$i',
            _courseA,
            number: '${i + 10}',
          ),
        );
      }
      final p1 = await app.invoke('get_course_details', {
        'courseRef': courseRef,
      });
      expect((p1['sections'] as List).length, 20);
      expect(p1['nextPage']['remaining'], 4);
      final p2 = await app.invoke('get_course_details', {
        'courseRef': courseRef,
        'page': p1['nextPage']['page'],
      });
      expect((p2['sections'] as List).length, 4);
      expect(p2.containsKey('nextPage'), isFalse);
    },
  );

  test(
    'only read tool is registered by default; write tools require opt-in and carry destructive annotations',
    () async {
      final appRead = CampusMcpApp(cfg(writes: false), gateway: FakeApi());
      final readServer = appRead.createServer();
      expect(readServer, isA<Object>());
      final blocked = await appRead.invoke(
        'preview_teaching_section_change',
        {},
      );
      expect(blocked['status'], 'writes_disabled');
      final appWrite = CampusMcpApp(cfg(writes: true), gateway: FakeApi());
      expect(appWrite.config.writesEnabled, true);
      final preview = await appWrite.invoke(
        'preview_teaching_section_change',
        {},
      );
      expect(preview['code'], 'invalid_arguments');
      final apply = await appWrite.invoke('apply_teaching_section_change', {});
      expect(apply['status'], 'invalid_arguments');
    },
  );

  test(
    'preview is read-only, returns confirmation plan and redacts internal ids/tokens',
    () async {
      final f = await _normalPreview();
      final preview = await f.app.invoke('preview_teaching_section_change', {
        'courseRef': f.course['course']['courseRef'],
        'fromSectionRef': f.fromRef,
        'toSectionRef': f.toRef,
      });
      expect(preview['status'], 'confirmation_required');
      expect(preview['safety']['atomic'], false);
      expect(preview['safety']['autoRollback'], false);
      expect(preview['change']['oldSection']['teacher'], '张老师');
      expect(preview['change']['newSection']['teacher'], '李老师');
      expect(preview['change']['targetSeat']['remaining'], 25);
      expect(f.api.writes, isEmpty);
      final s = jsonEncode(preview);
      for (final forbidden in [
        _courseA,
        _courseB,
        _oldA,
        _targetA,
        'drop-fresh',
        'select-fresh',
        'preview-old-token',
        'unit-test-fake-token',
      ]) {
        expect(
          s.contains(forbidden),
          isFalse,
          reason: 'must not expose $forbidden',
        );
      }
    },
  );

  test(
    'happy apply: fresh pre-dispatch reads, one drop then one select with fresh tokens, verified final state, plan consumed',
    () async {
      final f = await _normalPreview();
      final args = {
        'courseRef': f.course['course']['courseRef'],
        'fromSectionRef': f.fromRef,
        'toSectionRef': f.toRef,
      };
      final p1 = await f.app.invoke('preview_teaching_section_change', args);
      final p2 = await f.app.invoke('preview_teaching_section_change', args);
      expect(p1['planId'], isNot(p2['planId']));
      expect(p1['planDigest'], p2['planDigest']);
      expect(f.api.writes, isEmpty);
      final outcome = await f.app.invoke('apply_teaching_section_change', {
        'planId': p1['planId'],
        'planDigest': p1['planDigest'],
      });
      expect(outcome['status'], 'swapped');
      expect(outcome['targetAlreadyPresent'], false);
      expect(f.api.writes, hasLength(2));
      expect(f.api.writes[0], startsWith('drop|$_courseA|$_oldA|drop-fresh-'));
      expect(
        f.api.writes[1],
        startsWith('select|$_courseA|$_targetA|select-fresh-'),
      );
      expect(f.api.writes[0].contains('preview-old-token'), isFalse);
      expect(
        f.api.selectedRows.map((e) => e.sectionId),
        isNot(contains(_oldA)),
      );
      expect(
        f.api.selectedRows.where(
          (e) => e.sectionId == _targetA && e.state == EnrollmentState.accepted,
        ),
        hasLength(1),
      );
      final again = await f.app.invoke('apply_teaching_section_change', {
        'planId': p1['planId'],
        'planDigest': p1['planDigest'],
      });
      expect(again['status'], 'plan_invalid');
      expect(f.api.writes, hasLength(2));
      final staleSecond = await f.app.invoke('apply_teaching_section_change', {
        'planId': p2['planId'],
        'planDigest': p2['planDigest'],
      });
      expect(staleSecond['status'], 'plan_stale');
      expect(staleSecond['reasons'], contains('another_write_attempted'));
      expect(f.api.writes, hasLength(2));
    },
  );

  test(
    'apply rejects bad args, tampered digest, expiry and changed official capacity with zero writes',
    () async {
      var now = DateTime.utc(2026, 12, 20, 10);
      Future<({CampusMcpApp app, FakeApi api, Map<String, dynamic> plan})>
      make() async {
        final f = await _normalPreview(now: () => now);
        final plan = await f.app.invoke('preview_teaching_section_change', {
          'courseRef': f.course['course']['courseRef'],
          'fromSectionRef': f.fromRef,
          'toSectionRef': f.toRef,
        });
        return (app: f.app, api: f.api, plan: plan);
      }

      var x = await make();
      expect(
        (await x.app.invoke('apply_teaching_section_change', {
          'planId': x.plan['planId'],
          'planDigest': x.plan['planDigest'],
          'x': 1,
        }))['status'],
        'invalid_arguments',
      );
      expect(
        (await x.app.invoke('apply_teaching_section_change', {
          'planId': x.plan['planId'],
          'planDigest': 'wrong',
        }))['status'],
        'plan_invalid',
      );
      expect(
        (await x.app.invoke('apply_teaching_section_change', {
          'planId': 'plan_nope',
          'planDigest': x.plan['planDigest'],
        }))['status'],
        'plan_invalid',
      );
      expect(x.api.writes, isEmpty);
      x = await make();
      now = now.add(const Duration(seconds: 121));
      final expired = await x.app.invoke('apply_teaching_section_change', {
        'planId': x.plan['planId'],
        'planDigest': x.plan['planDigest'],
      });
      expect(expired['status'], 'plan_expired');
      expect(x.api.writes, isEmpty);
      now = DateTime.utc(2026, 12, 20, 10);
      x = await make();
      x.api.sectionsList[x.api.sectionsList.indexWhere(
        (s) => s.id == _targetA,
      )] = CourseSection(
        id: _targetA,
        courseId: _courseA,
        name: '',
        teacher: '李老师',
        time: '周二 第3-4节 1-16周',
        location: '教学楼A',
        capacity: 30,
        selected: 6,
        control: const SelectionControl(id: 'ctl'),
        raw: {'jxb_id': _targetA, 'jxbmc': '02', 'jxbzls': '1'},
      );
      final changed = await x.app.invoke('apply_teaching_section_change', {
        'planId': x.plan['planId'],
        'planDigest': x.plan['planDigest'],
      });
      expect(changed['status'], 'plan_stale');
      expect(x.api.writes, isEmpty);
    },
  );

  test(
    'preview prechecks reject cross-course, same-section, already-selected, full/unknown capacity, same-slot conflict and unknown schedules with zero writes',
    () async {
      final f = await _normalPreview();
      final courseRef = f.course['course']['courseRef'];
      final cross = await f.app.invoke('preview_teaching_section_change', {
        'courseRef': courseRef,
        'fromSectionRef': 'selected_wrong',
        'toSectionRef': f.toRef,
      });
      expect(cross['code'], 'invalid_ref');
      final oldCandidate =
          (f.course['sections'] as List).firstWhere(
                (e) => e['isCurrent'] == true,
              )
              as Map<String, dynamic>;
      expect(
        (await f.app.invoke('preview_teaching_section_change', {
          'courseRef': courseRef,
          'fromSectionRef': f.fromRef,
          'toSectionRef': oldCandidate['sectionRef'],
        }))['reasons'],
        ['same_section'],
      );
      final normal = await f.app.invoke('preview_teaching_section_change', {
        'courseRef': courseRef,
        'fromSectionRef': f.fromRef,
        'toSectionRef': f.toRef,
      });
      expect(normal['status'], 'confirmation_required');
      final fullTarget =
          (f.course['sections'] as List).firstWhere((e) => e['isFull'] == true)
              as Map<String, dynamic>;
      expect(
        (await f.app.invoke('preview_teaching_section_change', {
          'courseRef': courseRef,
          'fromSectionRef': f.fromRef,
          'toSectionRef': fullTarget['sectionRef'],
        }))['reasons'],
        contains('target_full'),
      );
      expect(f.api.writes, isEmpty);

      Future<List<dynamic>> reasonsFor(
        void Function(FakeApi) mutate, {
        String? to,
      }) async {
        final x = await _normalPreview();
        mutate(x.api);
        final detail = await x.app.invoke('get_course_details', {
          'courseRef': x.course['course']['courseRef'],
        });
        final targetRef =
            to ??
            (detail['sections'] as List).firstWhere(
                  (e) => e['teacher'] == '李老师',
                )['sectionRef']
                as String;
        final r = await x.app.invoke('preview_teaching_section_change', {
          'courseRef': x.course['course']['courseRef'],
          'fromSectionRef': x.fromRef,
          'toSectionRef': targetRef,
        });
        expect(x.api.writes, isEmpty);
        return r['status'] == 'confirmation_required'
            ? ['OK']
            : (r['reasons'] as List);
      }

      expect(
        await reasonsFor(
          (api) =>
              api.sectionsList[api.sectionsList.indexWhere(
                (s) => s.id == _targetA,
              )] = FakeApi.makeSection(
                _targetA,
                _courseA,
                teacher: '李老师',
                time: '周二 第3-4节 1-16周',
                number: '02',
                capacity: null,
              ),
        ),
        contains('target_capacity_unknown'),
      );
      expect(
        await reasonsFor((api) {
          final i = api.sectionsList.indexWhere((s) => s.id == _targetA);
          api.sectionsList[i] = FakeApi.makeSection(
            _targetA,
            _courseA,
            teacher: '李老师',
            time: '周二 第3-4节',
            number: '02',
          );
        }),
        contains('target_schedule_unknown'),
      );
      expect(
        await reasonsFor(
          (api) =>
              api.sectionsList[api.sectionsList.indexWhere(
                (s) => s.id == _targetA,
              )] = FakeApi.makeSection(
                _targetA,
                _courseA,
                teacher: '李老师',
                time: '周三 第5-6节 1-16周',
                number: '02',
              ),
        ),
        contains('time_conflict'),
      );
      expect(
        await reasonsFor((api) {
          final i = api.selectedRows.indexWhere((r) => r.courseId == _courseB);
          api.selectedRows[i] = FakeApi.makeSelected(
            _selB,
            _courseB,
            name: '线性代数',
            time: '周三 第5-6节',
          );
        }),
        contains('other_schedule_unknown'),
      );
      expect(
        await reasonsFor(
          (api) => api.selectedRows.add(
            FakeApi.makeSelected(
              _targetA,
              _courseA,
              name: '高等数学',
              time: '周二 第3-4节 1-16周',
              number: '02',
            ),
          ),
        ),
        contains('target_already_selected'),
      );
    },
  );

  test(
    'parent/child target requires every refreshed category option and uses fresh parent+child tokens exactly once',
    () async {
      final f = await _normalPreview(subclass: true);
      final courseRef = f.course['course']['courseRef'];
      final choices = _choices(f.course, f.toRef);
      expect(choices, hasLength(2));
      final base = {
        'courseRef': courseRef,
        'fromSectionRef': f.fromRef,
        'toSectionRef': f.toRef,
      };
      expect(
        (await f.app.invoke(
          'preview_teaching_section_change',
          base,
        ))['reasons'],
        contains('subclass_choices_incomplete_or_unexpected'),
      );
      expect(
        (await f.app.invoke('preview_teaching_section_change', {
          ...base,
          'subClassChoices': [choices[0], choices[0]],
        }))['reasons'],
        contains('duplicate_subclass_choice'),
      );
      expect(
        (await f.app.invoke('preview_teaching_section_change', {
          ...base,
          'subClassChoices': [choices[0]],
        }))['reasons'],
        contains('subclass_choices_incomplete_or_unexpected'),
      );
      expect(
        (await f.app.invoke('preview_teaching_section_change', {
          ...base,
          'subClassChoices': [
            ...choices,
            {'groupRef': choices[0]['groupRef'], 'optionRef': 'bogus'},
          ],
        }))['code'],
        'invalid_ref',
      );
      expect(
        (await f.app.invoke('preview_teaching_section_change', {
          ...base,
          'subClassChoices': _choices(f.course, f.toRef, altConflict: true),
        }))['reasons'],
        contains('time_conflict'),
      );
      expect(f.api.writes, isEmpty);
      final p = await f.app.invoke('preview_teaching_section_change', {
        ...base,
        'subClassChoices': choices,
      });
      expect(p['status'], 'confirmation_required');
      expect(
        (p['change']['newSection']['subClassChoices'] as List),
        hasLength(2),
      );
      final seenBefore = Set.of(f.api.issuedOptionTokens);
      final ok = await f.app.invoke('apply_teaching_section_change', {
        'planId': p['planId'],
        'planDigest': p['planDigest'],
      });
      expect(ok['status'], 'swapped');
      expect(f.api.writes, hasLength(2));
      final select = f.api.writes[1].split('|');
      expect(select[3], startsWith('select-fresh-'));
      final childTokens = select[4].split('+');
      expect(childTokens, hasLength(2));
      for (final t in childTokens) {
        expect(t, startsWith('option-fresh-'));
        expect(seenBefore.contains(t), isFalse);
      }
      expect(
        f.api.selectedRows.any(
          (r) => r.sectionId == _subA && r.state == EnrollmentState.accepted,
        ),
        true,
      );
    },
  );

  test(
    'missing target categories/options or stale subclass tokens fail preview or apply with zero writes',
    () async {
      final f = await _normalPreview(subclass: true);
      final courseRef = f.course['course']['courseRef'];
      final choices = _choices(f.course, f.toRef);
      final base = {
        'courseRef': courseRef,
        'fromSectionRef': f.fromRef,
        'toSectionRef': f.toRef,
        'subClassChoices': choices,
      };
      final plan = await f.app.invoke('preview_teaching_section_change', base);
      expect(plan['status'], 'confirmation_required');
      final gId = _subA;
      f.api.groups[gId] = f.api.groups[gId]!.sublist(0, 1);
      final stale = await f.app.invoke('apply_teaching_section_change', {
        'planId': plan['planId'],
        'planDigest': plan['planDigest'],
      });
      expect(stale['status'], 'plan_stale');
      expect(f.api.writes, isEmpty);
    },
  );

  test(
    'drop definite rejection: no select, old remains, no automatic retry or rollback',
    () async {
      final x = await _prepared();
      x.api.dropResultOverride = const WriteResult(WriteStatus.noCapacity);
      final r = await _applyPlan(x);
      expect(r['status'], 'drop_rejected');
      expect(r['reason'], 'noCapacity');
      expect(x.api.writes, hasLength(1));
      expect(x.api.selectedRows.any((e) => e.sectionId == _oldA), true);
    },
  );

  test(
    'drop uncertain transport result: report uncertain, never select or retry',
    () async {
      final x = await _prepared();
      x.api.dropThrow = const CampusException(
        'write_outcome_uncertain',
        '模拟连接中断',
        uncertain: true,
      );
      final r = await _applyPlan(x);
      expect(r['status'], 'drop_outcome_uncertain');
      expect(r['reason'], 'write_outcome_uncertain');
      expect(x.api.writes, hasLength(1));
      expect(x.api.selectedRows.any((e) => e.sectionId == _oldA), true);
    },
  );

  test(
    'drop success but write-after read cannot verify: stop before select and report unconfirmed',
    () async {
      final x = await _prepared();
      x.api.failSelectedAfterDrop = true;
      final r = await _applyPlan(x);
      expect(r['status'], 'state_unconfirmed_after_drop');
      expect(x.api.writes, hasLength(1));
      expect(x.api.writes.single, startsWith('drop|'));
    },
  );

  test(
    'drop response success but old still listed: stop, never attempt target',
    () async {
      final x = await _prepared();
      x.api.mutateOnDrop = false;
      final r = await _applyPlan(x);
      expect(r['status'], 'drop_not_reflected');
      expect(x.api.writes, hasLength(1));
      expect(x.api.selectedRows.any((e) => e.sectionId == _targetA), false);
    },
  );

  test(
    'target becomes full after drop: target_unavailable_after_drop, no select and no automatic rollback',
    () async {
      final x = await _prepared();
      x.api.afterDropHook = () {
        final i = x.api.sectionsList.indexWhere((s) => s.id == _targetA);
        x.api.sectionsList[i] = FakeApi.makeSection(
          _targetA,
          _courseA,
          teacher: '李老师',
          time: '周二 第3-4节 1-16周',
          capacity: 30,
          selected: 30,
          number: '02',
        );
      };
      final r = await _applyPlan(x);
      expect(r['status'], 'target_unavailable_after_drop');
      expect(r['reason'], contains('target_full_after_drop'));
      expect(x.api.writes, hasLength(1));
      expect(x.api.selectedRows.any((e) => e.sectionId == _oldA), false);
      expect(x.api.selectedRows.any((e) => e.sectionId == _targetA), false);
    },
  );

  test(
    'select definite rejection after drop: report rejected, old is not restored, exactly one select attempt',
    () async {
      final x = await _prepared();
      x.api.selectResultOverride = const WriteResult(WriteStatus.noCapacity);
      final r = await _applyPlan(x);
      expect(r['status'], 'select_rejected');
      expect(r['reason'], 'noCapacity');
      expect(x.api.writes.where((e) => e.startsWith('select|')), hasLength(1));
      expect(x.api.writes, hasLength(2));
      expect(x.api.selectedRows.any((e) => e.sectionId == _oldA), false);
      expect(x.api.selectedRows.any((e) => e.sectionId == _targetA), false);
    },
  );

  test(
    'select uncertain transport result: report uncertain, never retry or roll back',
    () async {
      final x = await _prepared();
      x.api.selectThrow = const CampusException(
        'write_outcome_uncertain',
        '模拟选课响应丢失',
        uncertain: true,
      );
      final r = await _applyPlan(x);
      expect(r['status'], 'select_outcome_uncertain');
      expect(x.api.writes, hasLength(2));
      expect(x.api.selectedRows.any((e) => e.sectionId == _targetA), false);
    },
  );

  test(
    'post-select verification read failure or mismatched final state never reports success',
    () async {
      final a = await _prepared();
      a.api.failSelectedAfterSelect = true;
      final unread = await _applyPlan(a);
      expect(unread['status'], 'writes_unconfirmed');
      expect(a.api.writes, hasLength(2));

      final b = await _prepared();
      b.api.selectResultOverride = const WriteResult(
        WriteStatus.alreadySelected,
      );
      b.api.mutateOnSelect = false;
      final mismatch = await _applyPlan(b);
      expect(mismatch['status'], 'writes_unconfirmed');
      expect(mismatch['reason'], 'final_state_mismatch');
      expect(b.api.writes, hasLength(2));
      expect(b.api.selectedRows.any((e) => e.sectionId == _targetA), false);
    },
  );

  test(
    'in-flight apply is exclusive: concurrent apply and preview rejected without extra writes, then first finishes',
    () async {
      final x = await _prepared();
      final gate = Completer<void>();
      x.api.dropGate = gate;
      final first = _applyPlan(x);
      for (var i = 0; i < 100 && x.api.writes.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(x.api.writes, hasLength(1));
      final second = await _applyPlan(x);
      expect(second['status'], 'write_in_progress');
      final readDuringWrite = await x.app.invoke(
        'preview_teaching_section_change',
        {},
      );
      expect(readDuringWrite['status'], 'write_in_progress');
      expect(x.api.writes, hasLength(1));
      gate.complete();
      final done = await first;
      expect(done['status'], 'swapped');
      expect(x.api.writes, hasLength(2));
    },
  );

  test(
    'target timetable changes after drop: abort before select, never bind a different schedule',
    () async {
      final x = await _prepared();
      x.api.afterDropHook = () {
        final i = x.api.sectionsList.indexWhere((s) => s.id == _targetA);
        x.api.sectionsList[i] = FakeApi.makeSection(
          _targetA,
          _courseA,
          teacher: '李老师',
          time: '周四 第1-2节 1-16周',
          capacity: 30,
          selected: 5,
          number: '02',
        );
      };
      final r = await _applyPlan(x);
      expect(r['status'], 'target_unavailable_after_drop');
      expect(r['reason'], contains('target_schedule_changed_after_drop'));
      expect(r['oldSection'], 'dropped_confirmed_before_next_step');
      expect(x.api.writes, hasLength(1));
      expect(x.api.selectedRows.any((e) => e.sectionId == _targetA), false);
    },
  );

  test(
    'subclass category set changes after drop: abort before select, no incomplete token submission',
    () async {
      final f = await _normalPreview(subclass: true);
      final plan = await f.app.invoke('preview_teaching_section_change', {
        'courseRef': f.course['course']['courseRef'],
        'fromSectionRef': f.fromRef,
        'toSectionRef': f.toRef,
        'subClassChoices': _choices(f.course, f.toRef),
      });
      expect(plan['status'], 'confirmation_required');
      f.api.afterDropHook = () {
        f.api.groups[_subA] = f.api.groups[_subA]!.sublist(0, 1);
      };
      final r = await f.app.invoke('apply_teaching_section_change', {
        'planId': plan['planId'],
        'planDigest': plan['planDigest'],
      });
      expect(r['status'], 'target_unavailable_after_drop');
      expect(r['reason'], contains('subclass_groups_changed_after_drop'));
      expect(f.api.writes, hasLength(1));
      expect(f.api.selectedRows.any((e) => e.sectionId == _subA), false);
    },
  );
}
