/// 拓展权限：哪些接口要在 `ext.json` 里声明、怎么跟用户说明。
///
/// 基础接口（配色 / 提示 / 关页 / 改自己的卡片）永远放行；敏感接口市场装的拓展
/// 必须声明，没声明就调用直接拒。这是**防误用**，不是沙箱——真正的隔离在
/// 「App 的用户数据不进这套接口」那一步。
library;

import 'ext_text.dart';

/// 敏感权限：市场清单里必须声明才会被放行。
const Set<String> kSensitivePermissions = {
  'storage',
  'network',
  'campus_net',
  'ai',
  'notification',
  'secrets',
  'clipboard',
  'login',
  'background',
  'files',
  // 语音输入：系统识别器要录音权限（用户点麦克风时才申请，识别结果只回填输入框）
  'voice',
  // 相机：扫码（取景 / 相册识码）与拍照（拍一张压缩后交给拓展）
  'camera',
  // 课表：只读当前学期课程名 / 时间 / 地点 / 老师，不含成绩与学籍
  'timetable',
  // 情侣课表配对：同一 Wi-Fi / 热点下把课表快照直传给对方，不经过服务器
  'couple',
  // 跳转到外部应用 / 微信小程序 / 系统浏览器
  'open',
};

/// 权限的中文说明（与市场仓库 `market_manifest.dart` 的文案保持一致）。
///
/// getter 而不是 const：文案在 `PluginI18n.load` 之后才读得到，const 里不能调 `etx()`。
Map<String, String> get kPermissionLabels => {
  'storage': etx('ext.perm.storage'),
  'network': etx('ext.perm.network'),
  'campus_net': etx('ext.perm.campusNet'),
  'ai': etx('ext.perm.ai'),
  'notification': etx('ext.perm.notification'),
  'secrets': etx('ext.perm.secrets'),
  'clipboard': etx('ext.perm.clipboard'),
  'login': etx('ext.perm.login'),
  'background': etx('ext.perm.background'),
  'files': etx('ext.perm.files'),
  'voice': etx('ext.perm.voice'),
  'camera': etx('ext.perm.camera'),
  'timetable': etx('ext.perm.timetable'),
  'couple': etx('ext.perm.couple'),
  'open': etx('ext.perm.open'),
  'theme': etx('ext.perm.theme'),
  'toast': etx('ext.perm.toast'),
  'close': etx('ext.perm.close'),
  'card': etx('ext.perm.card'),
};

/// 接口 → 需要的敏感权限。不在这张表里的方法属于基础接口，永远放行。
/// （`network` 不在这张表里：它管的是页面能不能联网，由内核注入的 CSP 落实。）
const Map<String, String> kMethodPermissions = {
  'storage.get': 'storage',
  'storage.set': 'storage',
  'storage.remove': 'storage',
  'ai.chat': 'ai',
  'ai.chatTools': 'ai',
  'ai.chatToolsStream': 'ai',
  'ai.models': 'ai',
  'ai.current': 'ai',
  'ai.setModel': 'ai',
  'notify.show': 'notification',
  'notify.schedule': 'notification',
  'notify.cancel': 'notification',
  'notify.cancelAll': 'notification',
  'secrets.get': 'secrets',
  'secrets.set': 'secrets',
  'secrets.remove': 'secrets',
  'net.request': 'network',
  'net.campus': 'campus_net',
  'clipboard.read': 'clipboard',
  'clipboard.write': 'clipboard',
  'login.open': 'login',
  'login.clear': 'login',
  'background.keepAlive': 'background',
  'files.pick': 'files',
  'files.save': 'files',
  'voice.start': 'voice',
  'voice.stop': 'voice',
  'voice.cancel': 'voice',
  'voice.available': 'voice',
  'scan.open': 'camera',
  // 拍照（同理走 camera 权限：都是一次明确按下快门）
  'camera.capture': 'camera',
  'camera.scan': 'camera',
  'camera.setGuide': 'camera',
  'camera.available': 'camera',
  'timetable.get': 'timetable',
  'couple.status': 'couple',
  'couple.invite': 'couple',
  'couple.join': 'couple',
  'couple.sync': 'couple',
  'couple.leave': 'couple',
  'app.openExternal': 'open',
  'app.openMiniProgram': 'open',
};

/// 服务名 → 需要的权限：给「源码体检」用（拓展工坊自检、市场 `check` 共用）。
///
/// 只收「一个服务对应一个权限」的：`net`、`files` 各有两种权限 / 文案，单独查。
const Map<String, String> kServicePermissions = {
  'storage': 'storage',
  'secrets': 'secrets',
  'notify': 'notification',
  'clipboard': 'clipboard',
  'login': 'login',
  'background': 'background',
  'ai': 'ai',
  'voice': 'voice',
  'scan': 'camera',
  'camera': 'camera',
  'timetable': 'timetable',
  'couple': 'couple',
};

/// 敏感权限的中文说明列表（市场页 / 安装弹窗 / 详情页共用）。
List<String> describeSensitivePermissions(Iterable<String> permissions) => [
  for (final p in kSensitivePermissions)
    if (permissions.contains(p)) kPermissionLabels[p] ?? p,
];
