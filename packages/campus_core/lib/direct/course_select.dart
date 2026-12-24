/// 正方教务 9.0「学生选课」（zzxk）的页面参数解析与请求参数构造。
///
/// 协议移植自 zhengfang-apk（GPL-3.0，https://github.com/znjhahaha/zhengfang-apk）。
library;

import '../api_error.dart';
import '../core_text.dart';
import 'course_select_parser.dart';

export 'class_timetable.dart';
export 'course_select_parser.dart';

/// 选课模块的 gnmkdm（正方 9.0 默认值）。
const String zfCourseGnmkdm = 'N253512';

/// 以下路径都相对教务根 `/jwglxt`。
const String zfCourseIndexPath = '/xsxk/zzxkyzb_cxZzxkYzbIndex.html';
const String zfCourseDisplayPath = '/xsxk/zzxkyzb_cxZzxkYzbDisplay.html';
const String zfCourseListPath = '/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html';
const String zfSelectedCoursesPath =
    '/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html';
const String zfSelectCoursePath = '/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html';
const String zfDropCoursePath = '/xsxk/zzxkyzb_tuikBcZzxkYzb.html';
const String zfCourseSectionsPath = '/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html';
const String zfSubClassDialogPath = '/xsxk/zzxkyzb_xkZyZzxkYzbZjxb.html';
const String zfSubClassDisplayPath =
    '/xsxk/zzxkyzb_xkZyDisplayZzxkYzbZjxb.html';
const String zfSelectedSubClassesPath = '/xsxk/zzxkyzb_cxZkcZzxkYzb.html';

/// 正方教务 9.0「班级推荐课表」接口（按行政班，不是个人已选课表）。
const String zfClassRecommendedTimetablePath = '/kbdy/bjkbdy_cxBjKb.html';
const String zfClassRecommendedTimetableGnmkdm = 'N214505';

/// 正方选课课程列表一次取全时传给 [jspage] 的页码上界。
///
/// 实网 `kspage`/`jspage` 是页码区间而不是记录号：服务端每页条数不固定，
/// 中途会出现不足一页的返回但仍有余下课程。上界远大于目录页数时服务端只
/// 返回到最后一页为止；实测 20000 可一次返回当前完整目录（991 门）。
const int zfCourseListAllPages = 20000;

/// 取页面里 `<input type="hidden" name="x" value="y">` 的隐藏域。
Map<String, String> parseZfHiddenFields(String html) {
  final out = <String, String>{};
  final tagRe = RegExp(r'<input\b[^>]*>', caseSensitive: false);
  final typeRe = RegExp(
    r'''\btype\s*=\s*["']([^"']*)["']''',
    caseSensitive: false,
  );
  final nameRe = RegExp(
    r'''\bname\s*=\s*["']([^"']*)["']''',
    caseSensitive: false,
  );
  final valueRe = RegExp(
    r'''\bvalue\s*=\s*["']([^"']*)["']''',
    caseSensitive: false,
  );
  for (final m in tagRe.allMatches(html)) {
    final tag = m.group(0)!;
    final type = (typeRe.firstMatch(tag)?.group(1) ?? '').trim().toLowerCase();
    if (type.isNotEmpty && type != 'hidden') continue;
    final name = (nameRe.firstMatch(tag)?.group(1) ?? '').trim();
    if (name.isEmpty) continue;
    out[name] = decodeZfEntities(valueRe.firstMatch(tag)?.group(1) ?? '');
  }
  return out;
}

/// 取承载 `queryCourse(...)` 的 `<a>` 文本作为类别名；不在锚点里时返回空。
String _categoryLabelOf(String html, RegExpMatch call) {
  final open = html.lastIndexOf(
    RegExp(r'<a\b', caseSensitive: false),
    call.start,
  );
  if (open < 0) return '';
  final openTagEnd = html.indexOf('>', open);
  if (openTagEnd < 0 || call.start < open || call.end > openTagEnd) return '';
  final tag = html.substring(open, openTagEnd);
  if (!RegExp(r'\bonclick\s*=', caseSensitive: false).hasMatch(tag)) {
    return '';
  }
  final close = html.indexOf('</a>', call.end);
  if (close < 0) return '';
  return zfHtmlToText(html.substring(openTagEnd + 1, close));
}

