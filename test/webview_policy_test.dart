import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_webview/plugin_webview.dart';

/// 内核纯逻辑：内联 html 的 http(s) 外链交给系统浏览器（否则垫片会把网页 ↔ App 通道送出去）、垫片预注入让首个同步脚本就能用 antiSIT。
void main() {
  group('主框架导航判定', () {
    NavAction nav(
      String url, {
      bool isMainFrame = true,
      required bool inline,
    }) => decideMainFrameNavigation(
      url,
      isMainFrame: isMainFrame,
      fromInlineHtml: inline,
    );

    test('内联页点 http(s) 外链 → 交系统浏览器（不带着通道跳走）', () {
      expect(
        nav('https://example.com/a', inline: true),
        NavAction.openExternal,
      );
      expect(nav('http://example.com', inline: true), NavAction.openExternal);
    });

    test('内联页自己的本地方案照走', () {
      for (final url in [
        'about:blank',
        'data:text/html,hi',
        'blob:https://x/y',
        'javascript:void(0)',
        '#anchor',
      ]) {
        expect(nav(url, inline: true), NavAction.allow, reason: url);
      }
    });

    test('内联页里的危险方案：拦下且不打开', () {
      expect(nav('file:///etc/passwd', inline: true), NavAction.block);
      expect(
        nav('intent://scan#Intent;scheme=zxing;end', inline: true),
        NavAction.block,
      );
      expect(nav('content://media/1', inline: true), NavAction.block);
    });

    test('网址形态：网页自己的本地方案照常浏览', () {
      for (final url in [
        'https://example.com/a',
        'http://other.com/login?next=x',
        'about:blank',
        'data:text/html,hi',
        'blob:https://x/y',
        'javascript:void(0)',
        '#anchor',
      ]) {
        expect(nav(url, inline: false), NavAction.allow, reason: url);
      }
    });

    test('网址形态：应用 scheme 交系统拉起（付费网站点「支付宝支付」）', () {
      for (final url in [
        'alipays://platformapi/startapp?appId=20000067&url=https%3A%2F%2Fx',
        'Alipays://platformapi/startapp?appId=1',
        'weixin://wap/pay?prepayid=x',
        'weixin://dl/business/?t=abc',
        'wechat://x',
        'unionpay://x',
        'upwallet://x',
        'tel:10086',
        'mailto:hi@example.com',
      ]) {
        expect(nav(url, inline: false), NavAction.openExternal, reason: url);
      }
    });

    test('网址形态：危险方案仍拦下且不打开', () {
      for (final url in [
        'file:///etc/passwd',
        'content://media/1',
        'intent://scan#Intent;scheme=zxing;end',
        'chrome://version',
        'ws://example.com/x',
        'wss://example.com/x',
        'ftp://example.com/x',
        '1x://bad',
      ]) {
        expect(nav(url, inline: false), NavAction.block, reason: url);
      }
    });

    test('内联页的应用 scheme 仍拦下：拓展要跳请显式调 ctx.app.openExternal', () {
      expect(
        nav('alipays://platformapi/startapp?x=1', inline: true),
        NavAction.block,
      );
      expect(nav('weixin://wap/pay?prepayid=x', inline: true), NavAction.block);
    });

    test('子框架（iframe）一律放行——那是网页自己的排版', () {
      expect(
        nav('https://cdn.example.com/w.html', isMainFrame: false, inline: true),
        NavAction.allow,
      );
    });
  });

  group('支付类 scheme 要确认', () {
    test('支付宝 / 微信 / 云闪付：跳转前弹确认', () {
      expect(isPaymentScheme('alipays://platformapi/startapp?x=1'), isTrue);
      expect(isPaymentScheme('alipay://x'), isTrue);
      expect(isPaymentScheme('weixin://wap/pay?prepayid=x'), isTrue);
      expect(isPaymentScheme('wechat://x'), isTrue);
      expect(isPaymentScheme('unionpay://x'), isTrue);
      expect(isPaymentScheme('upwallet://x'), isTrue);
    });

    test('其它链接不弹确认', () {
      expect(isPaymentScheme('https://example.com/pay'), isFalse);
      expect(isPaymentScheme('tel:10086'), isFalse);
      expect(isPaymentScheme('weixin'), isFalse);
      expect(isPaymentScheme('nonsense'), isFalse);
      expect(isPaymentScheme(''), isFalse);
    });
  });

  group('交给系统', () {
    test('应用 scheme 认得出，web / 危险方案不认', () {
      expect(isAppSchemeUrl('alipays://x'), isTrue);
      expect(isAppSchemeUrl('weixin://wap/pay?x=1'), isTrue);
      expect(isAppSchemeUrl('tel:10086'), isTrue);
      expect(isAppSchemeUrl('https://a.com/x'), isFalse);
      expect(isAppSchemeUrl('file:///etc/passwd'), isFalse);
      expect(isAppSchemeUrl('intent://x#Intent;scheme=alipays;end'), isFalse);
      expect(isAppSchemeUrl(''), isFalse);
    });

    test('支付类按 scheme 判定（intent 还原之后用得上）', () {
      expect(isPaymentSchemeOf('alipays'), isTrue);
      expect(isPaymentSchemeOf('WEIXIN'), isTrue);
      expect(isPaymentSchemeOf('taobao'), isFalse);
      expect(isPaymentSchemeOf(''), isFalse);
    });

    test('WebAppLaunch：应用 scheme 交给系统，坏地址不打开', () async {
      final opened = <String>[];
      WebAppLaunch.debugLaunch = (url) async {
        opened.add(url);
        return true;
      };
      addTearDown(() => WebAppLaunch.debugLaunch = null);
      expect(
        await WebAppLaunch.open('alipays://platformapi/startapp?x=1'),
        isTrue,
      );
      expect(opened, ['alipays://platformapi/startapp?x=1']);
      expect(await WebAppLaunch.open(''), isFalse);
    });
  });

  group('收银台的拉起写法', () {
    test('intent:// 还原成应用 scheme（支付宝 / 微信）', () {
      expect(
        schemeUrlFromIntent(
          'intent://platformapi/startapp?appId=20000067#Intent;scheme=alipays;package=com.eg.android.AlipayGphone;end',
        ),
        'alipays://platformapi/startapp?appId=20000067',
      );
      expect(
        schemeUrlFromIntent(
          'intent://wap/pay?prepayid=x#Intent;scheme=weixin;end',
        ),
        'weixin://wap/pay?prepayid=x',
      );
    });

    test('intent:// 带兜底链接也照样还原', () {
      expect(
        schemeUrlFromIntent(
          'intent://x#Intent;scheme=alipays;S.browser_fallback_url=https%3A%2F%2Fa.com;end',
        ),
        'alipays://x',
      );
    });

    test('还原不出可用 scheme 就给 null（按拦下处理）', () {
      expect(schemeUrlFromIntent('intent://x#Intent;end'), isNull);
      expect(schemeUrlFromIntent('intent://x#Intent;scheme=file;end'), isNull);
      expect(schemeUrlFromIntent('intent://x#Intent;scheme=https;end'), isNull);
      expect(schemeUrlFromIntent('alipays://x'), isNull);
      expect(schemeUrlFromIntent(''), isNull);
      // 内联拓展页不参与还原：那条边界只认 ctx.app.openExternal。
      expect(
        schemeUrlFromIntent(
          'intent://platformapi/startapp?appId=1#Intent;scheme=alipays;end',
          fromInlineHtml: true,
        ),
        isNull,
      );
    });

    test('兜底垫片挂住 window.open / 隐藏 iframe / 应用 scheme 链接', () {
      expect(kWebViewSchemeShim, contains('window.open ='));
      expect(kWebViewSchemeShim, contains('HTMLIFrameElement'));
      expect(kWebViewSchemeShim, contains('alipays?'));
    });
  });

  group('桥接能力按来源放行', () {
    bool allowed(
      String? current, {
      required String initial,
      bool inline = false,
    }) => bridgeAllowedOnPage(
      currentUrl: current,
      initialUrl: initial,
      fromInlineHtml: inline,
    );

    test('网址形态：同源才允许（含端口），跨站立即失效', () {
      expect(
        allowed(
          'https://ext.example.com/page2',
          initial: 'https://ext.example.com/app',
        ),
        isTrue,
      );
      expect(
        allowed(
          'https://ext.example.com:8443/app',
          initial: 'https://ext.example.com/app',
        ),
        isFalse,
      );
      expect(
        allowed(
          'https://evil.example.com/x',
          initial: 'https://ext.example.com/app',
        ),
        isFalse,
      );
      expect(
        allowed(
          'http://ext.example.com/app',
          initial: 'https://ext.example.com/app',
        ),
        isFalse,
        reason: '协议不同也不同源',
      );
    });

    test('网址形态：加载中 / 空地址不给能力', () {
      expect(allowed(null, initial: 'https://ext.example.com/app'), isFalse);
      expect(allowed('', initial: 'https://ext.example.com/app'), isFalse);
      expect(
        allowed('about:blank', initial: 'https://ext.example.com/app'),
        isFalse,
      );
    });

    test('内联 html 是拓展自己的页面：始终允许', () {
      expect(allowed('about:blank', initial: '', inline: true), isTrue);
      expect(allowed(null, initial: '', inline: true), isTrue);
    });
  });

  group('垫片预注入', () {
    const shim = 'window.antiSIT = 1;';

    test('有 head 就插在 head 之后（正文之前、页面自己的脚本之前）', () {
      final html =
          '<!doctype html><html><head><meta charset="utf-8"></head>'
          '<body>hi</body></html>';
      final out = injectBridgeShim(html, shim);
      expect(
        out,
        contains(
          '<head><script>window.antiSIT = 1;</script><meta charset="utf-8">',
        ),
      );
      expect(out.indexOf('<script>'), lessThan(out.indexOf('<body>')));
      expect(
        out.startsWith('<!doctype html>'),
        isTrue,
        reason: '别把 doctype 顶掉（怪异模式）',
      );
    });

    test('没有 head：插在 doctype 之后（仍在正文之前）', () {
      final out = injectBridgeShim('<!doctype html><body>x</body>', shim);
      expect(
        out,
        '<!doctype html><script>window.antiSIT = 1;</script><body>x</body>',
      );
    });

    test('什么都没有：放最前面', () {
      expect(
        injectBridgeShim('<h1>x</h1>', shim),
        '<script>window.antiSIT = 1;</script><h1>x</h1>',
      );
    });

    test('空垫片原样返回（没桥时不该动页面）', () {
      expect(injectBridgeShim('<h1>x</h1>', '  '), '<h1>x</h1>');
    });
  });

  group('收银台模式（本 App 自己发起的支付表单页）', () {
    test('支付类默认要确认，收银台不再确认', () {
      for (final scheme in [
        'alipays',
        'alipay',
        'weixin',
        'wechat',
        'unionpay',
      ]) {
        expect(
          shouldConfirmPaymentApp(scheme: scheme, cashier: false),
          isTrue,
          reason: '$scheme：网页能静默拉起支付 App，默认要确认一次',
        );
        expect(
          shouldConfirmPaymentApp(scheme: scheme, cashier: true),
          isFalse,
          reason: '$scheme：收银台是自家表单，不再询问',
        );
      }
    });

    test('非支付类两种模式都不弹确认', () {
      for (final scheme in ['tel', 'mailto', 'mqq', 'https', '']) {
        expect(
          shouldConfirmPaymentApp(scheme: scheme, cashier: false),
          isFalse,
          reason: scheme,
        );
        expect(
          shouldConfirmPaymentApp(scheme: scheme, cashier: true),
          isFalse,
          reason: scheme,
        );
      }
    });

    test('isAppSchemeOf：应用方案认得出，web / 危险 / 非法不认', () {
      for (final scheme in [
        'alipays',
        'weixin',
        'unionpay',
        'tel',
        'ALIPAYS',
      ]) {
        expect(isAppSchemeOf(scheme), isTrue, reason: scheme);
      }
      for (final scheme in [
        '',
        'http',
        'https',
        'about',
        'data',
        'blob',
        'javascript',
        'intent',
        'file',
        'content',
        '1x',
      ]) {
        expect(isAppSchemeOf(scheme), isFalse, reason: scheme);
      }
    });

    group('PaymentReturnGate：拉起支付 App 后，回到 App 才关页', () {
      test('没离开过 App（拉起瞬间的假 resume）不关', () {
        final gate = PaymentReturnGate()..arm();
        expect(gate.armed, isTrue);
        expect(
          gate.note(background: false),
          isFalse,
          reason: '只看 resumed 会把收银台页直接关掉',
        );
      });

      test('离开 → 回来：关一次，且只关一次', () {
        final gate = PaymentReturnGate()..arm();
        expect(gate.note(background: true), isFalse);
        expect(gate.note(background: false), isTrue);
        expect(gate.note(background: false), isFalse, reason: '同一次返回只关一次');
        expect(gate.armed, isFalse, reason: '关过就复位');
      });

      test('没 arm 时怎么回前台都不关', () {
        final gate = PaymentReturnGate();
        expect(gate.note(background: true), isFalse);
        expect(gate.note(background: false), isFalse);
      });

      test('关过一次后重新 arm 仍可用（第二次拉起）', () {
        final gate = PaymentReturnGate()..arm();
        expect(gate.note(background: true), isFalse);
        expect(gate.note(background: false), isTrue);
        gate.arm();
        expect(gate.note(background: true), isFalse);
        expect(gate.note(background: false), isTrue);
      });
    });
  });
}
