import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/foundation.dart';

import 'course_select_models.dart';
import 'course_select_text.dart';

/// 后台任务的执行状态。成功/失败/需确认/已停止都是终态，不再自动提交。
enum CourseGrabJobStatus {
  queued,
  preparing,
  submitting,
  waiting,
  verifying,
  succeeded,
  failed,
  uncertain,
  stopped,
}

/// 抢课管理器用到的只读教务能力；测试可替换成不联网的假实现。
abstract class CourseGrabGateway {
  Future<SelectionSnapshot> selected(List<CourseScope> scopes);
  Future<List<CourseSection>> sections(CourseOffer offer);
  Future<List<CourseSubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  );
  Future<CourseSelectResult> submit(
    CourseOffer offer,
    CourseSection section, {
    required List<String> subClassTokens,
  });
}

class ApiCourseGrabGateway implements CourseGrabGateway {
  const ApiCourseGrabGateway();

  @override
  Future<SelectionSnapshot> selected(List<CourseScope> scopes) =>
      loadSelectionSnapshot(scopes, force: true);

  @override
  Future<List<CourseSection>> sections(CourseOffer offer) =>
      ApiClient.I.courseSections(offer, force: true);

  @override
  Future<List<CourseSubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  ) => ApiClient.I.subClassGroups(offer, section);

  @override
  Future<CourseSelectResult> submit(
    CourseOffer offer,
    CourseSection section, {
    required List<String> subClassTokens,
  }) =>
      ApiClient.I.selectCourse(offer, section, subClassTokens: subClassTokens);
}

/// 一个后台目标自己的状态。UI 只读它，提交循环和凭据都由管理器私有持有。
class CourseGrabJob {
  CourseGrabJob({
    required this.id,
    required this.target,
    required this.scopes,
    required this.accountKey,
  });

  final String id;
  final List<CourseScope> scopes;
  final String accountKey;
  CourseGrabTarget target;

  CourseGrabJobStatus status = CourseGrabJobStatus.queued;
  int attempt = 0;
  int maxAttempts = 0;
  String message = '';
  String? resultText;
  DateTime? enqueuedAt = DateTime.now();
  DateTime? submitStartedAt;
  DateTime? finishedAt;
  DateTime? nextAttemptAt;
  bool stopRequested = false;
  Completer<void>? wake;

  bool get isTerminal =>
      status == CourseGrabJobStatus.succeeded ||
      status == CourseGrabJobStatus.failed ||
      status == CourseGrabJobStatus.uncertain ||
      status == CourseGrabJobStatus.stopped;

  bool get isActive => !isTerminal;

  bool get isSuccess => status == CourseGrabJobStatus.succeeded;

  String get sectionLabel => target.section.name.isEmpty
      ? crs('grab.defaultSection')
      : target.section.name;

  String get sectionSuffix => target.section.name.isEmpty
      ? ''
      : crs('grab.sectionSuffix', [target.section.name]);
}

/// 会话级抢课引擎：任务不依赖页面，切页/重开仍继续；同一账号的每次提交
/// 仍然一次只有一个在途结果、一个目标一次只提交一个 POST。
class CourseGrabManager extends ChangeNotifier {
  CourseGrabManager({
    CourseGrabGateway gateway = const ApiCourseGrabGateway(),
    int? intervalMs,
    int? maxAttempts,
    String Function()? accountKey,
    DateTime Function()? now,
  }) : _gateway = gateway,
       _intervalMsOverride = intervalMs,
       _maxAttemptsOverride = maxAttempts,
       _accountKey = accountKey ?? _defaultAccountKey,
       _now = now ?? DateTime.now;

  static CourseGrabManager instance = CourseGrabManager();

  /// 仅测试替换：重置为新管理器，旧任务会先停止。
  @visibleForTesting
  static void resetForTest(CourseGrabManager manager) {
    instance.stopAll();
    instance.dispose();
    instance = manager;
  }

  final CourseGrabGateway _gateway;
  final int? _intervalMsOverride;
  final int? _maxAttemptsOverride;
  final String Function() _accountKey;
  final DateTime Function() _now;
  final List<CourseGrabJob> _jobs = [];
  final Map<String, List<CoursePlanEntry>> _lastSelected = {};
  Future<void> _writeTail = Future<void>.value();
  int _nextId = 0;
  bool _disposed = false;

  static const int _defaultIntervalMs = 250;
  static const int _defaultMaxAttempts = 120;

