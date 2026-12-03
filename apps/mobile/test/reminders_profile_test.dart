import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gwittim/data/reminders.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/profile_screen.dart';

import 'reminders_test.dart' show FakeNotifier;

/// 내 정보 > 마감 알림 > 알림 받을 때 (D-084)
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('켬이면 시점 칩을 보이고, 고르면 기기에 남기며, 마지막 하나는 끄지 못한다', (tester) async {
    final prefs = MemoryReminderPrefs(timingsNow: {ReminderKind.twoDays});
    final reminders = ReminderService(notifier: FakeNotifier(), prefs: prefs, clock: () => DateTime(2026, 10, 17));
    final repo = SampleNoticeRepository(personalized: false);
    await tester.runAsync(repo.preload);
    await tester.pumpWidget(
      GwittimApp(
        repository: repo,
        openUrl: (_) async => true,
        today: DateTime(2026, 10, 17),
        briefingStore: MemoryBriefingStore(alwaysShown: true),
        reminders: reminders,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('내 정보'));
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('마감 당일'), 200, scrollable: list);
    await tester.pumpAndSettle();
    expect(find.text('알림 받을 때'), findsOneWidget);
    for (final (_, label) in reminderChoices) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.tap(find.text('2일 전')); // 마지막 하나
    await tester.pumpAndSettle();
    expect(prefs.timingsNow, {ReminderKind.twoDays});

    await tester.tap(find.text('1일 전'));
    await tester.pumpAndSettle();
    expect(prefs.timingsNow, {ReminderKind.twoDays, ReminderKind.oneDay});
    await tester.tap(find.text('2일 전'));
    await tester.pumpAndSettle();
    expect(prefs.timingsNow, {ReminderKind.oneDay});
    expect(reminders.timings, {ReminderKind.oneDay});

    await tester.tap(find.byType(Switch)); // 끔
    await tester.pumpAndSettle();
    expect(reminders.enabled, isFalse);
    expect(find.text('알림 받을 때'), findsNothing);
  });
}
