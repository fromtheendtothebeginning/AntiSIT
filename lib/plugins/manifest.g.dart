// GENERATED FILE —— 不要手改。
//
// 插件集合 = pubspec.yaml 里以 plugin_ 开头的依赖；改完依赖后运行：
//   dart run tool/gen_plugins.dart
//
// 每个 if 都是编译期常量判断：--dart-define=EXCLUDE_XXX=true 构建时该分支
// 不可达，插件包代码被 AOT 摇树丢弃（真正减小包体）。
//
// ignore_for_file: unused_import, prefer_single_quotes

import 'package:campus_core/campus_core.dart';

import 'package:plugin_feedback/plugin_feedback.dart' as plugin_feedback;
import 'package:plugin_electricity/plugin_electricity.dart' as plugin_electricity;
import 'package:plugin_activities/plugin_activities.dart' as plugin_activities;
import 'package:plugin_score/plugin_score.dart' as plugin_score;
import 'package:plugin_exams/plugin_exams.dart' as plugin_exams;
import 'package:plugin_grades/plugin_grades.dart' as plugin_grades;
import 'package:plugin_academic/plugin_academic.dart' as plugin_academic;
import 'package:plugin_course_select/plugin_course_select.dart' as plugin_course_select;
import 'package:plugin_timetable/plugin_timetable.dart' as plugin_timetable;
import 'package:plugin_webview/plugin_webview.dart' as plugin_webview;
import 'package:plugin_ext/plugin_ext.dart' as plugin_ext;
import 'package:plugin_camera/plugin_camera.dart' as plugin_camera;
import 'package:plugin_scan/plugin_scan.dart' as plugin_scan;
import 'package:plugin_evaluate/plugin_evaluate.dart' as plugin_evaluate;
import 'package:plugin_ecard/plugin_ecard.dart' as plugin_ecard;
import 'package:plugin_tools/plugin_tools.dart' as plugin_tools;
import 'package:plugin_backup/plugin_backup.dart' as plugin_backup;
import 'package:plugin_ai/plugin_ai.dart' as plugin_ai;
import 'package:plugin_appearance/plugin_appearance.dart' as plugin_appearance;
import 'package:plugin_risk/plugin_risk.dart' as plugin_risk;
import 'package:plugin_ai_deepseek/plugin_ai_deepseek.dart' as plugin_ai_deepseek;
import 'package:plugin_ai_opencode_go/plugin_ai_opencode_go.dart' as plugin_ai_opencode_go;
import 'package:plugin_ai_kimi/plugin_ai_kimi.dart' as plugin_ai_kimi;
import 'package:plugin_ai_glm/plugin_ai_glm.dart' as plugin_ai_glm;
import 'package:plugin_ai_qwen/plugin_ai_qwen.dart' as plugin_ai_qwen;
import 'package:plugin_ai_gpt/plugin_ai_gpt.dart' as plugin_ai_gpt;
import 'package:plugin_ai_gemini/plugin_ai_gemini.dart' as plugin_ai_gemini;
import 'package:plugin_ai_mimo/plugin_ai_mimo.dart' as plugin_ai_mimo;
import 'package:plugin_ai_minimax/plugin_ai_minimax.dart' as plugin_ai_minimax;
import 'package:plugin_reminder/plugin_reminder.dart' as plugin_reminder;
import 'package:plugin_fluid_cloud/plugin_fluid_cloud.dart' as plugin_fluid_cloud;
import 'package:plugin_course_cloud/plugin_course_cloud.dart' as plugin_course_cloud;
import 'package:plugin_home_widget/plugin_home_widget.dart' as plugin_home_widget;
import 'package:plugin_theme_glass/plugin_theme_glass.dart' as plugin_theme_glass;
import 'package:plugin_theme_ink/plugin_theme_ink.dart' as plugin_theme_ink;
import 'package:plugin_theme_bamboo/plugin_theme_bamboo.dart' as plugin_theme_bamboo;

