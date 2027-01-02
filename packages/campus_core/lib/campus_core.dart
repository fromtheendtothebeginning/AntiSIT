/// campus_core —— 宿主与插件包之间的唯一契约层。
///
/// 插件包只依赖这个包（`campus_core: {path: ../campus_core}`），
/// 需要的服务、组件、插件接口都从这里取：
///
/// ```dart
/// import 'package:campus_core/campus_core.dart';
/// ```
///
/// 反向是禁止的：core 不认识任何插件包（那样 pub 会报循环依赖），
/// 需要「往上跳」的地方（如登录成功回主壳）由宿主注入回调，见 [hostShellBuilder]。
library;

export 'usage_tip.dart';
export 'activity_watch.dart';
export 'api_client.dart';
export 'api_error.dart';
export 'app_launch.dart';
export 'app_state.dart';
export 'campus_queries.dart';
export 'campus_writes.dart';
export 'campus_tool_data.dart';
export 'timetable_snapshot.dart';
export 'course_plan.dart';
export 'course_select_cache.dart';
export 'demo_data.dart';
export 'direct/activities_util.dart';
export 'direct/academic.dart';
export 'ecard_bill.dart';
export 'ecard_bills_cache.dart';
export 'direct/campus_direct.dart';
export 'direct/cas.dart';
export 'direct/class_timetable.dart';
export 'direct/course_select.dart';
export 'direct/crypto.dart';
export 'direct/epay.dart';
export 'direct/http_session.dart';
export 'direct/jwxt.dart';
// ⚠️ 仅调试用的本地模拟校园服务：连接设置页手动启动，release 构建里整块被
// 摇树剔除。插件作者不要依赖它——它是给直连链路调试用的,不是对外契约。
export 'direct/mock_campus_server.dart';
export 'direct/mock_captcha.dart';
export 'direct/school.dart';
export 'direct/sm4.dart';
export 'direct/tunnel.dart';
export 'direct/xg.dart';
export 'electricity_forecast.dart';
export 'electricity_history.dart';
export 'electricity_watch.dart';
export 'host.dart';
export 'json_num.dart';
export 'nav_swipe.dart';
export 'pinyin_search.dart';
export 'pages/connect_page.dart';
export 'pages/login_page.dart';
export 'secure_store.dart';
export 'plugins/activities_capability.dart';
export 'plugins/ai_capability.dart';
export 'plugins/camera_capability.dart';
export 'plugins/capability.dart';
export 'plugins/course_cloud_capability.dart';
export 'plugins/fluid_cloud_capability.dart';
export 'plugins/home_widget_capability.dart';
export 'plugin_config.dart';
export 'plugin_i18n.dart';
export 'plugin_i18n_preload.dart';
export 'plugins/plugin.dart';
export 'plugins/plugin_folder.dart';
export 'plugins/json_theme.dart';
export 'plugins/registry.dart';
export 'plugins/reminder_capability.dart';
export 'plugins/risk_capability.dart';
export 'plugins/scan_capability.dart';
export 'plugins/webview_capability.dart';
export 'score_targets.dart';
export 'startup_trace.dart';
export 'timetable_ics.dart';
export 'timetable_adjustments.dart';
export 'timetable_models.dart';
export 'timetable_preview.dart';
export 'timetable_segments.dart';
export 'timetable_store.dart';
export 'plugins/share_capability.dart';
export 'plugins/timetable_capability.dart';
export 'tool_page_cache.dart';
export 'widgets/balance_chart.dart';
export 'widgets/captcha_dialog.dart';
export 'widgets/common.dart';
export 'widgets/flexible_grid.dart';
export 'widgets/theme_picker.dart';
export 'widgets/floating_tabs_header.dart';
export 'pages/connect_common.dart';
export 'pages/connect_credentials_card.dart';
export 'pages/connect_direct_section.dart';
export 'pages/connect_mock_card.dart';
export 'pages/connect_school_card.dart';
export 'pages/connect_self_host_card.dart';
export 'pages/connect_service_card.dart';
export 'pages/connect_server_section.dart';
export 'widgets/card_size_bar.dart';
export 'widgets/flexible_grid_drag.dart';
export 'widgets/flexible_grid_motion.dart';
export 'widgets/flexible_grid_painters.dart';
export 'widgets/flexible_grid_size.dart';
export 'widgets/glass_date_time_pickers.dart';
export 'widgets/glass_inputs.dart';
export 'widgets/glass_tabs.dart';
export 'widgets/flexible_grid_card.dart';
export 'widgets/flexible_grid_edge_scroll.dart';
