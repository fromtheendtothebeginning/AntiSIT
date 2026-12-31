import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_background.dart';
import 'timetable_geometry.dart';
import 'timetable_text.dart';

/// 课表页骨架：悬浮玻璃顶栏（学期标题 + 操作按钮）与 body 插槽。
Widget buildTimetableScaffold({
  required BuildContext context,
  required String title,
  required VoidCallback onTitleTap,
  required List<Widget> actions,
  required Widget body,
}) {
  return Scaffold(
    // 顶栏是悬浮玻璃条：内容从它底下穿过去，渐变模糊才有东西可糊
    extendBodyBehindAppBar: glassTopBarEnabled,
    appBar: glassAppBar(
      context,
      // 学期名靠左：它是这张表的标识；标题本身就是切换学期的入口。
      centerTitle: false,
      title: InkWell(
        onTap: onTitleTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 2),
              const Icon(Icons.arrow_drop_down, size: 22),
            ],
          ),
        ),
      ),
      actions: actions,
    ),
    body: body,
  );
}

/// 课表页 body：背景图 + 顶部两块与分页的同一条竖向滚动 + 底部悬浮导航条。
Widget buildTimetableBody({
  required BuildContext context,
  required double topInset,
  required Widget Function() todayCard,
  required Widget Function() examStrip,
  required Widget Function() pagerBuilder,
  required Widget Function() navBar,
  Widget Function()? filterBanner,
}) {
  return GlassFadedBody(
    barHeight: topInset,
    child: Builder(
      builder: (context) {
        return Stack(
          children: [
            // 背景图加载或更换时只刷新底图。登录态与主题由外层课表页监听。
            Positioned.fill(
              child: ListenableBuilder(
                listenable: TtBackground.I,
                builder: (context, _) {
                  final path = TtBackground.I.path;
                  if (path == null) return const SizedBox.shrink();
                  return Opacity(
                    opacity: TtBackground.I.opacity.clamp(
                      TtBackground.minOpacity,
                      TtBackground.maxOpacity,
                    ),
                    child: TtBackgroundImage(path),
                  );
                },
              ),
            ),
            // 顶部两块与课表在同一条竖向滚动里，但在分页之外（切周 / 切天时不横移）；
            // 底部要让开玻璃浮层底栏，否则最后几节课与切换条会被压住。
            Positioned.fill(
              child: SingleChildScrollView(
                // 自绘滚动内容：顶部让出悬浮顶栏，初始状态内容不被顶栏压住
                padding: EdgeInsets.only(
                  top: topInset,
                  bottom: 90 + MediaQuery.paddingOf(context).bottom,
                ),
                child: Column(
                  children: [
                    if (AppState.I.pendingCredentials == null &&
                        !AppState.I.loggedIn)
                      buildGuestBanner(AppState.I.direct),
                    if (filterBanner != null) filterBanner(),
                    todayCard(),
                    examStrip(),
                    pagerBuilder(),
                  ],
                ),
              ),
            ),
            // 底部悬浮导航条：周视图切周 / 日视图切天（压在玻璃底栏上方）
            Positioned(
              left: 0,
              right: 0,
              bottom: 12 + MediaQuery.paddingOf(context).bottom,
              child: navBar(),
            ),
          ],
        );
      },
    ),
  );
}

/// 未登录 / 未填凭据时的顶部提示条。
Widget buildGuestBanner(bool directMode) => Container(
  width: double.infinity,
  margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  decoration: BoxDecoration(
    color: SemColors.infoSoft,
    borderRadius: BorderRadius.circular(10),
    border: Border.all(color: SemColors.info.withValues(alpha: 0.3)),
  ),
  child: Text(
    tts(directMode ? 'shell.hint.direct' : 'shell.hint.server'),
    style: TextStyle(fontSize: 12, color: SemColors.info, height: 1.5),
  ),
);

/// 周视图分页：只有课表格子（顶部两块在分页之外），高度固定（11 节网格）。
Widget buildWeekPager({
  required PageController controller,
  required int weekCount,
  required ValueChanged<int> onPageChanged,
  required Widget Function(int week) gridBuilder,
}) => SizedBox(
  height: weekPagerHeight,
  child: PageView.builder(
    controller: controller,
    itemCount: weekCount,
    onPageChanged: onPageChanged,
    itemBuilder: (context, i) => gridBuilder(i + 1),
  ),
);

/// 日视图分页：页高取当周 7 天内容的最大高度（矮的页留白，高的页不被裁）。
Widget buildDayPager({
  required PageController controller,
  required int weekCount,
  required int probeWeek,
  required ValueChanged<int> onPageChanged,
  required Widget Function(int week, int day) bodyBuilder,
}) {
  final days = List.generate(7, (day) => bodyBuilder(probeWeek, day));
  return Stack(
    children: [
      // 不绘制测量用的副本。Stack 在同一轮布局中先取得当周最大自然高度，
      // 再把它传给 PageView，避免 GlobalKey 读尺寸与帧末二次重建。
      IndexedStack(index: null, children: days),
      Positioned.fill(
        child: PageView.builder(
          controller: controller,
          itemCount: weekCount * 7,
          onPageChanged: onPageChanged,
          itemBuilder: (context, idx) {
            final week = idx ~/ 7 + 1;
            final day = idx % 7;
            // 滑向下一周时，邻页可能暂时比本周高。
            return OverflowBox(
              alignment: Alignment.topLeft,
              minHeight: 0,
              maxHeight: double.infinity,
              child: week == probeWeek ? days[day] : bodyBuilder(week, day),
            );
          },
        ),
      ),
    ],
  );
}
