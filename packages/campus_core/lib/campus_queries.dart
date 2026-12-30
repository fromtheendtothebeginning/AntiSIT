import 'app_state.dart';
import 'core_text.dart';
import 'plugins/registry.dart';

/// 每项权限独立授予。课表沿用已有的拓展声明，其余均需新增声明。
enum CampusScope {
  timetable('timetable'),
  bills('ecard_bills'),
  electricity('campus_electricity'),
  activities('campus_activities'),
  score('campus_score'),
  exams('campus_exams'),
  grades('campus_grades'),
  academic('campus_academic'),
  courses('campus_courses'),
  evaluation('campus_evaluation');

  const CampusScope(this.permission);
  final String permission;
  String get label => coreT('reads.scope.$name');
}

enum _Param {
  semester(maxLength: 80),
  date(pattern: r'^20[0-9]{2}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$'),
  month(pattern: r'^20[0-9]{2}-(0[1-9]|1[0-2])$'),
  page(max: 1000),
  days(max: 365),
  xnm(pattern: r'^20[0-9]{2}$'),
  xqm(pattern: r'^(3|12)$');

  const _Param({this.max, this.maxLength, this.pattern});
  final int? max;
  final int? maxLength;
  final String? pattern;

  Map<String, dynamic> get schema => {
    'type': max == null ? 'string' : 'integer',
    if (max != null) ...{'minimum': 1, 'maximum': max},
    if (maxLength != null) ...{'minLength': 1, 'maxLength': maxLength},
    if (pattern != null) 'pattern': pattern,
    'description': coreT('reads.param.$name'),
  };

  bool accepts(Object? value) {
    if (max != null) return value is int && value > 0 && value <= max!;
    if (value is! String || value.trim().isEmpty) return false;
    if (maxLength != null && value.length > maxLength!) return false;
    if (pattern != null && !RegExp(pattern!).hasMatch(value)) return false;
    if (this == date) {
      final parsed = DateTime.tryParse(value);
      return parsed != null && parsed.toIso8601String().startsWith(value);
    }
    if (this == month) {
      return !DateTime.parse('$value-01').isAfter(DateTime.now());
    }
    return true;
  }
}

/// 唯一的外部工具名、授权范围、输入契约。服务端 API 名称不参与动态分发。
enum CampusQuery {
  timetable('get_timetable', CampusScope.timetable, [
    _Param.semester,
    _Param.date,
  ]),
  bills('get_ecard_bills', CampusScope.bills, [_Param.month, _Param.page]),
  electricity('get_electricity', CampusScope.electricity),
  history('get_electricity_history', CampusScope.electricity, [_Param.days]),
  activities('get_activities', CampusScope.activities, [_Param.page]),
  signed('get_signed_activities', CampusScope.activities, [_Param.page]),
  score('get_score', CampusScope.score),
  credits('get_credit_records', CampusScope.score, [_Param.page]),
  exams('get_exams', CampusScope.exams, [_Param.xnm, _Param.xqm]),
  grades('get_grades', CampusScope.grades, [
    _Param.xnm,
    _Param.xqm,
    _Param.page,
  ]),
  academic('get_academic_progress', CampusScope.academic),
  courses('get_selected_courses', CampusScope.courses),
  evaluation('get_evaluation_status', CampusScope.evaluation);

  const CampusQuery(this.tool, this.scope, [this._params = const []]);
  final String tool;
  final CampusScope scope;
  final List<_Param> _params;

  String get description => coreT('reads.tool.$name');
  Map<String, dynamic> get schema => {
    'type': 'object',
    'properties': {for (final p in _params) p.name: p.schema},
    'additionalProperties': false,
  };

  Map<String, Object?> describe() => {
    'name': tool,
    'description': description,
    'permission': scope.permission,
    'inputSchema': schema,
  };

  Map<String, dynamic> _validate(Object? raw) {
    if (raw == null) return const {};
    if (raw is! Map ||
        raw.length > _params.length ||
        raw.containsKey('xnm') != raw.containsKey('xqm')) {
      throw const CampusReadError('invalid_arguments');
    }
    for (final e in raw.entries) {
      if (!_params.any((p) => p.name == e.key && p.accepts(e.value))) {
        throw const CampusReadError('invalid_arguments');
      }
    }
    return Map<String, dynamic>.unmodifiable(raw);
  }
}

/// 只传固定错误码，不将上游异常、URL、请求参数或用户数据带回网页和模型。
class CampusReadError implements Exception {
  const CampusReadError(this.code);
  final String code;
  @override
  String toString() => code;
}

typedef CampusQueryHandler =
    Future<Map<String, Object?>> Function(Map<String, dynamic> args);

/// 直连凭据可在连接页原地更新，不一定会触发服务器会话代次变化。
/// 只比较身份与数据源，不保存密码、令牌或完整凭据。
class CampusReadSession {
  final _identity = _current();

  static (int, String, String, String, String, String) _current() {
    final state = AppState.I;
    return (
      state.sessionEpoch,
      state.creds.studentId.trim(),
      state.creds.dorm.trim(),
      state.school.jwxtBase,
      state.school.ecardBase,
      state.school.xgBase,
    );
  }

  bool get isCurrent => _identity == _current();
}

/// 每次列出、调用都查启用状态。授权等待与异步取数期间切换账号或停用插件即丢弃结果。
class CampusReadApi {
  CampusReadApi(this.registry, {required Set<CampusScope> allowed})
    : allowed = Set.unmodifiable(allowed);

  final PluginRegistry registry;
  final Set<CampusScope> allowed;

  Map<CampusQuery, CampusQueryHandler> get _available => {
    for (final plugin in registry.enabled)
      for (final entry in plugin.campusQueries.entries)
        if (allowed.contains(entry.key.scope)) entry.key: entry.value,
  };

  List<CampusQuery> get queries => _available.keys.toList(growable: false);

  Future<Map<String, Object?>> call(
    String name,
    Object? arguments, {
    Future<void> Function(CampusScope scope)? authorize,
  }) async {
    final available = _available;
    final query = available.keys.firstWhere(
      (q) => q.tool == name,
      orElse: () => throw const CampusReadError('unavailable'),
    );
    final args = query._validate(arguments);
    final handler = available[query]!;
    final state = AppState.I;
    final session = CampusReadSession();
    void check() {
      if (!session.isCurrent || _available[query] != handler) {
        throw const CampusReadError('unavailable');
      }
      if (query.scope != CampusScope.timetable && !state.loggedIn) {
        throw const CampusReadError('login_required');
      }
    }

    check();
    if (authorize != null) {
      await authorize(query.scope);
      check();
    }
    try {
      final result = await handler(args);
      check();
      return result;
    } on CampusReadError {
      rethrow;
    } catch (_) {
      throw const CampusReadError('query_failed');
    }
  }
}
