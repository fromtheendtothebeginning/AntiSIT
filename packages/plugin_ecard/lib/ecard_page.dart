import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'package:campus_core/campus_core.dart';

import 'ecard_bills_page.dart';
import 'ecard_recharge_page.dart';
import 'ecard_text.dart';

/// 校园码刷新间隔上限（秒）；服务端 `refresh` 标的是码的有效期，客户端按配置间隔更频繁地重取。
const int ecardMaxRefreshSeconds = 30;

/// 付款码的最长可信年龄：无论配置的换码间隔与倒计时还剩多少，从其他页切回时
/// 只要离上次成功取码已超过这么久，就必须立即换一张新码。
const Duration ecardMaxCodeAge = Duration(seconds: 30);

/// 以本机时钟判断一张码是否已超过可信年龄；没有取得时间也算过期。
bool ecardCodeExpired(DateTime? obtainedAt, DateTime now) =>
    obtainedAt == null || now.difference(obtainedAt) > ecardMaxCodeAge;

/// 倒计时下限（秒）与「服务端有效期更短时提前多少秒换码」：都在
/// `assets/config.json`（[PluginConfig] 按 key 取），读不到走这里的默认值。
int ecardMinCountdownSeconds() =>
    PluginConfig.intOf('plugin_ecard', 'minCountdownSeconds', 5);
int ecardQuickerBySeconds() =>
    PluginConfig.intOf('plugin_ecard', 'quickerBySeconds', 3);

/// 刷新倒计时：取配置间隔与服务端有效期的较小值，服务端更短时再提前几秒换码。
int ecardCountdownSeconds(int? fromServer, {int interval = 10}) {
  final server = fromServer ?? interval;
  final base = math.min(interval, server);
  final left = server < interval ? base - ecardQuickerBySeconds() : base;
  final floor = ecardMinCountdownSeconds();
  return left < floor ? floor : left;
}

/// 校园码：复刻网站「校园卡动态码」排版，亮码期间屏幕常亮。
class EcardPage extends StatefulWidget {
  const EcardPage({
    super.key,
    this.activeTab,
    this.myTab = 1,
    this.clock,
    this.fetcher,
  });

  /// 主页当前 Tab（IndexStack 常驻，仅在本页可见时才自动刷新）。
  final ValueListenable<int>? activeTab;
  final int myTab;

  /// 测试可注入时钟与取码函数；正常运行时分别用系统时间和 [ApiClient.ecard]。
  final DateTime Function()? clock;
  final Future<Map<String, dynamic>> Function()? fetcher;

  @override
  State<EcardPage> createState() => _EcardPageState();
}

class _EcardPageState extends State<EcardPage> with WidgetsBindingObserver {
  Map<String, dynamic>? _data;
  String? _err;
  bool _loading = false;
  int _countdown = 0;
  Timer? _ticker;
  bool _active = true;

  /// 最近一次成功收到校园码的本机时间；失败、仅刷新余额都不更新。
  DateTime? _codeObtainedAt;

  /// 本次处于前台页期间是否已经为“码过期”强制取过一次，避免失败后逐秒重试。
  bool _forcedForActivation = false;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  bool get _codeExpired => ecardCodeExpired(_codeObtainedAt, _now);

  /// 风险提醒（默认开启）拦在付款码前：开着就不请求、不显示码，原位给引导。
  RiskNoticeCapability? get _risk =>
      PluginRegistry.I.capability<RiskNoticeCapability>(PluginIds.risk);
  bool get _blocked => _risk != null;

