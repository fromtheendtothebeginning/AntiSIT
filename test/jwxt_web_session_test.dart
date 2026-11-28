import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 教务内嵌网页的会话材料：只用 App 已登录的教务 Cookie，原先的「服务器下发结构」
/// 与「校园隧道代理地址」随服务器模式一起下线。
void main() {
  test('Cookie 与教务域名逐字带上', () {
    final s = JwxtWebSession(
      cookies: const {'JSESSIONID': 'abc', 'route': '123'},
      base: 'https://jwxt.sit.edu.cn',
    );
    expect(s.cookies, {'JSESSIONID': 'abc', 'route': '123'});
    expect(s.base, 'https://jwxt.sit.edu.cn');
  });

  test('默认空会话：没有 Cookie 时顶栏仍能渲染', () {
    const s = JwxtWebSession();
    expect(s.cookies, isEmpty);
    expect(s.base, isEmpty);
  });

  test('内嵌网页代理：只有 HTTP(S) 能挂，SOCKS5 返回空串', () {
    AppState.I.demo = false;
    AppState.I.proxy = CampusProxyConfig.parse('http://anticraft.top:10004');
    expect(ApiClient.I.webProxy(), 'http://anticraft.top:10004');
    AppState.I.proxy = CampusProxyConfig.parse('socks5://anticraft.top:10104');
    expect(ApiClient.I.webProxy(), '', reason: 'WebView 只认 HTTP(S) 代理');
    AppState.I.proxy = null;
    expect(ApiClient.I.webProxy(), '');
  });
}
