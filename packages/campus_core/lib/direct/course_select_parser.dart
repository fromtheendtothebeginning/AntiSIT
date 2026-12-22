/// 正方教务 9.0 选课的数据模型与响应解析（纯解析，不碰网络与登录态）。
library;

import 'dart:convert';

import '../api_error.dart';
import '../core_text.dart';
import '../json_num.dart';

/// 一个选课轮次/类别（主修、通识、体育…）。
class CourseScope {
  const CourseScope({
    required this.id,
    required this.name,
    this.term = '',
    required this.params,
  });

  final String id;
  final String name;
  final String term;

  /// 该轮次的全部控制参数（xkxnm/xkxqm/xkkz_id/xkkz_xh/kklxdm/njdm_id/zyh_id…）。
  final Map<String, String> params;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'term': term,
    'params': params,
  };

  factory CourseScope.fromJson(Map<String, dynamic> json) => CourseScope(
    id: _jsonString(json['id']),
    name: _jsonString(json['name']),
    term: _jsonString(json['term']),
    params: _jsonStringMap(json['params']),
  );
}

/// 可选课程（培养方案里的课程，展开后才有教学班）。
class CourseOffer {
  const CourseOffer({
    required this.id,
    required this.name,
    required this.teacher,
    required this.time,
    required this.location,
    required this.credit,
    required this.capacity,
    required this.selected,
    required this.scopeId,
    required this.raw,
  });

  final String id; // kch_id / kch
  final String name; // kcmc
  final String teacher;
  final String time;
  final String location;
  final String credit;
  final int? capacity; // jxbrl
  final int? selected; // yxzrs
  final String scopeId;
  final Map<String, String> raw;

  /// 是否已满（有容量与已选人数且已达上限）。
  bool get isFull =>
      capacity != null &&
      selected != null &&
      capacity! > 0 &&
      selected! >= capacity!;

  /// 剩余名额；容量未知返回 null。
  int? get remaining {
    if (capacity == null || selected == null) return null;
    final left = capacity! - selected!;
    return left < 0 ? 0 : left;
  }

  /// 教学班类别数（正方 `jxbzls`）；大于 1 表示有需要在选课前逐类选择的子教学班。
  int get classKindCount {
    final v = (raw['jxbzls'] ?? '').trim();
    return int.tryParse(v) ?? 1;
  }

  bool get hasSubClasses => classKindCount > 1;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'teacher': teacher,
    'time': time,
    'location': location,
    'credit': credit,
    'capacity': capacity,
    'selected': selected,
    'scopeId': scopeId,
    'raw': raw,
  };

  factory CourseOffer.fromJson(Map<String, dynamic> json) => CourseOffer(
    id: _jsonString(json['id']),
    name: _jsonString(json['name']),
    teacher: _jsonString(json['teacher']),
    time: _jsonString(json['time']),
    location: _jsonString(json['location']),
    credit: _jsonString(json['credit']),
    capacity: asInt(json['capacity']),
    selected: asInt(json['selected']),
    scopeId: _jsonString(json['scopeId']),
    raw: _jsonStringMap(json['raw']),
  );
}

/// 教学班（同一门课的不同老师/时间）。
class CourseSection {
  const CourseSection({
    required this.id,
    required this.courseId,
    required this.name,
    required this.teacher,
    required this.time,
    required this.location,
    required this.capacity,
    required this.selected,
    required this.raw,
    this.control = const ZfSelectionControl(),
  });

  final String id; // jxb_id
  final String courseId;
  final String name;
  final String teacher;
  final String time;
  final String location;
  final int? capacity;
  final int? selected;
  final Map<String, String> raw;

  /// 可读的教务教学班名称；纯数字短号与长内部 ID 不算名称。
  String get teachingClassName => _readableTeachingClassName(raw['jxbmc']);

  /// 可读的教学班短号：优先纯数字 jxbmc，其次紧凑的 jxb_id。
  /// 32 位内部 ID 与退课/选课提交令牌永不作为展示编号。
  String get teachingClassNumber {
    final fromName = (raw['jxbmc'] ?? '').trim();
    if (_isCompactTeachingNumber(fromName)) return fromName;
    final fromRaw = (raw['jxb_id'] ?? '').trim();
    return _isCompactTeachingNumber(fromRaw) ? fromRaw : '';
  }

  /// 教学班真实序号；旧页面缓存的教学班行没有 jxbmc 时，若与课程行指向同一
  /// 稳定 jxb_id，则使用课程行自带的数字 jxbmc。其余情况绝不借用不相关编号。
  String teachingClassNumberFor(CourseOffer? offer) {
    final own = teachingClassNumber;
    if (own.isNotEmpty || offer == null) return own;
    final sectionJxbId = (raw['jxb_id'] ?? '').trim();
    final offerJxbId = (offer.raw['jxb_id'] ?? '').trim();
    if (sectionJxbId.isEmpty || offerJxbId != sectionJxbId) return '';
    final fromOffer = (offer.raw['jxbmc'] ?? '').trim();
    return _isCompactTeachingNumber(fromOffer) ? fromOffer : '';
  }

  /// 最近一次教学班响应返回的控制值（可能来自响应根级或课程行）。
  /// 为空表示响应没有给出，由提交参数回退到课程/轮次上的值。
  final ZfSelectionControl control;

  /// 选课提交用的请求令牌（do_jxb_id，可能和 jxb_id 不同）。
  String get selectionId {
    final v = (raw['do_jxb_id'] ?? '').trim();
    return v.isEmpty ? id : v;
  }

  /// 教学班类别数（正方 `jxbzls`）；大于 1 表示有需要在选课前逐类选择的子教学班。
  int get classKindCount {
    final v = (raw['jxbzls'] ?? '').trim();
    return int.tryParse(v) ?? 1;
  }

