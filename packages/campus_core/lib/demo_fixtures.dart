// 演示模式的固定假数据：周课表 / 成绩 / 活动 / 加分明细 / 学业情况 / 电费历史。
// 响应结构与 campus-api.md 保持一致。

/// 演示学期起点（周一）。
const demoSemesterStart = '2026-09-07';

String _dt(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:'
    '${d.minute.toString().padLeft(2, '0')}:00';

final Map<String, dynamic> demoScore = {
  'student': {
    'xh': '25110001', 'xm': '张三', 'nj': '2026',
    'bmmc': '计算机学院', 'zymc': '计算机科学与技术', 'bjmc': '计科2501',
  },
  'total': 8.0,
  'credit': 5.5,
  'groups': [
    {'name': '德育', 'subtotal': 2.0, 'rows': [
      {'name': '讲座报告', 'value': 0.8},
      {'name': '主题教育', 'value': 0.4},
      {'name': '志愿公益', 'value': 0.8},
    ]},
    {'name': '劳育', 'subtotal': 3.0, 'rows': [
      {'name': '劳动课堂', 'value': 1.5},
      {'name': '社会实践', 'value': 1.5},
    ]},
    {'name': '美育', 'subtotal': 1.0, 'rows': []},
    {'name': '健康教育', 'subtotal': 0.5, 'rows': []},
  ],
};

Map<String, dynamic> demoGrades({Map<String, String>? query}) {
  final xnm = query?['xnm'];
  final xqm = query?['xqm'];
  List grades;
  List terms;
  if (xnm == '2025') {
    grades = _grades25;
    terms = [_term25_3];
  } else if (xnm == '2026') {
    grades = _grades26;
    terms = [_term26_3];
  } else {
    grades = [..._grades26, ..._grades25];
    terms = [_term26_3, _term25_3];
  }
  if (xqm == '12') grades = grades.where((g) => (g['xqmmc'] as String).contains('第二')).toList();
  double sumJd = 0, sumXf = 0;
  for (final g in grades) {
    final xf = double.tryParse('${g['xf']}') ?? 0;
    sumJd += (g['jd'] as num) * xf;
    sumXf += xf;
  }
  return {
    'grades': grades,
    'gpa': sumXf == 0 ? 0 : double.parse((sumJd / sumXf).toStringAsFixed(2)),
    'count': grades.length,
    'terms': terms,
  };
}

const _term26_3 = {'xnm': '2026', 'xqm': '3', 'xnmmc': '2026-2027学年', 'xqmmc': '第一学期'};
const _term25_3 = {'xnm': '2025', 'xqm': '3', 'xnmmc': '2025-2026学年', 'xqmmc': '第一学期'};

List<Map<String, dynamic>> get _grades26 => [
  _g('高等数学(上)', '92', '4.0', 4.2, '必修', '考试', '2026-2027学年', '第一学期'),
  _g('大学英语(一)', '88', '3.0', 3.8, '必修', '考试', '2026-2027学年', '第一学期'),
  _g('程序设计基础', '95', '4.0', 4.5, '必修', '考试', '2026-2027学年', '第一学期'),
  _g('思想道德与法治', '90', '2.5', 4.0, '必修', '考查', '2026-2027学年', '第一学期'),
  _g('大学体育(一)', '86', '1.0', 3.6, '必修', '考查', '2026-2027学年', '第一学期'),
  _g('军事理论', 'P', '1.0', 4.0, '必修', '考查', '2026-2027学年', '第一学期'),
];

List<Map<String, dynamic>> get _grades25 => [
  _g('高等数学(上)', '90', '4.0', 4.0, '必修', '考试', '2025-2026学年', '第一学期'),
  _g('线性代数', '85', '2.0', 3.5, '必修', '考试', '2025-2026学年', '第一学期'),
  _g('中国近现代史纲要', '92', '2.0', 4.2, '必修', '考查', '2025-2026学年', '第一学期'),
];

/// 演示成绩的课程信息（教师 / 课程号 / 班级号 / 开课学院）。
const Map<String, List<String>> _demoGradeMeta = {
  '高等数学(上)': ['张老师', 'B1221031', '2501387', '数理学院'],
  '大学英语(一)': ['李老师', 'B1221045', '2501388', '外国语学院'],
  '程序设计基础': ['王老师', 'B1221076', '2501391', '计算机学院'],
  '思想道德与法治': ['赵老师', 'B1221003', '2501379', '马克思主义学院'],
  '大学体育(一)': ['陈老师', 'B1221090', '2501402', '体育教学部'],
  '军事理论': ['刘老师', 'B1221012', '2501380', '学生工作部'],
  '线性代数': ['周老师', 'B1221032', '2501521', '数理学院'],
  '中国近现代史纲要': ['吴老师', 'B1221004', '2501518', '马克思主义学院'],
};

/// 演示成绩行。
///
/// 除总评外还要给**成绩详情要用的内部字段**（jxb_id / xh_id / xnm / xqm）：
/// 演示模式下点开某门课看「平时 / 期中 / 期末」时，靠这四个去取假的分项数据。
Map<String, dynamic> _g(String kcmc, String cj, String xf, num jd, String lb, String fs, String xn, String xq) {
  final xnm = RegExp(r'^([0-9]{4})').firstMatch(xn)?.group(1) ?? '';
  final meta = _demoGradeMeta[kcmc] ?? const ['李老师', 'B1221001', '2501001', '演示学院'];
  return {
    'kcmc': kcmc, 'cj': cj, 'xf': xf, 'jd': jd, 'xfjd': jd * (double.tryParse(xf) ?? 0),
    'kclbmc': lb, 'kcxzmc': '主修', 'khfsmc': fs,
    // 学期名必须是「第一学期 / 第二学期」：以前这里错填成校区名，
    // 于是「按学期筛选」在演示模式下永远不生效（xqmmc 里根本没有「第二」）。
    'xqmmc': xq, 'xnmmc': xn, 'sfxwkc': '否',
    'xnm': xnm, 'xqm': xq == '第二学期' ? '12' : '3',
    // 演示用的内部 ID：真实数据由正方返回，这里造两个稳定值供详情接口查。
    'jxb_id': 'demo-jxb-${kcmc.hashCode}', 'xh_id': 'demo-xh-25110001',
    'jsxm': meta[0], 'kch': meta[1], 'jxbmc': meta[2], 'kkbmmc': meta[3],
  };
}

/// 演示「成绩分项」：按课程名给一份造得出来的平时 / 期中 / 期末，
/// 让演示模式点开课程也能看到详情页长什么样（真实数据来自正方详情页）。
Map<String, dynamic> demoGradeDetail(String kcmc) {
  // 用课程名散列造分数，同一门课每次进来看都一样（不要每次刷新都变）。
  final h = kcmc.hashCode.abs();
  final usual = 88 + (h % 10);
  final mid = 82 + ((h ~/ 7) % 14);
  final fin = 78 + ((h ~/ 13) % 20);
  final total = (usual * 0.3 + mid * 0.2 + fin * 0.5).round();
  return {
    'items': [
      {'name': '平时', 'ratio': 30.0, 'score': '$usual'},
      {'name': '期中', 'ratio': 20.0, 'score': '$mid'},
      {'name': '期末', 'ratio': 50.0, 'score': '$fin'},
    ],
    'total': '$total',
    'forcedFinal': false,
  };
}

/// 演示「我的报名」：两条已报名活动。
List<Map<String, dynamic>> demoSignedActivities() {
  final now = DateTime.now();
  return [
    {
      'id': 'a001',
      'name': 'AI 赋能学习效率提升讲座',
      'dlmc': '思想成长',
      'lbmc': '讲座报告',
      'start': _dt(now.subtract(const Duration(days: 3))),
      'end': _dt(now.subtract(const Duration(days: 3, hours: -2))),
      'place': '线下',
      'status_text': '已报名',
      'signed': true,
    },
    {
      'id': 'a002',
      'name': '秋季校园马拉松志愿者',
      'dlmc': '社会实践',
      'lbmc': '志愿服务',
      'start': _dt(now.subtract(const Duration(days: 10))),
      'end': _dt(now.subtract(const Duration(days: 10, hours: -6))),
      'place': '线下',
      'status_text': '无需报名',
      'signed': true,
    },
  ];
}

/// 演示「加分明细」：每次活动 + 学分 + 审批状态。
List<Map<String, dynamic>> demoCredits() {
  final now = DateTime.now();
  return [
    {
      'id': 'c1',
      'name': 'AI 赋能学习效率提升讲座',
      'dldm': '德育',
      'lbdm': '讲座报告',
      'credit': '0.20',
      'status': '通过',
      'start': _dt(now.subtract(const Duration(days: 3))),
      'date': _dt(now.subtract(const Duration(days: 2))),
    },
    {
      'id': 'c2',
      'name': '秋季校园马拉松志愿者',
      'dldm': '劳育',
      'lbdm': '志愿公益',
      'credit': '0.50',
      'status': '通过',
      'start': _dt(now.subtract(const Duration(days: 10))),
      'date': _dt(now.subtract(const Duration(days: 9))),
    },
    {
      'id': 'c3',
      'name': '程序设计实践结项答辩',
      'dldm': '劳育',
      'lbdm': '三创活动',
      'credit': '0.30',
      'status': '通过',
      'start': _dt(now.subtract(const Duration(days: 20))),
      'date': _dt(now.subtract(const Duration(days: 19))),
    },
  ];
}

final List<Map<String, dynamic>> _activities = [
  {
    'id': 'a001', 'name': 'AI 赋能学习效率提升讲座', 'dlmc': '思想成长', 'lbmc': '讲座报告',
    'host': '校学生会', 'bm_start': '2026-09-25 10:00:00', 'bm_end': '2026-10-08 22:00:00',
    'start': '2026-10-10 14:00:00', 'end': '2026-10-10 16:00:00', 'campus': '奉贤',
    'backfill': false, 'quota': '200 人',
    'signup': {'qq': ['765432198'], 'phone': ['13800000000'], 'tips': ['扫码报名', '到场签到'], 'contact_lines': ['联系人：李同学']},
    'hdms': '本次讲座邀请企业 AI 工程师分享大模型在学习场景的实践应用，涵盖资料检索、论文阅读、代码辅助等主题。参与即可获得第二课堂思想成长模块 0.2 分，请提前 10 分钟入场签到。',
  },
  {
    'id': 'a002', 'name': '秋季校园马拉松志愿者', 'dlmc': '社会实践', 'lbmc': '志愿服务',
    'host': '校团委', 'bm_start': '2026-10-05 12:00:00', 'bm_end': '2026-10-12 18:00:00',
    'start': '2026-10-18 07:00:00', 'end': '2026-10-18 13:00:00', 'campus': '奉贤+徐汇',
    'backfill': false, 'quota': '80 人',
    'signup': {'qq': ['123456789'], 'phone': [], 'tips': ['名额有限，先到先得'], 'contact_lines': []},
    'hdms': '负责赛道补给站物资发放与观众引导，提供午餐与志愿服务证明，计社会实践 0.5 分。',
  },
  {
    'id': 'a003', 'name': '实验室开放日参观', 'dlmc': '创新创业', 'lbmc': '实践活动',
    'host': '计算机学院', 'bm_start': '2026-09-01 09:00:00', 'bm_end': '2026-09-15 17:00:00',
    'start': '2026-09-20 13:30:00', 'end': '2026-09-20 17:00:00', 'campus': '奉贤',
    'backfill': false, 'quota': '30 人',
    'signup': {'qq': [], 'phone': ['13900000000'], 'tips': [], 'contact_lines': ['联系人：王老师']},
    'hdms': '参观人工智能实验室与机器人实验室，了解本科生科研训练项目报名方式。',
  },
  {
    'id': 'a004', 'name': '校园十佳歌手大赛', 'dlmc': '文体活动', 'lbmc': '文艺活动',
    'host': '大学生艺术团', 'bm_start': '2026-08-20 10:00:00', 'bm_end': '2026-09-02 22:00:00',
    'start': '2026-09-12 18:30:00', 'end': '2026-09-12 21:30:00', 'campus': '奉贤',
    'backfill': true, 'quota': '500 人',
    'signup': {'qq': ['222333444'], 'phone': [], 'tips': ['观众凭校园码入场'], 'contact_lines': []},
    'hdms': '年度校园文艺盛会，观众到场扫码签到计文体活动 0.2 分。',
  },
  {
    'id': 'a005', 'name': '考研经验分享会', 'dlmc': '思想成长', 'lbmc': '讲座报告',
    'host': '学院学习部', 'bm_start': '2026-10-01 10:00:00', 'bm_end': '2026-10-09 20:00:00',
    'start': '2026-10-11 19:00:00', 'end': '2026-10-11 20:30:00', 'campus': '徐汇',
    'backfill': false, 'quota': '120 人',
    'signup': {'qq': ['888777666'], 'phone': [], 'tips': ['线上腾讯会议同步'], 'contact_lines': ['联系人：刘同学']},
    'hdms': '邀请 2026 届上岸学长学姐分享择校、复习规划与复试经验。',
  },
];

/// 演示活动：第一条的报名窗口相对「现在」生成，其余按固定日期（多已结束）。
List<Map<String, dynamic>> demoActivities() {
  final now = DateTime.now();
  _activities.first['bm_start'] = _dt(now.subtract(const Duration(days: 2)));
  _activities.first['bm_end'] = _dt(now.add(const Duration(days: 5)));
  _activities.first['start'] = _dt(now.add(const Duration(days: 7)));
  _activities.first['end'] = _dt(now.add(const Duration(days: 7, hours: 2)));
  return _activities;
}

// 演示课表模板：weeks 为 [起周, 止周]
const _template = [
  {'name': '高等数学(下)', 'place': '二教E101', 'teachers': '王建国', 'code': 'MA1102', 'clazz': '数学2501-01', 'day': 0, 'slotStart': 0, 'slotEnd': 1, 'weeks': [1, 17]},
  {'name': '大学英语(二)', 'place': '外教楼305', 'teachers': '李梅', 'code': 'EN1102', 'clazz': '英语2503-02', 'day': 0, 'slotStart': 2, 'slotEnd': 2, 'weeks': [1, 17]},
  {'name': '数据结构', 'place': '一教A203', 'teachers': '陈强', 'code': 'CS2101', 'clazz': '计科2501-01', 'day': 1, 'slotStart': 0, 'slotEnd': 1, 'weeks': [1, 16]},
  {'name': '数据结构实验', 'place': '实验楼506', 'teachers': '陈强', 'code': 'CS2102', 'clazz': '计科2501-02', 'day': 3, 'slotStart': 3, 'slotEnd': 4, 'weeks': [2, 16]},
  {'name': '大学物理(二)', 'place': '二教B110', 'teachers': '赵芳', 'code': 'PH1201', 'clazz': '物理2502-01', 'day': 2, 'slotStart': 2, 'slotEnd': 2, 'weeks': [1, 17]},
  {'name': '思想道德与法治', 'place': '一教C108', 'teachers': '孙丽', 'code': 'PY1101', 'clazz': '思政2501-05', 'day': 4, 'slotStart': 0, 'slotEnd': 1, 'weeks': [1, 15]},
  {'name': '大学体育(二)', 'place': '体育馆', 'teachers': '周斌', 'code': 'PE1102', 'clazz': '体育 Club-08', 'day': 4, 'slotStart': 3, 'slotEnd': 3, 'weeks': [1, 16]},
  {'name': '线性代数', 'place': '二教E201', 'teachers': '吴敏', 'code': 'MA1201', 'clazz': '数学2502-03', 'day': 2, 'slotStart': 3, 'slotEnd': 4, 'weeks': [1, 17]},
  {'name': '程序设计实践', 'place': '实验楼402', 'teachers': '郑浩', 'code': 'CS1105', 'clazz': '计科2501-01', 'day': 1, 'slotStart': 3, 'slotEnd': 4, 'weeks': [3, 14]},
];

/// 演示课表的某一周（含当周 7 天日期）。
Map<String, dynamic> demoWeek(int zs) {
  final start = DateTime.parse(demoSemesterStart);
  final monday = start.add(Duration(days: (zs - 1) * 7));
  String fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final dates = List.generate(7, (i) => {'xqj': i + 1, 'rq': fmt(monday.add(Duration(days: i)))});
  final courses = _template
      .where((c) => zs >= (c['weeks'] as List)[0] && zs <= (c['weeks'] as List)[1])
      .map((c) => {
            'name': c['name'], 'place': c['place'], 'teachers': c['teachers'],
            'code': c['code'], 'clazz': c['clazz'],
            'day': c['day'], 'slotStart': c['slotStart'], 'slotEnd': c['slotEnd'],
          })
      .toList();
  return {
    'ok': true,
    'zs': zs,
    'courses': courses,
    'dates': dates,
    'xnmc': '2026-2027学年',
    'nj': '2026',
  };
}

/// 学业情况（演示）：整体统计（含绩点）+ 培养方案类别树 + 类别课程明细。
Map<String, dynamic> demoAcademic() {
  Map<String, dynamic> course(String name, String code, String score,
          String nature, String term, String status, num credit) =>
      {
        'name': name,
        'code': code,
        'score': score,
        'nature': nature,
        'term': term,
        'statusText': status,
        'credit': credit,
      };
  Map<String, dynamic> cat(String id, String name, String parent,
          num required, num earned, List<Map<String, dynamic>> courses) =>
      {
        'id': id,
        'name': name,
        'parent': parent,
        'required': required,
        'earned': earned,
        'courses': courses,
      };

  return {
    'sid': '25110001',
    'statistics': {
      'gpa': 3.62,
      'planed': {'total': 46, 'passed': 31, 'failed': 1, 'missed': 9, 'in': 5},
      'unplaned': {'passed': 3, 'failed': 0},
    },
    'categories': [
      cat('c-root-main', '主修课程', '', 160, 62.5, const <Map<String, dynamic>>[]),
      cat('c-general', '通识必修课', 'c-root-main', 45, 28, [
        course('高等数学(下)', 'B122001', '86', '必修', '2026-2027-1', '通过', 5),
        course('大学英语(二)', 'B131002', '91', '必修', '2026-2027-1', '通过', 3),
        course('思想道德与法治', 'B121003', '88', '必修', '2026-2027-1', '通过', 3),
        course('体育(二)', 'B141004', '—', '必修', '2026-2027-1', '在读', 1),
      ]),
      cat('c-basic', '学科基础课', 'c-root-main', 32, 18.5, [
        course('C语言程序设计', 'B211101', '92', '必修', '2026-2027-1', '通过', 4),
        course('离散数学', 'B211102', '79', '必修', '2026-2027-1', '通过', 3.5),
        course('数据结构', 'B211103', '—', '必修', '2026-2027-1', '在读', 3),
      ]),
      cat('c-major', '专业核心课', 'c-root-main', 40, 16, [
        course('计算机组成原理', 'B221201', '83', '必修', '2026-2027-1', '通过', 4),
        course('操作系统', 'B221202', '—', '必修', '2026-2027-1', '在读', 4),
        course('计算机网络', 'B221203', '—', '必修', '2026-2027-2', '未修', 3),
      ]),
      cat('c-practice', '集中实践环节', 'c-root-main', 43, 0, [
        course('程序设计实践', 'B231301', '—', '必修', '2026-2027-1', '在读', 2),
        course('军事训练', 'B231302', '—', '必修', '2026-2027-2', '未修', 2),
      ]),
      cat('c-elective', '通识选修课', 'c-root-other', 10, 2, [
        course('艺术鉴赏', 'B311401', '优秀的', '选修', '2026-2027-1', '通过', 1),
        course('创新创业基础', 'B311402', '良好', '选修', '2026-2027-1', '通过', 1),
      ]),
      cat('c-root-other', '其他课程', '', 10, 2, const <Map<String, dynamic>>[]),
    ],
  };
}

/// 电费历史：余额缓慢下降 + 周期性充值，升序，给 180 天。
List<Map<String, dynamic>> demoEleHistory() {
  final now = DateTime.now();
  final list = <Map<String, dynamic>>[];
  var balance = 128.0;
  for (var i = 179; i >= 0; i--) {
    final d = now.subtract(Duration(days: i));
    balance -= 1.2 + (i % 5) * 0.35;
    var recharge = 0.0;
    if (i % 22 == 7) {
      recharge = 50;
      balance += 50;
    }
    String two(int n) => n.toString().padLeft(2, '0');
    list.add({
      'balance': double.parse(balance.toStringAsFixed(2)),
      'remain': balance * 4.3,
      'dorm': '示例楼101',
      'time': '${d.year}-${two(d.month)}-${two(d.day)} 22:00:0${two(i % 6)[0]}',
      'recharge': recharge,
    });
  }
  return list;
}

/// 考试安排（演示）。
const List<Map<String, String>> demoExams = [
  {'name': '高等数学(下)', 'ksmc': '期末考试', 'date': '2027-01-10', 'start': '08:00', 'end': '09:40', 'place': '二教E101', 'seat': '12', 'ksfs': '笔试'},
  {'name': '数据结构', 'ksmc': '期末考试', 'date': '2027-01-12', 'start': '10:00', 'end': '11:40', 'place': '一教A203', 'seat': '05', 'ksfs': '笔试'},
  {'name': '大学英语(二)', 'ksmc': '期末考试', 'date': '2027-01-14', 'start': '14:00', 'end': '15:40', 'place': '外语楼305', 'seat': '23', 'ksfs': '机考'},
];
