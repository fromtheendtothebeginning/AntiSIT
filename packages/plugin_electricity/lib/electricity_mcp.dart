import 'package:campus_core/campus_core.dart';

import 'electricity_text.dart';

Future<CampusWritePlan> prepareElectricityRecharge(
  CampusJson args,
  CampusWriteRefs refs,
) async {
  final amount = args['amount'] as num;
  final min = PluginConfig.doubleOf(kElectricityTextId, 'recharge.min', 0.01);
  final max = PluginConfig.doubleOf(kElectricityTextId, 'recharge.max', 500);
  if (!amount.isFinite ||
      amount < min ||
      amount > max ||
      double.parse(amount.toStringAsFixed(2)) != amount) {
    throw const CampusReadError('invalid_arguments');
  }
  final state = AppState.I;
  final dorm = state.creds.dorm.trim();
  void check() {
    if (state.demo) throw const CampusReadError('demo_mode');
    if (PluginRegistry.I.capability<RiskNoticeCapability>(PluginIds.risk) !=
        null) {
      throw const CampusReadError('risk_blocked');
    }
    if (dorm.isEmpty ||
        state.creds.dorm.trim() != dorm ||
        state.creds.payPassword.isEmpty ||
        state.creds.studentId.trim().isEmpty) {
      throw const CampusReadError('payment_setup_required');
    }
  }

  check();
  final summary = '宿舍 $dorm\n将从校园卡扣款 ${amount.toStringAsFixed(2)} 元。';
  return CampusWritePlan(summary, (checkActive) async {
    check();
    final result = await ApiClient.I.electricityRecharge(
      amount,
      beforeSubmit: checkActive,
    );
    if (result['ok'] != true) {
      throw const CampusReadError('write_outcome_uncertain');
    }
    return {'status': 'recharged', 'amount': amount};
  });
}