/// 本次构建包含的插件包（顺序 = pubspec.yaml 里的书写顺序）。
List<PluginBundle> get pluginBundles => [
      if (!const bool.fromEnvironment('EXCLUDE_FEEDBACK')) plugin_feedback.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_ELECTRICITY')) plugin_electricity.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_ACTIVITIES')) plugin_activities.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_SCORE')) plugin_score.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_EXAMS')) plugin_exams.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_GRADES')) plugin_grades.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_ACADEMIC')) plugin_academic.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_COURSE_SELECT')) plugin_course_select.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_TIMETABLE')) plugin_timetable.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_WEBVIEW')) plugin_webview.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_EXT')) plugin_ext.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_CAMERA')) plugin_camera.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_SCAN')) plugin_scan.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_EVALUATE')) plugin_evaluate.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_ECARD')) plugin_ecard.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_TOOLS')) plugin_tools.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_BACKUP')) plugin_backup.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI')) plugin_ai.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_APPEARANCE')) plugin_appearance.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_RISK')) plugin_risk.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI_DEEPSEEK')) plugin_ai_deepseek.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI_OPENCODE_GO')) plugin_ai_opencode_go.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI_KIMI')) plugin_ai_kimi.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI_GLM')) plugin_ai_glm.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI_QWEN')) plugin_ai_qwen.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI_GPT')) plugin_ai_gpt.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI_GEMINI')) plugin_ai_gemini.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI_MIMO')) plugin_ai_mimo.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_AI_MINIMAX')) plugin_ai_minimax.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_REMINDER')) plugin_reminder.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_FLUID_CLOUD')) plugin_fluid_cloud.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_COURSE_CLOUD')) plugin_course_cloud.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_HOME_WIDGET')) plugin_home_widget.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_THEME_GLASS')) plugin_theme_glass.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_THEME_INK')) plugin_theme_ink.pluginBundle,
      if (!const bool.fromEnvironment('EXCLUDE_THEME_BAMBOO')) plugin_theme_bamboo.pluginBundle,
    ];

/// 插件 id → 所属包名（只含本次构建实际包含的插件包）。
/// 启动时只按需读取当前启用插件自己的文案与参数，不再全量预载。
const Map<String, String> pluginFeaturePackages = {
  if (!bool.fromEnvironment('EXCLUDE_FEEDBACK')) 'feedback': 'plugin_feedback',
  if (!bool.fromEnvironment('EXCLUDE_ELECTRICITY')) 'electricity': 'plugin_electricity',
  if (!bool.fromEnvironment('EXCLUDE_ACTIVITIES')) 'activities': 'plugin_activities',
  if (!bool.fromEnvironment('EXCLUDE_SCORE')) 'score': 'plugin_score',
  if (!bool.fromEnvironment('EXCLUDE_EXAMS')) 'exams': 'plugin_exams',
  if (!bool.fromEnvironment('EXCLUDE_GRADES')) 'grades': 'plugin_grades',
  if (!bool.fromEnvironment('EXCLUDE_GRADES')) 'gpa_calculator': 'plugin_grades',
  if (!bool.fromEnvironment('EXCLUDE_ACADEMIC')) 'academic': 'plugin_academic',
  if (!bool.fromEnvironment('EXCLUDE_COURSE_SELECT')) 'course_select': 'plugin_course_select',
  if (!bool.fromEnvironment('EXCLUDE_TIMETABLE')) 'timetable': 'plugin_timetable',
  if (!bool.fromEnvironment('EXCLUDE_WEBVIEW')) 'webview': 'plugin_webview',
  if (!bool.fromEnvironment('EXCLUDE_EXT')) 'ext': 'plugin_ext',
  if (!bool.fromEnvironment('EXCLUDE_CAMERA')) 'camera': 'plugin_camera',
  if (!bool.fromEnvironment('EXCLUDE_SCAN')) 'scan': 'plugin_scan',
  if (!bool.fromEnvironment('EXCLUDE_EVALUATE')) 'evaluate': 'plugin_evaluate',
  if (!bool.fromEnvironment('EXCLUDE_ECARD')) 'ecard': 'plugin_ecard',
  if (!bool.fromEnvironment('EXCLUDE_TOOLS')) 'tools': 'plugin_tools',
  if (!bool.fromEnvironment('EXCLUDE_BACKUP')) 'backup': 'plugin_backup',
  if (!bool.fromEnvironment('EXCLUDE_AI')) 'ai': 'plugin_ai',
  if (!bool.fromEnvironment('EXCLUDE_APPEARANCE')) 'appearance': 'plugin_appearance',
  if (!bool.fromEnvironment('EXCLUDE_RISK')) 'risk': 'plugin_risk',
  if (!bool.fromEnvironment('EXCLUDE_REMINDER')) 'reminder': 'plugin_reminder',
  if (!bool.fromEnvironment('EXCLUDE_FLUID_CLOUD')) 'fluid_cloud': 'plugin_fluid_cloud',
  if (!bool.fromEnvironment('EXCLUDE_COURSE_CLOUD')) 'course_cloud': 'plugin_course_cloud',
  if (!bool.fromEnvironment('EXCLUDE_HOME_WIDGET')) 'home_widget': 'plugin_home_widget',
};

