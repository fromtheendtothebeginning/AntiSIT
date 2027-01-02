import 'package:campus_core/campus_core.dart';

import 'mcp_permissions.dart';

typedef ConfirmMcpWrite =
    Future<bool> Function(CampusWrite action, String summary);

enum _Field {
  semester,
  lessonKey,
  targetDate,
  startMin,
  endMin,
  place,
  amount,
  name,
  start,
  targetRef,
  formRef,
  scores,
  comment,
  query,
  sectionRef,
  id,
  method,
  source,
  ref,
  url,
  sha256;

  static const _installMethods = ['market', 'url', 'bookmark'];

  CampusJson get schema => switch (this) {
    startMin || endMin => {'type': 'integer', 'minimum': 0, 'maximum': 1439},
    amount => {
      'type': 'number',
      'minimum': 0.01,
      'maximum': 500,
      'multipleOf': 0.01,
    },
    scores => {
      'type': 'array',
      'minItems': 1,
      'maxItems': 200,
      'items': {'type': 'integer', 'minimum': 0, 'maximum': 100},
    },
    method => {'type': 'string', 'enum': _installMethods},
    url => {'type': 'string', 'format': 'uri', 'maxLength': 2048},
    sha256 => {'type': 'string', 'pattern': r'^[0-9a-fA-F]{64}$'},
    _ => {
      'type': 'string',
      'minLength': 1,
      'maxLength': this == comment ? 2000 : 256,
    },
  };

  static final _controlChars = RegExp(
    r'[\x00-\x09\x0b-\x1f\u202a-\u202e\u2066-\u2069]',
  );

  bool accepts(Object? value) {
    switch (this) {
      case startMin:
      case endMin:
        return value is int && value >= 0 && value <= 1439;
      case amount:
        return value is num &&
            value.isFinite &&
            value >= 0.01 &&
            value <= 500 &&
            double.parse(value.toStringAsFixed(2)) == value;
      case scores:
        return value is List &&
            value.isNotEmpty &&
            value.length <= 200 &&
            value.every((v) => v is int && v >= 0 && v <= 100);
      case method:
        return value is String && _installMethods.contains(value);
      case sha256:
        return value is String && RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(value);
      // 协议留给各方式自己管：书签由 normalizeUrl 补 https，zip 在准备阶段只认 https。
      case url:
        return value is String &&
            value.length <= 2048 &&
            RegExp(r'^\S+$').hasMatch(value) &&
            !_controlChars.hasMatch(value);
      default:
        return value is String &&
            value.trim().isNotEmpty &&
            value.length <= (this == comment ? 2000 : 256) &&
            !_controlChars.hasMatch(value) &&
            (this == comment || !value.contains('\n'));
    }
  }
}

enum PhoneWriteTool {
  adjust(
    'adjust_timetable',
    CampusWrite.timetable,
    '调整 AntiSIT 课表中的单次课程，不改教务选课。用 get_timetable 的原课 lessonKey，目标日期 YYYY-MM-DD，起止时间为当天零点起的分钟数，地点可省略。',
    [_Field.lessonKey, _Field.targetDate, _Field.startMin, _Field.endMin],
    optional: [_Field.semester, _Field.place],
  ),
  recharge(
    'recharge_electricity',
    CampusWrite.electricity,
    '为手机绑定的宿舍充值电费。amount 单位元，最多两位小数。',
    [_Field.amount],
  ),
  signup(
    'signup_activity',
    CampusWrite.activities,
    '在线报名一项二课活动。使用 get_activities 的完整 name，同名时提供原始 start。',
    [_Field.name],
    optional: [_Field.start],
  ),
  forms(
    'get_evaluation_form',
    CampusWrite.evaluation,
    '不传参列出待评和已保存课程，传 targetRef 读取该教师的评分题目、分值范围和 formRef。',
    [],
    optional: [_Field.targetRef],
    lookup: true,
  ),
  evaluate(
    'submit_evaluation',
    CampusWrite.evaluation,
    '不可撤销地提交一位教师的评教。按 get_evaluation_form 题序传入用户指定的全部整数分数 scores 和可选评语 comment。',
    [_Field.formRef, _Field.scores],
    optional: [_Field.comment],
  ),
  sections(
    'search_grab_sections',
    CampusWrite.coursePlan,
    '用课程名称关键词 query 查可加入待抢计划的教学班和 sectionRef。',
    [_Field.query],
    lookup: true,
  ),
  plan(
    'add_to_grab_plan',
    CampusWrite.coursePlan,
    '使用 search_grab_sections 的 sectionRef 加入待抢计划。仅由用户在抢课页启动，子教学班也在该页选择。',
    [_Field.sectionRef],
  ),
  searchExtensions(
    'search_extensions',
    CampusWrite.extension,
    '在插件市场（官方目录 + 已添加的第三方源）里找拓展：query 按名称 / id / 简介匹配，source 限定来源。返回条目、已装版本与是否可更新；装之前先用它确认 id。',
    [],
    optional: [_Field.query, _Field.source],
    lookup: true,
  ),
  inspectExtension(
    'inspect_extension',
    CampusWrite.extension,
    '下载并校验一个 Cordis 拓展 zip（只认 https，必须带 sha256），返回包内清单与权限，不安装。返回的 ref 可交给 install_extension（method=url）免二次下载。',
    [_Field.url, _Field.sha256],
    lookup: true,
  ),
  installExtension(
    'install_extension',
    CampusWrite.extension,
    '在 AntiSIT 安装拓展，每次都要在手机上确认。method=market：按 id 从插件市场安装或更新（source 省略为官方目录，否则为第三方源的 id 或标签）；method=url：安装 https 地址的 zip，传 inspect_extension 的 ref，或 url + sha256；method=bookmark：只添加一个网址书签（name + url），不安装代码。',
    [_Field.method],
    optional: [
      _Field.id,
      _Field.source,
      _Field.ref,
      _Field.url,
      _Field.sha256,
      _Field.name,
    ],
  );

