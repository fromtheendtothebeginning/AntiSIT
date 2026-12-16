import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_text.dart';

/// 抢课的适配提示页：适配完成前唯一的入口页面。
class CourseSelectAdaptingPage extends StatelessWidget {
  const CourseSelectAdaptingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    return Scaffold(
      extendBodyBehindAppBar: glassTopBarEnabled,
      appBar: glassAppBar(context, title: Text(crs('page.title'))),
      body: GlassFadedBody(
        barHeight: topInset,
        child: Center(
          child: Text(
            crs('page.adapting'),
            style: TextStyle(fontSize: 15, color: SemColors.textMuted),
          ),
        ),
      ),
    );
  }
}
