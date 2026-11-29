/// 新建草稿时写入的 main.js 模板：一个最小可运行的 Cordis 插件。
library;

import '../ext_text.dart';

String workshopMainTemplate(String name) =>
    etx('ext.workshop.template.mainJs', [_jsString(name)]);

String _jsString(String s) =>
    s.replaceAll('\\', r'\\').replaceAll("'", r"\'").replaceAll('\n', r'\n');

/// 新建草稿时写入的 style.css 模板（AntiUI 已提供基础样式）。
String get workshopCssTemplate => etx('ext.workshop.template.css');
