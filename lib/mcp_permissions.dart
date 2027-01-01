import 'package:campus_core/campus_core.dart';

/// 每次开启独立授权。读取默认全开，写入必须逐项选择。
class McpPermissions {
  McpPermissions({
    required Set<CampusScope> read,
    Set<CampusWrite> write = const {},
  }) : read = Set.unmodifiable(read),
       write = Set.unmodifiable(write);

  factory McpPermissions.defaults() =>
      McpPermissions(read: CampusScope.values.toSet());

  final Set<CampusScope> read;
  final Set<CampusWrite> write;

  McpPermissions copyWith({Set<CampusScope>? read, Set<CampusWrite>? write}) =>
      McpPermissions(read: read ?? this.read, write: write ?? this.write);

  static Map<CampusWrite, CampusWriteHandler> availableWrites(
    PluginRegistry registry,
  ) => {for (final plugin in registry.enabled) ...plugin.campusWrites};
}
