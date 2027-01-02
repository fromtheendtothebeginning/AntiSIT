import 'dart:convert';
import 'dart:math';

import 'campus_queries.dart';
import 'campus_tool_data.dart';

enum CampusWrite {
  timetable,
  electricity,
  activities,
  evaluation,
  coursePlan,
  extension,
}

/// 插件在准备阶段只读。宿主核对身份、获得本机确认后才能调用 submit。
class CampusWritePlan {
  const CampusWritePlan(this.summary, this.submit);
  final String summary;

  /// 多阶段请求必须在真正提交前再次检查连接和身份。
  final Future<CampusJson> Function(void Function() checkActive) submit;
}

class CampusWriteHandler {
  const CampusWriteHandler(this.prepare, {this.lookup});
  final Future<CampusWritePlan> Function(CampusJson, CampusWriteRefs) prepare;
  final Future<CampusJson> Function(CampusJson, CampusWriteRefs)? lookup;
}

/// 每个 MCP 客户端独立持有短期引用，避免把教务标识和提交参数发给模型。
class CampusWriteRefs {
  final _random = Random.secure();
  final _values = <String, Object>{};

  String add(Object value) {
    if (_values.length >= 512) _values.remove(_values.keys.first);
    final key = base64UrlEncode(List.generate(18, (_) => _random.nextInt(256)));
    _values[key] = value;
    return key;
  }

  T resolve<T extends Object>(String key) {
    final value = _values[key];
    if (value is! T) throw const CampusReadError('invalid_reference');
    return value;
  }
}
