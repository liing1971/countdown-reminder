import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:countdown_reminder/main.dart';

void main() {
  testWidgets('启动后显示标题与新增区', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    expect(find.text('多任务倒计时提醒'), findsOneWidget);
    expect(find.text('添加'), findsOneWidget);
    expect(find.textContaining('语音播报'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink()); // 触发 dispose，取消周期定时器
  });

  testWidgets('添加计时后可暂停与删除', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.enterText(find.byType(TextField).at(0), '泡面');
    await tester.enterText(find.byType(TextField).at(1), '05:00');
    await tester.tap(find.text('添加'));
    await tester.pump();

    expect(find.text('泡面'), findsOneWidget);
    expect(find.text('00:05:00'), findsOneWidget);
    expect(find.text('运行中'), findsOneWidget);

    await tester.tap(find.text('暂停'));
    await tester.pump();
    expect(find.text('已暂停'), findsOneWidget);

    await tester.tap(find.byTooltip('删除'));
    await tester.pump();
    expect(find.text('泡面'), findsNothing);
    expect(find.textContaining('还没有倒计时'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
