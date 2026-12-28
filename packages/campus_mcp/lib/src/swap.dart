import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'course_gateway.dart';
import 'models.dart';
import 'protocol.dart';
import 'refs.dart';
import 'schedule.dart';

const _ruleVersion = 1;
const _courseKind = 'course';
const _selectedKind = 'selected';
const _candidateKind = 'candidate';
const _groupKind = 'group';
const _optionKind = 'option';

class _PrecheckFailure implements Exception {
  _PrecheckFailure(this.reasons);
  final List<String> reasons;
}

class _RequestedChoice {
  const _RequestedChoice(
    this.kind,
    this.stableId,
    this.groupRef,
    this.optionRef,
  );
  final String kind;
  final String stableId;
  final String groupRef;
  final String optionRef;
}

class _ChoiceView {
  const _ChoiceView({
    required this.kind,
    required this.kindName,
    required this.stableId,
    required this.name,
    required this.teacher,
    required this.rawTime,
  });
  final String kind;
  final String kindName;
  final String stableId;
  final String name;
  final String teacher;
  final String rawTime;
}

class _RemainingSchedule {
  const _RemainingSchedule(
    this.courseId,
    this.sectionId,
    this.state,
    this.rawTime,
    this.childTimes,
    this.meetings,
    this.name,
  );
  final String courseId;
  final String sectionId;
  final EnrollmentState state;
  final String rawTime;
  final List<String> childTimes;
  final List<CourseMeeting> meetings;
  final String name;
}

class _Candidate {
  _Candidate({
    required this.scope,
    required this.oldRow,
    required this.oldChildTokens,
    required this.oldRawTime,
    required this.oldChildTimes,
    required this.offer,
    required this.target,
    required this.targetGroupViews,
    required this.targetSubTokens,
    required this.remaining,
    required this.targetTimes,
    required this.digest,
    required this.oldMeetings,
  });
  final CourseScope scope;
  final SelectedCourse oldRow;
  final List<String> oldChildTokens;
  final String oldRawTime;
  final List<String> oldChildTimes;
  final CourseOffer offer;
  final CourseSection target;
  final List<_ChoiceView> targetGroupViews;
  final List<String> targetSubTokens;
  final List<_RemainingSchedule> remaining;
  final List<CourseMeeting> targetTimes;
  final String digest;
  final List<CourseMeeting> oldMeetings;
}

class _Plan {
  _Plan({
    required this.id,
    required this.digest,
    required this.courseRef,
    required this.fromRef,
    required this.toRef,
    required this.courseId,
    required this.fromSectionId,
    required this.toSectionId,
    required this.choices,
    required this.expiresAt,
    required this.epoch,
  });
  final String id;
  final String digest;
  final String courseRef;
  final String fromRef;
  final String toRef;
  final String courseId;
  final String fromSectionId;
  final String toSectionId;
  final List<_RequestedChoice> choices;
  final DateTime expiresAt;
  final int epoch;
}

/// 真实换教学班：严格预检 → 一次性计划 → 退旧一次 → 核实 → 选新一次 → 写后核实。
class SectionSwapService {
  SectionSwapService(
    this.gateway,
    this.refs, {
    DateTime Function()? now,
    this.planTtl = const Duration(seconds: 120),
  }) : _now = now ?? DateTime.now;

  final CourseApi gateway;
  final RefStore refs;
  final DateTime Function() _now;
  final Duration planTtl;
  final Map<String, _Plan> _plans = {};
  bool _busy = false;
  int _epoch = 0;

  Duration _retention() => planTtl + const Duration(minutes: 8);

  void _prune() {
    final now = _now();
    _plans.removeWhere((_, p) => now.isAfter(p.expiresAt.add(_retention())));
    if (_plans.length > 64) {
      final oldest = _plans.values.toList()
        ..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
      for (final p in oldest.take(_plans.length - 64)) {
        _plans.remove(p.id);
      }
    }
  }

  Map<String, dynamic> _stale([
    List<String> reasons = const ['state_changed'],
  ]) => {
    'status': 'plan_stale',
    'message':
        '官方状态、名额、身份或预检条件已变化；本次零写入。请重新调用 preview_teaching_section_change，并再次让用户确认。',
    'reasons': reasons,
  };

  Map<String, dynamic> _precheckFailure(
    _PrecheckFailure e, {
    bool duringApply = false,
  }) => {
    'status': duringApply ? 'plan_stale' : 'precondition_failed',
    'message': duringApply ? '预检条件已不成立；本次未写入旧班或新班。' : '预检未通过，尚未写入任何内容。',
    'reasons': e.reasons,
  };

