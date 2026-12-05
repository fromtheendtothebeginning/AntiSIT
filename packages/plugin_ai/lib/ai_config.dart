import 'dart:convert';

import 'package:campus_core/campus_core.dart';

import 'ai_text.dart';

/// AI 配置（本机保存）：统一走 OpenAI 兼容接口；[keys] 按提供商分别保存。
/// 提供商本身不在这里：一家一个插件包，这里只按 id 解析（见 [provider]）。
class AiConfig {
  AiConfig({
    this.enabled = false,
    this.providerId = 'deepseek',
    this.model = '',
    this.customBaseUrl = '',
    Map<String, String>? keys,
  }) : keys = keys ?? {};

  /// 是否启用 AI 识别（关闭则一律手动输验证码 / 手动填调休）。
  bool enabled;
  String providerId;
  String model;

  /// 自定义提供商专用（其他提供商一律用注册表里的地址，界面不给填）。
  String customBaseUrl;

  /// providerId → API Key。
  Map<String, String> keys;

  /// 当前提供商：存着的 id 没装时回退到第一个装了的，一个都没有就用兜底
  /// （基址为空 → [ready] 为假，界面表现为「未配置」）。
  AiProviderPlugin get provider => PluginRegistry.I.resolveProvider(providerId);

  /// 配置里的提供商是否可用（装着且没被停用）；不可用就不能发请求，
  /// 否则 `provider` 已回退到别家，而 [apiKey] 还是这家 id 的 Key，会把 Key 发到别家域名。
  /// 注册表还没装配（空表）时不判。
  bool get providerUsable {
    final all = PluginRegistry.I.providers;
    return all.isEmpty || PluginRegistry.I.isProviderEnabled(providerId);
  }

  /// 当前提供商的 Key。
  String get apiKey => (keys[providerId] ?? '').trim();

  String setApiKey(String v) => keys[providerId] = v.trim();

  /// 实际请求用的 Base URL：自定义用填的，其余用注册表里那家的。
  String get baseUrl =>
      provider.isCustom ? customBaseUrl.trim() : provider.baseUrl;

  /// 实际发请求用的 API Key：优先用用户填的；debug 构建下用户没填时用本机调试 Key
  /// （由 `AiVision.load` 读入），release 构建永远不读该字段。
  String get effectiveApiKey => apiKey.isNotEmpty ? apiKey : debugApiKey.trim();

  /// 开发期临时 Key（仅 debug 构建由 AiVision 注入，release 恒为空）。
  String debugApiKey = '';

  /// 是否已配好（能发起请求）。
  bool get ready =>
      !AppState.siteDemo &&
      enabled &&
      providerUsable &&
      effectiveApiKey.isNotEmpty &&
      model.trim().isNotEmpty &&
      baseUrl.isNotEmpty;

  String get summary => ait('plugin.summaryLine', [
    provider.label,
    model.isEmpty ? ait('plugin.summaryNoModel') : model,
  ]);

  /// 复制（含调试 Key，便于测试连接时仍能用到临时 Key）。
  AiConfig copy() {
    final c = AiConfig(
      enabled: enabled,
      providerId: providerId,
      model: model,
      customBaseUrl: customBaseUrl,
      keys: Map<String, String>.from(keys),
    );
    return c..debugApiKey = debugApiKey;
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'providerId': providerId,
    'model': model,
    'customBaseUrl': customBaseUrl,
    'keys': keys,
  };

  static AiConfig fromJson(Map<String, dynamic>? j) {
    if (j == null) return AiConfig();
    return AiConfig(
      enabled: j['enabled'] == true,
      providerId: (j['providerId'] ?? 'deepseek').toString(),
      model: (j['model'] ?? '').toString(),
      customBaseUrl: (j['customBaseUrl'] ?? '').toString(),
      keys: (j['keys'] is Map)
          ? (j['keys'] as Map).map(
              (k, v) => MapEntry(k.toString(), v.toString()),
            )
          : {},
    );
  }

  static String encode(AiConfig c) => jsonEncode(c.toJson());

  static AiConfig decode(String? raw) {
    if (raw == null || raw.isEmpty) return AiConfig();
    try {
      final j = jsonDecode(raw);
      final c = fromJson(j is Map ? j.cast<String, dynamic>() : null);
      // 兼容早期单 Key 版本（apiKey 字段）：迁移到当前提供商名下
      if (j is Map &&
          j['apiKey'] is String &&
          (j['apiKey'] as String).trim().isNotEmpty) {
        c.keys.putIfAbsent(c.providerId, () => (j['apiKey'] as String).trim());
      }
      return c;
    } catch (_) {
      return AiConfig();
    }
  }
}
