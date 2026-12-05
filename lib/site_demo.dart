import 'dart:js_interop';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'host_text.dart';
import 'main.dart' show CampusApp, siteDemoFontFamily;
import 'pages/home_page.dart';
import 'pages/plugin_manager_page.dart';
import 'plugins/bootstrap.dart';

@JS('bindAntiSitDemo')
external void _bindDemo(JSFunction onNavigate, JSFunction onTheme);

Future<void> main() async {
  if (!AppState.siteDemo) {
    throw StateError('Build this entry point with ANTISIT_SITE_DEMO=true');
  }
  WidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setPrefix('antisit_demo.');
  hostShellBuilder = () => const HomePage();
  hostPluginManagerBuilder = () => const PluginManagerPage();
  PluginRegistry.I = buildAppRegistry();
  final fontUrl = Uri.base.resolve('fonts/AntiSITDemoSans-Regular.woff2');
  final font = FontLoader(siteDemoFontFamily)
    ..addFont(http.readBytes(fontUrl).then(ByteData.sublistView));
  await Future.wait([loadHostText(), font.load()]);
  await AppState.I.load();
  await PluginRegistry.I.load();
  await PluginFolderCatalog.I.load();
  await TimetableStore.instance.load();
  await PluginRegistry.I.initAll();

  runApp(const CampusApp(home: HomePage()));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _bindDemo(_navigate.toJS, _setTheme.toJS);
  });
}

void _setTheme(JSString theme) {
  AppState.I.setThemeMode(
    theme.toDart == 'light' ? ThemeMode.light : ThemeMode.dark,
  );
}

void _navigate(JSString target) {
  final navigator = navKey.currentState;
  if (navigator == null) return;
  final page = target.toDart;
  navigator.popUntil((route) => route.isFirst);
  if (page == 'timetable' || page == 'ecard') {
    AppLaunch.I.post(page);
    return;
  }
  for (final (id, tool) in PluginRegistry.I.toolEntries) {
    if (id != page) continue;
    AppLaunch.I.post(PluginIds.tools);
    navigator.push(MaterialPageRoute<void>(builder: (_) => tool.open()));
    return;
  }
}