const Map<String, String> pluginProviderPackages = {
  if (!bool.fromEnvironment('EXCLUDE_AI')) 'custom': 'plugin_ai',
  if (!bool.fromEnvironment('EXCLUDE_AI_DEEPSEEK')) 'deepseek': 'plugin_ai_deepseek',
  if (!bool.fromEnvironment('EXCLUDE_AI_OPENCODE_GO')) 'opencode-go': 'plugin_ai_opencode_go',
  if (!bool.fromEnvironment('EXCLUDE_AI_KIMI')) 'kimi': 'plugin_ai_kimi',
  if (!bool.fromEnvironment('EXCLUDE_AI_GLM')) 'glm': 'plugin_ai_glm',
  if (!bool.fromEnvironment('EXCLUDE_AI_QWEN')) 'qwen': 'plugin_ai_qwen',
  if (!bool.fromEnvironment('EXCLUDE_AI_GPT')) 'gpt': 'plugin_ai_gpt',
  if (!bool.fromEnvironment('EXCLUDE_AI_GEMINI')) 'gemini': 'plugin_ai_gemini',
  if (!bool.fromEnvironment('EXCLUDE_AI_MIMO')) 'mimo': 'plugin_ai_mimo',
  if (!bool.fromEnvironment('EXCLUDE_AI_MIMO')) 'mimotokenplan': 'plugin_ai_mimo',
  if (!bool.fromEnvironment('EXCLUDE_AI_MINIMAX')) 'minimax': 'plugin_ai_minimax',
  if (!bool.fromEnvironment('EXCLUDE_AI_MINIMAX')) 'minimaxtokenplan': 'plugin_ai_minimax',
};

const Map<String, String> pluginThemePackages = {
  if (!bool.fromEnvironment('EXCLUDE_THEME_GLASS')) 'theme.glass': 'plugin_theme_glass',
  if (!bool.fromEnvironment('EXCLUDE_THEME_INK')) 'theme.ink': 'plugin_theme_ink',
  if (!bool.fromEnvironment('EXCLUDE_THEME_BAMBOO')) 'theme.bamboo': 'plugin_theme_bamboo',
};

