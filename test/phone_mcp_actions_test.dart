import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/phone_mcp_writes.dart';
import 'package:campus_service/plugins/bootstrap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_evaluate/evaluate_mcp.dart';
import 'package:plugin_evaluate/plugin_evaluate.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Evaluation extends EvaluateApi {
  _Evaluation()
    : super(session: EvaluateSession(fallbackBase: 'https://invalid.example'));
  int posts = 0;
  bool verified = true;
  @override
  Future<List<EvalTarget>> fetchTargets() async => [
    EvalTarget(
      jxbId: 'private-class',
      kchId: 'private-course',
      jghId: 'private-token',
      sfcjlrjs: '1',
      tjzt: posts > 0 && verified ? '1' : '-1',
      course: '高数',
      teacher: '张老师',
      className: '一班',
    ),
  ];
  @override
  Future<EvalForm> fetchForm(EvalTarget target) async => const EvalForm(
    jxbId: 'private-class',
    kchId: 'private-course',
    jghId: 'private-id',
    xsdm: '01',
    ztpjbl: '',
    jszdpjbl: '',
    xykzpjbl: '',
    commentMax: 10,
    models: [
      EvalModel(
        id: 'm',
        name: '题目',
        pjdxdm: '',
        fxzgf: '',
        savedId: '',
        groups: [
          EvalGroup(
            id: 'g',
            title: '内容',
            weight: 1,
            items: [
              EvalItem(
                id: 'i',
                text: '课堂讲解',
                required: true,
                min: 10,
                max: 100,
                gradeCodeId: '',
                templateCodeId: '',
              ),
            ],
          ),
        ],
      ),
    ],
  );
  @override
  Future<String> precheck(EvalForm form, double total) async => '';
  @override
  Future<String> submitForm(
    EvalForm form,
    Map<String, double> scores, {
    String comment = '',
  }) async {
    posts++;
    expect(scores, {'i': 85.0});
    expect(comment, '有帮助');
    return 'ok';
  }
}

void main() {
  final original = PluginRegistry.I;
  late PhoneMcpWrites writes;
  late CampusWriteRefs refs;
  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    AppState.I
      ..mode = AppMode.server
      ..token = 'test'
      ..demo = false;
    PluginRegistry.I = buildAppRegistry();
    refs = CampusWriteRefs();
    writes = PhoneMcpWrites(
      PluginRegistry.I,
      CampusWrite.values.toSet(),
      (_, _) async => true,
    );
    ApiClient.I.invalidateSnapshot();
  });
  tearDown(() async {
    PluginRegistry.I = original;
    await CampusDirect.I.disconnect();
    AppState.I
      ..token = null
      ..serverUrl = ''
      ..school = SchoolProfile.sit()
      ..creds = CampusCreds();
    ApiClient.I.invalidateSnapshot();
  });
  Matcher error(String code) =>
      throwsA(isA<CampusReadError>().having((e) => e.code, 'code', code));

  test('评教不返回内部标识，核对每题分数并复查同一教师的提交状态', () async {
    final api = _Evaluation();
    final list = await lookupEvaluation({}, refs, client: api);
    final form = await lookupEvaluation(
      {'targetRef': list['targets'].first['targetRef']},
      refs,
      client: api,
    );
    expect(jsonEncode([list, form]), isNot(contains('private-')));
    Future<CampusWritePlan> prepare(int score) => prepareEvaluation(
      {
        'formRef': form['formRef'],
        'scores': [score],
        'comment': '有帮助',
      },
      refs,
      client: api,
    );
    await expectLater(prepare(5), error('invalid_arguments'));
    final plan = await prepare(85);
    expect(plan.summary, contains('张老师'));
    expect(plan.summary, contains('课堂讲解  85'));
    expect(api.posts, 0);
    expect((await plan.submit(() {}))['status'], 'submitted');
    await expectLater(prepare(85), error('already_submitted'));
    expect(api.posts, 1);
    final unverified = _Evaluation()..verified = false;
    final unconfirmed = await prepareEvaluation(
      {
        'formRef': form['formRef'],
        'scores': [85],
        'comment': '有帮助',
      },
      refs,
      client: unverified,
    );
    await expectLater(
      unconfirmed.submit(() {}),
      error('write_outcome_uncertain'),
    );
    expect(unverified.posts, 1);
  });

  test('模拟校付宝受风险提醒拦截，授权后只扣款一次且不返回宿舍和余额', () async {
    final mock = MockCampusServer.instance;
    await mock.start();
    addTearDown(mock.stop);
    AppState.I
      ..serverUrl = ''
      ..school = mock.profile()
      ..creds = (CampusCreds()
        ..studentId = MockCampusServer.studentId
        ..payPassword = MockCampusServer.payPassword
        ..realName = MockCampusServer.realName
        ..dorm = MockCampusServer.dorm);
    Future<CampusJson> pay() => writes.call(
      PhoneWriteTool.recharge,
      {'amount': 10.25},
      refs,
      () => true,
    );
    await expectLater(pay(), error('risk_blocked'));
    expect(mock.debugRequests, isEmpty);
    await PluginRegistry.I.disable(PluginIds.risk);
    // 校付宝已生成订单但还没发出扣款时，停止连接应阻止 balancepay。
    await expectLater(
      writes.call(
        PhoneWriteTool.recharge,
        {'amount': 10.25},
        refs,
        () => !mock.debugRequests.any((s) => s.endsWith('/buyelectrityinit')),
      ),
      error('unavailable'),
    );
    expect(mock.debugRequests.where((s) => s.endsWith('/balancepay')), isEmpty);
    expect(await pay(), {'status': 'recharged', 'amount': 10.25});
    expect(
      mock.debugRequests.where((s) => s.endsWith('/balancepay')),
      hasLength(1),
    );
    expect((await CampusToolData.electricity())['balance'], 33.70);
  });

  test('服务器报名从活动名称解析 ID，已报名不发送，202 和 503 都不重试', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    AppState.I.serverUrl = 'http://127.0.0.1:${server.port}';
    var signed = true;
    var status = 202;
    var posts = 0;
    server.listen((req) async {
      await req.drain<void>();
      final response = req.response;
      response.headers.contentType = ContentType.json;
      if (req.uri.path.endsWith('/signup')) {
        posts++;
        response.statusCode = status;
        response.write(
          jsonEncode({
            'ok': true,
            'data': {'instance_id': 'private'},
          }),
        );
      } else if (req.uri.path.endsWith('/activities')) {
        response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'activities': [
                {'id': 'a1', 'name': '讲座', 'start': '14:00'},
                {'id': 'a2', 'name': '讲座', 'start': '16:00'},
              ],
            },
          }),
        );
      } else if (req.uri.path.endsWith('/a1')) {
        response.write(
          jsonEncode({
            'ok': true,
            'data': {'id': 'a1', 'signed': signed},
          }),
        );
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
    Future<CampusJson> signup({bool specific = true}) => writes.call(
      PhoneWriteTool.signup,
      {'name': '讲座', if (specific) 'start': '14:00'},
      refs,
      () => true,
    );
    await expectLater(signup(specific: false), error('activity_not_unique'));
    await expectLater(signup(), error('signup_unavailable'));
    expect(posts, 0);
    signed = false;
    await expectLater(signup(), error('write_rejected'));
    expect(posts, 1);
    status = 503;
    await expectLater(signup(), error('write_outcome_uncertain'));
    expect(posts, 2);
    status = 200;
    expect(await signup(), {'status': 'submitted'});
    expect(posts, 3);
  });
}