  Future<Map<String, dynamic>> preview(Map<String, dynamic> args) async {
    if (_busy) {
      return const {
        'status': 'write_in_progress',
        'message': '当前进程正在执行另一项真实换班，只读预检暂不可用。',
      };
    }
    _prune();
    try {
      final parsed = _parsePreviewArgs(args);
      final candidate = await _buildCandidate(
        parsed.$1,
        parsed.$2,
        parsed.$3,
        parsed.$4,
      );
      final planId = opaqueId('plan');
      final digest = candidate.digest;
      final expires = _now().toUtc().add(planTtl);
      final plan = _Plan(
        id: planId,
        digest: digest,
        courseRef: parsed.$1,
        fromRef: parsed.$2,
        toRef: parsed.$3,
        courseId: candidate.oldRow.courseId,
        fromSectionId: candidate.oldRow.stableSectionId,
        toSectionId: candidate.target.id,
        choices: parsed.$4,
        expiresAt: expires,
        epoch: _epoch,
      );
      _plans[planId] = plan;
      return {
        'status': 'confirmation_required',
        'message':
            '预览仅供确认；尚未发送任何退课或选课请求。宿主必须先向用户展示变化与风险，得到明确批准后才能调用 apply_teaching_section_change。',
        'planId': planId,
        'planDigest': digest,
        'expiresAt': expires.toIso8601String(),
        'change': _previewJson(candidate, parsed.$2, parsed.$3),
        'safety': {
          'atomic': false,
          'autoRetry': false,
          'autoRollback': false,
          'risk':
              '真实换班由先退旧教学班、再选新教学班两步组成，不是教务原子交换。退旧成功后，新班仍可能被占、被业务拒绝或结果不确定，旧位置不保证能选回。',
        },
        'nextStep':
            '仅在用户明确确认以上变化和风险后，把 planId 与 planDigest 原样交给 apply_teaching_section_change。计划一次性、短期有效；任何状态变化需重新预览。',
      };
    } on _PrecheckFailure catch (e) {
      return _precheckFailure(e);
    }
  }

  (String, String, String, List<_RequestedChoice>) _parsePreviewArgs(
    Map<String, dynamic> args,
  ) {
    const allowed = {
      'courseRef',
      'fromSectionRef',
      'toSectionRef',
      'subClassChoices',
    };
    if (args.keys.any((k) => !allowed.contains(k))) {
      throw const CampusException(
        'invalid_arguments',
        'preview_teaching_section_change 包含未定义参数。',
      );
    }
    for (final k in const ['courseRef', 'fromSectionRef', 'toSectionRef']) {
      if (args[k] is! String || (args[k] as String).isEmpty) {
        throw CampusException(
          'invalid_arguments',
          '缺少字符串参数 $k；必须使用 get_course_details 返回的不透明引用。',
        );
      }
    }
    final rawChoices = args['subClassChoices'];
    if (rawChoices != null && rawChoices is! List) {
      throw const CampusException(
        'invalid_arguments',
        'subClassChoices 必须是 [{groupRef, optionRef}] 数组。',
      );
    }
    final refsOut = <_RequestedChoice>[];
    for (final raw in (rawChoices as List? ?? const [])) {
      if (raw is! Map ||
          raw.keys.any((k) => k != 'groupRef' && k != 'optionRef') ||
          raw['groupRef'] is! String ||
          raw['optionRef'] is! String) {
        throw const CampusException(
          'invalid_arguments',
          '每个 subClassChoices 项只能含字符串 groupRef 与 optionRef。',
        );
      }
      final groupRef = raw['groupRef'] as String;
      final optionRef = raw['optionRef'] as String;
      final g = refs.payloadOf(groupRef, kinds: {_groupKind});
      final o = refs.payloadOf(optionRef, kinds: {_optionKind});
      final sameParent =
          g['scopeId'] == o['scopeId'] &&
          g['courseId'] == o['courseId'] &&
          g['sectionId'] == o['sectionId'];
      if (!sameParent ||
          g['kind'] != o['kind'] ||
          (o['stableId'] ?? '').isEmpty) {
        throw const CampusException(
          'invalid_ref',
          '子教学班组与选项引用不匹配；请重新调用 get_course_details。',
        );
      }
      refsOut.add(
        _RequestedChoice(
          g['kind'] ?? '',
          o['stableId'] ?? '',
          groupRef,
          optionRef,
        ),
      );
    }
    return (
      args['courseRef'] as String,
      args['fromSectionRef'] as String,
      args['toSectionRef'] as String,
      refsOut,
    );
  }

  Future<
    (_CourseScopeKind, CourseScope, SelectedCourse, CourseOffer, CourseSection)
  >
  _locate(String courseRef, String fromRef, String toRef) async {
    final c = refs.payloadOf(courseRef, kinds: {_courseKind});
    final f = refs.payloadOf(fromRef, kinds: {_selectedKind});
    final t = refs.payloadOf(toRef, kinds: {_candidateKind});
    final scopeId = c['scopeId'] ?? '';
    final courseId = c['courseId'] ?? '';
    if (scopeId.isEmpty ||
        courseId.isEmpty ||
        f['scopeId'] != scopeId ||
        t['scopeId'] != scopeId ||
        f['courseId'] != courseId ||
        t['courseId'] != courseId) {
      throw const CampusException(
        'invalid_ref',
        '课程、旧班、新班必须属于同一门课和同一选课范围；请重新查询。',
      );
    }
    if ((f['sectionId'] ?? '').isEmpty || (t['sectionId'] ?? '').isEmpty) {
      throw const CampusException('invalid_ref', '教学班引用缺少可核实的稳定身份；请重新查询。');
    }
    return _locateFresh(
      scopeId,
      courseId,
      f['sectionId'] ?? '',
      t['sectionId'] ?? '',
      c['name'] ?? '',
      c['code'] ?? '',
    );
  }