/// 解析首页的选课类别（新版写在 `queryCourse(...)` 调用里，旧版退回首页隐藏域）。
List<ZfCourseCategory> parseZfCourseCategories(
  String html,
  Map<String, String> hidden,
) {
  final first = ZfSelectionControl.fromMap({
    'xkkz_id': hidden['firstXkkzId'] ?? '',
    'xkkz_xh': hidden['firstXkkzXh'] ?? '',
  });
  final firstControl = first.isEmpty
      ? ZfSelectionControl.fromMap(hidden)
      : first;
  final xhOnly = firstControl.id.isEmpty && firstControl.xh.isNotEmpty;

  final callRe = RegExp(
    r"""queryCourse\s*\(\s*(?:this\s*,\s*)?((?:['"][^'"]*['"]\s*,\s*){3,4}['"][^'"]*['"])\s*\)""",
  );
  final argRe = RegExp(r"""['"]([^'"]*)['"]""");
  final out = <ZfCourseCategory>[];
  final seen = <String>{};
  for (final call in callRe.allMatches(html)) {
    final args = argRe
        .allMatches(call.group(1) ?? '')
        .map((m) => m.group(1) ?? '')
        .toList();
    if (args.length < 4) continue;
    final category = args[0].trim();
    final id = args[1].trim();
    final control = xhOnly
        ? ZfSelectionControl(xh: id)
        : ZfSelectionControl(
            id: id,
            xh: args.length >= 5
                ? args[4].trim()
                : (id == firstControl.id ? firstControl.xh : ''),
          );
    final item = ZfCourseCategory(
      category: category,
      control: control,
      grade: args[2].trim(),
      major: args[3].trim(),
      name: _categoryLabelOf(html, call),
    );
    final key =
        '${item.category}|${item.control.id}|${item.control.xh}|'
        '${item.grade}|${item.major}|${item.name}';
    if (seen.add(key)) out.add(item);
  }
  if (out.isNotEmpty) return out;

  if (firstControl.isEmpty) return const [];
  String value(String primary, String fallback) {
    final v = (hidden[primary] ?? '').trim();
    return v.isNotEmpty ? v : (hidden[fallback] ?? '').trim();
  }

  return [
    ZfCourseCategory(
      category: value('firstKklxdm', 'kklxdm'),
      control: firstControl,
      grade: value('firstNjdmId', 'njdm_id'),
      major: value('firstZyhId', 'zyh_id'),
      name: value('firstKklxmc', 'kklxmc'),
    ),
  ];
}

/// 选课轮次的展示页参数（获取该类别最新的 xkkz 控制值）。
Map<String, String> buildZfDisplayParams(
  Map<String, String> index,
  ZfCourseCategory category,
) {
  final merged = category.merge(index);
  merged['xszxzt'] = '1';
  merged['kspage'] = '0';
  merged['jspage'] = '0';
  final out = <String, String>{};
  for (final key in const [
    'kklxdm',
    'xszxzt',
    'njdm_id',
    'zyh_id',
    'kspage',
    'jspage',
  ]) {
    final v = merged[key];
    if (v != null) out[key] = v;
  }
  _addControl(out, merged, both: false);
  return out;
}

/// 从选课首页与类别展示页加载轮次；直连与服务器模式共用这一套流程。
///
/// [loadDisplay] 只负责发请求并返回展示页隐藏域，登录态/HTTP 错误由调用方按各自
/// 传输方式处理；类别、控制值合并与名称推导不再在两端各写一份。
Future<List<CourseScope>> loadZfCourseScopes({
  required String indexHtml,
  required Future<Map<String, String>> Function(
    ZfCourseCategory category,
    Map<String, String> displayParams,
  )
  loadDisplay,
}) async {
  final hidden = parseZfHiddenFields(indexHtml);
  final categories = parseZfCourseCategories(indexHtml, hidden);
  if (categories.isEmpty && (hidden['xkxnm'] ?? '').trim().isEmpty) {
    throw ApiError(coreT('campus.jwxt.noCourseEntry'));
  }
  if (categories.isEmpty) {
    return [
      CourseScope(
        id: 'zf-default',
        name: coreT('campus.jwxt.courseSelectName'),
        params: hidden,
      ),
    ];
  }
  final scopes = <CourseScope>[];
  for (var i = 0; i < categories.length; i++) {
    final cat = categories[i];
    final displayHidden = await loadDisplay(
      cat,
      buildZfDisplayParams(hidden, cat),
    );
    final params = cat.merge(hidden, displayHidden);
    final name = cat.name.isNotEmpty
        ? cat.name
        : ((params['kklxmc'] ?? '').trim().isNotEmpty
              ? params['kklxmc']!.trim()
              : cat.category);
    scopes.add(
      CourseScope(
        id: 'zf-$i-${cat.category}',
        name: name.isEmpty ? coreT('campus.jwxt.courseSelectName') : name,
        params: params,
      ),
    );
  }
  return scopes;
}

