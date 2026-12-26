import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api_client.dart';
import '../app_state.dart';
import '../core_text.dart';
import '../direct/campus_direct.dart';
import '../direct/epay.dart';
import '../direct/mock_campus_server.dart';
import '../direct/school.dart';
import '../json_num.dart';
import '../widgets/common.dart';
import '../widgets/floating_tabs_header.dart';
import 'connect_credentials_card.dart';
import 'connect_direct_section.dart';
import 'connect_mock_card.dart';
import 'connect_school_card.dart';
import 'connect_server_section.dart';
import 'connect_service_card.dart';

// 各段与各卡拆到同目录文件，这里 re-export 保持 connect_page.dart 的出口不变。
export 'connect_common.dart';
export 'connect_credentials_card.dart';
export 'connect_direct_section.dart';
export 'connect_mock_card.dart';
export 'connect_school_card.dart';
export 'connect_self_host_card.dart';
export 'connect_server_section.dart';

/// 连接设置：服务器模式（填服务器地址 + 该服务器的账号）与直连模式（填学校系统信息 + 校园凭据）。
class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key});

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  late AppMode _mode = AppState.I.mode;

  /// 模式滑块的连续位置（0 = 服务器 / 1 = 直连）：下方两套设置跟着它一起左右滑动。
  final ValueNotifier<double> _tabPos = ValueNotifier<double>(0);

  /// 在页面区域横滑时写这里（非 null = 拖动中），交给 GlassTabs 驱动同一个位置。
  final ValueNotifier<double?> _tabDrag = ValueNotifier<double?>(null);

  /// 「服务状态」卡：开启状态、加载中与折叠状态。
  bool _statusLoading = false;
  bool _statusOpen = true;

  int get _tabIndex => _mode == AppMode.server ? 0 : 1;

  final _server = TextEditingController();
  bool _serverTesting = false;
  String? _serverProbe;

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

  // 服务器模式的校园卡凭据（校付宝本机直连）。**不复用直连那一组控制器**：两套面板
  // 同时在树里，同一个 TextEditingController 挂两个输入框会串光标与选区。
  final _serverSid = TextEditingController();
  final _serverPwd = TextEditingController();
  final _serverPayPwd = TextEditingController();
  final _serverDormBuilding = TextEditingController();
  final _serverDormRoom = TextEditingController();
  final _serverRealName = TextEditingController();

  bool _testing = false;
  List<ProbeResult>? _probes;
  String? _error;
  String? _ok;

  @override
  void initState() {
    super.initState();
    _tabPos.value = _tabIndex.toDouble();
    final st = AppState.I;
    _server.text = st.serverUrl;
    _loadSchool(st.school);
    _reloadCreds();
    unawaited(_loadStatus());
  }

  /// 把本机校园凭据灌进两套面板的输入框。
  ///
  /// 切换模式时也要重灌：两套面板编辑的是同一份 [CampusCreds]，不重灌的话「在另一套里
  /// 改了并保存」之后，这一套的旧值一保存就会把新值盖回去。
  void _reloadCreds() {
    final c = AppState.I.creds;
    final dorm = splitDorm(c.dorm);
    _sid.text = c.studentId;
    _pwd.text = c.password;
    _payPwd.text = c.payPassword;
    _dormBuilding.text = dorm.building;
    _dormRoom.text = dorm.room;
    _realName.text = c.realName;
    _grade.text = c.grade;
    _serverSid.text = c.studentId;
    _serverPwd.text = c.password;
    _serverPayPwd.text = c.payPassword;
    _serverDormBuilding.text = dorm.building;
    _serverDormRoom.text = dorm.room;
    _serverRealName.text = c.realName;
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
      _server,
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
      _serverSid,
      _serverPwd,
      _serverPayPwd,
      _serverDormBuilding,
      _serverDormRoom,
      _serverRealName,
    ]) {
      c.dispose();
    }
    _tabPos.dispose();
    _tabDrag.dispose();
    super.dispose();
  }

  void _setTab(int i) {
    if (i == _tabIndex) return;
    setState(() {
      _mode = i == 0 ? AppMode.server : AppMode.direct;
      _probes = null;
      _error = null;
      _ok = null;
    });
    // 换到另一套面板：按当前凭据重灌，别让陈旧输入在下次保存时盖掉新值。
    _reloadCreds();
  }

  /// 切模式：两套设置的重心与「服务状态」卡内容都跟着当前模式走。
  void _switchMode(int i) {
    _setTab(i);
    unawaited(_loadStatus());
  }

  /// 拉一次服务状态（隧道 / 直连连通情况与各项登录就绪）；失败时保留上一次结果。
  Future<void> _loadStatus() async {
    if (!AppState.I.loggedIn) return;
    setState(() => _statusLoading = true);
    try {
      AppState.I.statusInfo = await ApiClient.I.status();
    } catch (_) {
      // 状态取不到不打断连接设置：卡片沿用上一次结果
    }
    if (mounted) setState(() => _statusLoading = false);
  }

  /// 断开当前会话（直连清会话 / 服务器断隧道），并刷新状态。
  Future<void> _disconnectVpn() async {
    final direct = AppState.I.direct;
    String text;
    try {
      await ApiClient.I.disconnect();
      text = direct
          ? coreT('connect.service.disconnectDirectDone')
          : coreT('connect.service.disconnectVpnDone');
    } catch (e) {
      text = coreT('connect.service.disconnectFailed', ['$e']);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
    await _loadStatus();
  }

  void _onTabDragStart(DragStartDetails _) => _tabDrag.value = _tabPos.value;

  void _onTabDragUpdate(DragUpdateDetails d) {
    final w = MediaQuery.sizeOf(context).width;
    if (w <= 0) return;
    // 与内容方向一致：往左拖 = 去下一格。
    final next = ((_tabDrag.value ?? _tabPos.value) - d.delta.dx / w).clamp(
      0.0,
      1.0,
    );
    _tabDrag.value = next;
    // 「界面实时跟着滑块切换」关掉时不在拖动中换——等松手落位再换。
    if (AppState.I.followSlider) _setTab(next.round());
  }

  void _onTabDragEnd(DragEndDetails d) {
    final w = MediaQuery.sizeOf(context).width;
    final v = (-d.velocity.pixelsPerSecond.dx / (w <= 0 ? 1 : w)).clamp(
      -8.0,
      8.0,
    );
    var target = (_tabDrag.value ?? _tabPos.value).round().clamp(0, 1);
    final next = target + (v > 0 ? 1 : -1);
    if (v.abs() >= 5.0 && next >= 0 && next <= 1) target = next; // 甩动多滑一格。
    _tabDrag.value = null; // 交还弹簧：滑块从当前位置弹到落点。
    _switchMode(target);
  }

  /// 两套设置并排放在同一个 Stack 里：最贴近滑块的那套决定高度，另一套跟着位置滑进滑出。
  ///
  /// 结构与二课活动 / 二课分数页一致：两页各自**整屏宽**，按 `(i - pos) * w` 平移，
  /// 横向裁剪交给外层 ListView 的 viewport —— 裁剪线正好落在屏幕边缘。
  /// （以前这块留在 ListView 的 12px 内边距里、自己用 ClipRect 裁，裁剪线落在内边距
  /// 内沿，拖动时卡片会在离屏幕边 12px 处被竖直切一刀，也就是「切边」。）
  ///
  /// 另外两处细节：
  /// * 完全滑出屏幕的那套用 [Offstage] 彻底不画 —— 它的 AppCard 外投影会渗回可见区；
  /// * 高度由最贴近滑块的那套决定，另一套用 Positioned 按自身高度布局。
  Widget _slidingSections(AppState st) {
    // 两套表单只在页面状态变化时构建一次；跟手滑动只搬动这两个已建好的子树，
    // 不再每个弹簧 tick 重跑 _serverPanel / _directPanel 的整棵表单。
    final panels = [
      RepaintBoundary(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _sidePad),
          child: _serverPanel(st),
        ),
      ),
      RepaintBoundary(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _sidePad),
          child: _directPanel(st),
        ),
      ),
    ];
    return ValueListenableBuilder<double>(
      valueListenable: _tabPos,
      builder: (context, rawPos, _) {
        // 开关关掉时两套设置不跟滑块连续滑，只按已落位的模式显示（松手才切）。
        final pos = AppState.I.followSlider ? rawPos : _tabIndex.toDouble();
        final w = MediaQuery.sizeOf(context).width;
        final active = pos.round().clamp(0, 1);
        final other = 1 - active;
        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          // 顶部锚定：默认的居中会让内容在高度动画期间整体上下漂移。
          alignment: Alignment.topCenter,
          // 纵向不裁：默认 hardEdge 会沿这块的边界把 AppCard 的外投影切断。
          clipBehavior: Clip.none,
          child: Stack(
            // 横向也不裁：滑到屏幕外的那半交给外层 ListView 的 viewport 按屏幕
            // 边缘切。在这里再裁一次，裁剪线会落在这块的内边距内沿（离屏幕边
            // 12px），拖动时卡片就被竖直切一刀——二课活动 / 二课分数页没有这个。
            clipBehavior: Clip.none,
            children: [
              // 当前这套：既是滑动的一方，也决定这块的高度。
              Transform.translate(
                offset: Offset((active - pos) * w, 0),
                child: panels[active],
              ),
              // 另一套按自身高度布局（不能 Positioned.fill：会被拉成当前那套的高度）。
              Positioned(
                left: (other - pos) * w,
                top: 0,
                width: w,
                child: Offstage(
                  offstage: (other - pos).abs() >= 0.999,
                  child: TickerMode(
                    enabled: (other - pos).abs() < 0.999,
                    child: panels[other],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 服务器模式段。
  Widget _serverPanel(AppState st) => ConnectServerSection(
    server: _server,
    probing: _serverTesting,
    probe: _serverProbe,
    onProbe: _probeServer,
    onSave: _save,
    demo: st.demo,
    loggedIn: st.token != null,
    username: st.username,
    serverUrl: st.serverUrl,
    remember: st.remember,
    onRememberChanged: (v) => st.setRemember(v),
    // 校园码 / 电费 / 校园卡充值走校付宝公网直连；抢课通过服务器代理时也要用这份学号 /
    // 统一身份认证密码登录教务，所以服务器模式也要填这两项。
    campusCard: ConnectCredentialsCard(
      title: coreT('connect.creds.cardTitle'),
      hint: coreT('connect.creds.ecardHint'),
      testLabel: coreT('connect.creds.ecardTest'),
      showAuthPassword: true,
      showGrade: false,
      sid: _serverSid,
      pwd: _serverPwd,
      payPwd: _serverPayPwd,
      dormBuilding: _serverDormBuilding,
      dormRoom: _serverDormRoom,
      realName: _serverRealName,
      testing: _testing,
      probes: _probes,
      onSave: _save,
      onTest: _testEcard,
    ),
  );

  /// 直连模式段。
  Widget _directPanel(AppState st) => ConnectDirectSection(
    mockCard: kDebugMode
        ? ConnectMockCard(testing: _testing, onUseMock: _useMock)
        : null,
    credentials: ConnectCredentialsCard(
      sid: _sid,
      pwd: _pwd,
      payPwd: _payPwd,
      payPasswordHint: coreT('connect.creds.payPasswordHint'),
      dormBuilding: _dormBuilding,
      dormRoom: _dormRoom,
      realName: _realName,
      grade: _grade,
      testing: _testing,
      probes: _probes,
      onSave: _save,
      onTest: _testDirect,
    ),
    schoolCard: ConnectSchoolCard(
      schools: st.schools,
      school: st.school,
      name: _schoolName,
      authBase: _authBase,
      jwxtBase: _jwxtBase,
      xgBase: _xgBase,
      ecardBase: _ecardBase,
      aesKey: _aesKey,
      allowSelfSigned: _allowSelfSigned,
      onSelfSignedChanged: (v) => setState(() => _allowSelfSigned = v),
      onAdd: _addSchool,
      onRemove: _removeSchool,
      onPick: _pickSchool,
    ),
  );

  /// 用空体登录请求探测服务器；空地址就地提示，不发请求。
  Future<void> _probeServer() async {
    final url = AppState.normalizeServer(_server.text);
    if (url.isEmpty) {
      setState(() => _serverProbe = coreT('connect.page.serverUrlFirst'));
      return;
    }
    setState(() {
      _serverTesting = true;
      _serverProbe = null;
    });
    final result = await probeServerEndpoint(url);
    if (!mounted) return;
    setState(() {
      _serverProbe = result;
      _serverTesting = false;
    });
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

  /// 服务器模式的「测试校园卡」：先探校付宝可达性，再用表单里的凭据真登录取一次码。
  /// 只读（不写任何数据）；用完还原凭据——点「测试」不等于「保存」。
  Future<void> _testEcard() async {
    final st = AppState.I;
    final backup = CampusCreds.fromJson(st.creds.toJson());
    setState(() {
      _testing = true;
      _probes = null;
      _error = null;
    });
    st.creds
      ..studentId = _serverSid.text.trim()
      ..payPassword = _serverPayPwd.text
      ..dorm = composeDorm(
        _serverDormBuilding.text.trim(),
        _serverDormRoom.text.trim(),
      )
      ..realName = _serverRealName.text.trim();
    CampusDirect.I.forgetLoginState();
    try {
      final probes = await testEcardReachability();
      try {
        final r = await ApiClient.I.ecard();
        final balance = asDouble((r['data'] as Map?)?['card_balance']);
        probes.add((
          name: coreT('connect.creds.ecardTest'),
          ok: true,
          detail: balance == null
              ? coreT('campus.probe.reachable')
              : coreT('campus.ecard.balanceOk', [balance.toStringAsFixed(2)]),
        ));
      } on ApiError catch (e) {
        probes.add((
          name: coreT('connect.creds.ecardTest'),
          ok: false,
          detail: e.message,
        ));
      } catch (e) {
        probes.add((
          name: coreT('connect.creds.ecardTest'),
          ok: false,
          detail: '$e',
        ));
      }
      if (mounted) setState(() => _probes = probes);
    } finally {
      st.creds = backup;
      CampusDirect.I.forgetLoginState();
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
      await st.setMode(AppMode.direct);
      await st.persistDirect();
      CampusDirect.I.forgetLoginState();
      st.statusInfo = null;
      st.studentInfo = null;
      if (!mounted) return;
      setState(() {
        _mode = AppMode.direct;
        _loadSchool(p);
        _sid.text = MockCampusServer.studentId;
        _pwd.text = MockCampusServer.password;
        _payPwd.text = MockCampusServer.payPassword;
        final dorm = splitDorm(MockCampusServer.dorm);
        _dormBuilding.text = dorm.building;
        _dormRoom.text = dorm.room;
        _realName.text = MockCampusServer.realName;
        _grade.text = MockCampusServer.grade;
        _ok = coreT('connect.page.mockSwitched', [
          MockCampusServer.instance.baseUrl,
        ]);
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = coreT('connect.page.mockFailed', [e]));
      }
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
        title: Text(coreT('connect.page.addSchool')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassField(
              label: coreT('connect.school.name'),
              controller: name,
              autofocus: true,
            ),
            const SizedBox(height: 12),
            GlassField(
              label: coreT('connect.page.schoolDomain'),
              controller: domain,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(coreT('action.cancel')),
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
            child: Text(coreT('action.add')),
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
      setState(() => _error = coreT('connect.page.keepOneSchool'));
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

  /// 保存当前模式的设置（服务器地址 / 学校档案 + 校园凭据）。
  Future<void> _save() async {
    final st = AppState.I;
    setState(() {
      _error = null;
      _ok = null;
    });
    if (_mode == AppMode.server) {
      // 校付宝本机直连用的凭据（学号 / 支付密码 / 寝室 / 姓名）：服务器模式不再从服务器读。
      final dormBuilding = _serverDormBuilding.text.trim();
      final dormRoom = _serverDormRoom.text.trim();
      if (dormBuilding.isEmpty != dormRoom.isEmpty) {
        setState(() => _error = coreT('connect.page.dormPair'));
        return;
      }
      await st.setServer(_server.text);
      await st.setMode(AppMode.server);
      st.creds
        ..studentId = _serverSid.text.trim()
        ..password = _serverPwd.text
        ..payPassword = _serverPayPwd.text
        ..dorm = composeDorm(dormBuilding, dormRoom)
        ..realName = _serverRealName.text.trim();
      // 凭据换了：校付宝令牌与 Cookie 作废，下次查询重新登录。
      CampusDirect.I.forgetLoginState();
      await st.persistDirect();
      st.statusInfo = null;
      st.studentInfo = null;
      if (mounted) {
        setState(() => _ok = coreT('connect.page.savedServer', [st.serverUrl]));
      }
      unawaited(_loadStatus());
      return;
    }
    final school = _draftSchool();
    if (!school.isComplete) {
      setState(() => _error = coreT('connect.page.needFourBases'));
      return;
    }
    final grade = _grade.text.trim();
    if (grade.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(grade)) {
      setState(() => _error = coreT('connect.page.gradeFormat'));
      return;
    }
    final dormBuilding = _dormBuilding.text.trim();
    final dormRoom = _dormRoom.text.trim();
    if (dormBuilding.isEmpty != dormRoom.isEmpty) {
      setState(() => _error = coreT('connect.page.dormPair'));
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
    await st.setMode(AppMode.direct);
    CampusDirect.I.forgetLoginState();
    await st.persistDirect();
    st.statusInfo = null;
    st.studentInfo = null;
    if (mounted) {
      setState(
        () => _ok = _pwd.text.isEmpty
            ? coreT('connect.page.savedNoPassword')
            : coreT('connect.page.savedDirect', [school.name]),
      );
    }
    unawaited(_loadStatus());
  }

  /// 悬浮切换器占的高度（列表顶部要让出这么多，内容才不会被它压住）。
  static const double _tabsRowHeight = 50;

  /// 列表的水平内边距；滑动裁剪要按它把裁剪线推到屏幕边缘（见 [_HorizontalClipper]）。
  static const double _sidePad = 12;

  /// 悬浮玻璃胶囊里的模式切换器（外层玻璃面由 [FloatingTabsHeader] 提供）。
  Widget _tabsRow() => GlassTabs(
    flat: true,
    labels: [
      coreT('connect.page.modeServer'),
      coreT('connect.page.modeDirect'),
    ],
    index: _tabIndex,
    position: _tabPos,
    dragPosition: _tabDrag,
    onChanged: _switchMode,
    height: 32,
    fontSize: 11.5,
  );

  @override
  Widget build(BuildContext context) {
    final st = AppState.I;
    // 整页监听 AppState：顶栏样式开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 顶栏留白要在建 Scaffold 之前算（body 里的 MediaQuery 已扣掉状态栏）。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(coreT('connect.page.title')),
            actions: [
              if (st.loggedIn)
                IconButton(
                  onPressed: _statusLoading ? null : _loadStatus,
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: coreT('connect.service.refresh'),
                ),
            ],
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            // 模式切换器悬浮在顶栏下方：下划收起、上滑展开（同二课活动 / 分数页）。
            child: FloatingTabsHeader(
              topInset: topInset,
              header: _tabsRow(),
              dragPosition: _tabDrag,
              child: GestureDetector(
                // 页面区域横滑切模式；页面内部真接住横滑的组件（滑块自己）照旧优先。
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: _onTabDragStart,
                onHorizontalDragUpdate: _onTabDragUpdate,
                onHorizontalDragEnd: _onTabDragEnd,
                onHorizontalDragCancel: () => _tabDrag.value = null,
                child: ListView(
                  // 左右不留内边距：滑动区要能顶到屏幕边缘（横向裁剪线才落在屏幕边），
                  // 各家自己的 12 由内部 Padding 给（见 [_sidePad]）。
                  padding: EdgeInsets.fromLTRB(
                    0,
                    8 + topInset + _tabsRowHeight,
                    0,
                    24,
                  ),
                  children: [
                    // 服务状态从「我的」收进连接设置：登录后固定在顶部，按当前模式展示。
                    if (st.loggedIn) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: _sidePad,
                        ),
                        child: ConnectServiceCard(
                          st: st,
                          status: st.statusInfo,
                          connected:
                              (st.statusInfo?['session']
                                  as Map<String, dynamic>?)?['connected'] ==
                              true,
                          loading: _statusLoading,
                          open: _statusOpen,
                          onToggle: () =>
                              setState(() => _statusOpen = !_statusOpen),
                          onDisconnect: _disconnectVpn,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    // 下方两套设置跟着滑块一起左右滑动（与主界面切页同一套观感）。
                    _slidingSections(st),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: _sidePad,
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: SemColors.dangerSoft,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: SemColors.danger.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: SemColors.danger,
                              height: 1.6,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (_ok != null) ...[
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: _sidePad,
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: SemColors.successSoft,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: SemColors.success.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            _ok!,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: SemColors.success,
                              height: 1.6,
                            ),
                          ),
                        ),
                      ),
                    ],
                    // 说明文案统一沉到页底。
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: _sidePad),
                      child: PageNotes(
                        lines: [
                          coreT('connect.page.noteServer'),
                          coreT('connect.page.noteDirect'),
                          coreT('connect.page.noteLocalOnly'),
                          coreT('connect.page.noteName'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
