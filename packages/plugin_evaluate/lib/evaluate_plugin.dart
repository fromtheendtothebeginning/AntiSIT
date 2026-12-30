import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'evaluate_page.dart';
import 'evaluate_api.dart';
import 'evaluate_model.dart';
import 'evaluate_session.dart';
import 'evaluate_text.dart';

/// 只查汇总，不进入会自动确认已读须知的页面流程。
Future<Map<String, Object?>> readEvaluationStatus(
  Map<String, dynamic> args,
) async {
  final state = AppState.I;
  final identity = CampusReadSession();
  final EvalSummary status;
  if (state.demo) {
    status = demoEvaluationSummary;
  } else {
    final session = EvaluateSession(fallbackBase: state.school.jwxtBase);
    session.adopt(await ApiClient.I.jwxtWebSession());
    final proxy = await ApiClient.I.serverWebProxy();
    if (!identity.isCurrent ||
        !session.hasCookies ||
        (!state.direct && proxy.isEmpty)) {
      throw const CampusReadError('unavailable');
    }
    status = await EvaluateApi(
      session: session,
      proxyUrl: proxy,
    ).fetchSummary();
  }
  return {
    'pending': status.pending,
    'saved': status.saved,
    'submitted': status.submitted,
  };
}

/// 学生评教（原生界面）：App 自己经校园代理连教务，逐位老师打分，协议细节见 [EvaluateApi]。
class EvaluatePlugin extends FeaturePlugin {
  const EvaluatePlugin();

  static const pluginId = 'evaluate';

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.evaluation: readEvaluationStatus,
  };

  @override
  String get id => pluginId;
  @override
  String get name => '学生评教'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => eva('plugin.description');

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kEvaluateTextId),
      PluginConfig.load(kEvaluateTextId),
    ]);
  }

  @override
  List<PluginTool> tools(PluginRegistry registry) {
    // 演示模式也给入口（假数据走一遍 UI）；真实提交 / 保存由页面自己拦截
    return [
      PluginTool(
        icon: Icons.rate_review_outlined,
        color: Colors.indigo,
        title: eva('page.title'),
        subtitle: () => eva('tool.subtitle'),
        open: () => const EvaluatePage(),
      ),
    ];
  }
}

/// 插件包入口：清单生成器按包名登记；EXCLUDE_EVALUATE 开关为真时整包被摇树丢掉。
const PluginBundle pluginBundle = PluginBundle(features: [EvaluatePlugin()]);