const List<String> _commonFields = [
  'rwlx',
  'xklc',
  'xkly',
  'bklx_id',
  'sfkkjyxdxnxq',
  'kzkcgs',
  'xqh_id',
  'jg_id',
  'njdm_id',
  'zyh_id',
  'zyfx_id',
  'bh_id',
  'xbm',
  'xslbdm',
  'mzm',
  'xz',
  'ccdm',
  'xsbj',
  'gnjkxdnj',
  'sfkknj',
  'sfkkzy',
  'kzybkxy',
  'sfznkx',
  'zdkxms',
  'sfkxq',
  'sfkcfx',
  'kkbk',
  'kkbkdj',
  'bklbkcj',
  'xkxnm',
  'xkxqm',
  'kklxdm',
  'bbhzxjxb',
  'zxgbxkkg',
  'rlkz',
  'adzxk',
  'kxqxsbj',
];

const List<String> _courseFields = [
  ..._commonFields,
  'njdm_id_1',
  'zyh_id_1',
  'bjgkczxbbjwcx',
  'bhbcyxkjxb',
  'sfkgbcx',
  'sfrxtgkcxd',
  'tykczgxdcs',
  'xkzgbj',
  'jxbzb',
  'zh',
  'kspage',
  'jspage',
];

const List<String> _sectionFields = [
  ..._commonFields,
  'kch_id',
  'bhbcyxkjxb',
  'jxbzcxskg',
  'xkxskcgskg',
  'cxbj',
  'fxbj',
  'cxcykclxxskg',
  'rlzlkz',
  'txbsfrl',
  'cdrlkz',
  'dzm',
];

const List<String> _selectionFields = [
  'jxb_ids',
  'kch_id',
  'kcmc',
  'rwlx',
  'rlkz',
  'cdrlkz',
  'rlzlkz',
  'sxbj',
  'xxkbj',
  'qz',
  'cxbj',
  'njdm_id',
  'zyh_id',
  'kklxdm',
  'xklc',
  'xkxnm',
  'xkxqm',
  'jcxx_id',
];

const List<String> _selectedFields = [
  'xkxnm',
  'xkxqm',
  'xqh_id',
  'jg_id',
  'njdm_id',
  'zyh_id',
  'zyfx_id',
  'bh_id',
  'xz',
  'ccdm',
  'xkly',
];

/// 教务「筛除结果查询」专门页面（选课菜单 N253513），不是已选列表的差集。
const String zfScreenedOutPath = '/xsxk/tjxkyzb_cxSxResultTjxkYzb.html';
const String zfScreenedOutGnmkdm = 'N253513';
const int zfScreenedOutRows = 1500;

/// 筛除结果查询表单。page/rows 与原页面 jqGrid 的 1500 行默认值一致；
/// 服务端返回的 totalCount 可能为 0，解析时只认 items 行。
Map<String, String> buildZfScreenedOutParams({int? nowMs}) => {
  '_search': 'false',
  'nd': '${nowMs ?? DateTime.now().millisecondsSinceEpoch}',
  'page': '1',
  'rows': '$zfScreenedOutRows',
  'sidx': '',
  'sord': 'asc',
};

Map<String, String> _pick(Map<String, String> source, List<String> keys) {
  final out = <String, String>{};
  for (final key in keys) {
    final v = source[key];
    if (v != null) out[key] = v;
  }
  return out;
}

void _addControl(
  Map<String, String> out,
  Map<String, String> source, {
  required bool both,
}) {
  final control = ZfSelectionControl.fromMap(source);
  if (control.id.isNotEmpty) out['xkkz_id'] = control.id;
  if (control.xh.isNotEmpty && (both || control.id.isEmpty)) {
    out['xkkz_xh'] = control.xh;
  }
}

void _addJgId(Map<String, String> out, Map<String, String> source) {
  final jg1 = (source['jg_id_1'] ?? '').trim();
  if (jg1.isNotEmpty) out['jg_id'] = jg1;
}

