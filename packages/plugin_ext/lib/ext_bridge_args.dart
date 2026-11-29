import 'ext_secrets.dart';
import 'ext_text.dart';
import 'package:campus_core/campus_core.dart';

/// storage / 通知这类接口的 `{key}`：必填非空。
String extArgKey(Object? args) {
  final key = args is Map ? '${args['key'] ?? ''}'.trim() : '';
  if (key.isEmpty) throw ArgumentError(etx('ext.args.needKey'));
  return key;
}

/// 加密凭据的 key：只允许 1–128 位字母 / 数字 / . _ : -。
String extSecretKey(Object? args) {
  final key = args is Map ? '${args['key'] ?? ''}'.trim() : '';
  if (!ExtSecrets.validKey(key)) {
    throw ArgumentError(etx('ext.args.badSecretKey'));
  }
  return key;
}

/// 是不是 http(s) 网址（图标字段判「图片网址」用）。
bool isHttpUrl(String s) => s.startsWith('http://') || s.startsWith('https://');

/// 工坊接口的字符串参数：默认不允许空值。
String extArgString(
  Map<String, Object?> args,
  String key, {
  bool allowEmpty = false,
}) {
  final value = '${args[key] ?? ''}'.trim();
  if (!allowEmpty && value.isEmpty) {
    throw ArgumentError(etx('ext.args.needValue', [key]));
  }
  return value;
}

/// 原生确认框里的预览文本：超过 1200 字截断。
String extPreviewText(String content) {
  final trim = PluginConfig.intOf(
    'plugin_ext',
    'limits.confirmPreviewChars',
    1200,
  );
  if (content.length <= trim) return content;
  return etx('ext.args.previewChars', [
    content.substring(0, trim),
    content.length,
  ]);
}
