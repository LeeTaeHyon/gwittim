import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/ui/external_search_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

/// 찾기 응답을 시험이 정한 때에 돌려준다
class _SlowRepo extends SampleNoticeRepository {
  _SlowRepo() : super(personalized: true);

  final reply = Completer<void>();

  @override
  Future<ExternalSearchResult> requestExternalSearch({
    required String requestId,
    String? category,
    List<String> interests = const [],
    String? period,
    List<String> regions = const [],
    String query = '',
  }) async {
    await reply.future;
    return super.requestExternalSearch(
      requestId: requestId,
      category: category,
      interests: interests,
      period: period,
      regions: regions,
      query: query,
    );
  }
}

Future<_SlowRepo> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1600, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = _SlowRepo();
  await tester.runAsync(repo.preload);
  await repo.grantAgentConsent();
  await tester.pumpWidget(
    MaterialApp(
      theme: gwittimTheme(),
      home: ExternalSearchScreen(repository: repo, today: DateTime(2026, 11, 30), openUrl: (_) async => true),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, '찾기 · 크레딧 2개'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return repo;
}

/// 한 번에 크게 건너뛰면 애니메이션이 시작 프레임에 머무르므로 잘게 나누어 흘려 보낸다.
Future<void> _elapse(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _progressKey = ValueKey('external-search-progress');

double _bar(WidgetTester tester) => tester
    .widget<FractionallySizedBox>(find.descendant(of: find.byKey(_progressKey), matching: find.byType(FractionallySizedBox)))
    .widthFactor!;

/// 결과 화면에만 있는 버튼
Finder get _resultShown => find.text('조건 바꿔 다시 찾기');

void main() {
  testWidgets('찾는 중: 단계 줄·띠, 4초 뒤 원문 읽는 중과 읽는 칸 칩, 응답 전 띠는 0.9 미만', (tester) async {
    await _open(tester);
    expect(find.text('웹에서 찾는 중'), findsWidgets); // 머리 글자 + 단계 줄
    expect(find.text('원문 읽는 중'), findsOneWidget);
    expect(find.text('내 정보와 비교 중'), findsOneWidget);
    expect(findText('접수 마감'), findsNothing);
    final early = _bar(tester);
    expect(early, greaterThan(0));

    await _elapse(tester, 4000);
    expect(find.text('원문 읽는 중'), findsWidgets);
    expect(findText('접수 마감'), findsOneWidget);
    expect(_bar(tester), allOf(greaterThan(early), lessThan(0.9)));

    await _elapse(tester, 6000);
    expect(find.text('내 정보와 비교 중'), findsWidgets);
    expect(_bar(tester), lessThan(0.9));
    expect(_resultShown, findsNothing);
  });

  testWidgets('응답이 오면 띠 100%·찾기 완료를 보인 뒤 약 1.1초 안에 결과로', (tester) async {
    final repo = await _open(tester);
    repo.reply.complete();
    await tester.pump();
    await _elapse(tester, 700);
    expect(_bar(tester), 1);
    expect(find.text('찾기 완료'), findsOneWidget);
    expect(_resultShown, findsNothing);

    await _elapse(tester, 500);
    await tester.pumpAndSettle();
    expect(_resultShown, findsOneWidget);
  });

  testWidgets('마무리 중에 누르면 바로 결과로', (tester) async {
    final repo = await _open(tester);
    repo.reply.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(800, 2000));
    await tester.pumpAndSettle();
    expect(_resultShown, findsOneWidget);
  });

  testWidgets('애니메이션 줄이기: 띠·머리 글자 없이 단계 줄만, 응답 오면 바로 결과', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final repo = await _open(tester);
    expect(find.byKey(_progressKey), findsNothing);
    expect(find.text('웹에서 찾는 중'), findsOneWidget);
    expect(findText('접수 마감'), findsNothing);

    repo.reply.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_resultShown, findsOneWidget);
  });
}
