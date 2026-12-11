import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:campus_core/campus_core.dart';

import 'ecard_text.dart';

/// 单次充值上限（元）：与电费充值同一口径。
const double ecardRechargeMax = 500;

/// 金额档位 / 自定义输入 → 金额（元）；自定义优先，解析不了返回 null。
double? rechargeAmountOf({required String custom, required int preset}) {
  final text = custom.trim();
  if (text.isEmpty) return preset.toDouble();
  return double.tryParse(text);
}

/// 单次充值是否在允许范围：0 < 金额 ≤ [ecardRechargeMax]。
bool rechargeAmountAllowed(double? amount) =>
    amount != null && amount > 0 && amount <= ecardRechargeMax;

/// 打开支付宝收银台：校付宝给的表单自动提交到支付宝网关，网关再用 `alipays://` 拉起 App。
///
/// 走内核的**收银台模式**（[WebViewCapability.openPage] 的 `cashier`）：拉起支付宝时
/// 不再弹「打开支付宝？」（这一页是自家下单接口拿回来的表单，不是别人的网页），
/// 并且付完款回到 App 时内核会自动关掉收银台页——本页的 `await` 随即返回、pop 回校园码。
@visibleForTesting
Future<void> openAlipayCashier(
  BuildContext context,
  WebViewCapability kernel, {
  required String html,
  required String title,
}) => kernel.openPage(
  context,
  html: html,
  title: title,
  treatAsWeb: true,
  cashier: true,
);

/// 校园卡充值：选金额 → 向校园卡系统下单 → 用 WebView 打开支付宝收银台。
///
/// 下单接口每调一次就多一张**未付款**订单（5 分钟自动失效、不扣钱），所以只提交一次、
/// 失败不自动重试；付完款回到校园码页会重新取一次余额。
class EcardRechargePage extends StatefulWidget {
  const EcardRechargePage({super.key, this.balance});

  /// 进页时的卡余额（只用于展示；付完款由校园码页重新取）。
  final double? balance;

  @override
  State<EcardRechargePage> createState() => _EcardRechargePageState();
}

class _EcardRechargePageState extends State<EcardRechargePage> {
  /// 校园卡 H5 的默认档位（src 里 rechargeAmount:[20,50,100,200]）。
  static const List<int> presets = [20, 50, 100, 200];

  final TextEditingController _custom = TextEditingController();
  int _preset = 20;
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  /// 自定义金额优先；输入框为空才用选中的档位。
  double? get _amount =>
      rechargeAmountOf(custom: _custom.text, preset: _preset);

  Future<void> _pay() async {
    if (_busy) return;
    final amount = _amount;
    if (amount == null || amount <= 0) {
      setState(() => _err = ec('recharge.badAmount'));
      return;
    }
    if (!rechargeAmountAllowed(amount)) {
      setState(() => _err = ec('recharge.tooLarge'));
      return;
    }
    final kernel = PluginRegistry.I.capability<WebViewCapability>(
      PluginIds.webview,
    );
    if (kernel == null || !kernel.available) {
      setState(() => _err = ec('recharge.noWebview'));
      return;
    }

    setState(() {
      _busy = true;
      _err = null;
    });
    Map<String, dynamic>? order;
    try {
      final r = await ApiClient.I.ecardRecharge(amount);
      order = (r['data'] as Map?)?.cast<String, dynamic>();
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (order == null) return;

    final html = (order['html'] ?? '').toString();
    if (html.isEmpty) {
      setState(() => _err = ec('recharge.noWebview'));
      return;
    }
    // 收银台放在 WebView 里：表单自动提交到支付宝，支付宝网关直接用 alipays:// 拉起 App；
    // 收银台模式不弹确认，付完款回来内核自动关页（见 openAlipayCashier）。
    await openAlipayCashier(
      context,
      kernel,
      html: html,
      title: ec('recharge.title'),
    );
    if (!mounted) return;
    // 回来就把校园码页的余额刷一遍（付没付由用户自己看结果）。
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final balance = widget.balance;
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(ec('recharge.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
              children: [
                if (balance != null) ...[
                  AppCard(
                    child: Row(
                      children: [
                        Text(
                          ec('recharge.balance'),
                          style: TextStyle(
                            fontSize: 13,
                            color: SemColors.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '¥${balance.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: SemColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ec('recharge.amount'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: SemColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final v in presets)
                            ChoiceChip(
                              label: Text('¥$v'),
                              selected:
                                  _custom.text.trim().isEmpty && _preset == v,
                              onSelected: (_) => setState(() {
                                _preset = v;
                                _custom.clear();
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _custom,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                        ],
                        decoration: InputDecoration(
                          labelText: ec('recharge.custom'),
                          hintText: ec('recharge.customHint'),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  ec('recharge.note'),
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: SemColors.textMuted,
                  ),
                ),
                if (_err != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _err!,
                    style: TextStyle(fontSize: 12, color: SemColors.danger),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _pay,
                  child: Text(
                    _busy ? ec('recharge.paying') : ec('recharge.pay'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