  Future<
    (_CourseScopeKind, CourseScope, SelectedCourse, CourseOffer, CourseSection)
  >
  _locateFresh(
    String scopeId,
    String courseId,
    String fromSectionId,
    String toSectionId,
    String fallbackName,
    String fallbackCode,
  ) async {
    if (fromSectionId == toSectionId) {
      throw _PrecheckFailure(['same_section']);
    }
    final scopes = await gateway.scopes();
    CourseScope? scope;
    for (final s in scopes) {
      if (s.id == scopeId) scope = s;
    }
    if (scope == null) throw _PrecheckFailure(['scope_gone']);
    final rows = await gateway.selected(scope);
    final oldMatches = rows
        .where(
          (r) => r.courseId == courseId && r.stableSectionId == fromSectionId,
        )
        .toList();
    if (oldMatches.length != 1) {
      throw _PrecheckFailure([
        oldMatches.isEmpty
            ? 'old_section_not_selected'
            : 'old_section_ambiguous',
      ]);
    }
    final old = oldMatches.single;
    if (old.state != EnrollmentState.accepted) {
      throw _PrecheckFailure(['old_section_not_accepted']);
    }
    if (!old.canDrop) {
      throw _PrecheckFailure(['old_section_not_droppable']);
    }
    final located = await _findTarget(
      scope,
      courseId,
      toSectionId,
      fallbackName,
      fallbackCode,
    );
    final offer = located.$1;
    final target = located.$2;
    if (rows.any((r) => r.stableSectionId == target.id)) {
      throw _PrecheckFailure(['target_already_selected']);
    }
    return (_CourseScopeKind.course, scope, old, offer, target);
  }

  Future<(CourseOffer, CourseSection)> _findTarget(
    CourseScope scope,
    String courseId,
    String sectionId,
    String fallbackName,
    String fallbackCode,
  ) async {
    final keywords = <String>[];
    for (final k in [fallbackCode, fallbackName]) {
      if (k.trim().isNotEmpty && !keywords.contains(k.trim())) {
        keywords.add(k.trim());
      }
    }
    var offers = <CourseOffer>[];
    final attempts = [...keywords, ''];
    for (final keyword in attempts) {
      offers = await gateway.offers(scope, keyword: keyword);
      if (offers.any((o) => o.id == courseId)) break;
    }
    final matchingOffers = offers.where((o) => o.id == courseId).toList();
    for (final offer in matchingOffers) {
      final sections = await gateway.sections(offer);
      for (final s in sections) {
        if (s.id == sectionId && s.id.isNotEmpty) return (offer, s);
      }
    }
    throw _PrecheckFailure(['target_section_not_found']);
  }

  Future<List<SelectedSubClass>> _freshChildRows(
    CourseScope scope,
    List<SelectedCourse> rows,
  ) async {
    final need = rows.where((r) => r.hasSubClasses).toList();
    if (need.isEmpty) return const [];
    return gateway.selectedSubClasses(scope, need);
  }

  List<String> _childTimes(List<SelectedSubClass> all, String parent) => [
    for (final r in all)
      if (r.parentJxbId == parent && r.time.trim().isNotEmpty) r.time.trim(),
  ];

  List<String> _childTokens(List<SelectedSubClass> all, String parent) => [
    for (final r in all)
      if (r.parentJxbId == parent && r.token.trim().isNotEmpty) r.token.trim(),
  ];

