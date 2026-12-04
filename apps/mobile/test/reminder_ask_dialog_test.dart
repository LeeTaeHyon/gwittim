import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/ui/icons.dart';
import 'package:gwittim/ui/reminder_ask_dialog.dart';
import 'package:gwittim/ui/theme.dart';

/// 마감 알림 안내 창(B안). 버튼 결과, 시점 세 줄, 작은 화면·큰 글자에서 넘치지 않음.
void main() {
  Future<void> open(WidgetTester tester, {Brightness brightness = Brightness.light}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(brightness),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => showReminderAskDialog(context), child: const Text('열기')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  testWidgets('제목, 시점 세 줄, 안내 문구', (tester) async {
    await open(tester);
    expect(find.text('공고가 저장되었습니다'), findsOneWidget);
    expect(find.text('마감 알림을 받으시겠습니까?'), findsOneWidget);
    for (final (label, _) in reminderAskTimings) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byWidgetPredicate((w) => w is GwIcon && w.glyph == GwGlyph.saved && w.filled), findsOneWidget);
    expect(find.text('알림 받기'), findsOneWidget);
    expect(find.text('나중에'), findsOneWidget);
  });

  testWidgets('화면 읽기: 머리글 제목 → 알림 질문 → 시점 순서', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(tester.getSemantics(find.text('공고가 저장되었습니다')), isSemantics(isHeader: true));
    final labels = [for (final node in tester.semantics.simulatedAccessibilityTraversal()) node.label];
    final title = labels.indexWhere((l) => l.contains('공고가 저장되었습니다'));
    final question = labels.indexWhere((l) => l.contains('마감 알림을 받으시겠습니까?'));
    final firstTiming = labels.indexWhere((l) => l.contains(reminderAskTimings.first.$1));
    expect(title, isNonNegative);
    expect(question, greaterThan(title));
    expect(firstTiming, greaterThan(question));
    handle.dispose();
  });

  Future<bool?> pressAndRead(WidgetTester tester, Finder target) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => result = await showReminderAskDialog(context),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(target));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('알림 받기는 true', (tester) async {
    expect(await pressAndRead(tester, find.text('알림 받기')), isTrue);
  });

  testWidgets('나중에는 false', (tester) async {
    expect(await pressAndRead(tester, find.text('나중에')), isFalse);
  });

  testWidgets('바깥을 누르면 false(나중에와 같음)', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => result = await showReminderAskDialog(context),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byType(ReminderAskDialog), findsNothing);
    expect(result, isFalse);
  });

  for (final brightness in Brightness.values) {
    testWidgets('작은 화면·큰 글자에서도 넘치지 않음 ($brightness)', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, brightness: brightness);
      expect(tester.takeException(), isNull);
      expect(find.byType(ReminderAskDialog), findsOneWidget);
      // 내리지 않아도 저장 완료 제목과 알림 질문이 처음 화면에 보인다(§B.6)
      expect(find.text('공고가 저장되었습니다').hitTestable(), findsOneWidget);
      expect(find.text('마감 알림을 받으시겠습니까?').hitTestable(), findsOneWidget);
      // 내용이 길면 창 안에서 내려 볼 수 있어 버튼에 닿을 수 있다
      await tester.scrollUntilVisible(find.text('나중에'), 50, scrollable: find.byType(Scrollable).last);
      expect(find.text('나중에').hitTestable(), findsOneWidget);
    });
  }
}
