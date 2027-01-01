import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// 两个 Flutter 引擎各有一份 SharedPreferences 单例，首次读之前都要安装。
void installStartupPreferences() {
  if (!kIsWeb && Platform.isAndroid) {
    SharedPreferencesStorePlatform.instance = AndroidStartupPreferences();
  }
}

/// 旧版把工具页完整响应放在设置里。先只取键名，再让原生端过滤，
/// 避免 StandardMessageCodec 为所有响应一次性分配连续的大缓冲区。
/// 只改变批量读取，保留插件原来的类型解码、写入和清理行为。
class AndroidStartupPreferences extends SharedPreferencesAndroid {
  late final _legacy = SharedPreferencesAsync(
    options: const SharedPreferencesAsyncAndroidOptions(
      backend: SharedPreferencesAndroidBackendLibrary.SharedPreferences,
      originalSharedPreferencesOptions: AndroidSharedPreferencesStoreOptions(
        fileName: 'FlutterSharedPreferences',
      ),
    ),
  );

  @override
  Future<Map<String, Object>> getAll() async {
    const prefix = 'flutter.';
    final keys = await _legacy.getKeys();
    final settings = keys.where(
      (key) =>
          key.startsWith(prefix) &&
          !key.startsWith(ToolPageCache.androidPrefix),
    );
    return getAllWithParameters(
      GetAllParameters(
        filter: PreferencesFilter(prefix: prefix, allowList: settings.toSet()),
      ),
    );
  }
}
