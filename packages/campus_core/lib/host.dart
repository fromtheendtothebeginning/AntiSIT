import 'package:flutter/widgets.dart';

/// 宿主导航壳构建器：core 不能 import 宿主页面，只能由宿主在 `main()` 里注入。
Widget Function() hostShellBuilder = () => const SizedBox.shrink();

