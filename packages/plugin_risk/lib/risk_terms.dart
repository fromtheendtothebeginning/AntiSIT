import 'risk_text.dart';

/// 《风险提醒组件条款》正文，法律条文形式：条 → 款 → 项（编号的段落为项，否则为款）。
///
/// 正文放在 `assets/i18n/zh.json` 的 `terms.c1..c8` 里：条文措辞是产品文案，
/// 改一句话不该动代码；拦截引导与条款页共用这一份。
///
/// 改文案须先定义后使用、不口语化、援引写全（如「第三条第（四）项」）。
class RiskTerms {
  const RiskTerms._();

  /// 文档标题（条款页标题栏、各处入口链接都用它）。
  static String get title => rk('terms.title');

  /// 条款总条数（正文按 `terms.c1`…`terms.c8` 排在 json 里）。
  static const int clauseCount = 8;

  /// 一条 = 条号 + 标题 + 正文（正文里的换行原样保留：换行即分款 / 分项）。
  static List<({String no, String title, String body})> get clauses => [
    for (var i = 1; i <= clauseCount; i++)
      (
        no: rk('terms.c$i.no'),
        title: rk('terms.c$i.title'),
        body: rk('terms.c$i.body'),
      ),
  ];
}
