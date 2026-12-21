import 'dart:math' as math;

import 'direct/course_select.dart';
import 'demo_fixtures.dart';

/// 演示模式假数据：按请求路径路由，响应结构与 campus-api.md 保持一致。
class DemoData {
  DemoData._();

  static double cardBalance = 56.70;
  static double eleBalance = 23.45;
  static const semesterStart = demoSemesterStart; // 周一

  static Future<Map<String, dynamic>> handle(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    await Future.delayed(const Duration(milliseconds: 400));
    switch (path) {
      case '/api/campus-open/status':
        return {
          'ok': true,
          'configured': true,
          'student_id_masked': '25****01',
          'has_pay_password': true,
          'has_dorm': true,
          'auto_captcha': true,
          'session': {'connected': true, 'status': 'connected', 'error': null},
          'cas_ready': true,
          'jwxt_ready': true,
        };
      case '/api/campus-open/disconnect':
        return {'ok': true};
      case '/api/campus-open/score':
        return {'ok': true, 'data': demoScore};
      case '/api/campus-open/grades':
        return {'ok': true, 'data': demoGrades(query: query)};
      case '/api/campus-open/grades/detail':
        return {
          'ok': true,
          'data': demoGradeDetail((query?['kcmc'] ?? '').trim()),
        };
      case '/api/campus-open/academic':
        return {'ok': true, 'data': demoAcademic()};
      case '/api/campus-open/activities':
        return {
          'ok': true,
          'data': {'student_id': '25110001', 'activities': demoActivities()},
        };
      case '/api/campus-open/activities/signed':
        return {'ok': true, 'activities': demoSignedActivities()};
      case '/api/campus-open/activities/sign':
        return {
          'ok': true,
          'data': {'msg': '签到成功（演示）'},
        };
      case '/api/campus-open/score/credits':
        return {'ok': true, 'records': demoCredits()};
      case '/api/campus-open/timetable/week':
        return demoWeek((body?['zs'] ?? 1) as int);
      case '/api/campus-open/timetable/exams':
        return {'ok': true, 'exams': demoExams};
      case '/api/campus-open/ecard':
        return {
          'ok': true,
          'data': {
            'image': null,
            'type': 'image/png',
            'code':
                'DEMO|25110001|${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
            'card_balance': cardBalance,
            'refresh': 55,
          },
        };
      case '/api/campus-open/electricity/query':
        return {
          'ok': true,
          'data': {
            'balance': eleBalance,
            'card_balance': cardBalance,
            'remain': 102.3,
            'dorm': '示例楼101',
          },
        };
      case '/api/campus-open/electricity/history':
        // 演示数据按请求的天数裁剪，否则 7/30/90 三个刻度看起来完全一样
        final days = (int.tryParse(query?['days'] ?? '') ?? 90).clamp(1, 365);
        final since = DateTime.now().subtract(Duration(days: days));
        final records = demoEleHistory().where((r) {
          final t = DateTime.tryParse('${r['time']}'.replaceFirst(' ', 'T'));
          return t != null && t.isAfter(since);
        }).toList();
        return {'ok': true, 'records': records};
      case '/api/campus-open/electricity/recharge':
        final amount = (body?['amount'] as num?) ?? 0;
        eleBalance += amount;
        return {
          'ok': true,
          'message': '充值成功（演示）',
          'data': {
            'balance': eleBalance,
            'card_balance': cardBalance,
            'amount': amount,
          },
        };
    }
    if (path.startsWith('/api/campus-open/activities/')) {
      if (method == 'POST' && path.endsWith('/signup')) {
        return {
          'ok': true,
          'data': {
            'instance_id':
                'demo-${DateTime.now().millisecondsSinceEpoch.toRadixString(16)}',
          },
        };
      }
      final aid = path.split('/')[4];
      final all = demoActivities();
      final a = all.firstWhere((e) => e['id'] == aid, orElse: () => all.first);
      return {
        'ok': true,
        'data': {...a, 'signed': aid == 'a002'}, // a002 演示「已报名」态（学校详情接口的 bm 透传）
      };
    }
    throw StateError('demo 未实现的接口: $path');
  }

  // ── 抢课（演示）──

  /// 选课轮次（演示）。
  static List<CourseScope> courseScopes() => const [
    CourseScope(
      id: 'demo-scope-1',
      name: '第二轮选课',
      term: '2026-2027-1',
      params: {'xkkz_id': 'demo-xkkz-1', 'xkkz_xh': '1'},
    ),
    CourseScope(
      id: 'demo-scope-2',
      name: '补选 / 退选',
      term: '2026-2027-1',
      params: {'xkkz_id': 'demo-xkkz-2', 'xkkz_xh': '1'},
    ),
  ];