  bool get hasSubClasses => classKindCount > 1;

  /// 是否已满（有容量与已选人数且已达上限）。
  bool get isFull =>
      capacity != null &&
      selected != null &&
      capacity! > 0 &&
      selected! >= capacity!;

  /// 剩余名额；容量未知返回 null。
  int? get remaining {
    if (capacity == null || selected == null) return null;
    final left = capacity! - selected!;
    return left < 0 ? 0 : left;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'courseId': courseId,
    'name': name,
    'teacher': teacher,
    'time': time,
    'location': location,
    'capacity': capacity,
    'selected': selected,
    'raw': raw,
    'control': control.toJson(),
  };

  factory CourseSection.fromJson(Map<String, dynamic> json) => CourseSection(
    id: _jsonString(json['id']),
    courseId: _jsonString(json['courseId']),
    name: _jsonString(json['name']),
    teacher: _jsonString(json['teacher']),
    time: _jsonString(json['time']),
    location: _jsonString(json['location']),
    capacity: asInt(json['capacity']),
    selected: asInt(json['selected']),
    raw: _jsonStringMap(json['raw']),
    control: json['control'] is Map
        ? ZfSelectionControl.fromJson(
            (json['control'] as Map).cast<String, dynamic>(),
          )
        : const ZfSelectionControl(),
  );
}

/// 父子教学班中某一类别（理论 / 实验等）下可选的子教学班。
class CourseSubClassOption {
  const CourseSubClassOption({
    required this.xsdm,
    required this.xsmc,
    required this.jxbId,
    required this.doJxbId,
    required this.name,
    required this.teacher,
    required this.time,
    required this.location,
    this.raw = const {},
  });

  final String xsdm;
  final String xsmc;
  final String jxbId;
  final String doJxbId;
  final String name;
  final String teacher;
  final String time;
  final String location;
  final Map<String, String> raw;

  Map<String, dynamic> toJson() => {
    'xsdm': xsdm,
    'xsmc': xsmc,
    'jxbId': jxbId,
    'doJxbId': doJxbId,
    'name': name,
    'teacher': teacher,
    'time': time,
    'location': location,
    'raw': raw,
  };

  factory CourseSubClassOption.fromJson(Map<String, dynamic> json) =>
      CourseSubClassOption(
        xsdm: _jsonString(json['xsdm']),
        xsmc: _jsonString(json['xsmc']),
        jxbId: _jsonString(json['jxbId']),
        doJxbId: _jsonString(json['doJxbId']),
        name: _jsonString(json['name']),
        teacher: _jsonString(json['teacher']),
        time: _jsonString(json['time']),
        location: _jsonString(json['location']),
        raw: _jsonStringMap(json['raw']),
      );
}

/// 一个教学班类别的子教学班候选。
class CourseSubClassGroup {
  const CourseSubClassGroup({
    required this.xsdm,
    required this.xsmc,
    required this.options,
  });

  final String xsdm;
  final String xsmc;
  final List<CourseSubClassOption> options;

  Map<String, dynamic> toJson() => {
    'xsdm': xsdm,
    'xsmc': xsmc,
    'options': [for (final o in options) o.toJson()],
  };

  factory CourseSubClassGroup.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    return CourseSubClassGroup(
      xsdm: _jsonString(json['xsdm']),
      xsmc: _jsonString(json['xsmc']),
      options: rawOptions is List
          ? [
              for (final o in rawOptions)
                if (o is Map)
                  CourseSubClassOption.fromJson(Map<String, dynamic>.from(o)),
            ]
          : const [],
    );
  }
}

/// 用户为父教学班选定的一个子教学班（只保存稳定身份与展示信息，不含临时令牌）。
class CourseSubClassChoice {
  const CourseSubClassChoice({
    required this.xsdm,
    required this.xsmc,
    required this.jxbId,
    required this.name,
    required this.teacher,
    required this.time,
    required this.location,
  });

  factory CourseSubClassChoice.fromOption(CourseSubClassOption option) =>
      CourseSubClassChoice(
        xsdm: option.xsdm,
        xsmc: option.xsmc,
        jxbId: option.jxbId,
        name: option.name,
        teacher: option.teacher,
        time: option.time,
        location: option.location,
      );

  final String xsdm;
  final String xsmc;
  final String jxbId;
  final String name;
  final String teacher;
  final String time;
  final String location;

  Map<String, dynamic> toJson() => {
    'xsdm': xsdm,
    'xsmc': xsmc,
    'jxbId': jxbId,
    'name': name,
    'teacher': teacher,
    'time': time,
    'location': location,
  };

  factory CourseSubClassChoice.fromJson(Map<String, dynamic> json) =>
      CourseSubClassChoice(
        xsdm: _jsonString(json['xsdm']),
        xsmc: _jsonString(json['xsmc']),
        jxbId: _jsonString(json['jxbId']),
        name: _jsonString(json['name']),
        teacher: _jsonString(json['teacher']),
        time: _jsonString(json['time']),
        location: _jsonString(json['location']),
      );

  bool sameOption(String otherXsdm, String otherJxbId) =>
      xsdm == otherXsdm && jxbId == otherJxbId;

  /// 弹窗里的类别名优先于本地缓存的类别名。
  String get label {
    final title = xsmc.trim();
    final who = teacher.trim().isNotEmpty ? teacher.trim() : name.trim();
    if (title.isEmpty) return who;
    if (who.isEmpty) return title;
    return '$title：$who';
  }
}

/// 32 位十六进制 / GUID 形态是内部稳定 ID，不能拿来当教学班短号。
bool _isOpaqueCourseId(String value) {
  final v = value.trim();
  return v.length >= 24 && RegExp(r'^[0-9A-Fa-f-]+$').hasMatch(v);
}

