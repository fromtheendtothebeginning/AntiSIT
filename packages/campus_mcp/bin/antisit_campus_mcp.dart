import 'dart:io';

import 'package:campus_mcp/campus_mcp.dart';
import 'package:mcp_dart/mcp_dart.dart';

/// stdio MCP 入口：stdout 只能承载协议帧；任何诊断只写 stderr 且不含凭据。
Future<void> main(List<String> arguments) async {
  final config = McpConfig.fromEnvironment(Platform.environment);
  final app = CampusMcpApp(config);
  final server = app.createServer();
  try {
    await server.connect(StdioServerTransport());
  } catch (e) {
    stderr.writeln('antisit-campus-mcp stopped: ${e.runtimeType}');
    exitCode = 1;
  }
}