  Future<_Candidate> _buildCandidate(
    String courseRef,
    String fromRef,
    String toRef,
    List<_RequestedChoice> requested,
  ) async {
    final located = await _locate(courseRef, fromRef, toRef);
    final scope = located.$2;
    final old = located.$3;
    final offer = located.$4;
    final target = located.$5;
    if (old.courseId.isEmpty ||
        target.courseId != old.courseId ||
        offer.id != old.courseId) {
      throw _PrecheckFailure(['course_identity_mismatch']);
    }

    final allRows = await gateway.selected(scope);
    final childRows = await _freshChildRows(scope, allRows);
    final oldChildren = old.hasSubClasses
        ? _childTokens(childRows, old.stableSectionId)
        : const <String>[];
    if (old.hasSubClasses && oldChildren.isEmpty) {
      throw _PrecheckFailure(['old_subclasses_tokens_missing']);
    }
    final oldChildTimes = old.hasSubClasses
        ? _childTimes(childRows, old.stableSectionId)
        : const <String>[];

    if (target.capacity == null || target.selected == null) {
      throw _PrecheckFailure(['target_capacity_unknown']);
    }
    if (target.selected! < 0 || target.capacity! <= 0) {
      throw _PrecheckFailure(['target_capacity_unknown']);
    }
    final remainingSeats = target.capacity! - target.selected!;
    if (remainingSeats <= 0) throw _PrecheckFailure(['target_full']);

    final remainingRows = allRows
        .where(
          (r) =>
              r.token != old.token || r.stableSectionId != old.stableSectionId,
        )
        .toList();
    final remaining = <_RemainingSchedule>[];
    for (final r in remainingRows) {
      final ct = r.hasSubClasses
          ? _childTimes(childRows, r.stableSectionId)
          : const <String>[];
      if (r.hasSubClasses && ct.isEmpty) {
        throw _PrecheckFailure([
          'other_schedule_unknown',
          '课程「${r.name}」的子班时间不可核实',
        ]);
      }
      final rawTime = _mergeTimes([r.time, ...ct]);
      final meetings = parseMeetings(rawTime);
      if (meetings.isEmpty || meetings.any((m) => m.weeksInferred)) {
        throw _PrecheckFailure([
          'other_schedule_unknown',
          '课程「${r.name}」的周次或节次不可核实',
        ]);
      }
      remaining.add(
        _RemainingSchedule(
          r.courseId,
          r.stableSectionId,
          r.state,
          rawTime,
          ct,
          meetings,
          r.name,
        ),
      );
    }

    final groups = target.hasSubClasses
        ? await _loadGroups(offer, target)
        : const <SubClassGroup>[];
    final choiceOptions = <SubClassOption>[];
    final choiceViews = <_ChoiceView>[];
    final tokens = <String>[];
    if (target.hasSubClasses) {
      final byKind = <String, _RequestedChoice>{};
      for (final c in requested) {
        if (byKind.containsKey(c.kind)) {
          throw _PrecheckFailure(['duplicate_subclass_choice']);
        }
        byKind[c.kind] = c;
      }
      final expectedKinds = groups.map((g) => g.kind).toSet();
      if (byKind.length != expectedKinds.length ||
          !expectedKinds.containsAll(byKind.keys)) {
        throw _PrecheckFailure(['subclass_choices_incomplete_or_unexpected']);
      }
      for (final g in groups) {
        final want = byKind[g.kind]!;
        SubClassOption? found;
        for (final o in g.options) {
          if (o.stableId == want.stableId && o.token.trim().isNotEmpty) {
            found = o;
          }
        }
        if (found == null) throw _PrecheckFailure(['subclass_option_gone']);
        choiceOptions.add(found);
        choiceViews.add(
          _ChoiceView(
            kind: g.kind,
            kindName: g.kindName,
            stableId: found.stableId,
            name: found.name,
            teacher: found.teacher,
            rawTime: found.time,
          ),
        );
        tokens.add(found.token);
      }
    } else if (requested.isNotEmpty) {
      throw _PrecheckFailure(['unexpected_subclass_choices']);
    }

    final baseTime = target.time.trim().isNotEmpty ? target.time : offer.time;
    List<String> optionTimes = const [];
    if (target.hasSubClasses) {
      optionTimes = choiceOptions.map((o) => o.time.trim()).toList();
      if (optionTimes.any((t) => t.isEmpty)) {
        throw _PrecheckFailure(['target_schedule_unknown']);
      }
    }
    final targetTimesRaw = _mergeTimes([baseTime, ...optionTimes]);
    final targetMeetings = parseMeetings(targetTimesRaw);
    if (targetMeetings.isEmpty || targetMeetings.any((m) => m.weeksInferred)) {
      throw _PrecheckFailure(['target_schedule_unknown']);
    }
    final conflicts = <String>[];
    for (final other in remaining) {
      for (final tm in targetMeetings) {
        for (final om in other.meetings) {
          if (tm.conflictsWith(om)) {
            final label = '${other.name}：${describeMeeting(om)}';
            if (!conflicts.contains(label)) conflicts.add(label);
          }
        }
      }
    }
    if (conflicts.isNotEmpty) {
      throw _PrecheckFailure(['time_conflict', ...conflicts]);
    }

    final oldRawTime = _mergeTimes([old.time, ...oldChildTimes]);
    final oldMeetings = parseMeetings(oldRawTime);
    final digest = _digest(
      scope: scope,
      old: old,
      oldRawTime: oldRawTime,
      oldChildTimes: oldChildTimes,
      target: target,
      targetTimesRaw: targetTimesRaw,
      choiceOptions: choiceOptions,
      remaining: remaining,
    );
    return _Candidate(
      scope: scope,
      oldRow: old,
      oldChildTokens: oldChildren,
      oldRawTime: oldRawTime,
      oldChildTimes: oldChildTimes,
      offer: offer,
      target: target,
      targetGroupViews: choiceViews,
      targetSubTokens: tokens,
      remaining: remaining,
      targetTimes: targetMeetings,
      digest: digest,
      oldMeetings: oldMeetings,
    );
  }

  Future<List<SubClassGroup>> _loadGroups(
    CourseOffer offer,
    CourseSection target,
  ) async {
    try {
      final groups = await gateway.subClassGroups(offer, target);
      if (groups.isEmpty) {
        throw const CampusException(
          'subclasses_unavailable',
          '官方未返回可用的子教学班选项。',
        );
      }
      return groups;
    } on _PrecheckFailure {
      rethrow;
    } on CampusException catch (e) {
      if (e.code == 'subclasses_unavailable' || e.code == 'protocol_error') {
        throw _PrecheckFailure(['subclasses_unavailable']);
      }
      rethrow;
    }
  }

  String _mergeTimes(List<String> raw) {
    final out = <String>[];
    for (final r in raw) {
      final t = r.trim();
      if (t.isNotEmpty && !out.contains(t)) out.add(t);
    }
    return out.join('；');
  }

