import 'dart:math';

import 'models.dart';

final Random _secure = Random.secure();

String opaqueId(String prefix) {
  final bytes = List<int>.generate(12, (_) => _secure.nextInt(256));
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${prefix}_$hex';
}

class RefEntry {
  const RefEntry(this.kind, this.key, this.payload);
  final String kind;
  final String key;
  final Map<String, String> payload;
}

/// 进程内的短期引用表：对外只给随机引用，官方稳定 ID/临时令牌不直接出进程。
class RefStore {
  final Map<String, RefEntry> _byRef = {};
  final Map<String, String> _byKey = {};

  String issue(String kind, String key, Map<String, String> payload) {
    final compound = '$kind|$key';
    final existing = _byKey[compound];
    if (existing != null) return existing;
    final ref = opaqueId(kind);
    _byKey[compound] = ref;
    _byRef[ref] = RefEntry(kind, key, Map.unmodifiable(payload));
    return ref;
  }

  Map<String, String> payloadOf(Object? ref, {required Set<String> kinds}) {
    if (ref is! String || ref.isEmpty) {
      throw const CampusException(
        'invalid_arguments',
        '必须提供由 get_course_details 返回的引用。',
      );
    }
    final entry = _byRef[ref];
    if (entry == null || !kinds.contains(entry.kind)) {
      throw const CampusException(
        'invalid_ref',
        '引用的课程/教学班不存在或已失效；请重新调用 get_course_details。',
      );
    }
    return entry.payload;
  }

  String? refFor(String kind, String key) => _byKey['$kind|$key'];
}
