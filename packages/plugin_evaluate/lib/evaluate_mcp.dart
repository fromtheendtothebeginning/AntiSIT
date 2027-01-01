import 'package:campus_core/campus_core.dart';

import 'evaluate_api.dart';
import 'evaluate_cache.dart';
import 'evaluate_model.dart';
import 'evaluate_session.dart';

Future<EvaluateApi> openEvaluationApi() async {
  final state = AppState.I;
  if (state.demo) throw const CampusReadError('demo_mode');
  final identity = CampusReadSession();
  final session = EvaluateSession(fallbackBase: state.school.jwxtBase);
  session.adopt(await ApiClient.I.jwxtWebSession());
  final proxy = await ApiClient.I.serverWebProxy();
  if (!identity.isCurrent ||
      !session.hasCookies ||
      (!state.direct && proxy.isEmpty)) {
    throw const CampusReadError('unavailable');
  }
  return EvaluateApi(session: session, proxyUrl: proxy);
}

// 列表中的教师令牌每次刷新都变，重新按学期、教学班、课程和教师精确匹配。
EvalTarget _match(List<EvalTarget> targets, EvalTarget target) {
  final matches = targets.where(
    (t) =>
        t.jxbId == target.jxbId &&
        t.kchId == target.kchId &&
        t.xsdm == target.xsdm &&
        t.teacher == target.teacher &&
        t.course == target.course &&
        t.xnm == target.xnm &&
        t.xqm == target.xqm,
  );
  if (matches.length != 1) throw const CampusReadError('evaluation_not_unique');
  return matches.single;
}

Future<(EvalTarget, EvalForm)> _loadForm(
  EvaluateApi api,
  EvalTarget original,
) async {
  final target = _match(await api.fetchTargets(), original);
  if (!target.pending && !target.saved) {
    throw const CampusReadError('already_submitted');
  }
  final form = await api.fetchForm(target);
  if (form.count == 0 ||
      form.jxbId != target.jxbId ||
      form.kchId != target.kchId ||
      form.jghId.isEmpty ||
      form.items.map((i) => i.id).toSet().length != form.count) {
    throw const CampusReadError('invalid_form');
  }
  return (target, form);
}

typedef _FormRef = (EvalTarget, EvalForm);

Future<CampusJson> lookupEvaluation(
  CampusJson args,
  CampusWriteRefs refs, {
  EvaluateApi? client,
}) async {
  final api = client ?? await openEvaluationApi();
  final key = args['targetRef'] as String?;
  if (key == null) {
    return {
      'targets': [
        for (final t in await api.fetchTargets())
          if (t.pending || t.saved)
            {
              'targetRef': refs.add(t),
              'course': t.course,
              'teacher': t.teacher,
              'className': t.className,
              'saved': t.saved,
            },
      ],
    };
  }
  final pair = await _loadForm(api, refs.resolve<EvalTarget>(key));
  final form = pair.$2;
  return {
    'formRef': refs.add(pair),
    'course': pair.$1.course,
    'teacher': pair.$1.teacher,
    'commentMax': form.commentMax,
    'items': [
      for (final item in form.items)
        {'text': item.title, 'min': item.min, 'max': item.max},
    ],
  };
}

Future<CampusWritePlan> prepareEvaluation(
  CampusJson args,
  CampusWriteRefs refs, {
  EvaluateApi? client,
}) async {
  final (original, previous) = refs.resolve<_FormRef>(args['formRef']);
  final api = client ?? await openEvaluationApi();
  final (target, form) = await _loadForm(api, original);
  final items = form.items.toList();
  final old = previous.items.toList();
  final values = args['scores'] as List;
  final comment = args['comment'] as String? ?? '';
  if (previous.jghId != form.jghId ||
      old.length != items.length ||
      values.length != items.length ||
      comment.length > form.commentMax) {
    throw const CampusReadError('invalid_form');
  }
  final scores = <String, double>{};
  final lines = <String>[
    '${target.course} · ${target.teacher}',
    target.className,
    '提交后不可撤销。',
  ];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    final score = values[i] as int;
    if (item.id != old[i].id ||
        item.text != old[i].text ||
        score < item.min ||
        score > item.max) {
      throw const CampusReadError('invalid_arguments');
    }
    scores[item.id] = score.toDouble();
    lines.add('${item.title}  $score');
  }
  if (comment.isNotEmpty) lines.add('评语\n$comment');
  if ((await api.precheck(form, form.total(scores))).isNotEmpty) {
    throw const CampusReadError('evaluation_blocked');
  }
  final identity = CampusReadSession();
  return CampusWritePlan(lines.join('\n'), (_) async {
    await api.submitForm(form, scores, comment: comment);
    // 正方可能静默丢弃提交，必须复查同一教师的状态。
    try {
      if (!_match(await api.fetchTargets(), target).submitted) {
        throw const CampusReadError('write_outcome_uncertain');
      }
    } catch (_) {
      throw const CampusReadError('write_outcome_uncertain');
    }
    if (identity.isCurrent) await EvaluationLocalScores.write(target, scores);
    return {'status': 'submitted'};
  });
}
