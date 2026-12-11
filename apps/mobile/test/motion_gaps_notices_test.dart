import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/ui/external_search_screen.dart';
import 'package:gwittim/ui/notices_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

Future<void> _pumpNotices(WidgetTester tester) async {
  final repo = SampleNoticeRepository();
  await tester.runAsync(repo.preload);
  await tester.pumpWidget(
    MaterialApp(
      theme: gwittimTheme(),
      home: Scaffold(
        body: NoticesScreen(repository: repo, openUrl: (_) async => true, today: DateTime(2026, 10, 17)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _chip(String label) => find.ancestor(of: findText(label), matching: find.byType(InkWell)).first;

double _listOpacity(WidgetTester tester) =>
    tester.widget<SliverFadeTransition>(find.byType(SliverFadeTransition)).opacity.value;

Future<void> _pumpExternal(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1600, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = SampleNoticeRepository(personalized: true);
  await tester.runAsync(repo.preload);
  await repo.grantAgentConsent();
  await tester.pumpWidget(
    MaterialApp(
      theme: gwittimTheme(),
      home: ExternalSearchScreen(repository: repo, today: DateTime(2026, 11, 30), openUrl: (_) async => true),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('공고 탭: 분류를 고르면 새 목록이 흐려진 데서 220ms에 나타난다', (tester) async {
    await _pumpNotices(tester);
    expect(_listOpacity(tester), 1); // 처음 그릴 때는 움직이지 않음

    await tester.tap(_chip('공모전·경진대회'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 80));
    expect(_listOpacity(tester), allOf(greaterThan(0), lessThan(1)));
    await tester.pumpAndSettle();
    expect(_listOpacity(tester), 1);
    expect(findTextContaining('글쓰기 공모전'), findsOneWidget);
  });

  testWidgets('공고 탭: 필터 칩 색이 80ms에 중간 색, 끝나면 cta', (tester) async {
    await _pumpNotices(tester);
    Color? fill() =>
        tester.widget<Material>(find.ancestor(of: findText('공모전·경진대회'), matching: find.byType(Material)).first).color;
    final before = fill();
    await tester.tap(_chip('공모전·경진대회'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final mid = fill();
    await tester.pumpAndSettle();
    final after = fill();
    expect(mid, isNot(before));
    expect(mid, isNot(after));
  });

  testWidgets('공고 탭: 애니메이션 줄이기면 목록이 바로 바뀜', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpNotices(tester);
    await tester.tap(_chip('공모전·경진대회'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_listOpacity(tester), 1);
    expect(findTextContaining('글쓰기 공모전'), findsOneWidget);
  });

  testWidgets('외부 찾기: 찾기를 누르면 새 본문이 오른쪽 48에서 밀려 들어오고, 돌아갈 때는 왼쪽', (tester) async {
    await _pumpExternal(tester);
    await tester.tap(find.widgetWithText(FilledButton, '찾기 · 크레딧 2개'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(find.byType(ListView)).dx, greaterThan(0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(ListView)).dx, 0);

    await tester.tap(find.text('조건 바꿔 다시 찾기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(find.byType(ListView)).dx, lessThan(0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(ListView)).dx, 0);
  });

  testWidgets('외부 찾기: 애니메이션 줄이기면 바로', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpExternal(tester);
    await tester.tap(find.widgetWithText(FilledButton, '찾기 · 크레딧 2개'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(tester.getTopLeft(find.byType(ListView)).dx, 0);
  });
}
