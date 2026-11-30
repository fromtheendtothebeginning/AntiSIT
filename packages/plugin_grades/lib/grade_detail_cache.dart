import 'package:campus_core/campus_core.dart';

/// 一门课的成绩分项缓存（平时 / 期中 / 期末的占比与得分）。

/// 为什么要缓存：分项只能从正方**成绩详情页**拿，一门课一次请求，
/// 一个学期几十门课就是几十次隧道往返——而分项只在成绩出来时变一次，
/// 之后反复点开是同一个答案。所以第一次查完就存下来，后面直接读。
///
/// 失效判定放在 key 里：**总评（cj）变了就换 key**。成绩单是每次刷新都拉的，
/// 学校改了分之后列表里的 cj 会变，旧 key 自然读不到，等于自动失效；
/// 没变就说明这门课还没出新数据，缓存可以继续用。
/// 退出登录 / 换账号会走 ToolPageCache.clearAll()，缓存一起清掉。
class GradeDetailCache {
  GradeDetailCache._();

  /// 缓存 key：课程内部编号 + 学年学期 + 总评。
  ///
  /// 不带总评的老成绩行（cj 缺失）也照常缓存，只是永远不会因为分数变化而失效；
  /// 这种行本来也读不到分项（缺 jxb_id / xh_id），不会写缓存。
  static String keyOf(Map<String, dynamic> grade) {
    final jxb = '${grade['jxb_id'] ?? ''}'.trim();
    final xnm = '${grade['xnm'] ?? ''}'.trim();
    final xqm = '${grade['xqm'] ?? ''}'.trim();
    final cj = '${grade['cj'] ?? ''}'.trim();
    return 'gradeDetail:$jxb:$xnm:$xqm:$cj';
  }

  /// 总评还没出来（cj 空）时缓存的保鲜期：这门课的分项还在变，",
  /// 没有总评可当「数据改动」的判据，只能用时间兜底。总评一出来就换成上面的永久缓存。
  static const Duration pendingMaxAge = Duration(hours: 24);

  /// 读缓存；没有 / 损坏 / 空分项都返回 null（空分项不缓存，见 [write]）。
  static Future<Map<String, dynamic>?> read(Map<String, dynamic> grade) async {
    final hit = await ToolPageCache.read(keyOf(grade));
    if (hit == null) return null;
    final items = hit['items'];
    if (items is! List || items.isEmpty) return null;
    final cj = '${grade['cj'] ?? ''}'.trim();
    if (cj.isEmpty) {
      final at = hit['cachedAt'];
      final age = at is int
          ? DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at))
          : const Duration(days: 365);
      if (age > pendingMaxAge) return null;
    }
    return hit;
  }

  /// 写缓存。**只存拿到分项的结果**：
  /// 「学校没公开分项」「后端版本旧」这两种空状态一旦缓存住，
  /// 后端补上接口后用户也还是看不到，只能靠清缓存——代价太大，索性不存。
  static Future<void> write(
    Map<String, dynamic> grade,
    Map<String, dynamic> data,
  ) async {
    final items = data['items'];
    if (items is! List || items.isEmpty) return;
    await ToolPageCache.write(keyOf(grade), {
      'items': items,
      'total': data['total'],
      'forcedFinal': data['forcedFinal'],
      'cachedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }
}
