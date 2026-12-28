/// 正方教务 9.0 课程的纯 Dart 协议适配：只解析官方响应与构造官方请求字段。
/// 与 App 的 course_select*.dart 同口径；令牌字段永不直接进入工具结果。
library;

import 'dart:convert';

import 'models.dart';

int? intOf(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return null;
  return int.tryParse(s) ?? double.tryParse(s)?.toInt();
}

bool isLoginPage(String html) =>
    html.contains('login_slogin') ||
    html.contains('login_getPublicKey') ||
    RegExp(r'<h5[^>]*>\s*用户登录\s*</h5>').hasMatch(html);

String decodeEntities(String s) => s
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'");

String htmlToText(String html) => decodeEntities(
  html.replaceAll(RegExp(r'<[^>]+>'), ' '),
).replaceAll(RegExp(r'\s+'), ' ').trim();

Map<String, String> parseHiddenFields(String html) {
  final out = <String, String>{};
  for (final tag in RegExp(
    r'<input\b[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final t = tag.group(0)!;
    String attr(String name) =>
        RegExp(
          r'''\b$name\s*=\s*["']([^"']*)["']''',
          caseSensitive: false,
        ).firstMatch(t)?.group(1) ??
        '';
    final type = attr('type').trim().toLowerCase();
    if (type.isNotEmpty && type != 'hidden') continue;
    final name = attr('name').trim();
    if (name.isNotEmpty) out[name] = decodeEntities(attr('value'));
  }
  return out;
}

String _categoryLabel(String html, RegExpMatch call) {
  final open = html.lastIndexOf(
    RegExp(r'<a\b', caseSensitive: false),
    call.start,
  );
  if (open < 0) return '';
  final closeTag = html.indexOf('>', open);
  if (closeTag < 0 || call.start < open || call.end > closeTag) return '';
  final tag = html.substring(open, closeTag);
  if (!RegExp(r'\bonclick\s*=', caseSensitive: false).hasMatch(tag)) return '';
  final close = html.indexOf('</a>', call.end);
  if (close < 0) return '';
  return htmlToText(html.substring(closeTag + 1, close));
}

List<CourseCategory> parseCategories(String html, Map<String, String> hidden) {
  final first = _controlOf({
    'xkkz_id': hidden['firstXkkzId'] ?? '',
    'xkkz_xh': hidden['firstXkkzXh'] ?? '',
  });
  final firstControl = first.isEmpty ? _controlOf(hidden) : first;
  final xhOnly = firstControl.id.isEmpty && firstControl.xh.isNotEmpty;
  final callRe = RegExp(
    r"""queryCourse\s*\(\s*(?:this\s*,\s*)?((?:['"][^'"]*['"]\s*,\s*){3,4}['"][^'"]*['"])\s*\)""",
  );
  final argsRe = RegExp(r"""['"]([^'"]*)['"]""");
  final out = <CourseCategory>[];
  final seen = <String>{};
  for (final call in callRe.allMatches(html)) {
    final args = argsRe
        .allMatches(call.group(1) ?? '')
        .map((m) => m.group(1) ?? '')
        .toList();
    if (args.length < 4) continue;
    final id = args[1].trim();
    final control = xhOnly
        ? SelectionControl(xh: id)
        : SelectionControl(
            id: id,
            xh: args.length >= 5
                ? args[4].trim()
                : (id == firstControl.id ? firstControl.xh : ''),
          );
    final item = CourseCategory(
      category: args[0].trim(),
      control: control,
      grade: args[2].trim(),
      major: args[3].trim(),
      name: _categoryLabel(html, call),
    );
    final key =
        '${item.category}|${control.id}|${control.xh}|${item.grade}|${item.major}|${item.name}';
    if (seen.add(key)) out.add(item);
  }
  if (out.isNotEmpty) return out;
  if (firstControl.isEmpty) return const [];
  String value(String primary, String fallback) =>
      (hidden[primary] ?? '').trim().isNotEmpty
      ? hidden[primary]!.trim()
      : (hidden[fallback] ?? '').trim();
  return [
    CourseCategory(
      category: value('firstKklxdm', 'kklxdm'),
      control: firstControl,
      grade: value('firstNjdmId', 'njdm_id'),
      major: value('firstZyhId', 'zyh_id'),
      name: value('firstKklxmc', 'kklxmc'),
    ),
  ];
}

SelectionControl _controlOf(Map<String, String> m) => SelectionControl(
  id: (m['xkkz_id'] ?? '').trim(),
  xh: (m['xkkz_xh'] ?? '').trim(),
);

Map<String, String> buildDisplayParams(
  Map<String, String> index,
  CourseCategory cat,
) {
  final merged = cat.merge(index)
    ..['xszxzt'] = '1'
    ..['kspage'] = '0'
    ..['jspage'] = '0';
  final out = <String, String>{};
  for (final k in const [
    'kklxdm',
    'xszxzt',
    'njdm_id',
    'zyh_id',
    'kspage',
    'jspage',
  ]) {
    final v = merged[k];
    if (v != null) out[k] = v;
  }
  final c = _controlOf(merged);
  if (c.id.isNotEmpty) out['xkkz_id'] = c.id;
  if (c.xh.isNotEmpty && c.id.isEmpty) out['xkkz_xh'] = c.xh;
  return out;
}

const _commonFields = [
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
const _courseFields = [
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
const _sectionFields = [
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
const _selectFields = [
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
const _selectedFields = [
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

Map<String, String> _pick(Map<String, String> source, List<String> keys) {
  final out = <String, String>{};
  for (final k in keys) {
    final v = source[k];
    if (v != null) out[k] = v;
  }
  return out;
}

void _addControl(
  Map<String, String> out,
  Map<String, String> source, {
  required bool both,
}) {
  final c = _controlOf(source);
  if (c.id.isNotEmpty) out['xkkz_id'] = c.id;
  if (c.xh.isNotEmpty && (both || c.id.isEmpty)) out['xkkz_xh'] = c.xh;
}

void _addJgId(Map<String, String> out, Map<String, String> source) {
  final jg1 = (source['jg_id_1'] ?? '').trim();
  if (jg1.isNotEmpty) out['jg_id'] = jg1;
}

Map<String, String> buildOfferParams(
  Map<String, String> source, {
  String keyword = '',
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
  out['jspage'] = '20000';
  return out;
}

Map<String, String> buildSectionParams(CourseOffer offer) {
  final out = _pick(offer.raw, _sectionFields);
  _addControl(out, offer.raw, both: true);
  _addJgId(out, offer.raw);
  out['dzm'] = offer.raw['dzm'] ?? '';
  out['kch_id'] = offer.id;
  return out;
}

Map<String, String> buildSelectParams(
  CourseOffer offer,
  CourseSection section, {
  List<String> subTokens = const [],
}) {
  final merged = <String, String>{...offer.raw, ...section.raw};
  final out = _pick(merged, _selectFields);
  final control = section.control.isEmpty
      ? _controlOf(offer.raw)
      : section.control;
  if (control.id.isNotEmpty) {
    out['xkkz_id'] = control.id;
  } else if (control.xh.isNotEmpty) {
    out['xkkz_xh'] = control.xh;
  }
  String normalized(String key, String fallback) {
    final v = (merged[key] ?? '').trim();
    return v.isEmpty ? fallback : v;
  }

  final tokens = [
    for (final t in subTokens)
      if (t.trim().isNotEmpty) t.trim(),
  ];
  if (section.hasSubClasses && tokens.isEmpty) {
    throw const CampusException('protocol_error', '目标教学班含子教学班，但最新子班令牌为空。');
  }
  if (subTokens.isNotEmpty && tokens.length != subTokens.length) {
    throw const CampusException('protocol_error', '子教学班令牌不完整。');
  }
  out['jxb_ids'] = ([
    if (tokens.isNotEmpty) section.selectionToken,
    ...tokens,
  ]).join(',');
  out['kch_id'] = offer.id;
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
  final name = offer.name.isNotEmpty ? offer.name : (offer.raw['kcmc'] ?? '');
  if (name.isNotEmpty) {
    final credit = offer.credit.trim();
    final code = (offer.raw['kch'] ?? '').trim();
    final displayCode = code.isNotEmpty ? code : offer.id;
    out['kcmc'] = credit.isEmpty || displayCode.isEmpty
        ? name
        : '($displayCode)$name - $credit 学分';
  }
  final category = (offer.raw['kklxdm'] ?? '').trim();
  if (category.isNotEmpty) out['kklxdm'] = category;
  return out;
}

Map<String, String> buildSubClassParams(
  CourseOffer offer,
  CourseSection section,
) {
  final merged = {...offer.raw, ...section.raw};
  String pick(String k, String fallback) =>
      (merged[k] ?? '').trim().isNotEmpty ? merged[k]!.trim() : fallback;
  final rawKinds = (section.raw['jxbzls'] ?? '').trim();
  return {
    'jxb_id': section.id,
    'do_jxb_id': section.selectionToken,
    'jxbzls': rawKinds.isEmpty ? pick('jxbzls', '2') : rawKinds,
    'rwlx': pick('rwlx', '1'),
    'zcongbj': pick('zcongbj', '0'),
    'syqz': pick('syqz', pick('qzz', '0')),
    'rlkz': pick('rlkz', '0'),
    'fxbj': pick('fxbj', '0'),
    'cxbj': pick('cxbj', '0'),
    'rlzlkz': pick('rlzlkz', '0'),
    'cdrlkz': pick('cdrlkz', '0'),
  };
}

Map<String, String> buildSubClassDisplayParams(
  CourseOffer offer,
  CourseSection section,
) {
  final merged = {...offer.raw, ...section.raw};
  String pick(String k, String fallback) =>
      (merged[k] ?? '').trim().isNotEmpty ? merged[k]!.trim() : fallback;
  final rawKinds = (section.raw['jxbzls'] ?? '').trim();
  return {
    'xkxnm': pick('xkxnm', ''),
    'xkxqm': pick('xkxqm', ''),
    'xkly': pick('xkly', '0'),
    'jxb_id': section.selectionToken,
    'jxbzls': rawKinds.isEmpty ? pick('jxbzls', '2') : rawKinds,
    'cdrlkz': pick('cdrlkz', '0'),
    'rlkz': pick('rlkz', '0'),
    'rlzlkz': pick('rlzlkz', '0'),
    'rwlx': pick('rwlx', '1'),
    'syqz': pick('syqz', pick('qzz', '0')),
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

Map<String, String> buildSelectedSubParams(
  CourseScope scope,
  List<SelectedCourse> selected,
) {
  final ids = <String>[];
  for (final c in selected) {
    final id = c.stableSectionId;
    if (id.isNotEmpty && !ids.contains(id)) ids.add(id);
  }
  if (ids.isEmpty) return const {};
  final p = scope.params;
  String pick(String k) => (p[k] ?? '').trim();
  final c = _controlOf(p);
  return {
    'jxb_ids': ids.join(','),
    if (c.id.isNotEmpty) 'xkkz_id': c.id,
    if (pick('bklx_id').isNotEmpty) 'bklx_id': pick('bklx_id'),
    if (pick('kklxdm').isNotEmpty) 'kklxdm': pick('kklxdm'),
    if (pick('xklc').isNotEmpty) 'xklc': pick('xklc'),
    if (pick('rlkz').isNotEmpty) 'rlkz': pick('rlkz'),
    if (pick('zyh_id').isNotEmpty) 'zyh_id': pick('zyh_id'),
    if (pick('njdm_id').isNotEmpty) 'njdm_id': pick('njdm_id'),
  };
}

Map<String, String> buildSelectedParams(Map<String, String> scopeParams) {
  final out = _pick(scopeParams, _selectedFields);
  _addJgId(out, scopeParams);
  return out;
}

Map<String, String> buildDropParams(
  CourseScope scope,
  SelectedCourse course, {
  List<String> childTokens = const [],
}) {
  String pick(String k) {
    final fromRow = (course.raw[k] ?? '').trim();
    return fromRow.isNotEmpty ? fromRow : (scope.params[k] ?? '').trim();
  }

  final courseId = course.courseId.trim().isNotEmpty
      ? course.courseId.trim()
      : (course.raw['kch_id'] ?? '').trim();
  final token = course.token.trim();
  if (courseId.isEmpty || token.isEmpty) {
    throw const CampusException('protocol_error', '官方已选行缺少必要的课程身份或当前退课令牌。');
  }
  final tokens = [
    token,
    for (final c in childTokens)
      if (c.trim().isNotEmpty) c.trim(),
  ];
  if (course.hasSubClasses && tokens.length < 2) {
    throw const CampusException('protocol_error', '父子教学班退课令牌不完整。');
  }
  return {
    'kch_id': courseId,
    'jxb_ids': tokens.join(','),
    'xkxnm': pick('xkxnm'),
    'xkxqm': pick('xkxqm'),
    'txbsfrl': pick('txbsfrl').isEmpty ? '0' : pick('txbsfrl'),
  };
}

Map<String, String> stringMapOf(Object? raw) {
  final out = <String, String>{};
  if (raw is! Map) return out;
  raw.forEach((k, v) {
    if (v == null) return;
    final s = '$v'.trim();
    if (s.isNotEmpty && s != 'null') out['$k'] = s;
  });
  return out;
}

Object? _decode(Object? json) {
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
  final decoded = _decode(json);
  if (decoded is List) return decoded;
  if (decoded is Map) {
    final containers = <Map>[
      decoded,
      if (decoded['data'] is Map) decoded['data'] as Map,
      if (decoded['result'] is Map) decoded['result'] as Map,
    ];
    for (final c in containers) {
      for (final key in [...preferred, 'data', 'aaData', 'rows', 'list']) {
        final v = c[key];
        if (v is List) return v;
      }
    }
  }
  return const [];
}

String _first(Map<String, String> raw, List<String> keys) {
  for (final k in keys) {
    final v = (raw[k] ?? '').trim();
    if (v.isNotEmpty) return v;
  }
  return '';
}

String _teacherNames(String raw) {
  final names = <String>[];
  for (final entry in htmlToText(raw).split(RegExp(r'[,，;；]+'))) {
    final t = entry.trim();
    if (t.isEmpty) continue;
    final parts = t.split('/').map((p) => p.trim()).toList();
    final name = parts.length >= 3
        ? parts[1]
        : (parts.length == 2 && RegExp(r'^\d+$').hasMatch(parts.first)
              ? parts[1]
              : t);
    if (name.isNotEmpty && !names.contains(name)) names.add(name);
  }
  return names.join('、');
}

String _teacherOf(Map<String, String> f) {
  final direct = _first(f, const ['jsxm', 'skls', 'xm']);
  return _teacherNames(direct.isNotEmpty ? direct : (f['jsxx'] ?? ''));
}

String _scheduleText(String raw, {bool dedupe = false}) {
  final parts = raw
      .split(RegExp(r'<br\s*/?>', caseSensitive: false))
      .map(htmlToText)
      .where((p) => p.isNotEmpty)
      .toList();
  if (!dedupe) return parts.join('；');
  final unique = <String>[];
  for (final p in parts) {
    if (!unique.contains(p)) unique.add(p);
  }
  return unique.join('；');
}

bool isGuid(String v) => RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(v.trim());
bool electronNumber(String v) => RegExp(r'^\d{2,12}$').hasMatch(v.trim());

String readableCode(Iterable<String> candidates) {
  for (final raw in candidates) {
    final v = raw.trim();
    if (v.isEmpty || isGuid(v) || v == 'null') continue;
    return v;
  }
  return '';
}

String readableClassName(Map<String, String> raw) {
  final v = (raw['jxbmc'] ?? '').trim();
  if (v.isEmpty || isGuid(v) || RegExp(r'^\d{2,12}$').hasMatch(v)) return '';
  return v;
}

String readableClassNumber(Map<String, String> raw) {
  final name = (raw['jxbmc'] ?? '').trim();
  if (RegExp(r'^\d{2,12}$').hasMatch(name)) return name;
  final id = (raw['jxb_id'] ?? '').trim();
  return RegExp(r'^\d{2,12}$').hasMatch(id) ? id : '';
}

List<CourseOffer> parseOffers(
  Object? json, {
  required CourseScope scope,
  String keyword = '',
}) {
  final out = <CourseOffer>[];
  for (final raw in _rowsOf(json, const ['tmpList', 'courses', 'items'])) {
    if (raw is! Map) continue;
    final f = stringMapOf(raw);
    final id = _first(f, const ['kch_id', 'kch', 'kcid', 'jx0404id']);
    final name = _first(f, const ['kcmc', 'kc_mc', 'fzmc', 'ktmc']);
    if (id.isEmpty && name.isEmpty) continue;
    out.add(
      CourseOffer(
        id: id,
        name: name,
        teacher: _teacherOf(f),
        time: _scheduleText(_first(f, const ['sksj', 'sksjmc'])),
        location: _scheduleText(
          _first(f, const ['jxdd', 'skdd', 'skddyw']),
          dedupe: true,
        ),
        credit: _first(f, const ['xf']),
        capacity: intOf(_first(f, const ['jxbrl', 'capacity', 'xkrs'])),
        selected: intOf(_first(f, const ['yxzrs', 'yxrs', 'selected'])),
        scopeId: scope.id,
        raw: {
          ...scope.params,
          ...f,
          if (keyword.isNotEmpty) 'mcp_keyword': keyword,
        },
      ),
    );
  }
  return out;
}

Map<String, String> _responseMeta(Object? json) {
  final d = _decode(json);
  if (d is! Map) return const {};
  final out = {...stringMapOf(d)};
  for (final k in const ['data', 'result']) {
    final n = d[k];
    if (n is Map) out.addAll(stringMapOf(n));
  }
  return out;
}

SelectionControl _sectionControl(
  Map<String, String> root,
  Map<String, String> row,
) {
  final r = _controlOf(root);
  final s = _controlOf(row);
  if (s.isEmpty) return r;
  if (r.isEmpty || !s.conflictsWith(r)) {
    return SelectionControl(
      id: s.id.isNotEmpty ? s.id : r.id,
      xh: s.xh.isNotEmpty ? s.xh : r.xh,
    );
  }
  return s;
}

List<CourseSection> parseSections(Object? json, CourseOffer offer) {
  final out = <CourseSection>[];
  final meta = _responseMeta(json);
  for (final raw in _rowsOf(json, const [
    'tmpList',
    'data',
    'courses',
    'jxbList',
  ])) {
    if (raw is! Map) continue;
    final f = stringMapOf(raw);
    if ((f['jxbzls'] ?? '').trim().isEmpty) {
      final inherited = (offer.raw['jxbzls'] ?? '').trim();
      if (inherited.isNotEmpty) f['jxbzls'] = inherited;
    }
    if ((f['jxbmc'] ?? '').trim().isEmpty) {
      final oid = (offer.raw['jxb_id'] ?? '').trim();
      final sid = (f['jxb_id'] ?? '').trim();
      final num = (offer.raw['jxbmc'] ?? '').trim();
      if (oid.isNotEmpty && oid == sid && electronNumber(num)) f['jxbmc'] = num;
    }
    final id = _first(f, const ['jxb_id', 'do_jxb_id']);
    if (id.isEmpty) continue;
    out.add(
      CourseSection(
        id: id,
        courseId: offer.id,
        name: _first(f, const ['jxbmc', 'ktmc', 'fzmc']),
        teacher: _teacherOf(f),
        time: _scheduleText(_first(f, const ['sksj', 'sksjmc'])),
        location: _scheduleText(
          _first(f, const ['jxdd', 'skdd']),
          dedupe: true,
        ),
        capacity: intOf(_first(f, const ['jxbrl', 'capacity'])),
        selected: intOf(_first(f, const ['yxzrs', 'yxrs', 'selected'])),
        raw: f,
        control: _sectionControl(meta, f),
      ),
    );
  }
  return out;
}

List<SubClassGroup> parseSubGroups(Object? json) {
  final order = <String>[];
  final names = <String, String>{};
  final byKind = <String, List<SubClassOption>>{};
  final seen = <String>{};
  for (final raw in _rowsOf(json, const ['tmpList', 'data', 'items'])) {
    if (raw is! Map) continue;
    final f = stringMapOf(raw);
    if ((f['rwn1'] ?? '').trim() == '1') continue;
    final kind = _first(f, const ['xsdm']);
    final stableId = _first(f, const ['jxb_id']);
    final token = _first(f, const ['do_jxb_id']);
    if (kind.isEmpty || stableId.isEmpty || token.isEmpty) continue;
    final kindName = _first(f, const ['xsmc']);
    final teacher = _teacherOf(f);
    final jxbmc = _first(f, const ['jxbmc']);
    final o = SubClassOption(
      kind: kind,
      kindName: kindName.isEmpty ? kind : kindName,
      stableId: stableId,
      token: token,
      name: jxbmc.isNotEmpty
          ? jxbmc
          : (teacher.isNotEmpty ? teacher : stableId),
      teacher: teacher,
      time: _scheduleText(_first(f, const ['sksj', 'sksjmc'])),
      location: _scheduleText(_first(f, const ['jxdd', 'skdd']), dedupe: true),
    );
    if (!order.contains(kind)) order.add(kind);
    if (kindName.isNotEmpty && (names[kind] ?? '').isEmpty) {
      names[kind] = kindName;
    }
    if (!seen.add('$kind|$stableId')) continue;
    byKind.putIfAbsent(kind, () => []).add(o);
  }
  final out = <SubClassGroup>[];
  for (final kind in order) {
    final opts = byKind[kind] ?? const [];
    if (opts.isNotEmpty) {
      out.add(
        SubClassGroup(
          kind: kind,
          kindName: names[kind] ?? kind,
          options: List.unmodifiable(opts),
        ),
      );
    }
  }
  if (out.isEmpty) {
    throw const CampusException('subclasses_unavailable', '官方未返回可用的子教学班选项。');
  }
  return List.unmodifiable(out);
}

List<SelectedSubClass> parseSelectedSub(Object? json) {
  final out = <SelectedSubClass>[];
  for (final raw in _rowsOf(json, const ['tmpList', 'data', 'items'])) {
    if (raw is! Map) continue;
    final f = stringMapOf(raw);
    final parent = _first(f, const ['fjxb_id', 'f_jxb_id']);
    final token = _first(f, const ['do_jxb_id']);
    if (parent.isEmpty || token.isEmpty) continue;
    out.add(
      SelectedSubClass(
        parentJxbId: parent,
        token: token,
        kind: _first(f, const ['xsdm']),
        time: _scheduleText(_first(f, const ['sksj', 'sksjmc'])),
      ),
    );
  }
  return out;
}

EnrollmentState enrollmentStateOf(Map<String, String> f) {
  final text = (f['ztmc'] ?? '').trim();
  if (text.contains('已选上')) return EnrollmentState.accepted;
  if (text.contains('待筛选') || text.contains('待选')) {
    return EnrollmentState.pending;
  }
  if (text.contains('被筛') || text.contains('筛除') || text.contains('已筛')) {
    return EnrollmentState.rejected;
  }
  final s = (f['sxbj'] ?? '').trim();
  if (s.isNotEmpty) {
    return s == '1' ? EnrollmentState.accepted : EnrollmentState.pending;
  }
  final flag = (f['ztbj'] ?? '').trim().toLowerCase();
  if (flag == '1' || flag == 'true') return EnrollmentState.accepted;
  if (flag == '0' || flag == 'false') return EnrollmentState.pending;
  return EnrollmentState.unknown;
}

List<SelectedCourse> parseSelected(Object? json) {
  final out = <SelectedCourse>[];
  for (final raw in _rowsOf(json, const [
    'tmpList',
    'courses',
    'items',
    'data',
  ])) {
    if (raw is! Map) continue;
    final f = stringMapOf(raw);
    final token = _first(f, const [
      'do_jxb_id',
      'jxb_id',
      'jx0404id',
      'jx0501id',
    ]);
    final name = _first(f, const ['kcmc', 'kc_mc']);
    if (token.isEmpty && name.isEmpty) continue;
    out.add(
      SelectedCourse(
        token: token,
        name: name,
        teacher: _teacherOf(f),
        courseId: _first(f, const ['kch_id', 'kcid', 'jx02id', 'kch']),
        // 只取稳定父教学班 id；jxb_id 缺失时保持未知，不拿退课令牌冒充。
        sectionId: _first(f, const ['jxb_id']),
        time: _scheduleText(_first(f, const ['sksj', 'sksjmc', 'time'])),
        location: _scheduleText(
          _first(f, const ['jxdd', 'skdd', 'location']),
          dedupe: true,
        ),
        credit: _first(f, const ['xf', 'credit']),
        raw: f,
        state: enrollmentStateOf(f),
      ),
    );
  }
  return out;
}

String _msgOf(String body) {
  final trimmed = body.trim();
  final decoded = _decode(trimmed);
  if (decoded is Map) {
    for (final k in const ['message', 'msg', 'msgContent', 'error']) {
      final v = '${decoded[k] ?? ''}'.trim();
      if (v.isNotEmpty && v != 'null') return v;
    }
  }
  final text = htmlToText(trimmed);
  return text.length > 240 ? text.substring(0, 240) : text;
}

WriteStatus _classify(String msg) {
  if (RegExp(
    r'请先登录|登录超时|会话失效|登录已失效|notLogin',
    caseSensitive: false,
  ).hasMatch(msg)) {
    return WriteStatus.sessionExpired;
  }
  if (msg.contains('验证码') || msg.toLowerCase().contains('verifycode')) {
    return WriteStatus.needCaptcha;
  }
  if (msg.contains('冲突')) return WriteStatus.conflict;
  if (RegExp(r'学分上限|超过学分|超出学分|学分限制').hasMatch(msg)) {
    return WriteStatus.creditLimit;
  }
  if (RegExp(
    r'未开始|未开放|已结束|选课时间已过|退课时间已过|不在选课时间|当前不属于选课阶段|只可退课',
  ).hasMatch(msg)) {
    return WriteStatus.roundClosed;
  }
  if (RegExp(r'已选该|已经选|重复选课|已选此|已选中').hasMatch(msg)) {
    return WriteStatus.alreadySelected;
  }
  if (msg.contains('非法操作')) return WriteStatus.rejected;
  if (RegExp(r'有子教学班|子教学班未选').hasMatch(msg)) return WriteStatus.rejected;
  if (RegExp(r'已满|无余量|名额不足|容量不足|人数已满').hasMatch(msg)) {
    return WriteStatus.noCapacity;
  }
  return WriteStatus.unknown;
}

bool _flagSuccess(Object? json) {
  if (json is! Map) return false;
  if (json.containsKey('success')) {
    final v = json['success'];
    return v is bool ? v : '${v ?? ''}'.trim().toLowerCase() == 'true';
  }
  final flag = '${json['flag'] ?? ''}'.trim();
  final code = '${json['code'] ?? ''}'.trim();
  return flag == '1' || (json.containsKey('code') && code == '0');
}

WriteResult parseSelectResponse(String body, int status) {
  final t = body.trim();
  if (status == 401 || status == 403) {
    return const WriteResult(WriteStatus.sessionExpired);
  }
  if (status == 429) return const WriteResult(WriteStatus.networkRetryable);
  if (status >= 500) return const WriteResult(WriteStatus.unknown);
  if (isLoginPage(t)) return const WriteResult(WriteStatus.sessionExpired);
  final ok2 = status >= 200 && status < 300;
  final bare = t.replaceAll(RegExp(r'^"+|"+$'), '');
  if (ok2 && bare == '1') return const WriteResult(WriteStatus.success);
  final decoded = _decode(t);
  if (ok2 && decoded is Map) {
    final flag = '${decoded['flag'] ?? ''}'.trim();
    final msg = '${decoded['msg'] ?? ''}'.trim();
    if (flag == '3') return const WriteResult(WriteStatus.success);
    if (flag == '6') return const WriteResult(WriteStatus.alreadySelected);
    if ((flag == '-1' || flag == '0') &&
        RegExp(r'^\d+,[0-9A-Za-z]+,\d*,?$').hasMatch(msg)) {
      return const WriteResult(WriteStatus.noCapacity);
    }
  }
  final msg = _msgOf(t);
  final detail = _classify(msg);
  final conflictId = decoded is Map
      ? '${decoded['yxjx0404id'] ?? ''}'.trim()
      : '';
  if (detail != WriteStatus.unknown) return WriteResult(detail);
  if (detail == WriteStatus.conflict ||
      (conflictId.isNotEmpty && conflictId != 'null')) {
    return const WriteResult(WriteStatus.conflict);
  }
  if (!ok2) return const WriteResult(WriteStatus.unknown);
  if (_flagSuccess(decoded)) return const WriteResult(WriteStatus.success);
  return const WriteResult(WriteStatus.unknown);
}

WriteResult parseDropResponse(String body, int status) {
  final t = body.trim();
  if (status == 401 || status == 403) {
    return const WriteResult(WriteStatus.sessionExpired);
  }
  if (status == 429) return const WriteResult(WriteStatus.networkRetryable);
  if (status >= 500) return const WriteResult(WriteStatus.unknown);
  if (isLoginPage(t)) return const WriteResult(WriteStatus.sessionExpired);
  final ok2 = status >= 200 && status < 300;
  final bare = t.replaceAll(RegExp(r'^"+|"+$'), '');
  if (ok2 && bare == '1') return const WriteResult(WriteStatus.success);
  final detail = _classify(_msgOf(t));
  if (detail == WriteStatus.sessionExpired ||
      detail == WriteStatus.needCaptcha) {
    return WriteResult(detail);
  }
  if (detail != WriteStatus.unknown && detail != WriteStatus.alreadySelected) {
    return WriteResult(detail);
  }
  return const WriteResult(WriteStatus.unknown);
}