  String _digest({
    required CourseScope scope,
    required SelectedCourse old,
    required String oldRawTime,
    required List<String> oldChildTimes,
    required CourseSection target,
    required String targetTimesRaw,
    required List<SubClassOption> choiceOptions,
    required List<_RemainingSchedule> remaining,
  }) {
    final rem = [...remaining]
      ..sort(
        (a, b) => '${a.courseId}|${a.sectionId}'.compareTo(
          '${b.courseId}|${b.sectionId}',
        ),
      );
    final canonical = {
      'ruleVersion': _ruleVersion,
      'scopeId': scope.id,
      'courseId': old.courseId,
      'fromSectionId': old.stableSectionId,
      'fromState': old.state.name,
      'fromRawTime': oldRawTime,
      'fromChildTimes': [...oldChildTimes]..sort(),
      'toSectionId': target.id,
      'toCapacity': target.capacity,
      'toSelected': target.selected,
      'toName': target.name,
      'toTeacher': target.teacher,
      'toRawTime': targetTimesRaw,
      'choices':
          [
            for (final o in choiceOptions)
              {
                'kind': o.kind,
                'stableId': o.stableId,
                'name': o.name,
                'time': o.time,
              },
          ]..sort(
            (a, b) => '${a['kind']}|${a['stableId']}'.compareTo(
              '${b['kind']}|${b['stableId']}',
            ),
          ),
      'remaining': [
        for (final r in rem)
          {
            'courseId': r.courseId,
            'sectionId': r.sectionId,
            'state': r.state.name,
            'rawTime': r.rawTime,
            'childTimes': [...r.childTimes]..sort(),
          },
      ],
    };
    return sha256.convert(utf8.encode(jsonEncode(canonical))).toString();
  }

  Map<String, dynamic> _oldView(_Candidate c, String fromRef) {
    final number = readableClassNumber(c.oldRow.raw);
    final name = readableClassName(c.oldRow.raw);
    return {
      'sectionRef': fromRef,
      'name': c.oldRow.name,
      'publicCode': readableCode([
        c.oldRow.raw['kch'] ?? '',
        c.oldRow.raw['kch_id'] ?? '',
        c.oldRow.courseId,
      ]),
      'teachingClass': {
        'name': name.isEmpty ? null : name,
        'number': number.isEmpty ? '未提供公开编号' : number,
      },
      'teacher': c.oldRow.teacher,
      'rawTime': c.oldRawTime,
      'meetings': c.oldMeetings.map((m) => m.toJson()).toList(),
      'location': c.oldRow.location,
      'credit': c.oldRow.credit,
    };
  }

  Map<String, dynamic> _previewJson(
    _Candidate c,
    String fromRef,
    String toRef,
  ) {
    final number = readableClassNumber(c.target.raw);
    final name = readableClassName(c.target.raw);
    return {
      'course': {
        'name': c.offer.name,
        'publicCode': readableCode([
          c.offer.raw['kch'] ?? '',
          c.offer.raw['kch_id'] ?? '',
          c.offer.id,
        ]),
        'credit': c.offer.credit,
        'scopeName': c.scope.name,
        'term': c.scope.term,
      },
      'oldSection': _oldView(c, fromRef),
      'newSection': {
        'sectionRef': toRef,
        'teachingClass': {
          'name': name.isEmpty ? null : name,
          'number': number.isEmpty ? '未提供公开编号' : number,
        },
        'teacher': c.target.teacher.isNotEmpty
            ? c.target.teacher
            : c.offer.teacher,
        'rawTime': _mergeTimes([
          c.target.time.isNotEmpty ? c.target.time : c.offer.time,
          ...c.targetGroupViews.map((v) => v.rawTime),
        ]),
        'meetings': c.targetTimes.map((m) => m.toJson()).toList(),
        'location': c.target.location.isNotEmpty
            ? c.target.location
            : c.offer.location,
        'subClassChoices': [
          for (final v in c.targetGroupViews)
            {
              'category': v.kindName,
              'name': v.name,
              'teacher': v.teacher,
              'rawTime': v.rawTime,
            },
        ],
      },
      'targetSeat': {
        'capacity': c.target.capacity,
        'selected': c.target.selected,
        'remaining': c.target.capacity! - c.target.selected!,
      },
      'checks': {
        'sameCourse': true,
        'sameScope': true,
        'oldAcceptedAndDroppable': true,
        'targetNotAlreadySelected': true,
        'targetHasRemainingSeat': true,
        'subClassesChosenCompletely': c.target.hasSubClasses
            ? true
            : 'not_applicable',
        'conflictCheckedAgainstRemainingCourses': c.remaining.length,
        'targetMeetings': c.targetTimes.map(describeMeeting).toList(),
      },
    };
  }