/// 可以展示给用户的紧凑教学班号（如 2650889）。
bool _isCompactTeachingNumber(String value) {
  final v = value.trim();
  if (v.isEmpty || v.length > 20 || _isOpaqueCourseId(v)) return false;
  return RegExp(r'^[0-9A-Za-z._-]+$').hasMatch(v);
}

/// 教务原始名称：去掉纯数字短号与长内部 ID，避免同一值既当名称又当编号。
String _readableTeachingClassName(String? value) {
  final v = (value ?? '').trim();
  if (v.isEmpty || _isOpaqueCourseId(v)) return '';
  if (RegExp(r'^\d{2,12}$').hasMatch(v)) return '';
  return v;
}

/// 已选父子教学班查询返回的子教学班行（含临时令牌，只用于展示冲突与退课）。
class SelectedSubClass {
  const SelectedSubClass({
    required this.parentJxbId,
    required this.doJxbId,
    required this.xsdm,
    required this.xsmc,
    required this.teacher,
    required this.time,
    required this.location,
    this.raw = const {},
  });

  final String parentJxbId;
  final String doJxbId;
  final String xsdm;
  final String xsmc;
  final String teacher;
  final String time;
  final String location;
  final Map<String, String> raw;
}

/// 已选课程。
/// 教务选课状态：选上、待筛选、筛除，以及字段不足时的未知。
enum CourseEnrollmentState { accepted, pending, rejected, unknown }

/// 解析教务行上的选课状态。
///
/// 有可识别的 `ztmc` 时以明确文字为准。真实已选行与选课下的个人课表行
/// 通常不带 `ztbj/ztmc`，而是用 `sxbj`：官方个人课表脚本把 `sxbj == "1"`
/// 画成蓝色「已选上」，其余已返回的值画成红色斜体「待筛选」。
/// `ztbj` 仅作为旧数据 / 其它教务表格的兼容兜底。
CourseEnrollmentState parseZfEnrollmentState(Map<String, String> raw) {
  final text = (raw['ztmc'] ?? '').trim();
  if (text.contains('已选上')) return CourseEnrollmentState.accepted;
  if (text.contains('待筛选') || text.contains('待选')) {
    return CourseEnrollmentState.pending;
  }
  if (text.contains('被筛') || text.contains('筛除') || text.contains('已筛')) {
    return CourseEnrollmentState.rejected;
  }
  final selectedFlag = (raw['sxbj'] ?? '').trim();
  if (selectedFlag.isNotEmpty) {
    return selectedFlag == '1'
        ? CourseEnrollmentState.accepted
        : CourseEnrollmentState.pending;
  }
  final flag = (raw['ztbj'] ?? '').trim().toLowerCase();
  if (flag == '1' || flag == 'true') return CourseEnrollmentState.accepted;
  if (flag == '0' || flag == 'false') return CourseEnrollmentState.pending;
  return CourseEnrollmentState.unknown;
}

class SelectedCourse {
  const SelectedCourse({
    required this.id,
    required this.name,
    required this.teacher,
    required this.courseId,
    required this.sectionId,
    this.time = '',
    this.location = '',
    this.credit = '',
    this.raw = const {},
    this.enrollmentState = CourseEnrollmentState.unknown,
  });

  final String id;
  final String name;
  final String teacher;
  final String courseId;
  final String sectionId;

  /// 已选接口一并返回的上课时间原文（可能为空，需要再按课程/教学班补查）。
  final String time;
  final String location;
  final String credit;

  /// 上游原始字段，用于后续补全时间与附带课程关系。
  final Map<String, String> raw;

  /// 当前选课状态；筛除行只来自专门查询接口，不含退课凭证。
  final CourseEnrollmentState enrollmentState;

  /// 仅选上/待筛选且带教务当前退课令牌的课程允许发起退课。
  bool get canDrop {
    if (enrollmentState == CourseEnrollmentState.rejected) return false;
    final token = (raw['do_jxb_id'] ?? '').trim();
    return token.isNotEmpty &&
        (courseId.trim().isNotEmpty || id.trim().isNotEmpty);
  }

  /// 可读的教务教学班名称；纯数字短号与长内部 ID 不算名称。
  String get teachingClassName => _readableTeachingClassName(raw['jxbmc']);

  /// 可读的教学班短号：优先纯数字 jxbmc，其次紧凑 jxb_id；不用退课令牌。
  String get teachingClassNumber {
    final fromName = (raw['jxbmc'] ?? '').trim();
    if (_isCompactTeachingNumber(fromName)) return fromName;
    final fromRaw = (raw['jxb_id'] ?? '').trim();
    return _isCompactTeachingNumber(fromRaw) ? fromRaw : '';
  }

  /// 已选行对应的父教学班稳定 id（`jxb_id`；`id` 是提交/退课令牌）。
  String get sectionJxbId {
    final v = (raw['jxb_id'] ?? '').trim();
    return v.isNotEmpty ? v : sectionId.trim();
  }

  int get classKindCount {
    final v = (raw['jxbzls'] ?? '').trim();
    return int.tryParse(v) ?? 1;
  }

