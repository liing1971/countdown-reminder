import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:countdown_reminder/i18n/strings.dart';
import 'package:countdown_reminder/main.dart';

void main() {
  setUp(() async {
    S.lang = AppLang.zh;
  });

  testWidgets('启动后显示标题、新增区与两个分页', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    expect(find.text('多任务倒计时提醒'), findsOneWidget);
    expect(find.text('添加'), findsOneWidget);
    expect(find.text('存为预设'), findsOneWidget);
    expect(find.text('倒计时列表'), findsOneWidget);
    expect(find.textContaining('计时结束将朗读名称'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink()); // 触发 dispose，取消周期定时器
  });

  testWidgets('添加计时后可暂停与删除', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.enterText(find.byType(TextField).at(0), '泡面');
    await tester.enterText(find.byType(TextField).at(1), '05:00');
    await tester.tap(find.text('添加'));
    await tester.pump();

    expect(find.text('泡面'), findsOneWidget);
    expect(find.text('00:05:00'), findsNWidgets(2)); // 总时长 + 剩余
    expect(find.text('运行中'), findsOneWidget);

    await tester.tap(find.text('泡面')); // 选中该行，启用操作按钮
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, '暂停'));
    await tester.pump();
    expect(find.text('已暂停'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, '删除').first);
    await tester.pump();
    expect(find.text('泡面'), findsNothing);
    expect(find.textContaining('还没有倒计时'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('一键切换界面语言', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    expect(find.text('多任务倒计时提醒'), findsOneWidget);
    await tester.tap(find.text('EN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    expect(find.text('Multi Countdown Reminder'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    expect(find.textContaining('name will be spoken'), findsOneWidget);
    S.lang = AppLang.zh;
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
