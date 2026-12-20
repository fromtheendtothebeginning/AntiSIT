import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_grab_manager.dart';
import 'package:plugin_course_select/course_select_models.dart';
import 'package:plugin_course_select/course_select_text.dart';

/// 管理器本身不依赖页面：用可控网关验证预检并发、单笔在途、重试节奏和停止安全。
class _FakeGateway implements CourseGrabGateway {
  int selectedCalls = 0;
  int sectionCalls = 0;
  int submitCalls = 0;
  int inFlight = 0;
  int maxInFlight = 0;
  final List<String> events = [];
  final List<String> submitTokens = [];
  final List<Completer<CourseSelectResult>> submits = [];
  final List<CourseSelectResult?> script = [];
  final List<List<CoursePlanEntry>> nextSelected = [];
  CourseSelectResult? fallback;
  Completer<void>? selectedGate;
  Completer<void>? sectionsGate;
  void Function(CourseOffer, CourseSection)? onSubmit;
  List<CoursePlanEntry> selectedEntries = [];

  @override
  Future<SelectionSnapshot> selected(List<CourseScope> scopes) async {
    selectedCalls++;
    events.add('selected');
    final gate = selectedGate;
    if (gate != null) await gate.future;
    final entries = nextSelected.isNotEmpty
        ? nextSelected.removeAt(0)
        : selectedEntries;
    return SelectionSnapshot(entries: entries, complete: true);
  }

  @override
  Future<List<CourseSection>> sections(CourseOffer offer) async {
    sectionCalls++;
    events.add('sections:${offer.name}');
    final gate = sectionsGate;
    if (gate != null) await gate.future;
    return [
      _section(
        offer.id,
        'JXB-${offer.id}',
        offerName: offer.name,
        time: offer.time,
        token: 'FRESH-${offer.id}-$sectionCalls',
      ),
    ];
  }

  @override
  Future<List<CourseSubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  ) async => const [];

  @override
  Future<CourseSelectResult> submit(
    CourseOffer offer,
    CourseSection section, {
    required List<String> subClassTokens,
  }) {
    final index = submitCalls++;
    events.add('submit:${offer.name}');
    submitTokens.add(section.selectionId);
    onSubmit?.call(offer, section);
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    final c = Completer<CourseSelectResult>();
    submits.add(c);
    final planned = index < script.length ? script[index] : null;
    if (planned != null) {
      c.complete(planned);
    } else if (fallback != null) {
      c.complete(fallback);
    }
    return c.future.whenComplete(() => inFlight--);
  }
}

CourseScope _scope() => const CourseScope(id: 'S1', name: '主修', params: {});

CourseOffer _offer(String id, String name, {String time = '周一1-2节'}) =>
    CourseOffer(
      id: id,
      name: name,
      teacher: '李老师',
      time: time,
      location: 'A101',
      credit: '4.0',
      capacity: 60,
      selected: 0,
      scopeId: 'S1',
      raw: const {},
    );

CourseSection _section(
  String courseId,
  String id, {
  String offerName = '',
  String time = '周一1-2节',
  String token = 'INITIAL',
}) => CourseSection(
  id: id,
  courseId: courseId,
  name: '${offerName.isEmpty ? courseId : offerName}01班',
  teacher: '李老师',
  time: time,
  location: 'A101',
  capacity: 60,
  selected: 0,
  raw: {'do_jxb_id': token},
);

CourseGrabTarget _target(String id, String name, {String time = '周一1-2节'}) {
  final scope = _scope();
  final offer = _offer(id, name, time: time);
  final section = _section(id, 'JXB-$id', time: time);
  return CourseGrabTarget(
    scope: scope,
    offer: offer,
    section: section,
    entry: targetPlanEntry(scope, offer, section),
  );
}

