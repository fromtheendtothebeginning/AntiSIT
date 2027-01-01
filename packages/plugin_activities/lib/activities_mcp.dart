import 'package:campus_core/campus_core.dart';

import 'activities_state.dart';

Future<CampusWritePlan> prepareActivitySignup(
  CampusJson args,
  CampusWriteRefs refs,
) async {
  if (AppState.I.demo) throw const CampusReadError('demo_mode');
  final session = CampusReadSession();
  final data = await CampusToolData.activities();
  final matches = (data['activities'] as List)
      .whereType<CampusJson>()
      .where(
        (row) =>
            row['name'] == args['name'] &&
            (args['start'] == null || args['start'] == row['start']),
      )
      .toList();
  if (matches.length != 1) throw const CampusReadError('activity_not_unique');
  final row = matches.single;
  final id = row['id']?.toString() ?? '';
  if (!session.isCurrent || !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
    throw const CampusReadError('unavailable');
  }
  final detail = (await ApiClient.I.activityDetail(id))['data'] as CampusJson;
  final activity = {...row, ...detail};
  void check() {
    if (!session.isCurrent ||
        row['signed'] == true ||
        const {
          '2',
          '3',
          '4',
          '5',
          '6',
        }.contains('${activity['status_code'] ?? activity['hdbmzt']}') ||
        activity['signed'] == true ||
        (detail['id'] != null && detail['id'].toString() != id) ||
        isIneligibleSignup(activity) ||
        isFullSignup(activity) ||
        activityStateOf(activity) != ActivityState.signing) {
      throw const CampusReadError('signup_unavailable');
    }
  }

  check();
  final summary = [
    'name',
    'start',
    'host',
    'place',
  ].map((key) => activity[key]).whereType<String>().join('\n');
  return CampusWritePlan(summary, (checkActive) async {
    check();
    final result = await ApiClient.I.activitySignup(
      id,
      beforeSubmit: checkActive,
    );
    if (result['ok'] != true) {
      throw const CampusReadError('write_outcome_uncertain');
    }
    return {'status': 'submitted'};
  });
}