  bool get hasSubClasses => classKindCount > 1;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'teacher': teacher,
    'courseId': courseId,
    'sectionId': sectionId,
    'time': time,
    'location': location,
    'credit': credit,
    'raw': raw,
    'enrollmentState': enrollmentState.name,
  };

  factory SelectedCourse.fromJson(Map<String, dynamic> json) {
    final raw = _jsonStringMap(json['raw']);
    final stored = '${json['enrollmentState'] ?? ''}'.trim();
    final parsed = switch (stored) {
      'accepted' => CourseEnrollmentState.accepted,
      'pending' => CourseEnrollmentState.pending,
      'rejected' => CourseEnrollmentState.rejected,
      'unknown' => CourseEnrollmentState.unknown,
      _ => null,
    };
    final storedUnknown =
        parsed == null || parsed == CourseEnrollmentState.unknown;
    return SelectedCourse(
      id: _jsonString(json['id']),
      name: _jsonString(json['name']),
      teacher: _jsonString(json['teacher']),
      courseId: _jsonString(json['courseId']),
      sectionId: _jsonString(json['sectionId']),
      time: _jsonString(json['time']),
      location: _jsonString(json['location']),
      credit: _jsonString(json['credit']),
      raw: raw,
      // 旧缓存曾把真实 sxbj 行写成 unknown；读回时按原始行重新识别，
      // 仍没有状态证据才保持未知。
      enrollmentState: storedUnknown ? parseZfEnrollmentState(raw) : parsed,
    );
  }
}

/// 选课请求的业务结果。
enum CourseSelectStatus {
  success,
  noCapacity,
  alreadySelected,
  rejected,
  conflict,
  creditLimit,
  roundClosed,
  sessionExpired,
  needCaptcha,
  networkRetryable,
  unknown,
}

/// 选课结果：状态 + 学校原文。
class CourseSelectResult {
  const CourseSelectResult(this.status, [this.message = '']);

  final CourseSelectStatus status;
  final String message;

  /// 是否算成功（含「已选过」）。
  bool get ok =>
      status == CourseSelectStatus.success ||
      status == CourseSelectStatus.alreadySelected;
}

/// 正方选课控制参数：xkkz_id 与 xkkz_xh 是两个独立值，不能互相推导。
class ZfSelectionControl {
  const ZfSelectionControl({this.id = '', this.xh = ''});

  final String id;
  final String xh;

  bool get isEmpty => id.isEmpty && xh.isEmpty;

  Map<String, dynamic> toJson() => {'id': id, 'xh': xh};

  factory ZfSelectionControl.fromJson(Map<String, dynamic> json) =>
      ZfSelectionControl(
        id: _jsonString(json['id']),
        xh: _jsonString(json['xh']),
      );

  /// 两组控制值是否冲突（两边都有值且不同）。
  bool conflictsWith(ZfSelectionControl other) =>
      (id.isNotEmpty && other.id.isNotEmpty && id != other.id) ||
      (xh.isNotEmpty && other.xh.isNotEmpty && xh != other.xh);

  /// 补齐同一控制对的空缺值。
  ///
  /// 只认 id 对 id、xh 对 xh，或其中一方为空的情况；两边的值对不上时绝不从
  /// 另一类别借值，否则会把 A 类别的 xkkz_id 和 B 类别的 xkkz_xh 拼在一起。
  ZfSelectionControl fillFromSameControl(ZfSelectionControl other) {
    if (isEmpty) return other;
    if (conflictsWith(other)) return this;
    final matches =
        (id.isNotEmpty && id == other.id) || (xh.isNotEmpty && xh == other.xh);
    if (!matches) return this;
    return ZfSelectionControl(
      id: id.isNotEmpty ? id : other.id,
      xh: xh.isNotEmpty ? xh : other.xh,
    );
  }

  /// 页面返回了新的控制值：冲突时保留原值，否则补齐同控制对的空缺。
  ZfSelectionControl withReturned(ZfSelectionControl other) =>
      fillFromSameControl(other);

  /// 从隐藏域取值（兼容 firstXxx 兜底字段）。
  static ZfSelectionControl fromMap(Map<String, String>? values) {
    String value(String key) => (values?[key] ?? '').trim();
    final current = ZfSelectionControl(
      id: value('xkkz_id'),
      xh: value('xkkz_xh'),
    );
    final first = ZfSelectionControl(
      id: value('firstXkkzId'),
      xh: value('firstXkkzXh'),
    );
    return current.fillFromSameControl(first);
  }
}

/// 页面 `queryCourse(...)` 里的一个选课类别。
class ZfCourseCategory {
  const ZfCourseCategory({
    required this.category,
    required this.control,
    required this.grade,
    required this.major,
    this.name = '',
  });

  final String category; // kklxdm
  final ZfSelectionControl control;
  final String grade; // njdm_id
  final String major; // zyh_id
  final String name; // kklxmc

  /// 合并首页隐藏域与类别展示页返回的隐藏域，得到该轮次的完整请求参数。
  Map<String, String> merge(
    Map<String, String> index, [
    Map<String, String> display = const {},
  ]) {
    final out = Map<String, String>.from(index);
    for (final key in const [
      'firstXkkzId',
      'firstXkkzXh',
      'xkkz_id',
      'xkkz_xh',
    ]) {
      out.remove(key);
    }
    out.addAll(display);
    // 展示页里与当前类别对不上的 xkkz_xh 也不能原样透传，否则又会拼出跨类别控制对。
    out.remove('xkkz_id');
    out.remove('xkkz_xh');
    final control = this.control.withReturned(
      ZfSelectionControl.fromMap(display),
    );
    if (control.id.isNotEmpty) out['xkkz_id'] = control.id;
    if (control.xh.isNotEmpty) out['xkkz_xh'] = control.xh;
    out['kklxdm'] = category;
    out['njdm_id'] = grade;
    out['zyh_id'] = major;
    if (name.isNotEmpty) out['kklxmc'] = name;
    return out;
  }
}

/// 最小 HTML 实体解码（正方页面常见 `&nbsp;`）。
String decodeZfEntities(String s) => s
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'");

/// 登录页判定：302 由 HttpSession 判，这里兜住「200 + 登录页 HTML」。
bool isZfLoginPage(String html) =>
    html.contains('login_slogin') ||
    html.contains('login_getPublicKey') ||
    RegExp(r'<h5[^>]*>\s*用户登录\s*</h5>').hasMatch(html);

