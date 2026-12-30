import 'api_client.dart';
import 'app_state.dart';
import 'campus_queries.dart';
import 'ecard_bill.dart';

typedef CampusJson = Map<String, dynamic>;

/// 页面和外部只读接口共用的取数层。调用者决定是否写入页面缓存。
abstract final class CampusToolData {
  static const billPageSize = 20;
  static Future<EcardBillPage> bills(DateTime month, int page) =>
      ApiClient.I.ecardBills(month: month, page: page, pageSize: billPageSize);

  static Future<CampusJson> _data(Future<CampusJson> response) async =>
      (await response)['data'] as CampusJson;

  static Future<CampusJson> electricity({bool recordHistory = true}) =>
      _data(ApiClient.I.electricityQuery(recordHistory: recordHistory));

  static Future<List<CampusJson>> history({int days = 90}) async =>
      _rows((await ApiClient.I.electricityHistory(days: days))['records']);

  static Future<CampusJson> activities() => _data(ApiClient.I.activities());

  static Future<List<CampusJson>> signed() async =>
      _rows((await ApiClient.I.signedActivities())['activities']);

  static Future<CampusJson> score() => _data(ApiClient.I.score());

  static Future<List<CampusJson>> credits() async =>
      _rows((await ApiClient.I.creditRecords())['records']);

  static Future<List<CampusJson>> exams(String xnm, String xqm) async =>
      _rows((await ApiClient.I.exams(xnm, xqm))['exams']);

  static Future<CampusJson> academic() => _data(ApiClient.I.academicStatus());

  static Future<CampusJson> grades({
    String? xnm,
    String? xqm,
    bool force = false,
    Future<CampusJson> Function({
      String? xnm,
      String? xqm,
      required bool force,
    })?
    loader,
  }) => _data((loader ?? ApiClient.I.grades)(xnm: xnm, xqm: xqm, force: force));
}

List<CampusJson> _rows(Object? raw) => (raw as List).cast<CampusJson>();

/// 上游嵌套对象也必须逐层选择字段，不能让同名对象通过标量字段透传。
CampusJson _pick(CampusJson data, List<String> fields) => {
  for (final key in fields)
    if (data[key] case String() || num() || bool()) key: data[key],
};

CampusJson _page(CampusJson args, List<CampusJson> rows, List<String> fields) {
  const size = 20;
  final page = args['page'] as int? ?? 1;
  return {
    'page': page,
    'count': rows.length,
    'hasMore': page * size < rows.length,
    'items': [
      for (final item in rows.skip((page - 1) * size).take(size))
        _pick(item, fields),
    ],
  };
}

