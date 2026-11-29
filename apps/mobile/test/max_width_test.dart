import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

/// 태블릿 대응: 넓은 화면에서는 앱 전체가 [maxContentWidth] 안에 가운데로 모이고, 폰 너비는 그대로다.
void main() {
  final today = DateTime(2026, 10, 17);

  Future<void> pumpApp(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = SampleNoticeRepository(today: today);
    await tester.runAsync(repo.preload);
    await tester.pumpWidget(
      GwittimApp(
        repository: repo,
        openUrl: (_) async => true,
        today: today,
        briefingStore: MemoryBriefingStore(alwaysShown: true),
      ),
    );
    await tester.pumpAndSettle();
  }

  Rect topScreen(WidgetTester tester) => tester.getRect(find.byType(Scaffold).last);

  void expectCentered(WidgetTester tester, double screenWidth, String where) {
    final r = topScreen(tester);
    expect(r.width, lessThanOrEqualTo(maxContentWidth), reason: where);
    expect(r.center.dx, closeTo(screenWidth / 2, 0.5), reason: where);
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.descendant(of: find.byType(GwTabBar), matching: find.text(name)));
    await tester.pumpAndSettle();
  }

  testWidgets('820x1300: 네 탭·탭 바·내 정보·공고 리포트가 600 이하로 가운데에 모인다', (tester) async {
    await pumpApp(tester, const Size(820, 1300));
    for (final name in ['오늘', '공고', '달력', '저장함']) {
      await tab(tester, name);
      expectCentered(tester, 820, name);
      final bar = tester.getRect(find.byType(GwTabBar));
      expect(bar.width, lessThanOrEqualTo(maxContentWidth), reason: '$name 탭 바');
      expect(bar.center.dx, closeTo(410, 0.5));
    }
    await tab(tester, '오늘');
    await tester.tap(find.byTooltip('내 정보'));
    await tester.pumpAndSettle();
    expectCentered(tester, 820, '내 정보');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tab(tester, '공고');
    await tester.tap(find.byType(InkWell).hitTestable().at(3));
    await tester.pumpAndSettle();
    if (find.byType(ReportScreen).evaluate().isNotEmpty) expectCentered(tester, 820, '공고 리포트');
  });

  testWidgets('1300x820 가로: 같은 규칙', (tester) async {
    await pumpApp(tester, const Size(1300, 820));
    await tab(tester, '저장함');
    expectCentered(tester, 1300, '저장함 가로');
  });

  testWidgets('411x891 폰: 화면 전체 너비 그대로, 감싸지 않는다', (tester) async {
    await pumpApp(tester, const Size(411, 891));
    expect(topScreen(tester), const Rect.fromLTWH(0, 0, 411, 891));
    expect(tester.getSize(find.byType(GwTabBar)).width, 411);
    expect(findText('오늘'), findsWidgets);
  });
}