Object? _decodeJson(Object? json) {
  if (json is String) {
    try {
      return jsonDecode(json);
    } catch (_) {
      return null;
    }
  }
  return json;
}

List<dynamic> _rowsOf(Object? json, List<String> preferred) {
  final decoded = _decodeJson(json);
  if (decoded is List) return decoded;
  if (decoded is Map) {
    final containers = <Map>[
      decoded,
      if (decoded['data'] is Map) decoded['data'] as Map,
      if (decoded['result'] is Map) decoded['result'] as Map,
    ];
    for (final container in containers) {
      for (final key in [...preferred, 'data', 'aaData', 'rows', 'list']) {
        final v = container[key];
        if (v is List) return v;
      }
    }
  }
  return const [];
}

Map<String, String> _stringMapOf(Map raw) {
  final out = <String, String>{};
  raw.forEach((k, v) {
    if (v == null) return;
    final s = '$v'.trim();
    if (s.isNotEmpty && s != 'null') out['$k'] = s;
  });
  return out;
}

String _jsonString(Object? v) => v == null ? '' : '$v';

Map<String, String> _jsonStringMap(Object? raw) {
  if (raw is! Map) return const {};
  return {
    for (final entry in raw.entries)
      if (entry.value != null) '${entry.key}': '${entry.value}',
  };
}

String _first(Map<String, String> raw, List<String> keys) {
  for (final key in keys) {
    final v = (raw[key] ?? '').trim();
    if (v.isNotEmpty) return v;
  }
  return '';
}

String _teacherOf(Map<String, String> fields) {
  final direct = _first(fields, const ['jsxm', 'skls', 'xm']);
  return _teacherNames(direct.isNotEmpty ? direct : (fields['jsxx'] ?? ''));
}

/// 兼容 `工号/姓名/职称`（多组用逗号分隔）和普通姓名；异常格式回退原值。
String _teacherNames(String raw) {
  final names = <String>[];
  for (final entry in zfHtmlToText(raw).split(RegExp(r'[,，;；]+'))) {
    final trimmed = entry.trim();
    if (trimmed.isEmpty) continue;
    final parts = trimmed.split('/').map((p) => p.trim()).toList();
    final name = parts.length >= 3
        ? parts[1]
        : (parts.length == 2 && RegExp(r'^\d+$').hasMatch(parts.first)
              ? parts[1]
              : trimmed);
    if (name.isNotEmpty && !names.contains(name)) names.add(name);
  }
  return names.join('、');
}

String _scheduleText(String raw, {bool dedupe = false}) {
  final parts = raw
      .split(RegExp(r'<br\s*/?>', caseSensitive: false))
      .map(zfHtmlToText)
      .where((p) => p.isNotEmpty)
      .toList();
  if (!dedupe) return parts.join('；');
  final unique = <String>[];
  for (final part in parts) {
    if (!unique.contains(part)) unique.add(part);
  }
  return unique.join('；');
}

/// 解析课程列表 JSON（`tmpList` / `courses` / `items` / `data` 等包法都兼容）。
List<CourseOffer> parseZfCourseOffers(
  Object? json, {
  required String scopeId,
  Map<String, String> scopeParams = const {},
}) {
  final out = <CourseOffer>[];
  for (final raw in _rowsOf(json, const ['tmpList', 'courses', 'items'])) {
    if (raw is! Map) continue;
    final fields = _stringMapOf(raw);
    final id = _first(fields, const ['kch_id', 'kch', 'kcid', 'jx0404id']);
    final name = _first(fields, const ['kcmc', 'kc_mc', 'fzmc', 'ktmc']);
    if (id.isEmpty && name.isEmpty) continue;
    out.add(
      CourseOffer(
        id: id,
        name: name,
        teacher: _teacherOf(fields),
        time: _scheduleText(_first(fields, const ['sksj', 'sksjmc'])),
        location: _scheduleText(
          _first(fields, const ['jxdd', 'skdd', 'skddyw']),
          dedupe: true,
        ),
        credit: _first(fields, const ['xf']),
        capacity: asInt(_first(fields, const ['jxbrl', 'capacity', 'xkrs'])),
        selected: asInt(_first(fields, const ['yxzrs', 'yxrs', 'selected'])),
        scopeId: scopeId,
        raw: {...scopeParams, ...fields},
      ),
    );
  }
  return out;
}

/// 解析教学班列表 JSON。
Map<String, String> _responseMeta(Object? json) {
  final decoded = _decodeJson(json);
  if (decoded is! Map) return const {};
  final out = <String, String>{..._stringMapOf(decoded)};
  for (final key in const ['data', 'result']) {
    final nested = decoded[key];
    if (nested is Map) out.addAll(_stringMapOf(nested));
  }
  return out;
}

/// 教学班响应里的控制值：行级更具体，冲突时只取行级，绝不把两边拼成一对。
ZfSelectionControl _sectionControlOf(
  Map<String, String> root,
  Map<String, String> row,
) {
  final rootControl = ZfSelectionControl.fromMap(root);
  final rowControl = ZfSelectionControl.fromMap(row);
  if (rowControl.isEmpty) return rootControl;
  if (rootControl.isEmpty) return rowControl;
  final conflict =
      (rowControl.id.isNotEmpty &&
          rootControl.id.isNotEmpty &&
          rowControl.id != rootControl.id) ||
      (rowControl.xh.isNotEmpty &&
          rootControl.xh.isNotEmpty &&
          rowControl.xh != rootControl.xh);
  if (conflict) return rowControl;
  return ZfSelectionControl(
    id: rowControl.id.isNotEmpty ? rowControl.id : rootControl.id,
    xh: rowControl.xh.isNotEmpty ? rowControl.xh : rootControl.xh,
  );
}