/// 随包实际带有文案 / 参数表的插件包；未列出的包不浪费一次必然失败读取。
const Set<String> bundledTextPackages = {
  if (!bool.fromEnvironment('EXCLUDE_FEEDBACK')) 'plugin_feedback',
  if (!bool.fromEnvironment('EXCLUDE_ELECTRICITY')) 'plugin_electricity',
  if (!bool.fromEnvironment('EXCLUDE_ACTIVITIES')) 'plugin_activities',
  if (!bool.fromEnvironment('EXCLUDE_SCORE')) 'plugin_score',
  if (!bool.fromEnvironment('EXCLUDE_EXAMS')) 'plugin_exams',
  if (!bool.fromEnvironment('EXCLUDE_GRADES')) 'plugin_grades',
  if (!bool.fromEnvironment('EXCLUDE_ACADEMIC')) 'plugin_academic',
  if (!bool.fromEnvironment('EXCLUDE_COURSE_SELECT')) 'plugin_course_select',
  if (!bool.fromEnvironment('EXCLUDE_TIMETABLE')) 'plugin_timetable',
  if (!bool.fromEnvironment('EXCLUDE_WEBVIEW')) 'plugin_webview',
  if (!bool.fromEnvironment('EXCLUDE_EXT')) 'plugin_ext',
  if (!bool.fromEnvironment('EXCLUDE_CAMERA')) 'plugin_camera',
  if (!bool.fromEnvironment('EXCLUDE_SCAN')) 'plugin_scan',
  if (!bool.fromEnvironment('EXCLUDE_EVALUATE')) 'plugin_evaluate',
  if (!bool.fromEnvironment('EXCLUDE_ECARD')) 'plugin_ecard',
  if (!bool.fromEnvironment('EXCLUDE_TOOLS')) 'plugin_tools',
  if (!bool.fromEnvironment('EXCLUDE_BACKUP')) 'plugin_backup',
  if (!bool.fromEnvironment('EXCLUDE_AI')) 'plugin_ai',
  if (!bool.fromEnvironment('EXCLUDE_APPEARANCE')) 'plugin_appearance',
  if (!bool.fromEnvironment('EXCLUDE_RISK')) 'plugin_risk',
  if (!bool.fromEnvironment('EXCLUDE_AI_DEEPSEEK')) 'plugin_ai_deepseek',
  if (!bool.fromEnvironment('EXCLUDE_AI_OPENCODE_GO')) 'plugin_ai_opencode_go',
  if (!bool.fromEnvironment('EXCLUDE_AI_KIMI')) 'plugin_ai_kimi',
  if (!bool.fromEnvironment('EXCLUDE_AI_GLM')) 'plugin_ai_glm',
  if (!bool.fromEnvironment('EXCLUDE_AI_QWEN')) 'plugin_ai_qwen',
  if (!bool.fromEnvironment('EXCLUDE_AI_GPT')) 'plugin_ai_gpt',
  if (!bool.fromEnvironment('EXCLUDE_AI_GEMINI')) 'plugin_ai_gemini',
  if (!bool.fromEnvironment('EXCLUDE_AI_MIMO')) 'plugin_ai_mimo',
  if (!bool.fromEnvironment('EXCLUDE_AI_MINIMAX')) 'plugin_ai_minimax',
  if (!bool.fromEnvironment('EXCLUDE_REMINDER')) 'plugin_reminder',
  if (!bool.fromEnvironment('EXCLUDE_FLUID_CLOUD')) 'plugin_fluid_cloud',
  if (!bool.fromEnvironment('EXCLUDE_COURSE_CLOUD')) 'plugin_course_cloud',
  if (!bool.fromEnvironment('EXCLUDE_HOME_WIDGET')) 'plugin_home_widget',
  if (!bool.fromEnvironment('EXCLUDE_THEME_GLASS')) 'plugin_theme_glass',
  if (!bool.fromEnvironment('EXCLUDE_THEME_INK')) 'plugin_theme_ink',
  if (!bool.fromEnvironment('EXCLUDE_THEME_BAMBOO')) 'plugin_theme_bamboo',
};

const Set<String> bundledConfigPackages = {
  if (!bool.fromEnvironment('EXCLUDE_ELECTRICITY')) 'plugin_electricity',
  if (!bool.fromEnvironment('EXCLUDE_ACTIVITIES')) 'plugin_activities',
  if (!bool.fromEnvironment('EXCLUDE_EXAMS')) 'plugin_exams',
  if (!bool.fromEnvironment('EXCLUDE_GRADES')) 'plugin_grades',
  if (!bool.fromEnvironment('EXCLUDE_ACADEMIC')) 'plugin_academic',
  if (!bool.fromEnvironment('EXCLUDE_COURSE_SELECT')) 'plugin_course_select',
  if (!bool.fromEnvironment('EXCLUDE_TIMETABLE')) 'plugin_timetable',
  if (!bool.fromEnvironment('EXCLUDE_EXT')) 'plugin_ext',
  if (!bool.fromEnvironment('EXCLUDE_EVALUATE')) 'plugin_evaluate',
  if (!bool.fromEnvironment('EXCLUDE_ECARD')) 'plugin_ecard',
  if (!bool.fromEnvironment('EXCLUDE_BACKUP')) 'plugin_backup',
  if (!bool.fromEnvironment('EXCLUDE_AI')) 'plugin_ai',
  if (!bool.fromEnvironment('EXCLUDE_APPEARANCE')) 'plugin_appearance',
  if (!bool.fromEnvironment('EXCLUDE_REMINDER')) 'plugin_reminder',
  if (!bool.fromEnvironment('EXCLUDE_COURSE_CLOUD')) 'plugin_course_cloud',
};
