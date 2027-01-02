import 'package:campus_core/campus_core.dart';
import 'package:campus_service/mcp_permissions.dart';
import 'package:campus_service/pages/mcp_permissions_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 某张卡片（按标题找）内的「全选 / 取消全选」按钮；读取与可写两张卡片各有一个。
Finder _toggleAllIn(String cardTitle, String label) => find.descendant(
  of: find.ancestor(of: find.text(cardTitle), matching: find.byType(AppCard)),
  matching: find.widgetWithText(TextButton, label),
);

void main() {
  const available = {
    CampusScope.timetable,
    CampusScope.bills,
    CampusScope.electricity,
  };

  test('默认只读权限全开且可写权限为空', () {
    final defaults = McpPermissions.defaults();
    expect(defaults.read, CampusScope.values.toSet());
    expect(defaults.write, isEmpty);
  });

  testWidgets('只读权限全选和取消全选不影响写入权限', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: McpPermissionsPage(
          available: available,
          initial: McpPermissions.defaults(),
        ),
      ),
    );
    expect(find.text('访问权限'), findsOneWidget);
    // 可写权限卡片排在只读权限上方。
    expect(
      tester.getTopLeft(find.text('可写权限')).dy,
      lessThan(tester.getTopLeft(find.text('只读权限')).dy),
    );
    for (final scope in available) {
      final tile = find.widgetWithText(CheckboxListTile, scope.label);
      expect(tile, findsOneWidget);
      expect(tester.widget<CheckboxListTile>(tile).value, isTrue);
    }
    expect(
      find.widgetWithText(CheckboxListTile, CampusScope.score.label),
      findsNothing,
    );
    expect(find.byType(Switch), findsNothing);
    expect(find.text('当前没有可用的写入权限。'), findsOneWidget);
    expect(_toggleAllIn('只读权限', '取消全选'), findsOneWidget);
    // 没有可用写入时，可写区的全选按钮禁用。
    expect(
      tester.widget<TextButton>(_toggleAllIn('可写权限', '全选')).onPressed,
      isNull,
    );

    await tester.tap(_toggleAllIn('只读权限', '取消全选'));
    await tester.pump();
    for (final scope in available) {
      final tile = find.widgetWithText(CheckboxListTile, scope.label);
      expect(tester.widget<CheckboxListTile>(tile).value, isFalse);
    }
    expect(_toggleAllIn('只读权限', '全选'), findsOneWidget);

    await tester.tap(_toggleAllIn('只读权限', '全选'));
    await tester.pump();
    for (final scope in available) {
      final tile = find.widgetWithText(CheckboxListTile, scope.label);
      expect(tester.widget<CheckboxListTile>(tile).value, isTrue);
    }
    expect(_toggleAllIn('只读权限', '取消全选'), findsOneWidget);
  });

  testWidgets('可写权限全选和取消全选不影响只读权限，完成后返回写入集合', (tester) async {
    const writes = {CampusWrite.activities, CampusWrite.electricity};
    McpPermissions? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.push<McpPermissions>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => McpPermissionsPage(
                      available: const {CampusScope.bills},
                      availableWrites: writes,
                      initial: McpPermissions.defaults(),
                    ),
                  ),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final signup = find.widgetWithText(CheckboxListTile, '报名活动');
    final recharge = find.widgetWithText(CheckboxListTile, '充值电费');
    final bills = find.widgetWithText(
      CheckboxListTile,
      CampusScope.bills.label,
    );
    expect(tester.widget<CheckboxListTile>(signup).value, isFalse);
    expect(_toggleAllIn('可写权限', '全选'), findsOneWidget);

    await tester.tap(_toggleAllIn('可写权限', '全选'));
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(signup).value, isTrue);
    expect(tester.widget<CheckboxListTile>(recharge).value, isTrue);
    expect(tester.widget<CheckboxListTile>(bills).value, isTrue);
    expect(_toggleAllIn('可写权限', '取消全选'), findsOneWidget);

    await tester.tap(_toggleAllIn('可写权限', '取消全选'));
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(signup).value, isFalse);
    expect(tester.widget<CheckboxListTile>(recharge).value, isFalse);
    expect(tester.widget<CheckboxListTile>(bills).value, isTrue);

    await tester.tap(_toggleAllIn('可写权限', '全选'));
    await tester.pump();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(result!.write, writes);
    expect(result!.read, CampusScope.values.toSet());
  });

  testWidgets('完成按钮悬浮在底部操作条，不随列表滚动', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: McpPermissionsPage(
          available: CampusScope.values.toSet(),
          initial: McpPermissions.defaults(),
        ),
      ),
    );
    final done = find.widgetWithText(FilledButton, '完成');
    expect(done, findsOneWidget);
    expect(
      find.descendant(of: find.byType(ListView), matching: done),
      findsNothing,
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar,
      isNotNull,
    );
    final rect = tester.getRect(done);
    expect(
      rect.bottom,
      greaterThan(tester.getRect(find.byType(Scaffold)).bottom - 120),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getRect(done), rect);
    await tester.tap(done);
    await tester.pumpAndSettle();
  });

  testWidgets('取消选中后完成会返回新的只读权限集合', (tester) async {
    McpPermissions? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<McpPermissions>(
                    MaterialPageRoute(
                      builder: (_) => McpPermissionsPage(
                        available: available,
                        initial: McpPermissions.defaults(),
                      ),
                    ),
                  );
                },
                child: const Text('打开权限'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开权限'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckboxListTile, CampusScope.bills.label),
    );
    await tester.pump();
    expect(result, isNull);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(
      result!.read,
      equals(CampusScope.values.toSet()..remove(CampusScope.bills)),
    );
    expect(result!.write, isEmpty);
  });

  testWidgets('只选写入也能保存，读取全选不改变写入选择', (tester) async {
    McpPermissions? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.push<McpPermissions>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => McpPermissionsPage(
                      available: {CampusScope.bills},
                      availableWrites: {
                        CampusWrite.activities,
                        CampusWrite.electricity,
                      },
                      initial: McpPermissions.defaults(),
                    ),
                  ),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final signup = find.widgetWithText(CheckboxListTile, '报名活动');
    expect(tester.widget<CheckboxListTile>(signup).value, isFalse);
    await tester.tap(signup);
    await tester.tap(find.text('取消全选'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(signup).value, isTrue);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(result!.read, isNot(contains(CampusScope.bills)));
    expect(result!.write, {CampusWrite.activities});
  });

  testWidgets('直接返回放弃改动', (tester) async {
    McpPermissions? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<McpPermissions>(
                    MaterialPageRoute(
                      builder: (_) => McpPermissionsPage(
                        available: available,
                        initial: McpPermissions.defaults(),
                      ),
                    ),
                  );
                },
                child: const Text('打开权限'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开权限'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消全选'));
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('连接开启时可以查看但权限控件全部禁用', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: McpPermissionsPage(
          available: available,
          initial: McpPermissions.defaults(),
          availableWrites: {CampusWrite.activities},
          locked: true,
        ),
      ),
    );
    expect(find.text('连接开启中，停止连接后可修改权限。'), findsOneWidget);
    expect(find.text('完成'), findsNothing);
    for (final scope in available) {
      final tile = find.widgetWithText(CheckboxListTile, scope.label);
      expect(tester.widget<CheckboxListTile>(tile).onChanged, isNull);
    }
    expect(
      tester
          .widget<CheckboxListTile>(
            find.widgetWithText(CheckboxListTile, '报名活动'),
          )
          .onChanged,
      isNull,
    );
    // 读取区的「取消全选」与可写区的「全选」都禁用。
    expect(
      tester.widget<TextButton>(_toggleAllIn('只读权限', '取消全选')).onPressed,
      isNull,
    );
    expect(
      tester.widget<TextButton>(_toggleAllIn('可写权限', '全选')).onPressed,
      isNull,
    );
  });
}