  Future<Map<String, dynamic>> apply(Map<String, dynamic> args) async {
    const allowed = {'planId', 'planDigest'};
    if (args.keys.any((k) => !allowed.contains(k)) ||
        args['planId'] is! String ||
        args['planDigest'] is! String) {
      return const {
        'status': 'invalid_arguments',
        'message':
            'apply_teaching_section_change 只接受预览返回的字符串 planId 与 planDigest。',
      };
    }
    if (_busy) {
      return const {
        'status': 'write_in_progress',
        'message': '已有真实换班正在执行或核实；本次未发送写请求。',
      };
    }
    _prune();
    final planId = args['planId'] as String;
    final digest = args['planDigest'] as String;
    final plan = _plans[planId];
    if (plan == null) {
      return const {
        'status': 'plan_invalid',
        'message': '计划不存在、已被消费或引用错误；本次未写入。请重新预览并取得确认。',
      };
    }
    if (plan.digest != digest) {
      return const {
        'status': 'plan_invalid',
        'message': '计划摘要不匹配；本次未写入。请使用完整预览结果，不得修改计划。',
      };
    }
    if (_now().toUtc().isAfter(plan.expiresAt)) {
      _plans.remove(planId);
      return const {
        'status': 'plan_expired',
        'message': '确认计划已过期；本次未写入，请重新读取并预览。',
      };
    }
    if (plan.epoch != _epoch) {
      _plans.remove(planId);
      return _stale(['another_write_attempted']);
    }
    _busy = true;
    try {
      return await _applyInner(plan);
    } on _PrecheckFailure catch (e) {
      _plans.remove(planId);
      return _precheckFailure(e, duringApply: true);
    } finally {
      _busy = false;
    }
  }

  Future<Map<String, dynamic>> _applyInner(_Plan plan) async {
    final fresh = await _buildCandidate(
      plan.courseRef,
      plan.fromRef,
      plan.toRef,
      plan.choices,
    );
    if (fresh.digest != plan.digest) {
      _plans.remove(plan.id);
      return _stale(['official_snapshot_changed']);
    }
    // 同步区段：校验通过后立刻消费计划并递增 epoch；从这里开始最多各发一次写。
    final stored = _plans.remove(plan.id);
    if (stored == null ||
        stored.digest != plan.digest ||
        plan.epoch != _epoch) {
      return _stale(['plan_already_used']);
    }
    _epoch++;

    // 1) 退旧班，只调用一次。
    WriteResult drop;
    try {
      drop = await gateway.dropOnce(
        fresh.scope,
        fresh.oldRow,
        childTokens: fresh.oldChildTokens,
      );
    } on CampusException catch (e) {
      if (e.uncertain) {
        return _outcome(
          'drop_outcome_uncertain',
          e.code,
          '退旧班请求可能已送达教务但结果不确定；未尝试选新班，也不会自动重试或回滚。请只读核实当前已选。',
        );
      }
      return _outcome(
        'drop_rejected',
        e.code,
        '退旧班未发送或确定被拒绝；未尝试选新班。请只读核实当前已选。',
      );
    }
    if (drop.status != WriteStatus.success) {
      if (_isDefiniteRejection(drop.status)) {
        return _outcome(
          'drop_rejected',
          drop.status.name,
          '退旧班被明确拒绝；未尝试选新班。旧班是否仍在以官方当前已选为准。',
        );
      }
      return _outcome(
        'drop_outcome_uncertain',
        drop.status.name,
        '退旧班响应无法确定为成功；未尝试选新班，也不会自动重试。请只读核实。',
      );
    }

    // 2) 写后读：必须确认旧班真的消失，才允许进入选新班。
    CourseScope? newScope;
    List<SelectedCourse> afterDrop;
    List<SelectedSubClass> afterChildRows;
    try {
      final scopes = await gateway.scopes();
      for (final s in scopes) {
        if (s.id == fresh.scope.id) newScope = s;
      }
      if (newScope == null) {
        return _outcome(
          'state_unconfirmed_after_drop',
          'scope_changed',
          '退旧班收到成功响应，但选课轮次已变化，无法核实现状；未尝试选新班。请只读核实。',
        );
      }
      afterDrop = await gateway.selected(newScope);
      if (afterDrop.any(
        (r) =>
            r.courseId == fresh.oldRow.courseId &&
            r.stableSectionId == fresh.oldRow.stableSectionId,
      )) {
        return _outcome(
          'drop_not_reflected',
          'old_still_selected',
          '退旧班收到成功响应，但刚读取到的官方已选仍有旧班；未尝试选新班，请只读核实。',
        );
      }
      final already = afterDrop
          .where(
            (r) =>
                r.courseId == fresh.target.courseId &&
                r.stableSectionId == fresh.target.id,
          )
          .toList();
      if (already.isNotEmpty) {
        if (already.length == 1 &&
            already.single.state == EnrollmentState.accepted) {
          return {
            'status': 'swapped',
            'message': '旧班已退，且最新已选已有目标班；最终状态与计划一致，本次未额外发送选新班请求。',
            'oldSection': 'absent_confirmed',
            'newSection': 'accepted_confirmed',
            'targetAlreadyPresent': true,
            'writes': {'dropSent': true, 'selectSent': false},
          };
        }
        return _outcome(
          'target_unavailable_after_drop',
          'target_in_unexpected_state',
          '旧班已退；目标班在最新已选中状态异常，未发送选新班请求。请只读核实并按需重新计划。',
        );
      }
      afterChildRows = await _freshChildRows(newScope, afterDrop);
    } on CampusException catch (e) {
      return _outcome(
        'state_unconfirmed_after_drop',
        e.code,
        '退旧班收到成功响应，但写后读取失败，无法确认当前已选；未尝试选新班。请只读核实。',
      );
    }

    // 3) 退班后重新定位目标、名额、子班令牌与冲突。任何一项不再成立都停止，不自动选回原班。
    _Candidate? afterCandidate;
    try {
      final located = await _findTarget(
        newScope,
        fresh.target.courseId,
        fresh.target.id,
        fresh.offer.name,
        (fresh.offer.raw['kch'] ?? '').toString(),
      );
      final newOffer = located.$1;
      final newTarget = located.$2;
      afterCandidate = await _candidateAfterDrop(
        scope: newScope,
        old: fresh.oldRow,
        offer: newOffer,
        target: newTarget,
        rows: afterDrop,
        childRows: afterChildRows,
        original: fresh,
      );
    } on _PrecheckFailure catch (e) {
      return _outcome(
        'target_unavailable_after_drop',
        e.reasons.join(','),
        '旧班已退，但重新检查发现目标班当前不可换；未发送选新班请求，也不会自动选回原班。请只读核实并重新规划。',
      );
    } on CampusException catch (e) {
      return _outcome(
        'target_unavailable_after_drop',
        e.code,
        '旧班已退，但重新读取目标班/冲突条件失败；未发送选新班请求。请只读核实并重新规划。',
      );
    }

    // 4) 选新班，只调用一次，使用刚刷新的父/子令牌。
    WriteResult selectedResult;
    try {
      selectedResult = await gateway.selectOnce(
        afterCandidate.offer,
        afterCandidate.target,
        subTokens: afterCandidate.targetSubTokens,
      );
    } on CampusException catch (e) {
      if (e.uncertain) {
        return _outcome(
          'select_outcome_uncertain',
          e.code,
          '旧班已退，选新班请求结果不确定；不会自动重试、也不会自动选回旧班。请立即只读核实当前已选。',
        );
      }
      return _outcome(
        'select_rejected',
        e.code,
        '旧班已退，选新班请求未发送或被明确拒绝；不会自动选回旧班。请只读核实当前已选。',
      );
    }
    if (!selectedResult.ok) {
      if (_isDefiniteRejection(selectedResult.status)) {
        return _outcome(
          'select_rejected',
          selectedResult.status.name,
          '旧班已退，选新班被明确拒绝；不会自动选回旧班。请只读核实当前已选并按需重新规划。',
        );
      }
      return _outcome(
        'select_outcome_uncertain',
        selectedResult.status.name,
        '旧班已退，选新班响应不能确定成功；不会自动重试或回滚。请立即只读核实。',
      );
    }

    // 5) 写后再次只读核实；只有目标 accepted 且旧班不在才报 swapped。
    List<SelectedCourse> finalRows;
    try {
      finalRows = await gateway.selected(newScope);
    } on CampusException catch (e) {
      return {
        ..._outcome(
          'writes_unconfirmed',
          e.code,
          '退旧、选新均已收到成功响应，但最终核实读取失败，不能报成功；不会自动重发写请求。',
        ),
        'writes': {'dropSent': true, 'selectSent': true},
      };
    }
    final oldGone = !finalRows.any(
      (r) =>
          r.courseId == fresh.oldRow.courseId &&
          r.stableSectionId == fresh.oldRow.stableSectionId,
    );
    final targets = finalRows
        .where(
          (r) =>
              r.courseId == fresh.target.courseId &&
              r.stableSectionId == fresh.target.id,
        )
        .toList();
    if (oldGone &&
        targets.length == 1 &&
        targets.single.state == EnrollmentState.accepted) {
      return {
        'status': 'swapped',
        'message': '已核实：旧教学班不在最新已选，目标教学班已选上。',
        'oldSection': 'absent_confirmed',
        'newSection': 'accepted_confirmed',
        'targetAlreadyPresent': false,
        'writes': {'dropSent': true, 'selectSent': true},
        'finalTimetableNote': '官方换班结果已核实；App 本机缓存课表可能需刷新才显示新班。',
      };
    }
    return {
      ..._outcome(
        'writes_unconfirmed',
        'final_state_mismatch',
        '写请求收到成功标记，但最终已选与预期不完全一致，不能报成功；不会自动重试或回滚。请只读核实。',
      ),
      'writes': {'dropSent': true, 'selectSent': true},
    };
  }