List<CourseSection> parseZfCourseSections(Object? json, CourseOffer course) {
  final out = <CourseSection>[];
  final meta = _responseMeta(json);
  for (final raw in _rowsOf(json, const [
    'tmpList',
    'data',
    'courses',
    'jxbList',
  ])) {
    if (raw is! Map) continue;
    final fields = _stringMapOf(raw);
    if (_first(fields, const ['jxbzls']).isEmpty) {
      final inherited = (course.raw['jxbzls'] ?? '').trim();
      if (inherited.isNotEmpty) fields['jxbzls'] = inherited;
    }
    // 实网教学班行不含 jxbmc/jxbh；同一 jxb_id 的课程行自带教务真实序号。
    // 只按稳定 jxb_id 精确继承，绝不拿提交令牌或长内部 ID 充当序号。
    if (_first(fields, const ['jxbmc']).isEmpty) {
      final offerJxbId = (course.raw['jxb_id'] ?? '').trim();
      final sectionJxbId = _first(fields, const ['jxb_id']);
      final offerNumber = (course.raw['jxbmc'] ?? '').trim();
      if (offerJxbId.isNotEmpty &&
          offerJxbId == sectionJxbId &&
          _isCompactTeachingNumber(offerNumber)) {
        fields['jxbmc'] = offerNumber;
      }
    }
    final id = _first(fields, const ['jxb_id', 'do_jxb_id']);
    if (id.isEmpty) continue;
    out.add(
      CourseSection(
        id: id,
        courseId: course.id,
        name: _first(fields, const ['jxbmc', 'ktmc', 'fzmc']),
        teacher: _teacherOf(fields),
        time: _scheduleText(_first(fields, const ['sksj', 'sksjmc'])),
        location: _scheduleText(
          _first(fields, const ['jxdd', 'skdd']),
          dedupe: true,
        ),
        capacity: asInt(_first(fields, const ['jxbrl', 'capacity'])),
        selected: asInt(_first(fields, const ['yxzrs', 'yxrs', 'selected'])),
        raw: fields,
        control: _sectionControlOf(meta, fields),
      ),
    );
  }
  return out;
}

/// 解析父子教学班选项 JSON（`zzxkyzb_xkZyDisplayZzxkYzbZjxb.html`）。
///
/// 顶层数组第一行通常是 `rwn1=1` 的主教学班描述（理论），不是可选项；其余行
/// 才按 `xsdm` 分组、按出现顺序生成可选类别。无有效选项时抛 [ApiError]，绝不
/// 返回空组让上层误提交。
List<CourseSubClassGroup> parseZfSubClassGroups(Object? json) {
  final order = <String>[];
  final names = <String, String>{};
  final optionsByGroup = <String, List<CourseSubClassOption>>{};
  final seen = <String>{};
  for (final raw in _rowsOf(json, const ['tmpList', 'data', 'items'])) {
    if (raw is! Map) continue;
    final fields = _stringMapOf(raw);
    if (_first(fields, const ['rwn1']) == '1') continue;
    final xsdm = _first(fields, const ['xsdm']);
    final jxbId = _first(fields, const ['jxb_id']);
    final doJxbId = _first(fields, const ['do_jxb_id']);
    if (xsdm.isEmpty || jxbId.isEmpty || doJxbId.isEmpty) continue;
    final xsmc = _first(fields, const ['xsmc']);
    final teacher = _teacherOf(fields);
    final jxbmc = _first(fields, const ['jxbmc']);
    final option = CourseSubClassOption(
      xsdm: xsdm,
      xsmc: xsmc.isEmpty ? xsdm : xsmc,
      jxbId: jxbId,
      doJxbId: doJxbId,
      name: jxbmc.isNotEmpty ? jxbmc : (teacher.isNotEmpty ? teacher : jxbId),
      teacher: teacher,
      time: _scheduleText(_first(fields, const ['sksj', 'sksjmc'])),
      location: _scheduleText(
        _first(fields, const ['jxdd', 'skdd']),
        dedupe: true,
      ),
      raw: fields,
    );
    if (!order.contains(xsdm)) order.add(xsdm);
    if (xsmc.isNotEmpty && (names[xsdm] ?? '').isEmpty) names[xsdm] = xsmc;
    if (!seen.add('$xsdm|$jxbId')) continue;
    optionsByGroup.putIfAbsent(xsdm, () => []).add(option);
  }

  final groups = <CourseSubClassGroup>[];
  for (final xsdm in order) {
    final options = optionsByGroup[xsdm] ?? const <CourseSubClassOption>[];
    if (options.isEmpty) continue;
    groups.add(
      CourseSubClassGroup(
        xsdm: xsdm,
        xsmc: names[xsdm] ?? xsdm,
        options: List.unmodifiable(options),
      ),
    );
  }
  if (groups.isEmpty) {
    throw ApiError(coreT('campus.courseSelect.subClassPageUnreadable'));
  }
  return List.unmodifiable(groups);
}

/// 解析已选父子教学班的子班行（`zzxkyzb_cxZkcZzxkYzb.html`）。
List<SelectedSubClass> parseZfSelectedSubClasses(Object? json) {
  final out = <SelectedSubClass>[];
  for (final raw in _rowsOf(json, const ['tmpList', 'data', 'items'])) {
    if (raw is! Map) continue;
    final fields = _stringMapOf(raw);
    final parent = _first(fields, const ['fjxb_id', 'f_jxb_id']);
    final token = _first(fields, const ['do_jxb_id']);
    if (parent.isEmpty || token.isEmpty) continue;
    out.add(
      SelectedSubClass(
        parentJxbId: parent,
        doJxbId: token,
        xsdm: _first(fields, const ['xsdm']),
        xsmc: _first(fields, const ['xsmc']),
        teacher: _teacherOf(fields),
        time: _scheduleText(_first(fields, const ['sksj', 'sksjmc'])),
        location: _scheduleText(
          _first(fields, const ['jxdd', 'skdd']),
          dedupe: true,
        ),
        raw: fields,
      ),
    );
  }
  return out;
}

