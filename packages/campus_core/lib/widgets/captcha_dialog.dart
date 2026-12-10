import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api_client.dart';
import '../core_text.dart';
import '../direct/campus_direct.dart';
import '../plugins/ai_capability.dart';
import '../plugins/plugin.dart';
import '../plugins/registry.dart';
import 'common.dart';

/// 验证码处理串行队列：同一时刻只允许一个验证码流程（AI 识别 + 弹窗），后到的排队
/// 等前一个结束——避免两个系统同时登录时弹窗叠着弹、AI 尝试次数互相干扰。
Future<void> _dialogQueue = Future.value();

/// 把任务排进队列依次执行。
Future<T> _serial<T>(Future<T> Function() task) {
  final r = _dialogQueue.then((_) => task());
  _dialogQueue = r.then((_) {}, onError: (_) {});
  return r;
}

/// 测试用：把验证码流程恢复干净（串行队列 + AI 尝试计数）。
///
/// 队列是进程级 Future，而 widget 测试每个用例跑在自己的 fake-async zone 里：
/// 上个用例 zone 里完成的 Future 会让下个用例的 `then` 一直排在队列里等下去。
@visibleForTesting
void resetCaptchaPromptStateForTests() {
  _dialogQueue = Future.value();
  _aiTries = 0;
}

/// 注入验证码处理（App 启动时调用一次）：直连与服务器模式共用。
///
/// 先让 AI 静默识码：认出来直接返回，**不弹窗**；AI 没开启 / 没配模型 / 识别失败才
/// 弹出输入框让用户手输。一次登录最多让 AI 试 [maxAiTries] 次。
void installDirectCaptchaPrompt() {
  CampusDirect.I.captchaPrompt = (image, hint, refresh, {error}) =>
      _serial(() => _aiThenManual(image, hint, refresh, error));
  ApiClient.I.captchaPrompt = (image, hint, refresh, {error}) =>
      _serial(() => _aiThenManual(image, hint, refresh, error));
}

/// 一次登录流程里最多让 AI 试几次（含首次）；用尽后一律手输。
const int maxAiTries = 2;
int _aiTries = 0;

/// 先让 AI 静默识码；没认出来才弹手动输入框。
Future<String?> _aiThenManual(
  Uint8List image,
  String hint,
  Future<Uint8List> Function() refresh,
  String? error,
) async {
  // AI 能力由「AI 设置」插件提供：core 只按 id 取，不 import 那个包。
  final ai = PluginRegistry.I.capability<AiCapability>(PluginIds.ai);
  await ai?.load();
  final noError = error == null || error.isEmpty;
  if (noError) {
    _aiTries = 0; // 新的一轮登录：重新计数
  }
  // 密码类错误说明验证码本来就是对的，别再折腾 AI。
  final captchaWrong = error != null && error.contains('验证码');
  final aiAllowed =
      (ai?.available ?? false) &&
      _aiTries < maxAiTries &&
      (noError || captchaWrong);
  if (aiAllowed) {
    final attempt = ++_aiTries;
    String? text;
    try {
      text = await ai!.solveCaptcha(image);
    } catch (e) {
      // 识图失败不该拦住登录：记一条日志，退到手动输入
      debugPrint('[AI] 验证码识别失败，回退手动输入：$e');
      text = null;
    }
    final code = text?.trim() ?? '';
    if (code.isNotEmpty) {
      debugPrint('[AI] 自动识别验证码（$hint，第 $attempt 次）：$code');
      return code; // 静默过码：这一步不弹窗
    }
    debugPrint('[AI] 未识别出验证码（$hint，第 $attempt 次），转为手动输入');
  }
  // 后台取数触发登录时没有界面可弹（navKey 无 context）：只能靠 AI，认不出来就按
  // 用户取消处理——不能把后台任务永远挂在这里。
  return _showCaptcha(image, hint, refresh, error, aiFailed: aiAllowed);
}

/// 弹出验证码输入框（没有可用的 Navigator 时返回 null）。
Future<String?> _showCaptcha(
  Uint8List image,
  String hint,
  Future<Uint8List> Function() refresh,
  String? error, {
  bool aiFailed = false,
}) {
  final ctx = navKey.currentContext;
  if (ctx == null) return Future.value(null);
  return showDialog<String>(
    context: ctx,
    barrierDismissible: false,
    builder: (_) => CaptchaDialog(
      image: image,
      hint: hint,
      onRefresh: refresh,
      error: error,
      aiFailed: aiFailed,
    ),
  );
}

/// 验证码输入弹窗：显示验证码图片，支持换图；AI 已经试过并失败时提示手输。
class CaptchaDialog extends StatefulWidget {
  const CaptchaDialog({
    super.key,
    required this.image,
    required this.hint,
    required this.onRefresh,
    this.error,
    this.aiFailed = false,
  });

  final Uint8List image;
  final String hint;
  final Future<Uint8List> Function() onRefresh;

  /// 上一次提交失败的原因（如「验证码错误」），首次弹出为 null。
  final String? error;

  /// AI 试过但没认出来：给一句「请手动输入」，免得用户以为还能自动过。
  final bool aiFailed;

  @override
  State<CaptchaDialog> createState() => _CaptchaDialogState();
}

class _CaptchaDialogState extends State<CaptchaDialog> {
  final _ctrl = TextEditingController();
  late Uint8List _image = widget.image;
  bool _refreshing = false;
  String? _refreshError;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// 换一张验证码；失败时把原因显示在弹窗里，不再叠一层弹窗。
  Future<void> _refresh() async {
    setState(() {
      _refreshing = true;
      _refreshError = null;
    });
    try {
      final img = await widget.onRefresh();
      if (mounted) setState(() => _image = img);
    } catch (e) {
      if (mounted) setState(() => _refreshError = e.toString());
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  /// 提交输入（空输入忽略）。
  void _submit() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.hint),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.error != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: SemColors.dangerSoft,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: SemColors.danger.withValues(alpha: 0.3),
                ),
              ),
              child: Text(
                coreT('captcha.lastFailed', [widget.error]),
                style: TextStyle(
                  fontSize: 12.5,
                  color: SemColors.danger,
                  height: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (_refreshError != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: SemColors.dangerSoft,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: SemColors.danger.withValues(alpha: 0.3),
                ),
              ),
              child: Text(
                coreT('captcha.refreshFailed', [_refreshError]),
                style: TextStyle(
                  fontSize: 12.5,
                  color: SemColors.danger,
                  height: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Container(
                height: 52,
                constraints: const BoxConstraints(minWidth: 120),
                decoration: BoxDecoration(
                  color: SemColors.neutralSoft,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: SemColors.border),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(_image, height: 52, fit: BoxFit.contain),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: _refreshing ? null : _refresh,
                icon: _refreshing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
                tooltip: coreT('captcha.refresh'),
              ),
            ],
          ),
          if (widget.aiFailed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                coreT('captcha.aiFailed'),
                style: TextStyle(fontSize: 11.5, color: SemColors.textMuted),
              ),
            ),
          const SizedBox(height: 12),
          GlassField(
            label: coreT('captcha.label'),
            controller: _ctrl,
            autofocus: true,
            textInputAction: TextInputAction.done,
            prefixIcon: const Icon(Icons.verified_outlined),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 10),
          Text(
            coreT('captcha.modelHint'),
            style: TextStyle(
              fontSize: 11.5,
              color: SemColors.textMuted,
              height: 1.6,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(coreT('action.cancel')),
        ),
        FilledButton(onPressed: _submit, child: Text(coreT('action.ok'))),
      ],
    );
  }
}
