import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:countdown_reminder/i18n/strings.dart';
import 'package:countdown_reminder/main.dart';
import 'package:countdown_reminder/services/ringtone.dart';
import 'package:countdown_reminder/services/settings.dart';

void main() {
  setUp(() {
    S.lang = AppLang.zh;
  });

  test('铃声文件名由计时 id 稳定推导', () {
    final a = VoiceRingtone.fileNameFor('timer-1');
    expect(a, VoiceRingtone.fileNameFor('timer-1'));
    expect(a, startsWith('cd_'));
    expect(a, endsWith('.caf'));
    expect(a, isNot(VoiceRingtone.fileNameFor('timer-2')));
  });

  test('合成文本跟随界面语言，并限制长度保证短于 30 秒', () {
    expect(VoiceRingtone.textFor('加样'), '加样，时间到');
    S.lang = AppLang.en;
    expect(VoiceRingtone.textFor('Add sample'), 'Add sample, time is up');
    final long = VoiceRingtone.textFor('名' * 80);
    expect(long.length, lessThan(50));
    expect(long, contains('…'));
  });

  test('语音铃声默认开启，重复提醒默认 3 次', () {
    final s = AppSettings();
    expect(s.voiceRingtone, isTrue);
    expect(s.ringtoneTimes, 3);
    expect(AppSettings.clampRingtoneTimes(99), 10);
    expect(AppSettings.clampRingtoneTimes(0), 1);
    expect(AppSettings.clampRingtoneTimes(null), 3);
  });

  testWidgets('每个计时名称旁都有生成铃声按钮', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.enterText(find.byType(TextField).at(0), '加样');
    await tester.enterText(find.byType(TextField).at(1), '05:00');
    await tester.tap(find.text('添加'));
    await tester.pump();
    expect(find.byIcon(Icons.music_note_outlined), findsOneWidget);
    await tester.tap(find.byIcon(Icons.music_note_outlined));
    await tester.pump();
    expect(find.text('语音铃声目前只在 iPhone 上可用'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('设置页能开关语音铃声并调整重复提醒', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('把名称做成该计时的铃声'), findsOneWidget);
    expect(find.text('重复提醒次数'), findsOneWidget);
    expect(find.text('重建全部铃声'), findsOneWidget);
    expect(find.textContaining('短于 30 秒'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