  Future<_Candidate> _candidateAfterDrop({
    required CourseScope scope,
    required SelectedCourse old,
    required CourseOffer offer,
    required CourseSection target,
    required List<SelectedCourse> rows,
    required List<SelectedSubClass> childRows,
    required _Candidate original,
  }) async {
    if (target.capacity == null || target.selected == null) {
      throw _PrecheckFailure(['target_capacity_unknown']);
    }
    if (target.capacity! <= 0 || target.selected! < 0) {
      throw _PrecheckFailure(['target_capacity_unknown']);
    }
    final remainingSeats = target.capacity! - target.selected!;
    if (remainingSeats <= 0) throw _PrecheckFailure(['target_full_after_drop']);
    if (rows.any((r) => r.stableSectionId == target.id)) {
      throw _PrecheckFailure(['target_already_selected']);
    }
    final remaining = <_RemainingSchedule>[];
    for (final r in rows) {
      if (r.stableSectionId == old.stableSectionId &&
          r.courseId == old.courseId) {
        continue;
      }
      final ct = r.hasSubClasses
          ? _childTimes(childRows, r.stableSectionId)
          : const <String>[];
      if (r.hasSubClasses && ct.isEmpty) {
        throw _PrecheckFailure(['other_schedule_unknown']);
      }
      final rawTime = _mergeTimes([r.time, ...ct]);
      final meetings = parseMeetings(rawTime);
      if (meetings.isEmpty || meetings.any((m) => m.weeksInferred)) {
        throw _PrecheckFailure(['other_schedule_unknown']);
      }
      remaining.add(
        _RemainingSchedule(
          r.courseId,
          r.stableSectionId,
          r.state,
          rawTime,
          ct,
          meetings,
          r.name,
        ),
      );
    }
    final groups = target.hasSubClasses
        ? await _loadGroups(offer, target)
        : const <SubClassGroup>[];
    final options = <SubClassOption>[];
    final tokens = <String>[];
    if (target.hasSubClasses) {
      final wanted = original.targetGroupViews.map((v) => v.kind).toSet();
      final actual = groups.map((g) => g.kind).toSet();
      if (wanted.isEmpty ||
          wanted.length != actual.length ||
          !wanted.containsAll(actual)) {
        throw _PrecheckFailure(['subclass_groups_changed_after_drop']);
      }
    }
    for (final want in original.targetGroupViews) {
      SubClassGroup? group;
      for (final g in groups) {
        if (g.kind == want.kind) group = g;
      }
      if (group == null) throw _PrecheckFailure(['subclass_group_gone']);
      SubClassOption? opt;
      for (final o in group.options) {
        if (o.stableId == want.stableId && o.token.trim().isNotEmpty) opt = o;
      }
      if (opt == null) throw _PrecheckFailure(['subclass_option_gone']);
      options.add(opt);
      tokens.add(opt.token);
    }
    if (!target.hasSubClasses && original.targetGroupViews.isNotEmpty) {
      throw _PrecheckFailure(['unexpected_subclass_choices']);
    }
    final baseTime = target.time.trim().isNotEmpty ? target.time : offer.time;
    final optionTimes = target.hasSubClasses
        ? options.map((o) => o.time.trim()).toList()
        : const <String>[];
    if (optionTimes.any((t) => t.isEmpty)) {
      throw _PrecheckFailure(['target_schedule_unknown']);
    }
    final targetTimesRaw = _mergeTimes([baseTime, ...optionTimes]);
    final targetMeetings = parseMeetings(targetTimesRaw);
    if (targetMeetings.isEmpty || targetMeetings.any((m) => m.weeksInferred)) {
      throw _PrecheckFailure(['target_schedule_unknown']);
    }
    if (!_sameMeetings(targetMeetings, original.targetTimes)) {
      throw _PrecheckFailure(['target_schedule_changed_after_drop']);
    }
    final conflicts = <String>[];
    for (final other in remaining) {
      for (final tm in targetMeetings) {
        for (final om in other.meetings) {
          if (tm.conflictsWith(om)) {
            final label = '${other.name}：${describeMeeting(om)}';
            if (!conflicts.contains(label)) conflicts.add(label);
          }
        }
      }
    }
    if (conflicts.isNotEmpty) {
      throw _PrecheckFailure(['time_conflict_after_drop', ...conflicts]);
    }
    final digest = _digest(
      scope: scope,
      old: old,
      oldRawTime: original.oldRawTime,
      oldChildTimes: original.oldChildTimes,
      target: target,
      targetTimesRaw: targetTimesRaw,
      choiceOptions: options,
      remaining: remaining,
    );
    return _Candidate(
      scope: scope,
      oldRow: old,
      oldChildTokens: original.oldChildTokens,
      oldRawTime: original.oldRawTime,
      oldChildTimes: original.oldChildTimes,
      offer: offer,
      target: target,
      targetGroupViews: [
        for (final o in options)
          _ChoiceView(
            kind: o.kind,
            kindName: o.kindName,
            stableId: o.stableId,
            name: o.name,
            teacher: o.teacher,
            rawTime: o.time,
          ),
      ],
      targetSubTokens: tokens,
      remaining: remaining,
      targetTimes: targetMeetings,
      digest: digest,
      oldMeetings: original.oldMeetings,
    );
  }

