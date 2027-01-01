import 'package:campus_core/campus_core.dart';

/// The permission selection for one MCP connection.
///
/// Only read scopes are wired to [CampusReadApi] in this version. [write] is
/// reserved for future write tools and must default to empty / all-off.
class McpPermissions {
  McpPermissions({required Set<CampusScope> read, Set<String> write = const {}})
    : read = Set.unmodifiable(read),
      write = Set.unmodifiable(write);

  /// Defaults: every known read-only scope is on; no write permission is on.
  factory McpPermissions.defaults() =>
      McpPermissions(read: CampusScope.values.toSet());

  final Set<CampusScope> read;
  final Set<String> write;

  McpPermissions copyWith({Set<CampusScope>? read, Set<String>? write}) =>
      McpPermissions(read: read ?? this.read, write: write ?? this.write);
}