  /// 演示用可选课程：名称 / 教师 / 时间 / 地点 / 学分 / 容量。
  static const List<Map<String, Object>> _demoOffers = [
    {
      'id': 'o-python',
      'name': 'Python 数据分析',
      'teacher': '李明',
      'time': '周三 第 5-6 节',
      'location': '实验楼 402',
      'credit': '2.0',
      'capacity': 60,
      'selected': 41,
    },
    {
      'id': 'o-ai',
      'name': '人工智能导论',
      'teacher': '王芳',
      'time': '周四 第 3-4 节',
      'location': '二教 E201',
      'credit': '2.0',
      'capacity': 50,
      'selected': 50,
    },
    {
      'id': 'o-web',
      'name': 'Web 前端开发',
      'teacher': '张伟',
      'time': '周二 第 7-8 节',
      'location': '实验楼 506',
      'credit': '1.5',
      'capacity': 45,
      'selected': 12,
    },
    {
      'id': 'o-robot',
      'name': '机器人创新实践',
      'teacher': '陈强',
      'time': '周五 第 5-6 节',
      'location': '工程训练中心',
      'credit': '2.0',
      'capacity': 30,
      'selected': 27,
    },
    {
      'id': 'o-music',
      'name': '音乐鉴赏',
      'teacher': '刘敏',
      'time': '周一 第 9-10 节',
      'location': '艺术楼 201',
      'credit': '1.0',
      'capacity': 80,
      'selected': 63,
    },
  ];

  static int _offerCap(Object? v) => v is int ? v : int.tryParse('$v') ?? 0;

  /// 可选课程列表（演示）：按轮次 / 关键词过滤，支持分页。
  static List<CourseOffer> courseOffers(
    CourseScope scope, {
    String keyword = '',
    int start = 0,
    int pageSize = 50,
  }) {
    final kw = keyword.trim().toLowerCase();
    final all =
        [
          for (final o in _demoOffers)
            CourseOffer(
              id: '${o['id']}',
              name: '${o['name']}',
              teacher: '${o['teacher']}',
              time: '${o['time']}',
              location: '${o['location']}',
              credit: '${o['credit']}',
              capacity: _offerCap(o['capacity']),
              selected: _offerCap(o['selected']),
              scopeId: scope.id,
              raw: {'kch_id': '${o['id']}', 'kcmc': '${o['name']}'},
            ),
        ].where((o) {
          if (kw.isEmpty) return true;
          return o.name.toLowerCase().contains(kw) ||
              o.teacher.toLowerCase().contains(kw) ||
              o.location.toLowerCase().contains(kw);
        }).toList();
    if (start >= all.length) return const [];
    final end = (start + pageSize).clamp(0, all.length);
    return all.sublist(start, end);
  }

  /// 某门课的教学班（演示）：每门给两个班，方便看展开效果。
  static List<CourseSection> courseSections(CourseOffer offer) {
    final cap = offer.capacity ?? 50;
    final sel = offer.selected ?? 0;
    return [
      CourseSection(
        id: '${offer.id}-s1',
        courseId: offer.id,
        name: '${offer.name} 01 班',
        teacher: offer.teacher,
        time: offer.time,
        location: offer.location,
        capacity: cap,
        selected: sel,
        raw: {'jxb_id': '${offer.id}-s1', 'do_jxb_id': '${offer.id}-s1'},
      ),
      CourseSection(
        id: '${offer.id}-s2',
        courseId: offer.id,
        name: '${offer.name} 02 班',
        teacher: offer.teacher.isEmpty ? '待定' : '${offer.teacher}等',
        time: '${offer.time}（另一时段）',
        location: '${offer.location}（分班）',
        capacity: cap,
        selected: (sel - 6).clamp(0, cap),
        raw: {'jxb_id': '${offer.id}-s2', 'do_jxb_id': '${offer.id}-s2'},
      ),
    ];
  }