/// 课程列表请求参数（对应正方 zzxkYzb.js 的 requestMap）。
///
/// `start`/`pageSize` 保留为调用方的**客户端逻辑分页**参数，不再编码进
/// `kspage`/`jspage`：上游按页码区间返回且每页条数不固定，用记录号偏移会漏课。
/// 传输层始终一次请求完整目录，由调用方对返回列表做逻辑切片。
Map<String, String> buildZfCourseListParams(
  Map<String, String> source, {
  String keyword = '',
  int start = 0,
  int pageSize = 50,
}) {
  final out = _pick(source, _courseFields);
  _addControl(out, source, both: true);
  _addJgId(out, source);
  for (final e in source.entries) {
    if (e.key.startsWith('filter_list[')) out[e.key] = e.value;
  }
  if (keyword.isNotEmpty) out['filter_list[0]'] = keyword;
  if (source['jxbzbkg'] == '1') {
    out['jxbzb'] = source['jxbzb'] ?? '';
  } else {
    out.remove('jxbzb');
  }
  if (source['jxbzhkg'] == '1') {
    out['zh'] = source['zh'] ?? '';
  } else {
    out.remove('zh');
  }
  out['kspage'] = '1';
  out['jspage'] = '$zfCourseListAllPages';
  return out;
}

/// 教学班列表请求参数。
Map<String, String> buildZfSectionParams(CourseOffer course) {
  final out = _pick(course.raw, _sectionFields);
  _addControl(out, course.raw, both: true);
  _addJgId(out, course.raw);
  out['dzm'] = course.raw['dzm'] ?? '';
  out['kch_id'] = course.id;
  return out;
}

/// 选课提交参数。
Map<String, String> buildZfSelectParams(
  CourseOffer course,
  CourseSection section, {
  List<String> subClassTokens = const [],
}) {
  final merged = <String, String>{...course.raw, ...section.raw};
  final out = _pick(merged, _selectionFields);
  // 展开教学班可能随本次响应下发新的控制值；提交要用最近一次读到的值。
  // 响应没给控制值时，才回退到课程/轮次上的旧值。
  final control = section.control.isEmpty
      ? ZfSelectionControl.fromMap(course.raw)
      : section.control;
  if (control.id.isNotEmpty) {
    out['xkkz_id'] = control.id;
  } else if (control.xh.isNotEmpty) {
    out['xkkz_xh'] = control.xh;
  }

  String normalized(String key, String fallback) {
    final value = (merged[key] ?? '').trim();
    return value.isEmpty ? fallback : value;
  }

  final tokens = [
    for (final token in subClassTokens)
      if (token.trim().isNotEmpty) token.trim(),
  ];
  if (section.hasSubClasses && tokens.isEmpty) {
    throw ApiError(coreT('campus.courseSelect.subClassRequired'));
  }
  if (subClassTokens.isNotEmpty && tokens.length != subClassTokens.length) {
    throw ApiError(coreT('campus.courseSelect.subClassTokenMissing'));
  }
  // 页面 DOM 中 select_do_jxb_00（父班 do_jxb_id）排在所有子班隐藏域之前，
  // 最终 jxb_ids 是「父令牌 + 各子班令牌」。
  final allTokens = <String>[
    if (tokens.isNotEmpty) section.selectionId,
    ...tokens,
  ];
  out['jxb_ids'] = allTokens.isEmpty
      ? section.selectionId
      : allTokens.join(',');
  out['kch_id'] = course.id;
  // 页面脚本会固定提交这些控制值：rwlx 默认 1，rlkz/cdrlkz/rlzlkz、
  // xxkbj/cxbj 默认 0；qz 在非权重选课下页面显式传 "0"（此前漏传导致
  // 教务返回「非法操作」）。真实成功请求见 test 里的 2026-12-18 实测样本。
  out['rwlx'] = normalized('rwlx', '1');
  out['rlkz'] = normalized('rlkz', '0');
  out['cdrlkz'] = normalized('cdrlkz', '0');
  out['rlzlkz'] = normalized('rlzlkz', '0');
  out['sxbj'] =
      (out['rlkz'] == '1' || out['cdrlkz'] == '1' || out['rlzlkz'] == '1')
      ? '1'
      : '0';
  out['xxkbj'] = normalized('xxkbj', '0');
  out['qz'] = normalized('qz', '0');
  out['cxbj'] = normalized('cxbj', '0');
  out['jcxx_id'] = '';
  final name = course.name.isNotEmpty
      ? course.name
      : (course.raw['kcmc'] ?? '');
  if (name.isNotEmpty) {
    // 页面取左侧课程标题单元格的完整文本作为 kcmc：
    // 「(课程号)课程名 - 学分数 学分」。
    final credit = course.credit.trim();
    final code = (course.raw['kch'] ?? '').trim();
    final displayCode = code.isNotEmpty ? code : course.id;
    out['kcmc'] = credit.isEmpty || displayCode.isEmpty
        ? name
        : '($displayCode)$name - $credit 学分';
  }
  final category = (course.raw['kklxdm'] ?? '').trim();
  if (category.isNotEmpty) out['kklxdm'] = category;
  return out;
}

