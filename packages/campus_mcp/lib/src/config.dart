/// 仅从 MCP 宿主的进程环境读取配置。凭据不进入参数、结果或异常。
class McpConfig {
  McpConfig({
    required this.baseUrl,
    required this.accountUsername,
    required this.accountPassword,
    required this.accessToken,
    required this.studentId,
    required this.campusPassword,
    required this.writesEnabled,
  });

  factory McpConfig.fromEnvironment(Map<String, String> env) => McpConfig(
    baseUrl: (env['ANTISIT_MCP_BASE_URL'] ?? '').trim(),
    accountUsername: (env['ANTISIT_MCP_USERNAME'] ?? '').trim(),
    accountPassword: env['ANTISIT_MCP_PASSWORD'] ?? '',
    accessToken: (env['ANTISIT_MCP_ACCESS_TOKEN'] ?? '').trim(),
    studentId: (env['ANTISIT_MCP_STUDENT_ID'] ?? '').trim(),
    campusPassword: env['ANTISIT_MCP_CAMPUS_PASSWORD'] ?? '',
    writesEnabled: env['ANTISIT_MCP_ENABLE_WRITES'] == '1',
  );

  final String baseUrl;
  final String accountUsername;
  final String accountPassword;
  final String accessToken;
  final String studentId;
  final String campusPassword;
  final bool writesEnabled;

  bool get hasAccessToken => accessToken.isNotEmpty;
  bool get hasAccountLogin =>
      accountUsername.isNotEmpty && accountPassword.isNotEmpty;

  /// 缺的只是变量名，绝不包含值。
  List<String> get missing {
    final out = <String>[];
    final uri = Uri.tryParse(baseUrl);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      out.add('ANTISIT_MCP_BASE_URL');
    }
    if (!hasAccessToken && !hasAccountLogin) {
      out.add('ANTISIT_MCP_ACCESS_TOKEN 或 ANTISIT_MCP_USERNAME/PASSWORD');
    }
    if (studentId.isEmpty) out.add('ANTISIT_MCP_STUDENT_ID');
    if (campusPassword.isEmpty) out.add('ANTISIT_MCP_CAMPUS_PASSWORD');
    return out;
  }

  bool get configured => missing.isEmpty;
}
