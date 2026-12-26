import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import 'json_num.dart';

/// 二课分数快照（/score 的 data 节点）。
class ScoreSnapshot {
  const ScoreSnapshot._(this.raw);

  factory ScoreSnapshot.fromJson(Map<String, dynamic> j) => ScoreSnapshot._(j);

  final Map<String, dynamic> raw;

  /// 已得分 / 达标分（缺字段按 0）；学工接口这两个字段是字符串（如 "8.0"）。
  num get credit => asNum(raw['credit']) ?? 0;
  num get total => asNum(raw['total']) ?? 0;

  /// 学籍信息节点（院系 / 专业 / 班级），二课达标线默认年级等场景用。
  Map<String, dynamic>? get student => raw['student'] is Map<String, dynamic>
      ? raw['student'] as Map<String, dynamic>
      : null;
}

/// 宿舍电费快照（/electricity/query 的 data 节点）。
class ElectricitySnapshot {
  const ElectricitySnapshot._(this.raw);

  factory ElectricitySnapshot.fromJson(Map<String, dynamic> j) =>
      ElectricitySnapshot._(j);

  final Map<String, dynamic> raw;

  /// 当前余额（元）。
  num get balance => asNum(raw['balance']) ?? 0;
}

/// 工具页与子页共享的缓存数值（宫格卡面速览），同时写闪存供冷启动使用。
class ToolCache {
  static const _scoreKey = 'tool_cache_score';
  static const _electricityKey = 'tool_cache_electricity';

  static ScoreSnapshot? _score;
  static ElectricitySnapshot? _electricity;
  static int _scoreGen = 0;
  static int _electricityGen = 0;
  static bool _scoreRead = false;
  static bool _electricityRead = false;
  static Future<void>? _loading;

  /// 测试用：拦在真正解码之前，模拟磁盘读取很慢、期间又写入了更新结果。
  @visibleForTesting
  static Future<String?> Function(String key)? debugReadForTest;

  static ScoreSnapshot? get score => _score;
  static ElectricitySnapshot? get electricity => _electricity;

  static set score(ScoreSnapshot? v) {
    ++_scoreGen;
    _score = v;
    _scoreRead = true;
    unawaited(_persist(_scoreKey, v?.raw));
  }

  static set electricity(ElectricitySnapshot? v) {
    ++_electricityGen;
    _electricity = v;
    _electricityRead = true;
    unawaited(_persist(_electricityKey, v?.raw));
  }

  /// data 节点缺失 / 类型不对时给 null，把判空集中在这一处。
  static ScoreSnapshot? scoreOf(Object? data) =>
      data is Map<String, dynamic> ? ScoreSnapshot.fromJson(data) : null;

  static ElectricitySnapshot? electricityOf(Object? data) =>
      data is Map<String, dynamic> ? ElectricitySnapshot.fromJson(data) : null;

  /// 功能使用前按需读回上次快照；并发调用共用同一趟读取，失败留待下次重试。
  ///
  /// 读取期间若新查询已写入某个快照（或 clear 清空），该槽位的旧盘值必须丢弃，
  /// 不能把刚更新的余额 / 学分覆盖回上次启动时的值。
  static Future<void> ensureLoaded() {
    if (_scoreRead && _electricityRead) return Future<void>.value();
    final running = _loading;
    if (running != null) return running;
    final sg = _scoreGen;
    final eg = _electricityGen;
    late final Future<void> task;
    task = () async {
      try {
        final sp = await SharedPreferences.getInstance();
        final read = debugReadForTest;
        final score = _decode(
          read == null ? sp.getString(_scoreKey) : await read(_scoreKey),
        );
        final ele = _decode(
          read == null
              ? sp.getString(_electricityKey)
              : await read(_electricityKey),
        );
        if (sg == _scoreGen && !_scoreRead) {
          _score = score == null ? null : ScoreSnapshot.fromJson(score);
          _scoreRead = true;
        }
        if (eg == _electricityGen && !_electricityRead) {
          _electricity = ele == null ? null : ElectricitySnapshot.fromJson(ele);
          _electricityRead = true;
        }
      } catch (_) {
        // 读盘失败当作暂时没有缓存；不标记已读，下次 ensure 还能重试。
      } finally {
        if (identical(_loading, task)) _loading = null;
      }
    }();
    _loading = task;
    return task;
  }

  /// 兼容旧入口：与 [ensureLoaded] 相同。
  static Future<void> load() => ensureLoaded();

  /// 退出登录 / 换账号时清空，别把上一个账号的数据留给下一个人。
  static Future<void> clear() async {
    ++_scoreGen;
    ++_electricityGen;
    _scoreRead = false;
    _electricityRead = false;
    _loading = null;
    _score = null;
    _electricity = null;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove(_scoreKey);
      await sp.remove(_electricityKey);
    } catch (_) {}
  }

  static Map<String, dynamic>? _decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw);
      return j is Map ? j.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _persist(String key, Map<String, dynamic>? raw) async {
    try {
      final sp = await SharedPreferences.getInstance();
      if (raw == null) {
        await sp.remove(key);
      } else {
        await sp.setString(key, jsonEncode(raw));
      }
    } catch (_) {}
  }
}