/// 拉取父子教学班选择弹窗的参数（对应页面 openDjxbWin 的 data）。
Map<String, String> buildZfSubClassParams(
  CourseOffer course,
  CourseSection section,
) {
  final merged = <String, String>{...course.raw, ...section.raw};
  String pick(String key, String fallback) {
    final v = (merged[key] ?? '').trim();
    return v.isEmpty ? fallback : v;
  }

  final rawKinds = (section.raw['jxbzls'] ?? '').trim();
  final syqz = pick('syqz', pick('qzz', '0'));
  return {
    'jxb_id': section.id,
    'do_jxb_id': section.selectionId,
    'jxbzls': rawKinds.isEmpty ? pick('jxbzls', '2') : rawKinds,
    'rwlx': pick('rwlx', '1'),
    'zcongbj': pick('zcongbj', '0'),
    'syqz': syqz,
    'rlkz': pick('rlkz', '0'),
    'fxbj': pick('fxbj', '0'),
    'cxbj': pick('cxbj', '0'),
    'rlzlkz': pick('rlzlkz', '0'),
    'cdrlkz': pick('cdrlkz', '0'),
  };
}

/// 拉取父子教学班可选子班列表的参数（`zzxkyzb_xkZyDisplayZzxkYzbZjxb.html`）。
///
/// 真实页面中 `jxb_id` 传父教学班的 `do_jxb_id`；其余控制字段来自选课首页 /
/// 展示页隐藏域，缺失时按 SIT 页面实测值兜底（非权重模式 `syqz` 取 `qzz`）。
Map<String, String> buildZfSubClassDisplayParams(
  CourseOffer course,
  CourseSection section,
) {
  final merged = <String, String>{...course.raw, ...section.raw};
  String pick(String key, String fallback) {
    final v = (merged[key] ?? '').trim();
    return v.isEmpty ? fallback : v;
  }

  final rawKinds = (section.raw['jxbzls'] ?? '').trim();
  final syqz = pick('syqz', pick('qzz', '0'));
  return {
    'xkxnm': pick('xkxnm', ''),
    'xkxqm': pick('xkxqm', ''),
    'xkly': pick('xkly', '0'),
    'jxb_id': section.selectionId,
    'jxbzls': rawKinds.isEmpty ? pick('jxbzls', '2') : rawKinds,
    'cdrlkz': pick('cdrlkz', '0'),
    'rlkz': pick('rlkz', '0'),
    'rlzlkz': pick('rlzlkz', '0'),
    'rwlx': pick('rwlx', '1'),
    'syqz': syqz,
    'zyfx_id': pick('zyfx_id', ''),
    'bh_id': pick('bh_id', ''),
    'zyh_id': pick('zyh_id', ''),
    'txbsfrl': pick('txbsfrl', '0'),
    'njdm_id': pick('njdm_id', ''),
    'sfkknj': pick('sfkknj', '1'),
    'gnjkxdnj': pick('gnjkxdnj', '0'),
    'sfkkzy': pick('sfkkzy', '0'),
    'zh': pick('zh', ''),
    'sfznkx': pick('sfznkx', '0'),
    'kklxdm': pick('kklxdm', ''),
    'xh_id': pick('xh_id', ''),
    'bklx_id': pick('bklx_id', '0'),
    'xklc': pick('xklc', '1'),
    'kkbk': pick('kkbk', '0'),
    'kkbkdj': pick('kkbkdj', '0'),
    'bklbkcj': pick('bklbkcj', '0'),
    'bhbcyxkjxb': pick('bhbcyxkjxb', '0'),
    'fxbj': pick('fxbj', '0'),
    'cxbj': pick('cxbj', '0'),
    'kzybkxy': pick('kzybkxy', '0'),
    'zcongbj': pick('zcongbj', '0'),
  };
}