/// 解析已选课程列表 JSON。
List<SelectedCourse> parseZfSelectedCourses(Object? json) {
  final out = <SelectedCourse>[];
  for (final raw in _rowsOf(json, const [
    'tmpList',
    'courses',
    'items',
    'data',
  ])) {
    if (raw is! Map) continue;
    final fields = _stringMapOf(raw);
    final id = _first(fields, const [
      'do_jxb_id',
      'jxb_id',
      'jx0404id',
      'jx0501id',
      'kch',
    ]);
    final name = _first(fields, const ['kcmc', 'kc_mc']);
    if (id.isEmpty && name.isEmpty) continue;
    final state = parseZfEnrollmentState(fields);
    out.add(
      SelectedCourse(
        id: id,
        name: name,
        teacher: _teacherOf(fields),
        courseId: _first(fields, const ['kch_id', 'kcid', 'jx02id', 'kch']),
        sectionId: _first(fields, const ['jxb_id', 'jx0404id', 'jx0501id']),
        time: _scheduleText(_first(fields, const ['sksj', 'sksjmc', 'time'])),
        location: _scheduleText(
          _first(fields, const ['jxdd', 'skdd', 'location']),
          dedupe: true,
        ),
        credit: _first(fields, const ['xf', 'credit']),
        raw: fields,
        enrollmentState: state,
      ),
    );
  }
  return out;
}

/// 解析教务「筛除结果查询」的响应。该列表的行天然都是被筛课程；
/// 不使用可能为 0 的分页统计字段，只以 `items` 实际行为准。
/// 行里没有退课令牌，也不伪造教学班 id。
List<SelectedCourse> parseZfScreenedOutCourses(Object? json) {
  final out = <SelectedCourse>[];
  for (final raw in _rowsOf(json, const ['items'])) {
    if (raw is! Map) continue;
    final fields = _stringMapOf(raw);
    final name = (fields['kcmc'] ?? '').trim();
    final courseId = _first(fields, const ['kch', 'kch_id']);
    if (name.isEmpty && courseId.isEmpty) continue;
    out.add(
      SelectedCourse(
        id: '',
        name: name,
        teacher: _teacherOf(fields),
        courseId: courseId,
        sectionId: '',
        time: _scheduleText((fields['sksj'] ?? '').trim()),
        location: _scheduleText((fields['jxdd'] ?? '').trim(), dedupe: true),
        credit: _first(fields, const ['xf']),
        raw: fields,
        enrollmentState: CourseEnrollmentState.rejected,
      ),
    );
  }
  return out;
}

