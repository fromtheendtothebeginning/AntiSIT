import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 市场目录必须固定先走自建镜像：以前记住 jsDelivr 后，新发的条目会长时间不可见。
void main() {
  test('即使上次记的是 jsDelivr，也先拉 anticraft 主镜像', () async {
    SharedPreferences.setMockInitialValues({
      'plugin.ext.market.mirror':
          'https://cdn.jsdelivr.net/gh/fromtheendtothebeginning/AntiSIT-market@main/',
    });
    final oldFetcher = MarketSource.fetcher;
    final urls = <String>[];
    MarketSource.fetcher = (uri) async {
      urls.add(uri.toString());
      throw StateError('offline');
    };
    addTearDown(() => MarketSource.fetcher = oldFetcher);
    MarketSource.I = MarketSource();
    await MarketSource.I.load(force: true);
    expect(urls, isNotEmpty);
    expect(urls.first, startsWith('https://anticraft.top/market/market.json'));
  });
}
