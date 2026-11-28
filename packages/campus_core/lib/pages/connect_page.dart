import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../direct/campus_direct.dart';
import '../direct/epay.dart';
import '../direct/mock_campus_server.dart';
import '../direct/school.dart';
import '../widgets/common.dart';
import 'connect_credentials_card.dart';
import 'connect_mock_card.dart';
import 'connect_proxy_card.dart';
import 'connect_proxy_probe.dart';
import 'connect_school_card.dart';
import 'connect_self_host_card.dart';
import 'login_page.dart';

// 各卡拆到同目录文件，这里 re-export 保持 connect_page.dart 的出口不变。
export 'connect_common.dart';
export 'connect_credentials_card.dart';
export 'connect_mock_card.dart';
export 'connect_proxy_card.dart';
export 'connect_proxy_probe.dart';
export 'connect_school_card.dart';
export 'connect_self_host_card.dart';

/// 连接设置：一套校园账号（学号 + 统一身份认证密码）填哪里都一致；
/// 下面可选填校园网代理，用于不在校园网 / 校内 VPN 时从代理出去。
class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key});

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  final _schoolName = TextEditingController();
  final _authBase = TextEditingController();
  final _jwxtBase = TextEditingController();
  final _xgBase = TextEditingController();
  final _ecardBase = TextEditingController();
  final _aesKey = TextEditingController();
  bool _allowSelfSigned = false;

  final _sid = TextEditingController();
  final _pwd = TextEditingController();
  final _payPwd = TextEditingController();
  final _dormBuilding = TextEditingController(); // 楼号，如 24。
  final _dormRoom = TextEditingController(); // 寝室号，如 1016。
  final _realName = TextEditingController();
  final _grade = TextEditingController();
  final _proxy = TextEditingController();

  bool _testing = false;
  List<ProbeResult>? _probes;
  String? _error;
  String? _ok;

  @override
  void initState() {
    super.initState();
    final st = AppState.I;
    _loadSchool(st.school);
    _sid.text = st.creds.studentId;
    _pwd.text = st.creds.password;
    _payPwd.text = st.creds.payPassword;
    final dorm = splitDorm(st.creds.dorm);
    _dormBuilding.text = dorm.building;
    _dormRoom.text = dorm.room;
    _realName.text = st.creds.realName;
    _grade.text = st.creds.grade;
    _proxy.text = st.proxy?.url ?? '';
  }

  /// 把学校档案写进表单。
  void _loadSchool(SchoolProfile s) {
    _schoolName.text = s.name;
    _authBase.text = s.authBase;
    _jwxtBase.text = s.jwxtBase;
    _xgBase.text = s.xgBase;
    _ecardBase.text = s.ecardBase;
    _aesKey.text = s.dektAesKey;
    _allowSelfSigned = s.allowSelfSigned;
  }

  /// 用表单当前值组一份学校档案草稿。
  SchoolProfile _draftSchool() => SchoolProfile(
    name: _schoolName.text.trim(),
    authBase: _authBase.text.trim(),
    jwxtBase: _jwxtBase.text.trim(),
    xgBase: _xgBase.text.trim(),
    ecardBase: _ecardBase.text.trim(),
    dektAesKey: _aesKey.text.trim(),
    allowSelfSigned: _allowSelfSigned,
  );

  @override
  void dispose() {
    for (final c in [
      _schoolName,
      _authBase,
      _jwxtBase,
      _xgBase,
      _ecardBase,
      _aesKey,
      _sid,
      _pwd,
      _payPwd,
      _dormBuilding,
      _dormRoom,
      _realName,
      _grade,
      _proxy,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// 用草稿地址探测四个学校系统；结束恢复原学校，真正切换交给「保存」。
  Future<void> _testDirect() async {
    final original = AppState.I.school;
    setState(() {
      _testing = true;
      _probes = null;
      _error = null;
    });
    await AppState.I.setSchool(_draftSchool());
    try {
      final r = await CampusDirect.I.testConnection();
      if (mounted) setState(() => _probes = r);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      await AppState.I.setSchool(original);
      if (mounted) setState(() => _testing = false);
    }
  }

  /// 调试：一键切到本机模拟校园服务（四个系统都在 127.0.0.1，凭据用模拟值）。
  Future<void> _useMock() async {
    setState(() {
      _testing = true;
      _error = null;
      _ok = null;
      _probes = null;
    });
    try {
      await MockCampusServer.instance.start();
      final p = MockCampusServer.instance.profile();
      final st = AppState.I;
      await st.upsertSchool(p);
      await st.setSchool(p);
      st.creds
        ..studentId = MockCampusServer.studentId
        ..password = MockCampusServer.password
        ..payPassword = MockCampusServer.payPassword
        ..dorm = MockCampusServer.dorm
        ..realName = MockCampusServer.realName
        ..grade = MockCampusServer.grade;
      await st.persistDirect();
      CampusDirect.I.forgetLoginState();
      st.statusInfo = null;
      st.studentInfo = null;
      if (!mounted) return;
      setState(() {
        _loadSchool(p);
        _sid.text = MockCampusServer.studentId;
        _pwd.text = MockCampusServer.password;
        _payPwd.text = MockCampusServer.payPassword;
        final dorm = splitDorm(MockCampusServer.dorm);
        _dormBuilding.text = dorm.building;
        _dormRoom.text = dorm.room;
        _realName.text = MockCampusServer.realName;
        _grade.text = MockCampusServer.grade;
        _ok =
            '已切到本地模拟服务（${MockCampusServer.instance.baseUrl}）：教务 / 统一认证 / 学工 / 校园卡都在本机模拟。返回首页查询会弹出验证码，图片上的数字就是答案（日志里也会打印）。';
      });
    } catch (e) {
      if (mounted) setState(() => _error = '本地模拟服务启动失败：$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  /// 弹窗添加一所学校（只填名称与域名，地址由域名推导）。
  Future<void> _addSchool() async {
    final name = TextEditingController();
    final domain = TextEditingController();
    final created = await showDialog<SchoolProfile>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加学校'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassField(label: '学校名称', controller: name, autofocus: true),
            const SizedBox(height: 12),
            GlassField(label: '学校域名', controller: domain),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final n = name.text.trim();
              if (n.isEmpty) return;
              final p = SchoolProfile.fromDomain(domain.text);
              Navigator.pop(
                ctx,
                SchoolProfile(
                  name: n,
                  authBase: p.authBase,
                  jwxtBase: p.jwxtBase,
                  xgBase: p.xgBase,
                  ecardBase: p.ecardBase,
                ),
              );
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
    name.dispose();
    domain.dispose();
    if (created == null) return;
    await AppState.I.upsertSchool(created);
    await AppState.I.setSchool(created);
    CampusDirect.I.forgetLoginState();
    if (!mounted) return;
    setState(() {
      _loadSchool(created);
      _probes = null;
    });
  }

  /// 删除当前学校档案（至少保留一个）。
  Future<void> _removeSchool() async {
    final name = AppState.I.school.name;
    if (AppState.I.schools.length <= 1) {
      setState(() => _error = '至少保留一个学校');
      return;
    }
    await AppState.I.removeSchool(name);
    CampusDirect.I.forgetLoginState();
    if (!mounted) return;
    setState(() {
      _loadSchool(AppState.I.school);
      _probes = null;
    });
  }

  /// 切换到另一所学校档案并刷新表单。
  Future<void> _pickSchool(SchoolProfile s) async {
    await AppState.I.setSchool(s);
    CampusDirect.I.forgetLoginState();
    if (!mounted) return;
    setState(() {
      _loadSchool(s);
      _probes = null;
    });
  }

  /// 保存学校档案 + 校园凭据（代理单独保存，见 [_saveProxy]）。
  Future<void> _save() async {
    final st = AppState.I;
    setState(() {
      _error = null;
      _ok = null;
    });
    final school = _draftSchool();
    if (!school.isComplete) {
      setState(() => _error = '需要四个学校系统地址（教务 / 学工 / 统一认证 / 校园卡）');
      return;
    }
    final grade = _grade.text.trim();
    if (grade.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(grade)) {
      setState(() => _error = '年级请填 4 位入学年，如 2027');
      return;
    }
    final dormBuilding = _dormBuilding.text.trim();
    final dormRoom = _dormRoom.text.trim();
    if (dormBuilding.isEmpty != dormRoom.isEmpty) {
      setState(() => _error = '楼号和寝室号请一起填写（电费查询用，不用可都留空）');
      return;
    }
    await st.upsertSchool(school);
    await st.setSchool(school);
    st.creds
      ..studentId = _sid.text.trim()
      ..password = _pwd.text
      ..payPassword = _payPwd.text
      ..dorm = composeDorm(dormBuilding, dormRoom)
      ..realName = _realName.text.trim()
      ..grade = grade;
    CampusDirect.I.forgetLoginState();
    await st.persistDirect();
    st.statusInfo = null;
    st.studentInfo = null;
    if (!mounted) return;
    setState(
      () => _ok = _pwd.text.isEmpty
          ? '已保存学校信息：还需填写统一身份认证密码才能查询校园数据'
          : '已保存：${school.name}（首次查询会要求输入验证码）',
    );
  }

  /// 保存代理：格式不对就地报，生效后清登录态让下一次查询走新出口。
  Future<void> _saveProxy() async {
    final st = AppState.I;
    await st.setProxyUrl(_proxy.text);
    CampusDirect.I.forgetLoginState();
  }

  /// 探测代理（HTTP(S) 只看可达，SOCKS5 真连一次教务域名）。
  Future<String> _testProxy() => probeCampusProxy(_proxy.text);

  @override
  Widget build(BuildContext context) {
    final st = AppState.I;
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: const Text('连接设置')),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
              children: [
                if (kDebugMode) ...[
                  ConnectMockCard(testing: _testing, onUseMock: _useMock),
                  const SizedBox(height: 10),
                ],
                _banner(st),
                const SizedBox(height: 10),
                ConnectCredentialsCard(
                  sid: _sid,
                  pwd: _pwd,
                  payPwd: _payPwd,
                  dormBuilding: _dormBuilding,
                  dormRoom: _dormRoom,
                  realName: _realName,
                  grade: _grade,
                  testing: _testing,
                  probes: _probes,
                  onSave: _save,
                  onTest: _testDirect,
                ),
                const SizedBox(height: 10),
                ConnectSchoolCard(
                  schools: st.schools,
                  school: st.school,
                  name: _schoolName,
                  authBase: _authBase,
                  jwxtBase: _jwxtBase,
                  xgBase: _xgBase,
                  ecardBase: _ecardBase,
                  aesKey: _aesKey,
                  allowSelfSigned: _allowSelfSigned,
                  onSelfSignedChanged: (v) =>
                      setState(() => _allowSelfSigned = v),
                  onAdd: _addSchool,
                  onRemove: _removeSchool,
                  onPick: _pickSchool,
                ),
                const SizedBox(height: 10),
                ConnectProxyCard(
                  controller: _proxy,
                  current: st.proxy,
                  onSave: _saveProxy,
                  onTest: _testProxy,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  _notice(_error!, SemColors.dangerSoft, SemColors.danger),
                ],
                if (_ok != null) ...[
                  const SizedBox(height: 10),
                  _notice(_ok!, SemColors.successSoft, SemColors.success),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const LoginPage()),
                        ),
                        child: const Text('去登录'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const ConnectSelfHostCard(),
                const SizedBox(height: 10),
                const PageNotes(
                  lines: [
                    '所有数据都由本机直接访问学校系统取回，不经过任何服务器；账号密码与直连一样是学号 + 统一身份认证密码。',
                    '不在校园网 / 校内 VPN 时，在最下方填一个可用的代理服务器（SOCKS5 或 HTTP(S)），让请求从代理出去。',
                    '校园凭据与代理账号只保存在本机，不会上传。',
                    '「姓名」留空时查学工会自动补全（校园卡登录用）。',
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 顶部说明：当前入口是哪种（校园网 / 代理 / 未配置）。
  Widget _banner(AppState st) {
    final proxy = st.proxy;
    final text = proxy == null
        ? '不用代理：请确保设备已连接校园网或校内 VPN（校园内网）。'
        : '当前经 ${proxy.label} ${proxy.host}:${proxy.port} 访问校园内网。';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: SemColors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: SemColors.warning.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12.5, color: SemColors.warning, height: 1.7),
      ),
    );
  }

  Widget _notice(String text, Color bg, Color fg) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: fg.withValues(alpha: 0.3)),
    ),
    child: Text(text, style: TextStyle(fontSize: 12.5, color: fg, height: 1.6)),
  );
}
