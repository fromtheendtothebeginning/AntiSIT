import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';
import 'package:plugin_course_select/course_select_page_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

CourseScope _scope() => CourseScope(
  id: 'scope-1',
  name: '主修选课',
  term: '2026-2027-1',
  params: const {
    'xkxnm': '2026',
    'xkxqm': '12',
    'xkkz_id': 'KZ1',
    'kklxdm': '1',
  },
);

const _offer = CourseOffer(
  id: 'K001',
  name: '高等数学',
  teacher: '李老师',
  time: '周一1-2节',
  location: 'A101',
  credit: '4.0',
  capacity: 60,
  selected: 12,
  scopeId: 'scope-1',
  raw: {'kch_id': 'K001', 'kcmc': '高等数学'},
);

const _section = CourseSection(
  id: 'JXB1',
  courseId: 'K001',
  name: '高等数学01班',
  teacher: '李老师',
  time: '周一1-2节',
  location: 'A101',
  capacity: 60,
  selected: 12,
  raw: {'do_jxb_id': 'T1'},
  control: ZfSelectionControl(id: 'KZ1', xh: 'XH1'),
);

const _selected = SelectedCourse(
  id: 'JXB1',
  name: '高等数学',
  teacher: '李老师',
  courseId: 'K001',
  sectionId: 'JXB1',
  time: '周一1-2节',
  location: 'A101',
  credit: '4.0',
  raw: {'kch_id': 'K001'},
);

