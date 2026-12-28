import 'antisit_client.dart';
import 'models.dart';
import 'protocol.dart';

/// 课程读/写能力接口；生产走 [CourseGateway]，测试可注入确定性假后端。
abstract interface class CourseApi {
  Future<List<CourseScope>> scopes();
  Future<List<CourseOffer>> offers(CourseScope scope, {String keyword});
  Future<List<CourseSection>> sections(CourseOffer offer);
  Future<List<SelectedCourse>> selected(CourseScope scope);
  Future<List<SelectedSubClass>> selectedSubClasses(
    CourseScope scope,
    List<SelectedCourse> selected,
  );
  Future<List<SubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  );
  Future<WriteResult> selectOnce(
    CourseOffer offer,
    CourseSection section, {
    List<String> subTokens,
  });
  Future<WriteResult> dropOnce(
    CourseScope scope,
    SelectedCourse course, {
    List<String> childTokens,
  });
}

/// 官方课程/教学班/已选/子班接口。没有跨调用缓存；每次调用均取当前数据。
class CourseGateway implements CourseApi {
  CourseGateway(this.client);
  final AntiSitClient client;

  static const _prefix = '/api/campus-open/course-select';

  Map<String, dynamic> _okData(Map<String, dynamic> r) => r;

  @override
  Future<List<CourseScope>> scopes() async {
    final index = await client.readCourse('$_prefix/scopes/index', null);
    final indexStatus = index['status'] is num
        ? (index['status'] as num).toInt()
        : 200;
    if (indexStatus < 200 || indexStatus >= 300) {
      throw const CampusException('upstream_unavailable', '选课首页暂时不可用，尚未写入。');
    }
    final html = '${index['html'] ?? ''}';
    if (isLoginPage(html)) {
      throw const CampusException('auth_required', '教务登录态失效，请先在可交互客户端完成登录。');
    }
    final hidden = parseHiddenFields(html);
    final categories = parseCategories(html, hidden);
    if (categories.isEmpty && (hidden['xkxnm'] ?? '').trim().isEmpty) {
      throw const CampusException(
        'selection_unavailable',
        '当前教务未开放选课轮次或无法读取选课信息。',
      );
    }
    if (categories.isEmpty) {
      return [
        CourseScope(
          id: 'zf-default',
          name: '选课',
          term: '',
          params: Map.unmodifiable(hidden),
        ),
      ];
    }
    final out = <CourseScope>[];
    for (var i = 0; i < categories.length; i++) {
      final cat = categories[i];
      final r = await client.readCourse(
        '$_prefix/scopes/display',
        buildDisplayParams(hidden, cat),
      );
      final status = r['status'] is num ? (r['status'] as num).toInt() : 200;
      if (status < 200 || status >= 300) {
        throw const CampusException('upstream_unavailable', '选课类别暂时不可用，尚未写入。');
      }
      final displayHtml = '${r['html'] ?? ''}';
      if (isLoginPage(displayHtml)) {
        throw const CampusException('auth_required', '教务登录态失效，请先完成登录。');
      }
      final params = cat.merge(hidden, parseHiddenFields(displayHtml));
      final name = cat.name.isNotEmpty
          ? cat.name
          : ((params['kklxmc'] ?? '').trim().isNotEmpty
                ? params['kklxmc']!.trim()
                : cat.category);
      final term = [
        params['xkxnm'],
        params['xkxqm'],
      ].where((e) => (e ?? '').isNotEmpty).join('/');
      out.add(
        CourseScope(
          id: 'zf-$i-${cat.category}',
          name: name.isEmpty ? '选课' : name,
          term: term,
          params: Map.unmodifiable(params),
        ),
      );
    }
    return List.unmodifiable(out);
  }

  @override
  Future<List<CourseOffer>> offers(
    CourseScope scope, {
    String keyword = '',
  }) async {
    final r = _okData(
      await client.readCourse(
        '$_prefix/offers',
        buildOfferParams(scope.params, keyword: keyword),
      ),
    );
    return parseOffers(r['data'], scope: scope, keyword: keyword);
  }

  @override
  Future<List<CourseSection>> sections(CourseOffer offer) async {
    final r = _okData(
      await client.readCourse('$_prefix/sections', buildSectionParams(offer)),
    );
    return parseSections(r['data'], offer);
  }

  @override
  Future<List<SelectedCourse>> selected(CourseScope scope) async {
    final r = _okData(
      await client.readCourse(
        '$_prefix/selected',
        buildSelectedParams(scope.params),
      ),
    );
    return parseSelected(r['data']);
  }

  @override
  Future<List<SelectedSubClass>> selectedSubClasses(
    CourseScope scope,
    List<SelectedCourse> selected,
  ) async {
    final params = buildSelectedSubParams(scope, selected);
    if (params.isEmpty) return const [];
    final r = _okData(
      await client.readCourse('$_prefix/selected-sub-classes', params),
    );
    return parseSelectedSub(r['data']);
  }

  @override
  Future<List<SubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  ) async {
    if (!section.hasSubClasses) return const [];
    final dialog = await client.readCourse(
      '$_prefix/sub-classes',
      buildSubClassParams(offer, section),
    );
    final html = '${dialog['body'] ?? ''}';
    if (isLoginPage(html)) {
      throw const CampusException('auth_required', '教务登录态失效，请先完成登录。');
    }
    final display = await client.readCourse(
      '$_prefix/sub-class-display',
      buildSubClassDisplayParams(offer, section),
    );
    return parseSubGroups(display['data']);
  }

  @override
  Future<WriteResult> selectOnce(
    CourseOffer offer,
    CourseSection section, {
    List<String> subTokens = const [],
  }) async {
    final params = buildSelectParams(offer, section, subTokens: subTokens);
    final r = await client.writeCourseOnce('$_prefix/select', params);
    final outerStatus = r['status'] is num
        ? (r['status'] as num).toInt()
        : (int.tryParse('${r['status'] ?? ''}') ?? 200);
    final body = '${r['body'] ?? ''}';
    return parseSelectResponse(body, outerStatus);
  }

  @override
  Future<WriteResult> dropOnce(
    CourseScope scope,
    SelectedCourse course, {
    List<String> childTokens = const [],
  }) async {
    final params = buildDropParams(scope, course, childTokens: childTokens);
    final r = await client.writeCourseOnce('$_prefix/drop', params);
    final outerStatus = r['status'] is num
        ? (r['status'] as num).toInt()
        : (int.tryParse('${r['status'] ?? ''}') ?? 200);
    final body = '${r['body'] ?? ''}';
    return parseDropResponse(body, outerStatus);
  }
}