/// 面向 MCP 和拓展的字段白名单。禁止按名称转发 ApiClient 或序列化原始模型。
abstract final class CampusToolReads {
  static Future<CampusJson> bills(CampusJson args) async {
    final now = DateTime.now();
    final month =
        args['month'] as String? ??
        '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final data = await CampusToolData.bills(
      DateTime.parse('$month-01'),
      args['page'] as int? ?? 1,
    );
    return {
      'month': month,
      'page': data.page,
      'totalPages': data.totalPages,
      'hasMore': data.hasMore,
      'expenseTotal': data.expenseTotal,
      'rechargeTotal': data.rechargeTotal,
      'entries': [
        for (final e in data.entries)
          {
            'kind': e.kind.name,
            'title': e.title,
            'billName': e.billName,
            'amountYuan': e.amountYuan,
            'incoming': e.incoming,
            'paidAt': e.paidAt?.toIso8601String(),
          },
      ],
    };
  }

  static Future<CampusJson> electricity(CampusJson args) async => _pick(
    await CampusToolData.electricity(recordHistory: false),
    const ['balance', 'remain'],
  );

  static Future<CampusJson> history(CampusJson args) async => {
    'records': [
      for (final record in await CampusToolData.history(
        days: args['days'] as int? ?? 90,
      ))
        _pick(record, const ['time', 'balance', 'remain', 'recharge']),
    ],
  };

  static const _activityFields = [
    'name',
    'dlmc',
    'lbmc',
    'host',
    'bm_start',
    'bm_end',
    'start',
    'end',
    'campus',
    'place',
    'quota',
    'enrolled',
    'status_text',
    'signed',
    'backfill',
  ];

  static Future<CampusJson> activities(CampusJson args) async => _page(
    args,
    _rows((await CampusToolData.activities())['activities']),
    _activityFields,
  );

  static Future<CampusJson> signed(CampusJson args) async =>
      _page(args, await CampusToolData.signed(), _activityFields);

  static Future<CampusJson> score(CampusJson args) async {
    final data = await CampusToolData.score();
    return {
      ..._pick(data, const ['credit', 'total']),
      'groups': [
        for (final group in _rows(data['groups'] ?? const []))
          {
            ..._pick(group, const ['name', 'subtotal']),
            'rows': [
              for (final row in _rows(group['rows'] ?? const []))
                _pick(row, const ['name', 'value']),
            ],
          },
      ],
    };
  }

  static Future<CampusJson> credits(CampusJson args) async => _page(
    args,
    await CampusToolData.credits(),
    const ['name', 'dldm', 'lbdm', 'credit', 'status', 'start', 'end', 'date'],
  );

  static Future<CampusJson> exams(CampusJson args) async {
    final (year, term) = AppState.inferSemester(DateTime.now());
    final xnm = args['xnm'] as String? ?? year;
    final xqm = args['xqm'] as String? ?? term;
    return {
      'xnm': xnm,
      'xqm': xqm,
      'exams': [
        for (final exam in await CampusToolData.exams(xnm, xqm))
          _pick(exam, const [
            'name',
            'ksmc',
            'date',
            'start',
            'end',
            'place',
            'seat',
            'ksfs',
          ]),
      ],
    };
  }

  static Future<CampusJson> grades(CampusJson args) async {
    final data = await CampusToolData.grades(
      xnm: args['xnm'] as String?,
      xqm: args['xqm'] as String?,
    );
    return {
      ..._pick(data, const ['gpa']),
      ..._page(args, _rows(data['grades']), const [
        'kcmc',
        'cj',
        'xf',
        'jd',
        'xfjd',
        'kclbmc',
        'kcxzmc',
        'khfsmc',
        'xnmmc',
        'xqmmc',
        'xnm',
        'xqm',
        'jsxm',
      ]),
    };
  }

  static Future<CampusJson> academic(CampusJson args) async {
    final data = await CampusToolData.academic();
    if ('${data['error'] ?? ''}'.trim().isNotEmpty) {
      throw const CampusReadError('query_failed');
    }
    return {
      'categories': [
        for (final category in _rows(data['categories']))
          {
            ..._pick(category, const [
              'name',
              'level',
              'required',
              'earned',
              'missed',
              'passed',
            ]),
            'courses': [
              for (final course in _rows(category['courses'] ?? const []))
                _pick(course, const [
                  'name',
                  'credit',
                  'statusText',
                  'nature',
                  'category',
                  'term',
                ]),
            ],
          },
      ],
    };
  }

  static Future<CampusJson> courses(CampusJson args) async {
    final session = CampusReadSession();
    final scopes = await ApiClient.I.courseScopes();
    final results = <CampusJson>[];
    for (final scope in scopes) {
      if (!session.isCurrent) {
        throw const CampusReadError('unavailable');
      }
      final selected = await ApiClient.I.selectedCourses(scope);
      results.add({
        'name': scope.name,
        'term': scope.term,
        'courses': [
          for (final c in selected)
            {
              'name': c.name,
              'teacher': c.teacher,
              'credit': c.credit,
              'time': c.time,
              'location': c.location,
              'state': c.enrollmentState.name,
            },
        ],
      });
    }
    return {'scopes': results};
  }
}