  List<CourseGrabJob> get jobs => List.unmodifiable(_jobs);
  List<CourseGrabJob> get activeJobs =>
      List.unmodifiable(_jobs.where((j) => j.isActive));
  List<CourseGrabJob> get finishedJobs =>
      List.unmodifiable(_jobs.where((j) => j.isTerminal));
  int get activeCount => _jobs.where((j) => j.isActive).length;
  String? get lastMessage => finishedJobs.isEmpty
      ? null
      : finishedJobs.reduce((a, b) {
          final at = a.finishedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bt = b.finishedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return bt.isAfter(at) ? b : a;
        }).message;

  int get _intervalMs =>
      _intervalMsOverride ??
      PluginConfig.intOf(
        kCourseSelectTextId,
        'grab.intervalMs',
        _defaultIntervalMs,
      );

  int get _maxAttempts =>
      _maxAttemptsOverride ??
      PluginConfig.intOf(
        kCourseSelectTextId,
        'grab.maxAttempts',
        _defaultMaxAttempts,
      );

  static String _defaultAccountKey() {
    final st = AppState.I;
    final cred = st.creds;
    final passwordMark = cred.password.isEmpty
        ? ''
        : '${cred.password.length}:${cred.password.hashCode}';
    return '${st.mode.name}|${st.serverUrl}|${st.school.name}|${st.school.jwxtBase}|${cred.studentId}|$passwordMark';
  }

  bool hasActiveCourse(CoursePlanEntry entry) => _jobs.any(
    (j) => j.isActive && sameCoursePlanCourse(j.target.entry, entry),
  );

  bool hasActiveSection(CoursePlanEntry entry) => _jobs.any(
    (j) =>
        j.isActive &&
        j.target.entry.sectionId.isNotEmpty &&
        j.target.entry.sectionId == entry.sectionId,
  );

  bool conflictsWithActive(CoursePlanEntry entry) => _jobs.any(
    (j) =>
        j.isActive &&
        conflictsForCourseEntry(entry, [j.target.entry]).isNotEmpty,
  );

  List<CourseGrabJob> activeForSection(CoursePlanEntry entry) => [
    for (final j in _jobs)
      if (j.isActive &&
          j.target.entry.sectionId.isNotEmpty &&
          j.target.entry.sectionId == entry.sectionId)
        j,
  ];

  List<CoursePlanEntry> get activeEntries =>
      List.unmodifiable(activeJobs.map((j) => j.target.entry));

  /// 加入一个后台目标。重复的同课程/同教学班或与在途目标冲突时返回 null，
  /// 由页面先展示原因；这里的判断不访问网络。
  CourseGrabJob? enqueue(CourseGrabTarget target, List<CourseScope> scopes) {
    if (_disposed || target.needsSubClassChoice) return null;
    for (final job in activeJobs) {
      if (sameCoursePlanCourse(job.target.entry, target.entry) ||
          conflictsForCourseEntry(target.entry, [
            job.target.entry,
          ]).isNotEmpty) {
        return null;
      }
    }
    final job = CourseGrabJob(
      id: 'grab-${++_nextId}',
      target: target,
      scopes: List.unmodifiable(scopes),
      accountKey: _accountKey(),
    )..maxAttempts = _maxAttempts;
    job.message = crs('grab.queued');
    _jobs.add(job);
    _notify();
    unawaited(_run(job));
    return job;
  }

  /// 新加入/已存在的任务结束后只保留最近一小段历史，避免页面长期累积。
  void clearFinished() {
    _jobs.removeWhere((j) => j.isTerminal);
    _notify();
  }

  void stopJob(CourseGrabJob job) {
    if (job.isTerminal || job.stopRequested) return;
    job.stopRequested = true;
    if (job.status != CourseGrabJobStatus.submitting &&
        job.status != CourseGrabJobStatus.verifying) {
      job.status = CourseGrabJobStatus.stopped;
      job.message = crs('grab.stopped');
      job.finishedAt = _now();
      job.nextAttemptAt = null;
      final wake = job.wake;
      if (wake != null && !wake.isCompleted) wake.complete();
    } else {
      job.message = crs('grab.stopping');
    }
    _notify();
  }

