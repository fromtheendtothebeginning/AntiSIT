import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';

CourseOffer _offer({String name = '课程', Map<String, String> raw = const {}}) =>
    CourseOffer(
      id: 'K-$name',
      name: name,
      teacher: '',
      time: '',
      location: '',
      credit: '',
      capacity: null,
      selected: null,
      scopeId: 's',
      raw: raw,
    );

void main() {
  group('通识轮次与具体类别', () {
    test('轮次名称或 kklxdm=10 识别为通识轮次', () {
      expect(
        isGeneralScope(const CourseScope(id: 'g', name: '通识选修课', params: {})),
        isTrue,
      );
      expect(
        isGeneralScope(
          const CourseScope(id: 'g', name: '其他类别', params: {'kklxdm': '10'}),
        ),
        isTrue,
      );
      expect(
        isGeneralScope(
          const CourseScope(id: 'm', name: '主修课程', params: {'kklxdm': '01'}),
        ),
        isFalse,
      );
    });

    test('拆分多类型、通用头与中英文分隔，保留首次出现顺序', () {
      final offer = _offer(
        raw: const {'kklxdm': '10', 'kzmc': '通识课，历史文化与公民素养、企业文化与职业素养；通识选修课'},
      );
      expect(courseGeneralCategories(offer), ['历史文化与公民素养', '企业文化与职业素养']);
      expect(courseTypeLabel(offer), '历史文化与公民素养 · 企业文化与职业素养');
      expect(generalTypeOptions([offer, offer]), ['历史文化与公民素养', '企业文化与职业素养']);
      final noCategory = _offer(
        raw: const {'kklxdm': '10', 'kzmc': '通识选修课（教育）'},
      );
      expect(courseGeneralCategories(noCategory), isEmpty);
    });
  });

  group('通识类型搜索与筛选', () {
    final business = _offer(
      name: '企业文化',
      raw: const {'kklxdm': '10', 'kzmc': '通识课,企业文化与职业素养'},
    );
    final multi = _offer(
      name: '多类型',
      raw: const {'kklxdm': '10', 'kzmc': '通识课,企业文化与职业素养、历史文化与公民素养'},
    );
    final unclassified = _offer(
      name: '未分类通识',
      raw: const {'kklxdm': '10', 'kzmc': '通识课'},
    );
    final normal = _offer(
      name: '企业文化普通课',
      raw: const {'kclbmc': '专业课', 'kzmc': '企业文化与职业素养'},
    );

    test('类型关键字忽略大小写与多余空白并匹配具体类别片段', () {
      expect(courseMatchesGeneralTypeQuery(business, '职业素养'), isTrue);
      expect(courseMatchesGeneralTypeQuery(business, '  企业  文化 '), isFalse);
      expect(courseMatchesGeneralTypeQuery(business, '企业 文化'), isFalse);
      expect(courseMatchesGeneralTypeQuery(unicodeOffer(), '通识'), isTrue);
      expect(courseMatchesGeneralTypeQuery(business, '企业	文化'), isFalse);
      expect(
        courseMatchesGeneralTypeQuery(unicodeOffer(), '  CULTURE  '),
        isTrue,
      );
      expect(courseMatchesGeneralTypeQuery(normal, '职业素养'), isFalse);
      expect(courseMatchesGeneralTypeQuery(normal, '通识课'), isFalse);
    });

    test('通识轮次内通用词匹配全部通识行，不误伤非通识课程', () {
      for (final query in ['通识', '通识课', ' 通识选修课 ', '通识教育选修课']) {
        expect(
          courseMatchesGeneralTypeQuery(
            unclassified,
            query,
            scopeName: '通识选修课',
          ),
          isTrue,
          reason: query,
        );
        expect(
          courseMatchesGeneralTypeQuery(normal, query, generalScope: true),
          isTrue,
          reason: '通识轮次的行没有类型字段也归为通识',
        );
      }
      final outside = _offer(name: '名称含通识课但不是通识', raw: const {'kclbmc': '专业课'});
      expect(courseMatchesGeneralTypeQuery(outside, '通识课'), isFalse);
    });

    test('结构化类型精确匹配任一具体类别，不把子串当作同类型', () {
      expect(courseMatchesGeneralType(business, '企业文化与职业素养'), isTrue);
      expect(courseMatchesGeneralType(business, ' 企业文化与职业素养 '), isTrue);
      expect(courseMatchesGeneralType(business, '企业文化'), isFalse);
      expect(courseMatchesGeneralType(multi, '历史文化与公民素养'), isTrue);
      expect(courseMatchesGeneralType(business, '历史文化与公民素养'), isFalse);
      expect(courseMatchesGeneralType(business, ''), isTrue);
      expect(courseMatchesGeneralType(normal, '企业文化与职业素养'), isFalse);
    });
  });
}

CourseOffer unicodeOffer() => _offer(
  name: '跨文化',
  raw: const {'kklxdm': '10', 'kzmc': '通识课,Intercultural Culture  Culture'},
);