  const PhoneWriteTool(
    this.tool,
    this.action,
    this.description,
    this._fields, {
    List<_Field> optional = const [],
    this.lookup = false,
  }) : _optional = optional;
  final String tool;
  final CampusWrite action;
  final String description;
  final List<_Field> _fields;
  final List<_Field> _optional;
  final bool lookup;

  CampusJson get schema => {
    'type': 'object',
    'properties': {
      for (final field in [..._fields, ..._optional]) field.name: field.schema,
    },
    'required': [for (final field in _fields) field.name],
    'additionalProperties': false,
  };

  void validate(CampusJson args) {
    if (_fields.any((f) => !args.containsKey(f.name)) ||
        args.entries.any(
          (e) => ![
            ..._fields,
            ..._optional,
          ].any((f) => f.name == e.key && f.accepts(e.value)),
        )) {
      throw const CampusReadError('invalid_arguments');
    }
  }
}

/// 一次开启的所有客户端共用一个写入锁。每次确认只绑定一份已解析计划。
class PhoneMcpWrites {
  PhoneMcpWrites(this.registry, Set<CampusWrite> allowed, this.confirm)
    : handlers = Map.unmodifiable(
        McpPermissions.availableWrites(registry)
          ..removeWhere((key, _) => !allowed.contains(key)),
      );
  final PluginRegistry registry;
  final Map<CampusWrite, CampusWriteHandler> handlers;
  final ConfirmMcpWrite confirm;
  bool _busy = false;

  Iterable<PhoneWriteTool> get tools => PhoneWriteTool.values.where(
    (tool) =>
        handlers.containsKey(tool.action) &&
        (!tool.lookup || handlers[tool.action]!.lookup != null),
  );

  Future<CampusJson> call(
    PhoneWriteTool tool,
    CampusJson args,
    CampusWriteRefs refs,
    bool Function() active,
  ) async {
    final action = tool.action;
    final handler = handlers[action];
    final identity = CampusReadSession();
    void check() {
      if (!active() ||
          !identity.isCurrent ||
          handler == null ||
          McpPermissions.availableWrites(registry)[action] != handler) {
        throw const CampusReadError('unavailable');
      }
      // 课表在本机、拓展装在本机：这两项不需要校园登录。
      if (action != CampusWrite.timetable &&
          action != CampusWrite.extension &&
          !AppState.I.loggedIn) {
        throw const CampusReadError('login_required');
      }
    }

    check();
    tool.validate(args);
    if (_busy) throw const CampusReadError('write_busy');
    _busy = true;
    try {
      if (tool.lookup) {
        final result = await handler!.lookup!(args, refs);
        check();
        return result;
      }
      final plan = await handler!.prepare(args, refs);
      check();
      if (!await confirm(action, plan.summary)) {
        throw const CampusReadError('cancelled');
      }
      check();
      try {
        final result = await plan.submit(check);
        check();
        return result;
      } on CampusReadError {
        rethrow;
      } catch (error) {
        throw CampusReadError(
          writeOutcomeUncertain(error)
              ? 'write_outcome_uncertain'
              : 'write_rejected',
        );
      }
    } on CampusReadError {
      rethrow;
    } catch (_) {
      throw const CampusReadError('preparation_failed');
    } finally {
      _busy = false;
    }
  }
}