const _preview = TimetablePreviewData(
  title: '课表预览',
  weekCount: 20,
  inferredWeeks: true,
  courses: [
    TimetablePreviewCourse(
      id: 'pv-0',
      name: '高等数学',
      sectionName: '01 班',
      place: 'A101',
      teachers: '李老师',
      code: 'K001',
      kind: 'target',
      day: 0,
      startSlot: 0,
      endSlot: 1,
      weeks: {3, 1, 2},
      weeksInferred: true,
    ),
  ],
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SecureStore.I = MemorySecureStore();
    await AppState.I.load();
    AppState.I
      ..demo = false
      ..mode = AppMode.server
      ..token = 'test-token'
      ..username = '25110001'
      ..serverUrl = 'http://127.0.0.1:9999'
      ..creds = (CampusCreds()
        ..studentId = '25110001'
        ..password = 'pw');
  });

  test('跨实例复用教学班冲突，计划变化或切换账号不复用', () async {
    final scope = _scope();
    CoursePlanEntry entry(String id, String time) => CoursePlanEntry(
      key: id,
      scopeId: scope.id,
      offerId: id,
      sectionId: id,
      name: id,
      rawTime: time,
      meetings: parseCourseMeetings(time),
    );
    final selected = entry('selected', '周二1-2节');
    final pending = entry(
      'pending',
      '周一1-2节',
    ).copyWith(kind: CoursePlanKind.target);
    final first = PersistentSectionConflicts();
    first.cache.updatePlan([selected, pending]);
    expect(first.cache.conflicts(scope, _offer, _section), isTrue);
    await first.flush();

    final next = PersistentSectionConflicts();
    await next.restore();
    next.cache.updatePlan([pending, selected]);
    expect(next.cache.snapshot()['rows'], hasLength(1));
    var misses = 0;
    final cache = SectionConflictCache(onMiss: () => misses++);
    cache.restore(next.cache.snapshot());
    cache.updatePlan([selected, pending]);
    expect(cache.conflicts(scope, _offer, _section), isTrue);
    expect(misses, 0);
    final moved = CourseSection.fromJson({
      ..._section.toJson(),
      'time': '周三1-2节',
    });
    expect(cache.conflicts(scope, _offer, moved), isFalse);
    final added = CourseSection.fromJson({
      ..._section.toJson(),
      'id': 'new',
      'time': '周三1-2节',
    });
    expect(cache.conflicts(scope, _offer, added), isFalse);
    expect(misses, 2);
    cache.updatePlan([selected]);
    expect(cache.conflicts(scope, _offer, _section), isFalse);
    cache.updatePlan([entry('selected', '周一1-2节')]);
    expect(cache.conflicts(scope, _offer, _section), isTrue);
    expect(misses, 4);

    AppState.I.username = 'other';
    final other = PersistentSectionConflicts();
    await other.restore();
    other.cache.updatePlan([selected, pending]);
    expect(other.cache.snapshot()['rows'], isEmpty);
  });

  test('选课模型和预览数据 JSON 往返保持字段', () {
    final scope = _scope();
    expect(CourseScope.fromJson(scope.toJson()).toJson(), scope.toJson());
    expect(CourseOffer.fromJson(_offer.toJson()).toJson(), _offer.toJson());
    expect(
      CourseSection.fromJson(_section.toJson()).toJson(),
      _section.toJson(),
    );
    expect(
      SelectedCourse.fromJson(_selected.toJson()).toJson(),
      _selected.toJson(),
    );
    expect(
      ZfSelectionControl.fromJson(_section.control.toJson()).toJson(),
      _section.control.toJson(),
    );
    final preview = TimetablePreviewData.fromJson(_preview.toJson());
    expect(preview.toJson(), _preview.toJson());
    expect(preview.courses.single.weeks, [1, 2, 3]);
  });

  test('旧预览缓存版本作废，新缓存保留归组 key，旧 JSON 缺字段可解析', () async {
    final oldKey =
        'course_select.preview.v1.${courseSelectFingerprint(ApiClient.I.courseSelectCacheNamespace)}';
    await ToolPageCache.write(oldKey, {'data': _preview.toJson()});
    expect(await CourseSelectPageCache.readPreview(), isNull);

    const withKey = TimetablePreviewData(
      title: '课表预览',
      weekCount: 3,
      courses: [
        TimetablePreviewCourse(
          id: 'pv-0',
          name: '高等数学',
          sectionName: '01 班',
          place: 'A101',
          teachers: '李老师',
          code: 'K001',
          kind: 'selected',
          day: 0,
          startSlot: 0,
          endSlot: 1,
          weeks: {1, 2},
          weeksInferred: false,
          courseKey: 'selected:s1|JXB1',
        ),
      ],
    );
    await CourseSelectPageCache.writePreview(withKey);
    final restored = await CourseSelectPageCache.readPreview();
    expect(restored?.courses.single.courseKey, 'selected:s1|JXB1');
    expect(restored?.courses.single.code, 'K001');

    final oldCourse = Map<String, dynamic>.from(
      _preview.toJson()['courses'][0] as Map,
    )..remove('courseKey');
    expect(TimetablePreviewCourse.fromJson(oldCourse).courseKey, isEmpty);
  });

  test('持久缓存按账号隔离并可容忍损坏数据', () async {
    final scope = _scope();
    final scopeKey = courseScopeCacheKey(scope);
    await CourseSelectPageCache.writeScopes(
      CachedCourseScopes(scopes: [scope], scopeIndex: 0),
    );
    await CourseSelectPageCache.writeScopeView(
      scope,
      const CachedScopeView(
        offers: [_offer],
        expanded: 'scope-1|K001',
        sections: [_section],
      ),
    );
    await CourseSelectPageCache.writeSelected({
      scopeKey: const [_selected],
    });
    await CourseSelectPageCache.writePreview(_preview);

    expect(
      (await CourseSelectPageCache.readScopes())?.toJson(),
      CachedCourseScopes(scopes: [scope], scopeIndex: 0).toJson(),
    );
    final view = await CourseSelectPageCache.readScopeView(scope);
    expect(view?.toJson(), isNotNull);
    expect(view?.offers.single.toJson(), _offer.toJson());
    expect(view?.toJson().containsKey('hasMore'), isFalse);
    expect(view?.expanded, 'scope-1|K001');
    expect(view?.sections?.single.toJson(), _section.toJson());
    final selected = await CourseSelectPageCache.readSelected();
    expect(selected?[scopeKey]?.single.toJson(), _selected.toJson());
    expect(
      (await CourseSelectPageCache.readPreview())?.toJson(),
      _preview.toJson(),
    );

    AppState.I.creds = (CampusCreds()
      ..studentId = '25110002'
      ..password = 'pw');
    expect(await CourseSelectPageCache.readScopes(), isNull);
    expect(await CourseSelectPageCache.readScopeView(scope), isNull);
    expect(await CourseSelectPageCache.readSelected(), isNull);
    expect(await CourseSelectPageCache.readPreview(), isNull);

    AppState.I.creds = (CampusCreds()
      ..studentId = '25110001'
      ..password = 'pw');
    final ns = courseSelectFingerprint(ApiClient.I.courseSelectCacheNamespace);
    await ToolPageCache.write('course_select.scopes.v1.$ns', {
      'scopes': 'broken',
    });
    expect(await CourseSelectPageCache.readScopes(), isNull);
  });
}
