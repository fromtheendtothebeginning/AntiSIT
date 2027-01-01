import 'package:campus_core/campus_core.dart';
import 'package:campus_service/mcp_permissions.dart';
import 'package:campus_service/pages/mcp_permissions_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

  testWidgets('只读权限支持全选和取消全选，可写权限固定关闭', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: McpPermissionsPage(
          available: available,
          initial: McpPermissions.defaults(),
        ),
      ),
    );
    expect(find.text('访问权限'), findsOneWidget);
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
    expect(find.textContaining('暂未开放'), findsOneWidget);
    expect(find.text('取消全选'), findsOneWidget);

    await tester.tap(find.text('取消全选'));
    await tester.pump();
    for (final scope in available) {
      final tile = find.widgetWithText(CheckboxListTile, scope.label);
      expect(tester.widget<CheckboxListTile>(tile).value, isFalse);
    }
    expect(find.text('全选'), findsOneWidget);

    await tester.tap(find.text('全选'));
    await tester.pump();
    for (final scope in available) {
      final tile = find.widgetWithText(CheckboxListTile, scope.label);
      expect(tester.widget<CheckboxListTile>(tile).value, isTrue);
    }
    expect(find.text('取消全选'), findsOneWidget);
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
    final toggle = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '取消全选'),
    );
    expect(toggle.onPressed, isNull);
  });
}