  /// 上次看到的拦截状态，只在「拦 ↔ 放行」翻转时动手。
  bool _blockedSeen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.activeTab?.addListener(_onTabChanged);
    PluginRegistry.I.addListener(_onRegistryChanged);
    AppState.I.addListener(_onSettingsChanged);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _active = (widget.activeTab?.value ?? widget.myTab) == widget.myTab;
    _blockedSeen = _blocked;
    if (AppState.I.loggedIn && _active && !_blocked) {
      WakelockPlus.enable();
      _fetch();
    }
  }

  /// 风险提醒被关掉 / 开回来：立刻恢复取码或停止刷新。
  void _onRegistryChanged() {
    if (!mounted || _blocked == _blockedSeen) return;
    _blockedSeen = _blocked;
    if (_blocked) {
      WakelockPlus.disable();
    } else if (_active && !_loading) {
      _fetch();
    }
    setState(() {});
  }

  /// 「配置」里改了换码间隔：倒计时立刻按新间隔收敛，不等下一轮取码。
  void _onSettingsChanged() {
    if (!mounted || _data == null || _loading) return;
    final interval = AppState.I.ecardRefreshSeconds;
    if (_countdown > interval) {
      setState(
        () => _countdown = ecardCountdownSeconds(
          asInt(_data?['refresh']),
          interval: interval,
        ),
      );
    }
  }

  /// 从别的 App 回到前台（例如在支付宝里付完款回来）：立刻换一张码，
  /// 别让屏幕上停着离开前那张旧码和旧余额。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!_active || _blocked || _loading) return;
    _fetch();
  }

  void _onTabChanged() {
    final v = widget.activeTab?.value ?? widget.myTab;
    final wasActive = _active;
    _active = v == widget.myTab;
    final becameActive = _active && !wasActive;
    if (becameActive) _forcedForActivation = false;
    if (_active && !_blocked) {
      if ((becameActive || _data == null) && _codeExpired) {
        _forceRefreshOnce();
      } else if (becameActive && _countdown <= 0 && !_loading) {
        _fetch();
      }
    }
    if (mounted) setState(() {});
  }

  /// 过期后的强制刷新：绕过倒计时，但同一段激活期与同一在途请求都只触发一次。
  void _forceRefreshOnce() {
    if (_loading || !_active || _blocked || _forcedForActivation) return;
    _forcedForActivation = true;
    _fetch();
  }

  void _tick() {
    if (_blocked || !_active) return;
    if (_loading) {
      // 请求可能挂在慢网络上；码一到 30 秒就要撤下，不等着请求返回才重建。
      if (_codeExpired && mounted) setState(() {});
      return;
    }
    if (_codeExpired && !_forcedForActivation) {
      _forceRefreshOnce();
      return;
    }
    if (_countdown > 0) {
      if (mounted) setState(() => _countdown--);
      return;
    }
    _fetch();
  }

  Future<void> _fetch() async {
    if (_loading) return;
    _loading = true;
    await WakelockPlus.enable();
    if (mounted) setState(() {});
    try {
      final r = await (widget.fetcher?.call() ?? ApiClient.I.ecard());
      _data = r['data'] as Map<String, dynamic>?;
      if (_data != null) {
        _codeObtainedAt = _now;
        _forcedForActivation = false;
      }
      _err = null;
      _countdown = ecardCountdownSeconds(
        asInt(_data?['refresh']),
        interval: AppState.I.ecardRefreshSeconds,
      );
      // 桌面卡片只同步余额，动态码不进桌面。
      final homeWidget = PluginRegistry.I.capability<HomeWidgetCapability>(
        PluginIds.homeWidget,
      );
      final balance = asDouble(_data?['card_balance']);
      if (homeWidget != null && balance != null) {
        unawaited(homeWidget.syncEcard(balance: balance.toStringAsFixed(2)));
      }
    } catch (e) {
      _err = e is ApiError ? e.message : e.toString();
      _countdown = AppState.I.ecardRefreshSeconds;
    } finally {
      _loading = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.activeTab?.removeListener(_onTabChanged);
    PluginRegistry.I.removeListener(_onRegistryChanged);
    AppState.I.removeListener(_onSettingsChanged);
    _ticker?.cancel();
    WakelockPlus.disable();
    super.dispose();
  }

  /// 拦截态卡片：二维码区换成引导，本页不请求任何付款码数据。
  Widget _blockedCard() => AppCard(
    child: Column(
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: Capsule(ec('page.cardTitle'), color: SemColors.textMuted),
        ),
        const SizedBox(height: 14),
        // 引导占二维码原位：至少 220×220，内容更高时让框长高，不裁不溢出。
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 220, minHeight: 220),
          child: Center(
            child: _risk!.blockedNotice(
              context,
              feature: ec('page.blockedFeature'),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          ec('page.blockedHint'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: SemColors.textMuted),
        ),
      ],
    ),
  );

  Widget _qr() {
    final d = _data;
    if (d == null) return const SizedBox.shrink();
    final img = d['image'] as String?;
    final code = (d['code'] as String?) ?? '';
    if (img != null && img.isNotEmpty) {
      try {
        // 兼容 dataURI 前缀（data:image/png;base64,xxx）。
        final b64 = img.contains(',') ? img.split(',').last : img;
        final bytes = base64Decode(b64);
        if (bytes.length > 64) {
          return Image.memory(
            bytes,
            gaplessPlayback: true,
            fit: BoxFit.contain,
          );
        }
      } catch (_) {}
    }
    if (code.isNotEmpty) {
      // 透明底交给下方 _qrPlate。
      return QrImageView(
        data: code,
        size: 220,
        backgroundColor: Colors.transparent,
      );
    }
    return SizedBox(
      width: 220,
      height: 220,
      child: Center(child: Text(ec('page.qrFailed'))),
    );
  }

  /// 二维码底板：浅色不画白底，深色垫圆角白底（否则深色模块无法辨认）。
  Widget _qrPlate(Widget child) => QrPlate(child: child);

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：悬浮玻璃顶栏开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 先算顶栏留白：body 里的 MediaQuery 已扣掉状态栏。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(ec('page.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: LoginGate(
              child: Center(
                child: SingleChildScrollView(
                  // 顶部让出悬浮顶栏，底部让出玻璃浮层底栏。
                  padding: EdgeInsets.fromLTRB(
                    20,
                    20 + topInset,
                    20,
                    20 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      children: [
                        // 拦截 / 失败 / 正常三张卡片切换走统一高度过渡：顶部锚定，内容不上下漂移。
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: _blocked
                              ? _blockedCard()
                              : (_err != null && _data == null
                                    ? _errorCard()
                                    : _codeCard()),
                        ),
                        const SizedBox(height: 12),
                        // 只读消费明细始终可查：即使付款码被风险提醒拦下，也不生成或展示付款码。
                        OutlinedButton.icon(
                          key: const ValueKey('ecard-bills-entry'),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const EcardBillsPage(),
                            ),
                          ),
                          icon: const Icon(
                            Icons.receipt_long_outlined,
                            size: 18,
                          ),
                          label: Text(ec('bills.entry')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 充值：二级页选金额，下单成功后由内核 WebView 打开支付宝收银台；
  /// 从二级页回来（不论付没付）都重新取一次余额。
  Future<void> _openRecharge() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            EcardRechargePage(balance: asDouble(_data?['card_balance'])),
      ),
    );
    if (changed == true && mounted) _fetch();
  }

  /// 正常态：动态码 + 余额 + 倒计时 + 立即刷新。
  Widget _codeCard() {
    final balance = asDouble(_data?['card_balance']);
    return AppCard(
      child: Column(
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: Capsule(ec('page.cardTitle'), color: SemColors.success),
          ),
          const SizedBox(height: 14),
          if (_data == null)
            const SizedBox(
              width: 220,
              height: 220,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_codeExpired)
            SizedBox(
              key: const ValueKey('ecard-code-expired'),
              width: 220,
              height: 220,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_loading)
                      const CircularProgressIndicator()
                    else
                      Icon(
                        Icons.timer_off_outlined,
                        size: 38,
                        color: SemColors.textMuted,
                      ),
                    const SizedBox(height: 12),
                    Text(
                      _loading
                          ? ec('action.refreshing')
                          : (_err ?? ec('page.codeExpired')),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: SemColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            _qrPlate(_qr()),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                ec('page.balanceLabel'),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
              Text(
                balance == null ? '—' : '¥${balance.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: SemColors.textPrimary,
                ),
              ),
              const SizedBox(width: 14),
              Text(
                _loading
                    ? ec('action.refreshing')
                    : ec('page.secondsLeft', [_countdown]),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton(
                onPressed: _loading ? null : _fetch,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(color: SemColors.border),
                  foregroundColor: SemColors.textSecondary,
                ),
                child: Text(
                  _loading ? ec('action.refreshing') : ec('action.refreshNow'),
                ),
              ),
              // 充值走校付宝的支付宝 H5 下单（本机直连，两种模式都有）；演示模式不发起真实请求。
              if (!AppState.I.demo) ...[
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _loading ? null : _openRecharge,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(ec('action.recharge')),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            ec('page.cardHint'),
            style: TextStyle(fontSize: 11, color: SemColors.textMuted),
          ),
        ],
      ),
    );
  }

  /// 取码失败且还没有任何数据时的兜底：错误提示 + 重试。
  Widget _errorCard() => Column(
    children: [
      Icon(Icons.error_outline, size: 44, color: SemColors.danger),
      const SizedBox(height: 10),
      Text(_err!, textAlign: TextAlign.center),
      const SizedBox(height: 14),
      FilledButton.tonal(onPressed: _fetch, child: Text(ec('page.retry'))),
    ],
  );
}
