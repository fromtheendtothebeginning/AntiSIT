/// App 备案号的构建期参数入口。
///
/// 备案号本体不写进仓库：本机放在被 .gitignore 忽略的 `dart_defines.json`
/// （`flutter build apk --dart-define-from-file=dart_defines.json`），GitHub 发版时由
/// 仓库变量 `ICP_BEIAN` 注入（见 release.yml）。不传就是空串，界面隐藏备案号一栏。
const String kIcpBeian = String.fromEnvironment('ICP_BEIAN');

/// 工信部 ICP/IP 地址/域名信息备案管理系统（备案号点击后的查询页）。
const String kIcpBeianUrl = 'https://beian.miit.gov.cn/';