Future<void> _until(bool Function() done, {int timeoutMs = 2000}) async {
  final sw = Stopwatch()..start();
  while (!done()) {
    if (sw.elapsedMilliseconds > timeoutMs) {
      fail('等待条件超时（${sw.elapsedMilliseconds}ms）');
    }
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await PluginI18n.load(kCourseSelectTextId);
  });

  late _FakeGateway gateway;
  late CourseGrabManager manager;
  late String account;

  setUp(() {
    gateway = _FakeGateway();
    account = 'account-A';
    manager = CourseGrabManager(
      gateway: gateway,
      intervalMs: 40,
      maxAttempts: 5,
      accountKey: () => account,
    );
  });

  tearDown(() async {
    manager.stopAll();
    manager.dispose();
  });

  test('首次尝试并行核对已选与准备目标，立即提交一次且不复用旧令牌', () async {
    gateway.selectedGate = Completer<void>();
    gateway.sectionsGate = Completer<void>();
    manager.dispose();
    manager = CourseGrabManager(
      gateway: gateway,
      intervalMs: 1000,
      maxAttempts: 1,
      accountKey: () => account,
    );
    gateway.script.add(const CourseSelectResult(CourseSelectStatus.success));
    final sw = Stopwatch()..start();
    final job = manager.enqueue(_target('A', '高等数学'), [_scope()])!;
    await _until(() => gateway.selectedCalls == 1 && gateway.sectionCalls == 1);
    expect(gateway.submitCalls, 0, reason: '两项前置读取未完成前不能提交');
    gateway.selectedGate!.complete();
    gateway.sectionsGate!.complete();
    await _until(() => gateway.submitCalls == 1);
    expect(sw.elapsedMilliseconds, lessThan(800), reason: '首次尝试不等待重试间隔');
    expect(gateway.submitTokens.single, isNot('INITIAL'));
    expect(gateway.submitTokens.single, startsWith('FRESH-A-'));
    await _until(() => job.isTerminal);
    expect(job.status, CourseGrabJobStatus.succeeded);
    expect(gateway.maxInFlight, 1);
  });

  test('满员重试按提交起点计间隔，每次重新读教学班并换新令牌', () async {
    manager.dispose();
    manager = CourseGrabManager(
      gateway: gateway,
      intervalMs: 70,
      maxAttempts: 5,
      accountKey: () => account,
    );
    gateway.script.addAll(const [
      CourseSelectResult(CourseSelectStatus.noCapacity, '满员'),
      CourseSelectResult(CourseSelectStatus.noCapacity, '满员'),
      CourseSelectResult(CourseSelectStatus.success),
    ]);
    final starts = <int>[];
    gateway.onSubmit = (_, _) =>
        starts.add(DateTime.now().millisecondsSinceEpoch);
    final job = manager.enqueue(_target('A', '高等数学'), [_scope()])!;
    await _until(() => job.isTerminal);
    expect(job.status, CourseGrabJobStatus.succeeded);
    expect(job.attempt, 3);
    expect(gateway.submitTokens.length, 3);
    expect(gateway.submitTokens.toSet().length, 3);
    expect(gateway.sectionCalls, 3);
    expect(gateway.selectedCalls, 2, reason: '重试不重读已选；仅首检和成功校验');
    for (var i = 1; i < starts.length; i++) {
      expect(starts[i] - starts[i - 1], greaterThanOrEqualTo(65));
    }
  });

  test('两个目标按公平写锁轮流提交，同一时间只有一笔在途', () async {
    manager.dispose();
    manager = CourseGrabManager(
      gateway: gateway,
      intervalMs: 180,
      maxAttempts: 5,
      accountKey: () => account,
    );
    final a = manager.enqueue(_target('A', '高等数学'), [_scope()])!;
    final b = manager.enqueue(_target('B', '大学英语', time: '周二3-4节'), [
      _scope(),
    ])!;
    await _until(() => gateway.submitCalls == 1);
    expect(gateway.events, ['selected', 'sections:高等数学', 'submit:高等数学']);
    expect(gateway.maxInFlight, 1);
    gateway.submits[0].complete(
      const CourseSelectResult(CourseSelectStatus.noCapacity, '满员'),
    );
    // A 进入重试等待，不占锁；B 不必等 A 的间隔就能提交。
    await _until(() => gateway.submitCalls == 2);
    expect(gateway.events.sublist(3), [
      'selected',
      'sections:大学英语',
      'submit:大学英语',
    ]);
    expect(gateway.submitCalls, 2, reason: 'B 完成前不能开始 A 的下一笔');
    expect(gateway.maxInFlight, 1);
    gateway.submits[1].complete(
      const CourseSelectResult(CourseSelectStatus.success),
    );
    await _until(() => gateway.submitCalls == 3);
    expect(gateway.events.last, 'submit:高等数学');
    gateway.submits[2].complete(
      const CourseSelectResult(CourseSelectStatus.success),
    );
    await _until(() => a.isTerminal && b.isTerminal);
    expect(a.status, CourseGrabJobStatus.succeeded);
    expect(b.status, CourseGrabJobStatus.succeeded);
    expect(gateway.maxInFlight, 1);
  });

  test('结果不确定立即停止且不自动重试；次数保险丝按目标生效', () async {
    manager.dispose();
    manager = CourseGrabManager(
      gateway: gateway,
      intervalMs: 15,
      maxAttempts: 3,
      accountKey: () => account,
    );
    gateway.fallback = const CourseSelectResult(
      CourseSelectStatus.noCapacity,
      '满员',
    );
    gateway.script.add(
      const CourseSelectResult(CourseSelectStatus.unknown, 'backend 502'),
    );
    final first = manager.enqueue(_target('A', '高等数学'), [_scope()])!;
    await _until(() => first.isTerminal);
    expect(first.status, CourseGrabJobStatus.uncertain);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(gateway.submitCalls, 1);
    expect(gateway.selectedCalls, 2, reason: '不确定后只核对一次已选，不再提交');

    gateway.script.clear();
    gateway.fallback = const CourseSelectResult(
      CourseSelectStatus.noCapacity,
      '满员',
    );
    final second = manager.enqueue(_target('B', '大学英语'), [_scope()])!;
    await _until(() => second.isTerminal);
    expect(second.status, CourseGrabJobStatus.failed);
    expect(second.attempt, 3);
    expect(gateway.submitCalls, 4);
  });

  test('提交在途时停止只记停止意图，等结果返回后不再提交', () async {
    final job = manager.enqueue(_target('A', '高等数学'), [_scope()])!;
    await _until(() => gateway.submitCalls == 1);
    gateway.script.add(
      const CourseSelectResult(CourseSelectStatus.noCapacity, '满员'),
    );
    // 这一笔由测试手动控制；先让停止发生在结果之前。
    manager.stopJob(job);
    expect(job.isActive, isTrue);
    expect(job.stopRequested, isTrue);
    expect(job.status, CourseGrabJobStatus.submitting);
    gateway.submits[0].complete(
      const CourseSelectResult(CourseSelectStatus.noCapacity, '满员'),
    );
    await _until(() => job.isTerminal);
    expect(job.status, CourseGrabJobStatus.stopped);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(gateway.submitCalls, 1);
  });

  test('账号切换后等待中的任务不会继续提交', () async {
    gateway.fallback = const CourseSelectResult(
      CourseSelectStatus.noCapacity,
      '满员',
    );
    gateway.onSubmit = (_, _) => account = 'account-B';
    final job = manager.enqueue(_target('A', '高等数学'), [_scope()])!;
    await _until(() => job.isTerminal);
    expect(job.status, CourseGrabJobStatus.stopped);
    expect(gateway.submitCalls, 1);
    expect(job.message, contains('账号'));
  });

  test('成功后核对附带课程，并停掉与新已选时间冲突的其他后台目标', () async {
    final a = _target('A', '高等数学');
    final b = _target('B', '大学英语', time: '周二3-4节');
    final cOffer = _offer('C', '大学物理', time: '周二3-4节');
    final cSection = _section('C', 'JXB-C', time: '周二3-4节');
    final selectedA = targetPlanEntry(a.scope, a.offer, _section('A', 'JXB-A'));
    final attached = targetPlanEntry(a.scope, cOffer, cSection);
    final ja = manager.enqueue(a, [_scope()])!;
    await _until(() => gateway.submitCalls == 1);
    final jb = manager.enqueue(b, [_scope()])!;
    gateway.nextSelected.add([selectedA, attached]);
    gateway.submits[0].complete(
      const CourseSelectResult(CourseSelectStatus.success),
    );
    await _until(() => ja.isTerminal && jb.isTerminal);
    expect(ja.status, CourseGrabJobStatus.succeeded);
    expect(ja.message, contains('大学物理'));
    expect(ja.message, contains('附带'));
    expect(jb.status, CourseGrabJobStatus.stopped);
    expect(jb.message, contains('时间冲突'));
    expect(gateway.submitCalls, 1, reason: '冲突目标尚未提交就被停掉');
  });
}
