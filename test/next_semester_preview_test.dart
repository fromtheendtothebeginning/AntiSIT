import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:plugin_course_select/next_semester_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await PluginI18n.load(kCourseSelectTextId);
  });

  test('按当前日期推算下学期：第一学期后是第二学期，第二学期后是下一学年第一学期', () {
    expect(nextSemesterAfter(DateTime(2026, 10, 1)), ('2026', '12'));
    expect(nextSemesterAfter(DateTime(2027, 1, 15)), ('2026', '12'));
    expect(nextSemesterAfter(DateTime(2027, 3, 1)), ('2027', '3'));
    expect(nextSemesterAfter(DateTime(2027, 8, 31)), ('2027', '3'));
  });

  Map<String, Object?> course(String name) => {
    'name': name,
    'place': 'A101',
    'teachers': '王老师',
    'code': 'K001',
    'clazz': '01班',
    'day': 0,
    'slotStart': 0,
    'slotEnd': 1,
  };

  test('读取下学期已发布课表并转为只读周预览，未发布周正常结束', () async {
    final calls = <String>[];
    final data = await loadNextSemesterPreview(
      now: DateTime(2026, 10, 1),
      readWeek: (xnm, xqm, week) async {
        calls.add('$xnm-$xqm-$week');
        if (week == 1) {
          return {
            'courses': [course('高等数学')],
          };
        }
        throw ApiError('这周没有课表');
      },
    );
    expect(calls, ['2026-12-1', '2026-12-2']);
    expect(data, isNotNull);
    expect(data!.title, '2026-2027学年第二学期课表');
    expect(data.weekCount, 1);
    expect(data.courses, hasLength(1));
    final c = data.courses.single;
    expect(c.name, '高等数学');
    expect(c.sectionName, '01班');
    expect(c.place, 'A101');
    expect(c.teachers, '王老师');
    expect(c.code, 'K001');
    expect(c.kind, 'official');
    expect(c.day, 0);
    expect(c.startSlot, 0);
    expect(c.endSlot, 1);
    expect(c.weeks, {1});
    expect(c.weeksInferred, isFalse);
  });

  test('课程从更晚周次开始时保留前面的空周与真实周次', () async {
    final calls = <int>[];
    final data = await loadNextSemesterPreview(
      now: DateTime(2027, 3, 1),
      readWeek: (xnm, xqm, week) async {
        expect((xnm, xqm), ('2027', '3'));
        calls.add(week);
        if (week == 1) return {'courses': <Object?>[]};
        if (week == 2) {
          return {
            'courses': [course('大学英语')],
          };
        }
        throw ApiError('这周没有课表');
      },
    );
    expect(calls, [1, 2, 3]);
    expect(data, isNotNull);
    expect(data!.title, '2027-2028学年第一学期课表');
    expect(data.weekCount, 2);
    expect(data.courses.single.name, '大学英语');
    expect(data.courses.single.weeks, {2});
  });

  test('下学期未发布时返回 null，不把空课表当成已发布', () async {
    final calls = <int>[];
    final data = await loadNextSemesterPreview(
      now: DateTime(2026, 10, 1),
      readWeek: (xnm, xqm, week) async {
        calls.add(week);
        throw ApiError('该学年学期没有课表');
      },
    );
    expect(data, isNull);
    expect(calls, [1]);
  });

  test('网络或登录失败照常抛出，不伪装成未发布', () async {
    await expectLater(
      loadNextSemesterPreview(
        now: DateTime(2026, 10, 1),
        readWeek: (xnm, xqm, week) async => throw ApiError('网络连接失败'),
      ),
      throwsA(isA<ApiError>().having((e) => e.message, 'message', '网络连接失败')),
    );
    var calls = 0;
    await expectLater(
      loadNextSemesterPreview(
        now: DateTime(2026, 10, 1),
        readWeek: (xnm, xqm, week) async {
          calls++;
          if (week == 1) {
            return {
              'courses': [course('高等数学')],
            };
          }
          throw ApiError('登录状态已失效');
        },
      ),
      throwsA(isA<ApiError>().having((e) => e.message, 'message', '登录状态已失效')),
    );
    expect(calls, 2);
  });

  test('响应缺少课程列表时视为格式错误而不是没有课表', () async {
    await expectLater(
      loadNextSemesterPreview(
        now: DateTime(2026, 10, 1),
        readWeek: (xnm, xqm, week) async => {'ok': true},
      ),
      throwsA(isA<ApiError>()),
    );
  });
}