  void stopAll() {
    for (final job in activeJobs) {
      stopJob(job);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<T> _serialWrite<T>(Future<T> Function() action) {
    final completer = Completer<void>();
    final previous = _writeTail;
    _writeTail = completer.future;
    return () async {
      await previous;
      try {
        return await action();
      } finally {
        completer.complete();
      }
    }();
  }

  bool _stopBeforeSubmit(CourseGrabJob job) =>
      job.stopRequested || job.isTerminal;

  Future<void> _run(CourseGrabJob job) async {
    while (job.isActive) {
      if (job.attempt >= job.maxAttempts) {
        _finish(
          job,
          CourseGrabJobStatus.failed,
          crs('grab.maxAttempts', [job.maxAttempts]),
        );
        return;
      }
      if (_stopBeforeSubmit(job)) return;
      final action = await _serialWrite(() => _attempt(job));
      if (action != _GrabAction.retry || job.isTerminal) return;
      final started = job.submitStartedAt ?? _now();
      final elapsed = _now().difference(started).inMilliseconds;
      final wait = _intervalMs - elapsed;
      if (wait > 0) {
        await _waitForRetry(job, Duration(milliseconds: wait));
      }
      if (job.isTerminal || _stopBeforeSubmit(job)) return;
    }
  }

  Future<void> _waitForRetry(CourseGrabJob job, Duration duration) async {
    final wake = Completer<void>();
    job.wake = wake;
    final timer = Timer(duration, () {
      if (!wake.isCompleted) wake.complete();
    });
    await wake.future;
    timer.cancel();
    if (identical(job.wake, wake)) job.wake = null;
  }

  /// 取得写通道后的一整次尝试：预检/准备 → 一次 POST → 结果处理。
  /// 成功后也在通道内核对已选并协调其他任务，避免附带课程被同时重复选。
  Future<_GrabAction> _attempt(CourseGrabJob job) async {
    if (job.isTerminal || _stopBeforeSubmit(job)) return _GrabAction.stop;
    if (_accountKey() != job.accountKey) {
      _finish(job, CourseGrabJobStatus.stopped, crs('grab.accountChanged'));
      return _GrabAction.stop;
    }
    job.status = CourseGrabJobStatus.preparing;
    job.message = crs('grab.preparingTarget', [job.target.entry.name]);
    job.nextAttemptAt = null;
    _notify();
    try {
      if (job.attempt == 0) {
        final results = await Future.wait<Object>([
          _gateway.selected(job.scopes),
          _prepareTarget(job.target),
        ]);
        final snap = results[0] as SelectionSnapshot;
        final prepared = results[1] as _PreparedTarget;
        _lastSelected[job.accountKey] = snap.entries;
        if (!snap.complete) {
          _finish(
            job,
            CourseGrabJobStatus.failed,
            crs('grab.selectionIncomplete', [snap.error ?? '']),
          );
          return _GrabAction.stop;
        }
        if (_stopBeforeSubmit(job)) {
          _markStopped(job);
          return _GrabAction.stop;
        }
        final already = matchSelectedCourse(snap.entries, job.target.entry);
        if (already != null) {
          _reconcile(job, snap.entries, alreadyName: job.target.entry.name);
          _finish(
            job,
            CourseGrabJobStatus.succeeded,
            crs('plan.alreadySelected', [job.target.entry.name]),
            result: crs('plan.alreadySelected', [job.target.entry.name]),
          );
          return _GrabAction.stop;
        }
        return _submitPrepared(job, prepared);
      }
      final prepared = await _prepareTarget(job.target);
      if (_stopBeforeSubmit(job)) {
        _markStopped(job);
        return _GrabAction.stop;
      }
      return _submitPrepared(job, prepared);
    } catch (e) {
      _finish(job, CourseGrabJobStatus.failed, _errorText(e));
      return _GrabAction.stop;
    }
  }

  Future<_GrabAction> _submitPrepared(
    CourseGrabJob job,
    _PreparedTarget prepared,
  ) async {
    if (_accountKey() != job.accountKey) {
      _finish(job, CourseGrabJobStatus.stopped, crs('grab.accountChanged'));
      return _GrabAction.stop;
    }
    if (_stopBeforeSubmit(job)) {
      _markStopped(job);
      return _GrabAction.stop;
    }
    job.target = prepared.target;
    job.attempt++;
    job.status = CourseGrabJobStatus.submitting;
    job.submitStartedAt = _now();
    job.message = crs('grab.attempting', [job.attempt]);
    _notify();
    CourseSelectResult result;
    try {
      result = await _gateway.submit(
        job.target.offer,
        job.target.section,
        subClassTokens: prepared.subClassTokens,
      );
    } catch (e) {
      final msg = _errorText(e);
      final uncertain = RegExp(
        crs('grab.uncertainPattern'),
        caseSensitive: false,
      ).hasMatch(msg);
      _finish(
        job,
        uncertain ? CourseGrabJobStatus.uncertain : CourseGrabJobStatus.failed,
        uncertain ? crs('grab.uncertainShort', [msg]) : msg,
      );
      await _bestEffortVerify(job);
      return _GrabAction.stop;
    }
    switch (result.status) {
      case CourseSelectStatus.noCapacity:
        if (job.stopRequested) {
          _markStopped(job);
          return _GrabAction.stop;
        }
        if (job.attempt >= job.maxAttempts) {
          _finish(
            job,
            CourseGrabJobStatus.failed,
            crs('grab.maxAttempts', [job.maxAttempts]),
          );
          return _GrabAction.stop;
        }
        job.status = CourseGrabJobStatus.waiting;
        job.nextAttemptAt = _now().add(Duration(milliseconds: _intervalMs));
        job.message = crs('grab.full', [
          job.attempt,
          result.message.isEmpty ? '' : '\n${result.message}',
        ]);
        _notify();
        return _GrabAction.retry;
      case CourseSelectStatus.success:
      case CourseSelectStatus.alreadySelected:
        await _afterSuccess(job, result);
        return _GrabAction.stop;
      case CourseSelectStatus.conflict:
      case CourseSelectStatus.creditLimit:
        _finish(
          job,
          CourseGrabJobStatus.failed,
          result.message.isEmpty ? crs('grab.rejected') : result.message,
        );
        await _bestEffortVerify(job);
        return _GrabAction.stop;
      case CourseSelectStatus.rejected:
        _finish(
          job,
          CourseGrabJobStatus.failed,
          result.message.isEmpty
              ? crs('grab.rejected')
              : crs('grab.schoolRejected', [result.message]),
        );
        await _bestEffortVerify(job);
        return _GrabAction.stop;
      case CourseSelectStatus.roundClosed:
        _finish(
          job,
          CourseGrabJobStatus.failed,
          result.message.isEmpty ? crs('grab.closed') : result.message,
        );
        return _GrabAction.stop;
      case CourseSelectStatus.needCaptcha:
        _finish(
          job,
          CourseGrabJobStatus.failed,
          result.message.isEmpty ? crs('grab.captcha') : result.message,
        );
        return _GrabAction.stop;
      case CourseSelectStatus.sessionExpired:
        _finish(job, CourseGrabJobStatus.failed, crs('grab.expired'));
        return _GrabAction.stop;
      case CourseSelectStatus.networkRetryable:
      case CourseSelectStatus.unknown:
        _finish(
          job,
          CourseGrabJobStatus.uncertain,
          crs('grab.uncertain', [
            result.message.isEmpty ? '' : '\n${result.message}',
          ]),
        );
        await _bestEffortVerify(job);
        return _GrabAction.stop;
    }
  }

  Future<void> _afterSuccess(
    CourseGrabJob job,
    CourseSelectResult result,
  ) async {
    job.status = CourseGrabJobStatus.verifying;
    job.message = crs('grab.verifying');
    _notify();
    final known = _lastSelected[job.accountKey] ?? const <CoursePlanEntry>[];
    final before = known.map(_identityOf).toSet();
    SelectionSnapshot? fresh;
    try {
      fresh = await _gateway.selected(job.scopes);
    } catch (_) {
      fresh = null;
    }
    final base = result.message.isEmpty ? crs('grab.success') : result.message;
    if (fresh == null || !fresh.complete) {
      final msg = crs('grab.verifyFailed', [base, fresh?.error ?? job.message]);
      _finish(job, CourseGrabJobStatus.succeeded, msg, result: base);
      return;
    }
    _lastSelected[job.accountKey] = fresh.entries;
    final extras = fresh.entries
        .where(
          (e) =>
              !before.contains(_identityOf(e)) &&
              e.sectionId != job.target.entry.sectionId &&
              e.sectionId != job.target.section.selectionId,
        )
        .map((e) => e.name)
        .toSet()
        .toList();
    _reconcile(job, fresh.entries);
    final extrasText = extras.isEmpty
        ? ''
        : '；${crs('grab.attached', [extras.join('、')])}';
    final msg = '$base：${job.target.entry.name}$extrasText';
    _finish(job, CourseGrabJobStatus.succeeded, msg, result: base);
  }

  Future<void> _bestEffortVerify(CourseGrabJob job) async {
    try {
      final fresh = await _gateway.selected(job.scopes);
      if (fresh.complete) {
        _lastSelected[job.accountKey] = fresh.entries;
        _reconcile(job, fresh.entries);
      }
    } catch (_) {
      // 结果已经记录下来；网络不可用时留待用户到已选课程核实，不重试写。
    }
  }

  /// 有新课选上/确认后，其他后台目标若变成重复或冲突就立即停下。
  void _reconcile(
    CourseGrabJob source,
    List<CoursePlanEntry> fresh, {
    String? alreadyName,
  }) {
    for (final other in _jobs) {
      if (identical(other, source) || !other.isActive) continue;
      final selectedMatch = matchSelectedCourse(fresh, other.target.entry);
      final conflicts = conflictsForCourseEntry(other.target.entry, fresh);
      if (selectedMatch == null && conflicts.isEmpty) continue;
      final reason = selectedMatch != null
          ? crs(
              sameCoursePlanSection(selectedMatch, other.target.entry)
                  ? 'plan.alreadySelected'
                  : 'plan.sameCourseSelected',
              [other.target.entry.name],
            )
          : crs('grab.backgroundConflict', [
              other.target.entry.name,
              alreadyName ?? source.target.entry.name,
            ]);
      other.stopRequested = true;
      final wake = other.wake;
      if (wake != null && !wake.isCompleted) wake.complete();
      _finish(other, CourseGrabJobStatus.stopped, reason);
    }
  }

  String _identityOf(CoursePlanEntry e) =>
      e.sectionId.isNotEmpty ? e.sectionId : e.key;

  String _errorText(Object e) => e is ApiError ? e.message : e.toString();

  void _markStopped(CourseGrabJob job) {
    job.stopRequested = true;
    job.status = CourseGrabJobStatus.stopped;
    job.message = crs('grab.stopped');
    job.finishedAt = _now();
    job.nextAttemptAt = null;
    _notify();
  }

  void _finish(
    CourseGrabJob job,
    CourseGrabJobStatus status,
    String message, {
    String? result,
  }) {
    // 已经停止/结束的任务不再被稍晚返回的异步结果覆盖。
    if (job.isTerminal) return;
    job.status = status;
    job.message = message;
    job.resultText = result ?? message;
    job.finishedAt = _now();
    job.nextAttemptAt = null;
    final wake = job.wake;
    if (wake != null && !wake.isCompleted) wake.complete();
    _notify();
  }

  Future<_PreparedTarget> _prepareTarget(CourseGrabTarget target) async {
    final list = await _gateway.sections(target.offer);
    CourseSection? fresh;
    for (final s in list) {
      if (s.id == target.section.id ||
          (target.section.selectionId.isNotEmpty &&
              s.selectionId == target.section.selectionId)) {
        fresh = s;
        break;
      }
    }
    if (fresh == null) throw ApiError(crs('grab.sectionGone'));
    final next = target.withSection(fresh);
    if (!fresh.hasSubClasses && target.subClasses.isEmpty) {
      return _PreparedTarget(next, const <String>[]);
    }
    if (!fresh.hasSubClasses) throw ApiError(crs('grab.subClassUnavailable'));
    if (target.subClasses.isEmpty) throw ApiError(crs('plan.missingSubClass'));
    final List<CourseSubClassGroup> groups;
    try {
      groups = await _gateway.subClassGroups(target.offer, fresh);
    } catch (e) {
      throw ApiError(crs('grab.subClassRefreshFailed', [_errorText(e)]));
    }
    final tokens = <String>[];
    final used = <String>{};
    for (final group in groups) {
      CourseSubClassChoice? choice;
      for (final c in target.subClasses) {
        if (c.xsdm == group.xsdm) {
          choice = c;
          break;
        }
      }
      if (choice == null) throw ApiError(crs('grab.subClassUnavailable'));
      CourseSubClassOption? option;
      for (final o in group.options) {
        if (o.jxbId == choice.jxbId) {
          option = o;
          break;
        }
      }
      if (option == null || option.doJxbId.trim().isEmpty) {
        throw ApiError(crs('grab.subClassUnavailable'));
      }
      tokens.add(option.doJxbId.trim());
      used.add('${group.xsdm}|${choice.jxbId}');
    }
    if (tokens.length != target.subClasses.length ||
        target.subClasses.any((c) => !used.contains('${c.xsdm}|${c.jxbId}'))) {
      throw ApiError(crs('grab.subClassUnavailable'));
    }
    return _PreparedTarget(next, List.unmodifiable(tokens));
  }

  @override
  void dispose() {
    _disposed = true;
    for (final job in _jobs) {
      final wake = job.wake;
      if (wake != null && !wake.isCompleted) wake.complete();
    }
    super.dispose();
  }
}

class _PreparedTarget {
  const _PreparedTarget(this.target, this.subClassTokens);

  final CourseGrabTarget target;
  final List<String> subClassTokens;
}

enum _GrabAction { retry, stop }
