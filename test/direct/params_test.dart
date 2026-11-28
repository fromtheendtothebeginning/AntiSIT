import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('寝室解析（校付宝 buildid = 楼号 + 1）', () {
    test('常见写法', () {
      for (final s in ['24号楼1016', '24-1016', '奉贤校区 24 号楼 1016']) {
        final d = parseDorm(s);
        expect(d.building, 24, reason: s);
        expect(d.room, 1016, reason: s);
        expect(d.buildid, 25, reason: s);
        expect(d.roomid, 1016, reason: s);
      }
    });

    test('解析不了时明确报错', () {
      expect(() => parseDorm('东侧宿舍'), throwsA(isA<Exception>()));
    });

    test('表单拆分楼号 / 寝室号，再拼回原串', () {
      final d = splitDorm('24号楼1016');
      expect(d.building, '24');
      expect(d.room, '1016');
      expect(composeDorm(d.building, d.room), '24号楼1016');
      expect(composeDorm('24', '1016'), '24号楼1016');
      // 只填一半 = 没填（保存时会提示一起填写）
      expect(composeDorm('', '1016'), '');
      expect(composeDorm('24', ''), '');
    });

    test('旧格式回填不丢输入', () {
      expect(splitDorm('24-1016').building, '24');
      expect(splitDorm('奉贤校区 24 号楼 1016').room, '1016');
      final weird = splitDorm('东侧宿舍');
      expect(weird.building, '');
      expect(weird.room, '东侧宿舍');
    });
  });

  group('教务字段解析', () {
    test('课程代码跳过 32 位 GUID 内部 ID', () {
      const guid = 'A1B2C3D4E5F60718293A4B5C6D7E8F90';
      expect(readableCourseCode([guid, 'CS101']), 'CS101');
      expect(readableCourseCode([null, '  ', 'kch-1']), 'kch-1');
      expect(readableCourseCode([guid, null]), '');
    });
  });

  group('活动说明解析', () {
    test('名额提取与「不限」识别', () {
      expect(extractQuota('本次活动招募人数：30 人，先到先得'), '30 人');
      expect(extractQuota('名额：25'), '25 人');
      expect(extractQuota('人数不限'), isNull);
      expect(extractQuota(''), isNull);
    });

    test('报名线索：QQ 群 / 手机号 / 扫码提示，手机号不重复算群号', () {
      final s = extractSignup('请加群 123456789 报名，联系人张三 13800138000，扫码进群');
      expect((s['qq'] as List).cast<String>(), ['123456789']);
      expect((s['phone'] as List).cast<String>(), ['13800138000']);
      expect((s['tips'] as List).cast<String>(), contains('扫码'));
      expect((s['contact_lines'] as List).length, greaterThan(0));
    });

    test('「群体/社群」等正常叙述不误判为报名线索', () {
      final s = extractSignup('面向青年群体的社群创始人，讲述人群画像');
      expect(s['contact_lines'], isNull);
    });

    test('校区与事后补录', () {
      expect(campusOf({'hdmc': '徐汇校区图书馆志愿服务'}), '徐汇');
      expect(campusOf({'hdmc': '奉贤校区 + 徐汇校区联合活动'}), '奉贤+徐汇');
      expect(campusOf({'hdmc': '线上活动'}), '未标注');
      expect(
        isBackfill({
          'hdkssj': '2026-03-01 09:00:00',
          'hdbmkssj': '2026-03-05 09:00:00',
        }),
        isTrue,
      );
      expect(
        isBackfill({
          'hdkssj': '2026-03-10 09:00:00',
          'hdbmkssj': '2026-03-05 09:00:00',
        }),
        isFalse,
      );
    });

    test('活动快照字段与开放接口同形', () {
      final snap = activitySnapshot({
        'id': 7,
        'hdmc': '讲座',
        'hdbmkssj': '2026-03-05 09:00:00',
        'hdbmjzsj': '2026-03-06 09:00:00',
        'hdkssj': '2026-03-10 09:00:00',
        'hdjssj': '2026-03-10 11:00:00',
        'zbfmc': '校团委',
        'hdms': '人数30人，请加群123456789',
        '_dlmc': '思想成长',
        '_lbmc': '讲座报告',
      });
      expect(snap['name'], '讲座');
      expect(snap['dlmc'], '思想成长');
      expect(snap['lbmc'], '讲座报告');
      expect(snap['quota'], '30 人');
      expect((snap['signup'] as Map)['qq'], ['123456789']);
      expect(snap['backfill'], isFalse);
    });
  });

  group('学校信息', () {
    test('按域名推导四个系统地址', () {
      final s = SchoolProfile.fromDomain('https://sit.edu.cn/');
      expect(s.authBase, 'https://authserver.sit.edu.cn/authserver');
      expect(s.jwxtBase, 'https://jwxt.sit.edu.cn');
      expect(s.xgBase, 'https://xg.sit.edu.cn');
      expect(s.ecardBase, 'https://ecard.sit.edu.cn');
      expect(s.isComplete, isTrue);
    });

    test('JSON 往返（多学校存档）', () {
      final list = [
        SchoolProfile.sit(),
        SchoolProfile.fromDomain('example.edu.cn'),
      ];
      final back = SchoolProfile.decodeList(SchoolProfile.encodeList(list));
      expect(back.length, 2);
      expect(back[0].name, '上海应用技术大学');
      expect(back[1].jwxtBase, 'https://jwxt.example.edu.cn');
    });

    test('学号打码', () {
      expect(maskStudentId('2211234567'), '221****67');
      expect(maskStudentId(''), '');
    });
  });

  group('代理地址解析（socks5 / http）', () {
    test('不写协议按 HTTP 代理，socks5 前缀识别为 SOCKS5', () {
      expect(CampusProxyConfig.parse(''), isNull);
      expect(
        CampusProxyConfig.parse('10.0.0.2:8888')?.kind,
        CampusProxyKind.http,
      );
      expect(CampusProxyConfig.parse('http://10.0.0.2:8888')?.port, 8888);
      expect(
        CampusProxyConfig.parse('https://proxy.example.cn:8443')?.host,
        'proxy.example.cn',
      );
      expect(
        CampusProxyConfig.parse('socks5://10.0.0.2:1080')?.isSocks,
        isTrue,
      );
    });

    test('账号密码写在 user:pass@host:port 里', () {
      final p = CampusProxyConfig.parse('socks5://me:secret@10.0.0.2:1080');
      expect(p?.username, 'me');
      expect(p?.password, 'secret');
      expect(p?.url, 'socks5://me:secret@10.0.0.2:1080');
      expect(p?.findProxy, 'PROXY 10.0.0.2:1080');
    });

    test('缺端口 / 端口越界 / 不认识的协议都报格式错', () {
      expect(() => CampusProxyConfig.parse('10.0.0.2'), throwsFormatException);
      expect(
        () => CampusProxyConfig.parse('10.0.0.2:99999'),
        throwsFormatException,
      );
      expect(
        () => CampusProxyConfig.parse('ftp://10.0.0.2:21'),
        throwsFormatException,
      );
    });
  });
}
