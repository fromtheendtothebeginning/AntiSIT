import 'models.dart';
import 'course_gateway.dart';
import 'protocol.dart';
import 'refs.dart';
import 'schedule.dart';

const _courseKind = 'course';
const _selectedKind = 'selected';
const _candidateKind = 'candidate';
const _groupKind = 'group';
const _optionKind = 'option';

/// 只读详情目录：从最新官方响应聚合，不返回原始 JSON、临时令牌或账号。
class DetailService {
  DetailService(this.gateway, this.refs);
  final CourseApi gateway;
  final RefStore refs;
  final Map<String, _Page> _pages = {};

  String _norm(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  Map<String, dynamic> _offerJson(
    CourseScope scope,
    CourseOffer offer, {
    bool includeTeacher = true,
  }) {
    return {
      'courseRef': refs.issue(_courseKind, '${scope.id}|${offer.id}', {
        'scopeId': scope.id,
        'courseId': offer.id,
        'name': offer.name,
        'code': (offer.raw['kch'] ?? '').trim(),
      }),
      'name': offer.name,
      'publicCode': readableCode([
        offer.raw['kch'] ?? '',
        offer.raw['kch_id'] ?? '',
        offer.id,
      ]),
      'scopeName': scope.name,
      'term': scope.term,
      if (includeTeacher) 'teacher': offer.teacher,
      'credit': offer.credit,
    };
  }

  String _sectionRefFor(
    CourseScope scope,
    CourseOffer offer,
    CourseSection section,
  ) => refs.issue(_candidateKind, '${scope.id}|${offer.id}|${section.id}', {
    'scopeId': scope.id,
    'courseId': offer.id,
    'sectionId': section.id,
  });

  String _selectedRefFor(CourseScope scope, SelectedCourse c) => refs.issue(
    _selectedKind,
    '${scope.id}|${c.courseId}|${c.stableSectionId}',
    {
      'scopeId': scope.id,
      'courseId': c.courseId,
      'sectionId': c.stableSectionId,
    },
  );

  Map<String, dynamic> _selectedJson(
    CourseScope scope,
    SelectedCourse c, {
    bool? isCurrent,
  }) {
    final number = readableClassNumber(c.raw);
    final name = readableClassName(c.raw);
    final stable = c.stableSectionId;
    final selectedRef = stable.isEmpty ? null : _selectedRefFor(scope, c);
    return {
      'selectedRef': selectedRef,
      // 同一引用同时以 sectionRef 暴露，供只读聚焦；fromSectionRef 用 selectedRef 明确旧班身份。
      'sectionRef': selectedRef,
      if (isCurrent != null) 'isCurrent': isCurrent,
      'courseRef': c.courseId.isEmpty
          ? null
          : refs.issue(_courseKind, '${scope.id}|${c.courseId}', {
              'scopeId': scope.id,
              'courseId': c.courseId,
              'name': c.name,
              'code': (c.raw['kch'] ?? '').trim(),
            }),
      'name': c.name,
      'publicCode': readableCode([
        c.raw['kch'] ?? '',
        c.raw['kch_id'] ?? '',
        c.courseId,
      ]),
      'teachingClass': {
        'name': name.isEmpty ? null : name,
        'number': number.isEmpty ? '未提供公开编号' : number,
      },
      'teacher': c.teacher,
      'rawTime': c.time,
      'meetings': parseMeetings(c.time).map((m) => m.toJson()).toList(),
      'location': c.location,
      'credit': c.credit,
      'hasSubClasses': c.hasSubClasses,
      'enrollment': c.state.name,
      'scopeName': scope.name,
      'term': scope.term,
    };
  }

  Future<List<(CourseScope, SelectedCourse)>> _allSelected(
    List<CourseScope> scopes,
  ) async {
    final out = <(CourseScope, SelectedCourse)>[];
    final seen = <String>{};
    for (final scope in scopes) {
      final rows = await gateway.selected(scope);
      for (final row in rows) {
        final key =
            '${scope.id}|${row.courseId}|${row.stableSectionId}|${row.token}';
        if (seen.add(key)) out.add((scope, row));
      }
    }
    return out;
  }

  Future<Map<String, dynamic>> getCourseDetails(
    Map<String, dynamic> args,
  ) async {
    const allowed = {
      'query',
      'courseRef',
      'sectionRef',
      'includeSections',
      'page',
    };
    if (args.keys.any((k) => !allowed.contains(k))) {
      throw const CampusException(
        'invalid_arguments',
        'get_course_details 包含未定义参数。',
      );
    }
    final provided = [
      for (final k in const ['query', 'courseRef', 'sectionRef'])
        if (args[k] != null) k,
    ];
    if (provided.length > 1) {
      throw const CampusException(
        'invalid_arguments',
        'query、courseRef、sectionRef 最多只能提供一个。',
      );
    }
    if (args['includeSections'] != null && args['includeSections'] is! bool) {
      throw const CampusException(
        'invalid_arguments',
        'includeSections 必须是布尔值。',
      );
    }
    final includeSections = args['includeSections'] == true;
    if (args['page'] != null && args['page'] is! String) {
      throw const CampusException(
        'invalid_arguments',
        'page 必须使用上次返回的不透明下一页引用。',
      );
    }
    if (args['query'] != null &&
        (args['query'] is! String ||
            (args['query'] as String).trim().isEmpty)) {
      throw const CampusException('invalid_arguments', 'query 必须是非空搜索词。');
    }
    if (args['query'] is String && (args['query'] as String).length > 80) {
      throw const CampusException(
        'invalid_arguments',
        'query 过长，请使用更具体的课程名称、代码、教师或教学班号。',
      );
    }

    final scopes = await gateway.scopes();
    if (provided.isEmpty) {
      final selected = await _allSelected(scopes);
      return {
        'status': 'ok',
        'availableScopes': scopes
            .map((s) => {'name': s.name, 'term': s.term})
            .toList(),
        'selected': [for (final (s, c) in selected) _selectedJson(s, c)],
        if (selected.isEmpty) 'message': '当前已读轮次中未找到已选课程；可能尚未选课、轮次关闭或官方数据未包含。',
      };
    }
    if (provided.single == 'query') {
      final q = _norm(args['query'] as String);
      final allSelected = await _allSelected(scopes);
      final selectedMatches = allSelected.where((p) {
        final (_, c) = p;
        final hay = _norm(
          [
            c.name,
            c.teacher,
            c.raw['kch'] ?? '',
            c.raw['kch_id'] ?? '',
            c.raw['jxbmc'] ?? '',
            readableClassNumber(c.raw),
          ].join(' '),
        );
        return hay.contains(q);
      }).toList();
      final offerMatches = <String, (CourseScope, CourseOffer)>{};
      final scopeOf = <String, CourseScope>{};
      for (final scope in scopes) {
        final offers = await gateway.offers(
          scope,
          keyword: args['query'] as String,
        );
        for (final offer in offers) {
          final hay = _norm(
            [
              offer.name,
              offer.teacher,
              offer.raw['kch'] ?? '',
              offer.raw['kch_id'] ?? '',
              offer.raw['jxbmc'] ?? '',
            ].join(' '),
          );
          if (!hay.contains(q)) continue;
          final key = '${scope.id}|${offer.id}|${offer.name}';
          scopeOf[key] = scope;
          offerMatches.putIfAbsent(key, () => (scope, offer));
        }
      }
      int? offset;
      if (args['page'] != null) {
        offset = _pageOffset(args['page'] as String, 'query:${args['query']}');
      }
      offset ??= 0;
      final all = [for (final e in offerMatches.values) (e.$1, e.$2)];
      final pageItems = all.skip(offset).take(10).toList();
      Map<String, dynamic>? nextPage;
      final nextOffset = offset + pageItems.length;
      if (nextOffset < all.length) {
        final cursor = _newPage('query:${args['query']}', nextOffset);
        nextPage = {'page': cursor, 'remaining': all.length - nextOffset};
      }
      final courses = <Map<String, dynamic>>[];
      for (final (scope, offer) in pageItems) {
        final map = _offerJson(scope, offer);
        if (includeSections) {
          map['sections'] = await _sectionsFor(scope, offer);
        }
        courses.add(map);
      }
      if (includeSections && offset != 0) {
        throw const CampusException(
          'invalid_arguments',
          '不透明翻页仅用于课程列表；带 includeSections 时请勿传 page。',
        );
      }
      return {
        'status': 'ok',
        'query': args['query'],
        'selectedMatches': [
          for (final (s, c) in selectedMatches.take(20)) _selectedJson(s, c),
        ],
        'courses': courses,
        if (nextPage != null) 'nextPage': nextPage,
        if (selectedMatches.isEmpty && all.isEmpty)
          'message': '当前已选和可用课程目录中未找到规范化匹配的课程；不会按别名或相似度猜测。',
      };
    }
    if (provided.single == 'sectionRef') {
      final p = refs.payloadOf(
        args['sectionRef'],
        kinds: {_selectedKind, _candidateKind},
      );
      final courseId = p['courseId'] ?? '';
      if (courseId.isEmpty) {
        return {
          'status': 'course_identity_missing',
          'message': '官方行缺少稳定课程身份，不能定位其他教学班。',
        };
      }
      final detail = await _courseDetail(
        p['scopeId'] ?? '',
        courseId,
        p['name'] ?? '',
        p['code'] ?? '',
        includeSections: true,
        pageOffset: 0,
      );
      final target = p['sectionId'];
      final sections = detail['sections'];
      if (sections is List) {
        final candidateRef = refs.refFor(
          _candidateKind,
          '${p['scopeId'] ?? ''}|$courseId|${target ?? ''}',
        );
        detail['focusSectionRef'] = args['sectionRef'];
        detail['focusFound'] = sections.any(
          (s) =>
              s is Map &&
              candidateRef != null &&
              s['sectionRef'] == candidateRef,
        );
      }
      return detail;
    }
    final p = refs.payloadOf(args['courseRef'], kinds: {_courseKind});
    final sectionFilter = 'sections:${p['scopeId']}|${p['courseId']}';
    final pageOffset = args['page'] == null
        ? 0
        : _pageOffset(args['page'] as String, sectionFilter);
    return _courseDetail(
      p['scopeId'] ?? '',
      p['courseId'] ?? '',
      p['name'] ?? '',
      p['code'] ?? '',
      includeSections: true,
      pageOffset: pageOffset,
    );
  }

  int _pageOffset(String token, String scope) {
    final p = _pages[token];
    if (p == null || p.scope != scope) {
      throw const CampusException('invalid_page', '下一页引用无效或已过期，请从头查询。');
    }
    return p.offset;
  }

  String _newPage(String scope, int offset) {
    // 防止长期会话里翻页引用无限增长。
    if (_pages.length > 128) _pages.remove(_pages.keys.first);
    final token = opaqueId('page');
    _pages[token] = _Page(scope, offset);
    return token;
  }

  Future<Map<String, dynamic>> _courseDetail(
    String scopeId,
    String courseId,
    String fallbackName,
    String fallbackCode, {
    required bool includeSections,
    required int pageOffset,
  }) async {
    final scopes = await gateway.scopes();
    CourseScope? scope;
    for (final s in scopes) {
      if (s.id == scopeId) scope = s;
    }
    if (scope == null) {
      throw const CampusException(
        'invalid_ref',
        '课程所属选课轮次已变化，请重新调用 get_course_details。',
      );
    }
    final selected = await gateway.selected(scope);
    var offers = await gateway.offers(
      scope,
      keyword: fallbackCode.isNotEmpty ? fallbackCode : fallbackName,
    );
    CourseOffer? offer;
    for (final o in offers) {
      if (o.id == courseId) offer = o;
    }
    if (offer == null) {
      offers = await gateway.offers(scope);
      for (final o in offers) {
        if (o.id == courseId) offer = o;
      }
    }
    final selectedSameCourse = selected
        .where((c) => c.courseId == courseId)
        .toList();
    if (offer == null) {
      return {
        'status': 'course_not_in_catalog',
        'message': '已读到时课程但当前可选目录没有它；不能从已选信息猜测其他教学班。',
        'selected': [
          for (final c in selectedSameCourse) _selectedJson(scope, c),
        ],
      };
    }
    final selectedStable = selectedSameCourse
        .map((c) => c.stableSectionId)
        .toSet();
    final allSections = await gateway.sections(offer);
    final total = allSections.length;
    final pageSize = 20;
    final end = (pageOffset + pageSize).clamp(0, total);
    final start = pageOffset.clamp(0, total);
    final pageSections = allSections.sublist(start, end);
    final out = <Map<String, dynamic>>[];
    for (final s in pageSections) {
      final number = readableClassNumber(s.raw);
      final name = readableClassName(s.raw);
      final map = <String, dynamic>{
        'sectionRef': _sectionRefFor(scope, offer, s),
        'teachingClass': {
          'name': name.isEmpty ? null : name,
          'number': number.isEmpty ? '未提供公开编号' : number,
        },
        'teacher': s.teacher.isNotEmpty ? s.teacher : offer.teacher,
        'rawTime': s.time.isNotEmpty ? s.time : offer.time,
        'meetings': parseMeetings(
          s.time.isNotEmpty ? s.time : offer.time,
        ).map((m) => m.toJson()).toList(),
        'location': s.location.isNotEmpty ? s.location : offer.location,
        'credit': offer.credit,
        'capacity': s.capacity,
        'selected': s.selected,
        'remaining': s.remaining,
        'isFull': s.remaining == null ? null : s.isFull,
        'hasSubClasses': s.hasSubClasses,
        'isCurrent': selectedStable.contains(s.id),
      };
      if (s.hasSubClasses) {
        try {
          final groups = await gateway.subClassGroups(offer, s);
          map['subClassesStatus'] = 'available';
          map['subClassGroups'] = [
            for (final g in groups)
              {
                'groupRef': refs.issue(
                  _groupKind,
                  '${scope.id}|${offer.id}|${s.id}|${g.kind}',
                  {
                    'scopeId': scope.id,
                    'courseId': offer.id,
                    'sectionId': s.id,
                    'kind': g.kind,
                  },
                ),
                'name': g.kindName,
                'options': [
                  for (final o in g.options)
                    {
                      'optionRef': refs.issue(
                        _optionKind,
                        '${scope.id}|${offer.id}|${s.id}|${g.kind}|${o.stableId}',
                        {
                          'scopeId': scope.id,
                          'courseId': offer.id,
                          'sectionId': s.id,
                          'kind': g.kind,
                          'stableId': o.stableId,
                        },
                      ),
                      'name': o.name,
                      'teacher': o.teacher,
                      'rawTime': o.time,
                      'meetings': parseMeetings(
                        o.time,
                      ).map((m) => m.toJson()).toList(),
                      'location': o.location,
                    },
                ],
              },
          ];
        } on CampusException catch (e) {
          map['subClassesStatus'] = 'unavailable';
          map['subClassesCode'] = e.code;
        }
      }
      out.add(map);
    }
    String? nextPage;
    if (end < total) {
      final pageKey = 'sections:$scopeId|$courseId';
      nextPage = _newPage(pageKey, end);
    }
    return {
      'status': 'ok',
      'course': {
        ..._offerJson(scope, offer),
        'teacher': offer.teacher,
        'rawTime': offer.time,
        'meetings': parseMeetings(offer.time).map((m) => m.toJson()).toList(),
        'location': offer.location,
        'credit': offer.credit,
      },
      'selectedSections': [
        for (final c in selectedSameCourse) _selectedJson(scope, c),
      ],
      'sections': out,
      if (nextPage != null)
        'nextPage': {'page': nextPage, 'remaining': total - end},
      'sectionCount': total,
      'ruleNote':
          '名额、时间和教学班身份来自本次官方读取；真正换班前必须调用 preview_teaching_section_change。',
    };
  }

  Future<List<Map<String, dynamic>>> _sectionsFor(
    CourseScope scope,
    CourseOffer offer,
  ) async {
    final list = await gateway.sections(offer);
    final selected = await gateway.selected(scope);
    final stable = selected
        .where((c) => c.courseId == offer.id)
        .map((c) => c.stableSectionId)
        .toSet();
    return [
      for (final s in list)
        {
          'sectionRef': _sectionRefFor(scope, offer, s),
          'teachingClass': {
            'name': readableClassName(s.raw),
            'number': readableClassNumber(s.raw),
          },
          'teacher': s.teacher.isNotEmpty ? s.teacher : offer.teacher,
          'rawTime': s.time.isNotEmpty ? s.time : offer.time,
          'meetings': parseMeetings(
            s.time.isNotEmpty ? s.time : offer.time,
          ).map((m) => m.toJson()).toList(),
          'location': s.location.isNotEmpty ? s.location : offer.location,
          'capacity': s.capacity,
          'selected': s.selected,
          'remaining': s.remaining,
          'hasSubClasses': s.hasSubClasses,
          'isCurrent': stable.contains(s.id),
        },
    ];
  }
}

class _Page {
  const _Page(this.scope, this.offset);
  final String scope;
  final int offset;
}