/// 查询已选父子教学班的子教学班行（按父 jxb_id 列表批量查）。
Map<String, String> buildZfSelectedSubClassParams(
  CourseScope scope,
  List<SelectedCourse> selected,
) {
  final ids = <String>[];
  for (final c in selected) {
    final id = c.sectionJxbId.trim();
    if (id.isNotEmpty && !ids.contains(id)) ids.add(id);
  }
  if (ids.isEmpty) return const {};
  final p = scope.params;
  String pick(String key) => (p[key] ?? '').trim();
  final control = ZfSelectionControl.fromMap(p);
  return {
    'jxb_ids': ids.join(','),
    if (control.id.isNotEmpty) 'xkkz_id': control.id,
    if (pick('bklx_id').isNotEmpty) 'bklx_id': pick('bklx_id'),
    if (pick('kklxdm').isNotEmpty) 'kklxdm': pick('kklxdm'),
    if (pick('xklc').isNotEmpty) 'xklc': pick('xklc'),
    if (pick('rlkz').isNotEmpty) 'rlkz': pick('rlkz'),
    if (pick('zyh_id').isNotEmpty) 'zyh_id': pick('zyh_id'),
    if (pick('njdm_id').isNotEmpty) 'njdm_id': pick('njdm_id'),
  };
}

/// 已选课程列表请求参数。
Map<String, String> buildZfSelectedParams(Map<String, String> scopeParams) {
  final out = _pick(scopeParams, _selectedFields);
  _addJgId(out, scopeParams);
  return out;
}

/// 退课提交参数：只发送已核实的五个字段。
///
/// `jxb_ids` 必须取刚拉取的已选行里的 `do_jxb_id`（[SelectedCourse.id]），
/// 不能使用旧缓存或教学班展开时拿到的 `selectionId`。
Map<String, String> buildZfDropParams(
  CourseScope scope,
  SelectedCourse course, {
  List<String> childTokens = const [],
}) {
  String pick(String key) {
    final fromRow = (course.raw[key] ?? '').trim();
    if (fromRow.isNotEmpty) return fromRow;
    return (scope.params[key] ?? '').trim();
  }

  final courseId = course.courseId.trim().isNotEmpty
      ? course.courseId.trim()
      : (course.raw['kch_id'] ?? '').trim();
  final rawToken = (course.raw['do_jxb_id'] ?? '').trim();
  final token = rawToken.isNotEmpty ? rawToken : course.id.trim();
  if (courseId.isEmpty) {
    throw ApiError(coreT('campus.courseSelect.dropMissingCourseId'));
  }
  if (token.isEmpty) {
    throw ApiError(coreT('campus.courseSelect.dropMissingToken'));
  }
  final tokens = <String>[
    token,
    for (final child in childTokens)
      if (child.trim().isNotEmpty) child.trim(),
  ];
  if (course.hasSubClasses && tokens.length < 2) {
    throw ApiError(coreT('campus.courseSelect.subClassDropRequired'));
  }
  return {
    'kch_id': courseId,
    'jxb_ids': tokens.join(','),
    'xkxnm': pick('xkxnm'),
    'xkxqm': pick('xkxqm'),
    // SIT 页面脚本与已选行通常不带 txbsfrl，页面退课固定传 0；缺失时不能发空串。
    'txbsfrl': pick('txbsfrl').isEmpty ? '0' : pick('txbsfrl'),
  };
}

/// 从选课轮次携带的学生/班级控制参数构造班级推荐课表请求（实网端点参数）。
///
/// `xnm`/`xqm` 可显式指定；否则用轮次的 `xkxnm`/`xkxqm`。缺少班级或年级/专业
/// 标识时返回空表，由调用方给出「当前账号缺少班级信息」提示。
Map<String, String> buildZfClassRecommendedTimetableParams(
  CourseScope scope, {
  String xnm = '',
  String xqm = '',
}) {
  String pick(String key) => (scope.params[key] ?? '').trim();
  final year = xnm.trim().isNotEmpty ? xnm.trim() : pick('xkxnm');
  final term = xqm.trim().isNotEmpty ? xqm.trim() : pick('xkxqm');
  final grade = pick('njdm_id');
  final major = pick('zyh_id');
  final classId = pick('bh_id');
  if (year.isEmpty ||
      term.isEmpty ||
      grade.isEmpty ||
      major.isEmpty ||
      classId.isEmpty) {
    return const {};
  }
  return {
    'xnm': year,
    'xqm': term,
    'njdm_id': grade,
    'zyh_id': major,
    'bh_id': classId,
    'tjkbzdm': '1',
    'tjkbzxsdm': '0',
  };
}
