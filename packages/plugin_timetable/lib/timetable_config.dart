import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 课程表插件的可调参数：几何尺寸、上限、默认值。
///
/// 数值都在 `packages/plugin_timetable/assets/config.json`，代码里按名字取；
/// 想调课表格子高矮 / 学期周数上限，改 JSON 就行，不用在源码里满地找数字。
///
/// **读不到配置 / 某项缺省时用 [TtConfig.defaults]**：配置坏了顶多重置成默认排版，
/// 不该让课表页崩掉。测试里没加载配置时也落在同一套默认值上。
class TtConfig {
  const TtConfig({
    this.axisWidth = 30,
    this.slotHeight = 56,
    this.bandHeight = 20,
    this.noonHeight = 12,
    this.gapHeight = 48,
    this.headerHeight = 44,
    this.gridMaxWidth = 520,
    this.minBlockHeight = 26,
    this.formHeightRatio = 0.86,
    this.maxSemesterWeeks = 40,
    this.repeatSwitcherHeight = 30,
    this.defaultEventStartHour = 19,
    this.defaultEventEndHour = 20,
  });

  /// 与之前写死在代码里的值一致；也是配置文件缺项时的兜底。
  static const TtConfig defaults = TtConfig();

  /// 从 JSON 建实例：缺项走默认值，类型不对的项就当没写。
  factory TtConfig.fromJson(Map<String, dynamic> json) {
    const d = TtConfig.defaults;
    double dbl(String k, double fallback) {
      final v = json[k];
      return v is num ? v.toDouble() : fallback;
    }

    int integer(String k, int fallback) {
      final v = json[k];
      return v is num ? v.toInt() : fallback;
    }

    return TtConfig(
      axisWidth: dbl('axisWidth', d.axisWidth),
      slotHeight: dbl('slotHeight', d.slotHeight),
      bandHeight: dbl('bandHeight', d.bandHeight),
      noonHeight: dbl('noonHeight', d.noonHeight),
      gapHeight: dbl('gapHeight', d.gapHeight),
      headerHeight: dbl('headerHeight', d.headerHeight),
      gridMaxWidth: dbl('gridMaxWidth', d.gridMaxWidth),
      minBlockHeight: dbl('minBlockHeight', d.minBlockHeight),
      formHeightRatio: dbl('formHeightRatio', d.formHeightRatio),
      maxSemesterWeeks: integer('maxSemesterWeeks', d.maxSemesterWeeks),
      repeatSwitcherHeight: dbl('repeatSwitcherHeight', d.repeatSwitcherHeight),
      defaultEventStartHour: integer(
        'defaultEventStartHour',
        d.defaultEventStartHour,
      ),
      defaultEventEndHour: integer(
        'defaultEventEndHour',
        d.defaultEventEndHour,
      ),
    );
  }

  /// 左侧节次轴宽度。
  final double axisWidth;

  /// 一节课的格子高度。
  final double slotHeight;

  /// 「上午 / 下午 / 晚上」小标题条高度。
  final double bandHeight;

  /// 中午分隔带高度（11:55 那条线画在它中间）。
  final double noonHeight;

  /// 晚上分组前的空档高度（16:30–18:00 没有节次，留一行给日程）。
  final double gapHeight;

  /// 顶部星期表头高度。
  final double headerHeight;

  /// 周视图最大宽度：平板 / 桌面下居中，不再无限拉宽。
  final double gridMaxWidth;

  /// 一节课块的最小高度：再短的课也要放得下一行字。
  final double minBlockHeight;

  /// 添加课程 / 日程弹层占屏幕高度的比例（固定高度，切换选择条不挪位置）。
  final double formHeightRatio;

  /// 学期周数上限：学期设置滑块与教务导入都按它截断。
  final int maxSemesterWeeks;

  /// 「每周 / 每两周 / 每月 / 自定义」这条选择槽的固定高度。
  final double repeatSwitcherHeight;

  /// 新日程默认的开始 / 结束小时（分钟固定 0）。
  final int defaultEventStartHour;
  final int defaultEventEndHour;

  static const String _assetPath =
      'packages/plugin_timetable/assets/config.json';

  static TtConfig _current = defaults;

  /// 当前生效的配置（[load] 之后换成文件里的值）。
  static TtConfig get value => _current;

  /// 读插件自带的 `assets/config.json`；失败就保持默认值并留一行日志。
  static Future<void> load() async {
    try {
      final raw = jsonDecode(await rootBundle.loadString(_assetPath));
      if (raw is Map<String, dynamic>) _current = TtConfig.fromJson(raw);
    } catch (e) {
      debugPrint('[timetable] config.json 读取失败，用默认值：$e');
      _current = defaults;
    }
  }

  /// 测试用：直接塞一份配置，不读盘。
  @visibleForTesting
  static void install(TtConfig config) => _current = config;

  /// 测试用：回到默认值。
  @visibleForTesting
  static void reset() => _current = defaults;
}

/// 学期周数上限：学期设置滑块、教务导入与课表网格都按它截断。
///
/// 取的是 [TtConfig.maxSemesterWeeks]（随 `assets/config.json` 可调）；放在这一层是为了
/// 让教务导入 / 表单这些「只想要个上限」的地方不用 import 设置页。
int get kMaxSemesterWeeks => TtConfig.value.maxSemesterWeeks;