/// 把教务 HTML 片段转成单行纯文本（去标签、解码实体、压缩空白）。
String zfHtmlToText(String html) {
  final text = decodeZfEntities(html.replaceAll(RegExp(r'<[^>]+>'), ' '));
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _messageOf(Object? json, String fallback) {
  if (json is Map) {
    for (final key in const ['message', 'msg', 'msgContent', 'error']) {
      final v = '${json[key] ?? ''}'.trim();
      if (v.isNotEmpty && v != 'null') return v;
    }
  }
  final text = zfHtmlToText(fallback);
  return text.length > 180 ? text.substring(0, 180) : text;
}

CourseSelectStatus _classify(String message) {
  if (RegExp(
    r'请先登录|登录超时|会话失效|登录已失效|notLogin',
    caseSensitive: false,
  ).hasMatch(message)) {
    return CourseSelectStatus.sessionExpired;
  }
  if (message.contains('验证码') || message.toLowerCase().contains('verifycode')) {
    return CourseSelectStatus.needCaptcha;
  }
  if (message.contains('冲突')) return CourseSelectStatus.conflict;
  if (RegExp(r'学分上限|超过学分|超出学分|学分限制').hasMatch(message)) {
    return CourseSelectStatus.creditLimit;
  }
  if (RegExp(
    r'未开始|未开放|已结束|选课时间已过|退课时间已过|不在选课时间|当前不属于选课阶段|只可退课',
  ).hasMatch(message)) {
    return CourseSelectStatus.roundClosed;
  }
  if (RegExp(r'已选该|已经选|重复选课|已选此|已选中').hasMatch(message)) {
    return CourseSelectStatus.alreadySelected;
  }
  if (message.contains('非法操作')) return CourseSelectStatus.rejected;
  // 正方会在教学班带子教学班时要求先刷新页面选子班；这是明确业务拒绝，
  // 不能归到 unknown 再提示「提交结果不确定」误导用户去核对已选。
  if (RegExp(r'有子教学班|子教学班未选').hasMatch(message)) {
    return CourseSelectStatus.rejected;
  }
  if (RegExp(r'已满|无余量|名额不足|容量不足|人数已满').hasMatch(message)) {
    return CourseSelectStatus.noCapacity;
  }
  return CourseSelectStatus.unknown;
}

/// 正方前端认的成功标记；只认 flag / success / code 三种有证据的写法。
bool _hasSelectSuccess(Object? json) {
  if (json is! Map) return false;
  if (json.containsKey('success')) {
    final value = json['success'];
    if (value is bool) return value;
    return '${value ?? ''}'.trim().toLowerCase() == 'true';
  }
  final flag = '${json['flag'] ?? ''}'.trim();
  final code = '${json['code'] ?? ''}'.trim();
  return flag == '1' || (json.containsKey('code') && code == '0');
}

/// 解析选课提交响应（成功多为纯文本 `1`，失败可能是 JSON 或 HTML 错误页）。
///
/// 名额满时学校回 `"已报人数,jxb_id,剩余,"` 的 msg，按此识别。
CourseSelectResult parseZfSelectResponse(String body, int statusCode) {
  final trimmed = body.trim();
  if (statusCode == 401 || statusCode == 403) {
    return const CourseSelectResult(CourseSelectStatus.sessionExpired);
  }
  if (statusCode == 429) {
    return const CourseSelectResult(CourseSelectStatus.networkRetryable);
  }
  if (statusCode >= 500) {
    return CourseSelectResult(
      CourseSelectStatus.unknown,
      coreT('campus.courseSelect.httpStatus', [statusCode]),
    );
  }
  if (isZfLoginPage(trimmed)) {
    return const CourseSelectResult(CourseSelectStatus.sessionExpired);
  }
  final ok2xx = statusCode >= 200 && statusCode < 300;
  final bare = trimmed.replaceAll(RegExp(r'^"+|"+$'), '');
  if (ok2xx && bare == '1') {
    return CourseSelectResult(
      CourseSelectStatus.success,
      coreT('campus.courseSelect.success'),
    );
  }

  final json = _decodeJson(trimmed);
  if (ok2xx && json is Map) {
    final flag = '${json['flag'] ?? ''}'.trim();
    final capMsg = '${json['msg'] ?? ''}'.trim();
    if (flag == '3') {
      return CourseSelectResult(
        CourseSelectStatus.success,
        capMsg.isNotEmpty ? capMsg : coreT('campus.courseSelect.success'),
      );
    }
    if (flag == '6') {
      return CourseSelectResult(
        CourseSelectStatus.alreadySelected,
        capMsg.isNotEmpty
            ? capMsg
            : coreT('campus.courseSelect.alreadySelected'),
      );
    }
    if ((flag == '-1' || flag == '0') &&
        RegExp(r'^\d+,[0-9A-Za-z]+,\d*,?$').hasMatch(capMsg)) {
      return CourseSelectResult(CourseSelectStatus.noCapacity, capMsg);
    }
  }

  final msg = json is Map ? _messageOf(json, body) : _messageOf(null, body);
  final detail = _classify(msg);
  final conflictId = json is Map ? '${json['yxjx0404id'] ?? ''}'.trim() : '';
  if (detail == CourseSelectStatus.sessionExpired ||
      detail == CourseSelectStatus.needCaptcha) {
    return CourseSelectResult(detail, msg);
  }
  if (detail == CourseSelectStatus.conflict ||
      (conflictId.isNotEmpty && conflictId != 'null')) {
    return CourseSelectResult(CourseSelectStatus.conflict, msg);
  }
  if (detail != CourseSelectStatus.unknown) {
    return CourseSelectResult(detail, msg);
  }
  if (json is! Map && msg.isEmpty) {
    return CourseSelectResult(
      CourseSelectStatus.unknown,
      coreT('campus.courseSelect.unknown'),
    );
  }
  if (!ok2xx) {
    return CourseSelectResult(
      CourseSelectStatus.unknown,
      msg.isEmpty ? coreT('campus.courseSelect.httpStatus', [statusCode]) : msg,
    );
  }
  if (_hasSelectSuccess(json)) {
    return CourseSelectResult(
      CourseSelectStatus.success,
      coreT('campus.courseSelect.success'),
    );
  }
  return CourseSelectResult(
    CourseSelectStatus.unknown,
    msg.isEmpty ? coreT('campus.courseSelect.unknown') : msg,
  );
}

/// 解析退课提交响应：SIT 实测成功只返回纯文本 `1`。
///
/// 退课与选课的响应语义不同，不能把选课专用的 `flag=3/6` 成功标记套过来；
/// 非 2xx、登录页或无法确认的 2xx 都不能判成功。
CourseSelectResult parseZfDropResponse(String body, int statusCode) {
  final trimmed = body.trim();
  if (statusCode == 401 || statusCode == 403) {
    return const CourseSelectResult(CourseSelectStatus.sessionExpired);
  }
  if (statusCode == 429) {
    return const CourseSelectResult(CourseSelectStatus.networkRetryable);
  }
  if (statusCode >= 500) {
    return CourseSelectResult(
      CourseSelectStatus.unknown,
      coreT('campus.courseSelect.httpStatus', [statusCode]),
    );
  }
  if (isZfLoginPage(trimmed)) {
    return const CourseSelectResult(CourseSelectStatus.sessionExpired);
  }
  final ok2xx = statusCode >= 200 && statusCode < 300;
  final bare = trimmed.replaceAll(RegExp(r'^"+|"+$'), '');
  if (ok2xx && bare == '1') {
    return CourseSelectResult(
      CourseSelectStatus.success,
      coreT('campus.courseSelect.dropSuccess'),
    );
  }
  final json = _decodeJson(trimmed);
  final msg = json is Map ? _messageOf(json, body) : _messageOf(null, body);
  final detail = _classify(msg);
  if (detail == CourseSelectStatus.sessionExpired ||
      detail == CourseSelectStatus.needCaptcha) {
    return CourseSelectResult(detail, msg);
  }
  if (detail != CourseSelectStatus.unknown) {
    return CourseSelectResult(detail, msg);
  }
  if (!ok2xx) {
    return CourseSelectResult(
      CourseSelectStatus.unknown,
      msg.isEmpty ? coreT('campus.courseSelect.httpStatus', [statusCode]) : msg,
    );
  }
  final fallback = coreT('campus.courseSelect.dropUnknown');
  return CourseSelectResult(
    CourseSelectStatus.unknown,
    msg.isEmpty ? fallback : msg,
  );
}
