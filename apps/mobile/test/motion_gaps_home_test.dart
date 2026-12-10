// 홈 움직임 빈 곳(motion-gaps-1211): 커버 카드 목록, 첫 할 일 저장 중, '그 외 저장한 공고' 글, 애니메이션 줄이기
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/home_widgets.dart';

import 'case_fakes.dart';
import 'finders.dart';

final today = DateTime(2026, 11, 30, 12);

RecommendationEntry rel(NoticeSummary n) => RecommendationEntry(
  recommendation: Recommendation(noticeId: n.noticeId, score: 1, eligibilityStatus: 'needs_check', reasonCodes: const ['interest_match']),
  notice: n,
);

class _Repo extends FakeCaseRepository {
  _Repo({super.recommendations, super.saved});

  /// 있으면 저장은 이 문이 열릴 때까지 끝나지 않는다
  Completer<void>? saveGate;

  @override
  Future<void> saveNotice(String noticeId) async {
    await saveGate?.future;
    return super.saveNotice(noticeId);
  }

  @override
  Future<List<DictionaryItem>> dictionary(String name) async => const [];
}

Future<void> _pump(WidgetTester tester, _Repo repo, {Map<String, ApplicationCase> cases = const {}}) async {
  tester.view.physicalSize = const Size(1080, 2600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    GwittimApp(
      repository: repo,
      openUrl: (_) async => true,
      today: today,
      briefingStore: MemoryBriefingStore(alwaysShown: true),
      caseStore: ApplicationCaseStore(storage: MemoryCaseStorage(cases), now: () => today),
    ),
  );
  await tester.pumpAndSettle();
}

List<RecommendationEntry> _three() => [
  rel(summaryOf('a', deadline: dateOnly('2026-12-01'), title: '첫 할 일 공고')),
  rel(summaryOf('c', deadline: dateOnly('2026-12-02'), title: '저장할 공고')),
  rel(summaryOf('d', deadline: dateOnly('2026-12-03'), title: '남을 공고')),
];

Finder _cover(String id) => find.byWidgetPredicate((w) => w is CoverCard && w.key == ValueKey('cover-$id'));

double _left(WidgetTester tester, String id) => tester.getTopLeft(_cover(id)).dx;

void main() {
  // 챙기는 공고가 이미 있어 첫 할 일 카드가 뜨지 않는 홈(커버 카드 a, c, d)
  Future<void> pumpWithHeld(WidgetTester tester, _Repo repo) {
    final held = summaryOf('held', deadline: dateOnly('2027-01-31'), title: '챙기는 공고');
    repo.saved = [savedOf(held)];
    return _pump(tester, repo, cases: {'held': caseOf('held', CaseState.saved)});
  }

  testWidgets('커버 카드를 저장하면 그 카드가 접히며 흐려지고 뒤 카드가 미끄러져 온다', (tester) async {
    await pumpWithHeld(tester, _Repo(recommendations: _three()));
    final before = _left(tester, 'c');
    await tester.tap(find.byTooltip('저장').first); // 커버 카드 첫 장 = 저장할 공고(a)
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(_cover('a'), findsOneWidget); // 접히는 중
    final mid = _left(tester, 'c');
    expect(mid, lessThan(before));
    expect(mid, greaterThan(before - (homeCoverWidthOf(tester) + 12))); // 한 번에 점프하지 않았다
    await tester.pumpAndSettle();
    expect(_cover('a'), findsNothing);
    expect(_left(tester, 'c'), before - (homeCoverWidthOf(tester) + 12));
  });

  testWidgets('애니메이션 줄이기면 카드가 바로 빠진다', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpWithHeld(tester, _Repo(recommendations: _three()));
    await tester.tap(find.byTooltip('저장').first);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(_cover('a'), findsNothing);
  });

  testWidgets('첫 할 일 카드의 저장은 누르는 즉시 저장 중이 되고, 끝나면 지금 할 일 카드가 된다', (tester) async {
    final repo = _Repo(recommendations: _three())..saveGate = Completer<void>();
    await _pump(tester, repo);
    expect(find.byType(FirstStepCard), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(FirstStepCard), matching: find.byType(FilledButton)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.descendant(of: find.byType(FirstStepCard), matching: find.text('저장 중')), findsOneWidget);
    final button = tester.widget<FilledButton>(find.descendant(of: find.byType(FirstStepCard), matching: find.byType(FilledButton)));
    expect(button.onPressed, isNull);
    repo.saveGate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(FirstStepCard), findsNothing);
    expect(find.text('지금 할 일'), findsOneWidget);
  });

  testWidgets("'그 외 저장한 공고' 글은 펼치면 서로 흐려지며 바뀐다", (tester) async {
    final all = [for (var i = 0; i < 2; i++) summaryOf('s$i', deadline: dateOnly('2026-12-${10 + i}'), title: '공고 $i')];
    final repo = _Repo(saved: [for (final n in all) savedOf(n)]);
    await _pump(tester, repo, cases: {for (final n in all) n.noticeId: caseOf(n.noticeId, CaseState.saved)});
    await tester.tap(findTextContaining('그 외 저장한 공고 1건'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(findTextContaining('다음 마감'), findsOneWidget); // 옛 글이 아직 흐려지는 중
    expect(findTextContaining('접기'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(findTextContaining('다음 마감'), findsNothing);
    expect(findTextContaining('접기'), findsOneWidget);
  });
}

double homeCoverWidthOf(WidgetTester tester) => tester.getSize(_cover('c')).width;