  static List<CourseSubClassGroup> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  ) => const [];

  /// 班级推荐课表（演示）：只推荐部分演示课程，课程代码与可选课程一致，
  /// 便于演示「只看班级课表」筛选。
  static List<ClassRecommendedCourse> classRecommendedTimetable(
    CourseScope scope,
  ) => [
    for (var i = 0; i < 3; i++)
      ClassRecommendedCourse(
        name: '${_demoOffers[i]['name']}',
        courseCode: '${_demoOffers[i]['id']}',
        teacher: '${_demoOffers[i]['teacher']}',
        weekday: null,
        weekdayName: '',
        periods: '${_demoOffers[i]['time']}',
        weeks: '1-16周',
        location: '${_demoOffers[i]['location']}',
        teachingClassId: '${_demoOffers[i]['id']}-s1',
        teachingClassNumber: '${2650889 + i}',
        category: '',
      ),
  ];

  static List<SelectedSubClass> selectedSubClasses(
    CourseScope scope,
    List<SelectedCourse> selected,
  ) => const [];

  /// 演示模式下「已选课程」（先放一门，方便看列表不是空的）。
  static final Map<String, SelectedCourse> _demoSelected = {
    'o-music|o-music-s1': const SelectedCourse(
      id: 'sel-o-music',
      name: '音乐鉴赏',
      teacher: '刘敏',
      courseId: 'o-music',
      sectionId: 'o-music-s1',
      enrollmentState: CourseEnrollmentState.accepted,
      raw: {'jxbmc': '音乐鉴赏01班', 'ztmc': '已选上'},
    ),
  };

  /// 演示模式的被筛课程：含可在抢课中重选但尚未选的课程，以及已重新选上的历史记录。
  static List<SelectedCourse> screenedOutCourses() => const [
    SelectedCourse(
      id: '',
      name: '人工智能导论',
      teacher: '王芳',
      courseId: 'o-ai',
      sectionId: '',
      enrollmentState: CourseEnrollmentState.rejected,
      raw: {'jxbmc': '人工智能导论01班', 'ztmc': '已筛除'},
    ),
    SelectedCourse(
      id: '',
      name: '创新创业基础',
      teacher: '陈老师',
      courseId: 'o-rejected',
      sectionId: '',
      enrollmentState: CourseEnrollmentState.rejected,
      raw: {'jxbmc': '创新创业基础03班', 'ztmc': '已筛除'},
    ),
    SelectedCourse(
      id: '',
      name: '音乐鉴赏',
      teacher: '刘敏',
      courseId: 'o-music',
      sectionId: '',
      enrollmentState: CourseEnrollmentState.rejected,
      raw: {'jxbmc': '音乐鉴赏01班', 'ztmc': '已筛除'},
    ),
  ];

  /// 提交选课（演示）：满员 / 已选走对应状态，其余一律成功并记进「已选」。
  static CourseSelectResult selectCourse(
    CourseOffer offer,
    CourseSection section,
  ) {
    final key = '${offer.id}|${section.id}';
    if (_demoSelected.containsKey(key)) {
      return const CourseSelectResult(
        CourseSelectStatus.alreadySelected,
        '这门课已经选过了（演示）',
      );
    }
    if (section.isFull) {
      return const CourseSelectResult(
        CourseSelectStatus.noCapacity,
        '教学班名额已满（演示）',
      );
    }
    _demoSelected[key] = SelectedCourse(
      id: 'sel-${section.id}',
      name: offer.name,
      teacher: section.teacher,
      courseId: offer.id,
      sectionId: section.id,
      enrollmentState: CourseEnrollmentState.pending,
      raw: {'do_jxb_id': 'sel-${section.id}', 'ztmc': '待筛选'},
    );
    return CourseSelectResult(
      CourseSelectStatus.success,
      '选课成功：${offer.name}（演示）',
    );
  }

  /// 退课（演示）：从演示已选列表移除对应课程。
  static CourseSelectResult dropCourse(
    CourseScope scope,
    SelectedCourse course,
  ) {
    final key = _demoSelected.entries
        .where(
          (e) =>
              e.value.courseId == course.courseId &&
              e.value.sectionId == course.sectionId,
        )
        .map((e) => e.key)
        .toList();
    if (key.isEmpty) {
      return const CourseSelectResult(
        CourseSelectStatus.rejected,
        '这门课不在已选列表里（演示）',
      );
    }
    _demoSelected.remove(key.first);
    return CourseSelectResult(
      CourseSelectStatus.success,
      '退课成功：${course.name}（演示）',
    );
  }

  /// 已选课程列表（演示）。
  static List<SelectedCourse> selectedCourses(CourseScope scope) =>
      _demoSelected.values.toList();

  /// 校园卡消费明细（演示）：合成 26 条收支，支持按页查询与月度合计。
  static Map<String, dynamic> ecardBills(
    DateTime month, {
    int page = 1,
    int pageSize = 20,
  }) {
    final y = month.year.toString().padLeft(4, '0');
    final m = month.month.toString().padLeft(2, '0');
    final shops = ['第一食堂一层', '校园超市', '第二食堂二层', '校医院药房', '水果店', '教育超市'];
    final expenses = [12.50, 18.00, 8.80, 23.50, 6.00, 15.20];
    final all = <Map<String, dynamic>>[];
    var expenseTotal = 0.0;
    var rechargeTotal = 0.0;
    for (var i = 0; i < 26; i++) {
      final day = (26 - i).toString().padLeft(2, '0');
      final hour = (8 + i % 12).toString().padLeft(2, '0');
      final minute = ((i * 7) % 60).toString().padLeft(2, '0');
      final time = '$y$m$day$hour$minute';
      if (i == 3 || i == 17) {
        rechargeTotal += 100;
        all.add({
          'tradetype': 1,
          'amount': 100,
          'paytime': time,
          'billname': '支付宝充值（演示）',
          'routeinfo': '校园卡充值',
        });
      } else {
        final amount = expenses[i % expenses.length];
        expenseTotal += amount;
        all.add({
          'tradetype': 2,
          'amount': -amount,
          'paytime': time,
          'shopname': shops[i % shops.length],
          'billname': '校园卡消费（演示）',
          'routeinfo': '校园卡余额',
        });
      }
    }
    final start = (page - 1) * pageSize;
    final rows = start >= all.length
        ? const <Map<String, dynamic>>[]
        : all.sublist(start, math.min(start + pageSize, all.length));
    return {
      'list': rows,
      'totlist': [
        {'tradetype': 1, 'tot': rechargeTotal},
        {'tradetype': 2, 'tot': -expenseTotal},
      ],
      'totalPage': (all.length / pageSize).ceil(),
    };
  }
}