  bool _isDefiniteRejection(WriteStatus s) => switch (s) {
    WriteStatus.success ||
    WriteStatus.alreadySelected ||
    WriteStatus.unknown ||
    WriteStatus.networkRetryable => false,
    _ => true,
  };

  Map<String, dynamic> _outcome(
    String status,
    String reason,
    String message,
  ) => {
    'status': status,
    'reason': reason,
    'message': message,
    'oldSection': switch (status) {
      'drop_rejected' || 'drop_outcome_uncertain' => 'not_verified',
      'drop_not_reflected' => 'listed_after_drop_response',
      'state_unconfirmed_after_drop' =>
        'drop_reported_success_state_unconfirmed',
      _ => 'dropped_confirmed_before_next_step',
    },
    'newSection': status == 'swapped' ? 'accepted_confirmed' : 'not_confirmed',
  };
}

enum _CourseScopeKind { course }

bool _sameMeetings(List<CourseMeeting> a, List<CourseMeeting> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    final y = b[i];
    if (x.day != y.day ||
        x.startSlot != y.startSlot ||
        x.endSlot != y.endSlot ||
        x.weeksInferred != y.weeksInferred ||
        x.weeks.length != y.weeks.length ||
        !x.weeks.containsAll(y.weeks)) {
      return false;
    }
  }
  return true;
}
