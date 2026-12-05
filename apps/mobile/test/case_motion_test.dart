// 지금 할 일 카드·단계 막대 움직임 (now-card-motion-1205-spec §2.1~§2.4)
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/home_widgets.dart';
import 'package:gwittim/ui/icons.dart';
import 'package:gwittim/ui/theme.dart';

import 'case_fakes.dart';
import 'case_report_test.dart' show pumpReport;
import 'finders.dart';
import 'home_v2_test.dart' show HomeRepo, pump, rel, today;

/// 최신 모드(첫 할 일 카드 없음): 저장 건이 처음 생기면 지금 할 일 카드가 빈 자리에 나타난다
class LatestRepo extends HomeRepo {
  LatestRepo({super.recommendations});

  @override
  Future<RecommendationList> listRecommendations() async =>
      RecommendationList(mode: 'latest', items: recommendations, generatedAt: today);
}

/// 저장이 늘 실패하는 저장소
class SaveFailsRepo extends LatestRepo {
  SaveFailsRepo({super.recommendations});

  @override
  Future<void> saveNotice(String noticeId) async => throw const RepositoryException(RepositoryErrorKind.unavailable);
}

/// 저장이 [gate]가 끝날 때까지 기다리는 저장소(서버 응답 전 모습을 보려고)
class SlowSaveRepo extends LatestRepo {
  SlowSaveRepo({super.recommendations});

  final gate = Completer<void>();

  @override
  Future<void> saveNotice(String noticeId) async {
    await gate.future;
    await super.saveNotice(noticeId);
  }
}

/// 커버 카드 책갈피가 채운 모양인지
bool bookmarkFilled(WidgetTester tester) =>
    tester.widget<GwIcon>(find.descendant(of: find.byTooltip('저장').first, matching: find.byType(GwIcon))).filled;

/// [i]번째 막대가 찬 비율: 꽉 차면 1, 비면 0, 차는 중이면 채움 막대의 폭 비율
double fillOf(WidgetTester tester, int i) {
  final fill = find.byKey(ValueKey('case-step-fill-$i'));
  if (fill.evaluate().isNotEmpty) return tester.widget<FractionallySizedBox>(fill).widthFactor!;
  final bars = tester.widgetList<Container>(find.byWidgetPredicate((w) => w is Container && w.constraints?.maxHeight == 4));
  final color = (bars.elementAt(i).decoration! as BoxDecoration).color;
  return color == GwColors.light.chip ? 0 : 1;
}

Widget steps(int current, {bool fillOnStart = false, bool still = false}) => MaterialApp(
  theme: gwittimTheme(),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: CaseSteps(current: current, fillOnStart: fillOnStart)),
  ),
);

void main() {
  group('단계 막대 (§2.1)', () {
    testWidgets('처음 그릴 때는 움직이지 않고 지금 상태 그대로', (tester) async {
      await tester.pumpWidget(steps(1));
      expect([fillOf(tester, 0), fillOf(tester, 1), fillOf(tester, 2)], [1, 1, 0]);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('한 단계 올라가면 새 막대가 400ms에 왼쪽부터 참', (tester) async {
      await tester.pumpWidget(steps(0));
      await tester.pumpWidget(steps(1));
      await tester.pump(const Duration(milliseconds: 200));
      final mid = fillOf(tester, 1);
      expect(mid, greaterThan(0));
      expect(mid, lessThan(1));
      expect(fillOf(tester, 2), 0);
      await tester.pump(const Duration(milliseconds: 200));
      expect(fillOf(tester, 1), 1);
      expect(tester.widget<Text>(find.text('준비 중')).style!.color, GwColors.light.check);
    });

    testWidgets('두 단계를 건너뛰면 둘째가 먼저, 셋째는 200ms 뒤에 시작', (tester) async {
      await tester.pumpWidget(steps(0));
      await tester.pumpWidget(steps(2));
      await tester.pump(const Duration(milliseconds: 150));
      expect(fillOf(tester, 1), greaterThan(0));
      expect(fillOf(tester, 2), 0);
      await tester.pump(const Duration(milliseconds: 150)); // 300ms
      expect(fillOf(tester, 2), greaterThan(0));
      expect(fillOf(tester, 2), lessThan(fillOf(tester, 1)));
      await tester.pump(const Duration(milliseconds: 300)); // 600ms
      expect([fillOf(tester, 1), fillOf(tester, 2)], [1, 1]);
    });

    testWidgets('되돌리면 220ms 뒤 막대가 비어 있다', (tester) async {
      await tester.pumpWidget(steps(1));
      await tester.pumpWidget(steps(0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fillOf(tester, 1), inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 120));
      expect(fillOf(tester, 1), 0);
    });

    testWidgets('첫 막대 채우기를 켜면 빈 막대에서 시작해 200ms 뒤부터 참', (tester) async {
      await tester.pumpWidget(steps(0, fillOnStart: true));
      expect(fillOf(tester, 0), 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(fillOf(tester, 0), 0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(fillOf(tester, 0), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(fillOf(tester, 0), 1);
    });

    testWidgets('애니메이션 줄이기면 한 프레임 뒤 최종 모습', (tester) async {
      await tester.pumpWidget(steps(0, still: true));
      await tester.pumpWidget(steps(2, still: true));
      await tester.pump();
      expect([fillOf(tester, 1), fillOf(tester, 2)], [1, 1]);
      await tester.pumpWidget(steps(0, still: true));
      await tester.pump();
      expect([fillOf(tester, 1), fillOf(tester, 2)], [0, 0]);
      await tester.pumpWidget(steps(0, fillOnStart: true, still: true));
      await tester.pump();
      expect(fillOf(tester, 0), 1);
    });
  });

  group('지금 할 일 버튼 (§2.2)', () {
    Future<ApplicationCaseStore> openHome(WidgetTester tester, {double width = 412, double scale = 1}) async {
      final n = summaryOf('a', deadline: dateOnly('2026-12-02'), title: '첫째 공고');
      final store = await pump(tester, HomeRepo(saved: [savedOf(n)]), cases: {'a': caseOf('a', CaseState.saved)});
      tester.view.physicalSize = Size(width * 3, 2600);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      return store;
    }

    testWidgets("'준비 시작'을 누르면 채운 버튼 폭이 줄며 260ms 뒤 두 버튼으로 나뉜다", (tester) async {
      final store = await openHome(tester);
      final full = tester.getSize(find.widgetWithText(FilledButton, '준비 시작')).width;
      await tester.tap(find.text('준비 시작'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 130));
      expect(store['a']!.state, CaseState.preparing); // 기록은 바로
      final mid = tester.getSize(find.byType(FilledButton).first).width;
      expect(mid, lessThan(full));
      expect(find.text('신청 완료 표시'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 130));
      final open = tester.getSize(find.widgetWithText(FilledButton, '원문 열기')).width;
      expect(open, lessThan(mid));
      expect(find.text('준비 시작'), findsNothing);
      final soft = tester.getRect(find.text('신청 완료 표시'));
      expect(soft.left, greaterThan(tester.getRect(find.widgetWithText(FilledButton, '원문 열기')).right));
      expect(tester.takeException(), isNull);
    });

    testWidgets('큰 글자(1.3배, 폭 360)에서는 위아래로 쌓이고 넘치지 않는다', (tester) async {
      await openHome(tester, width: 360, scale: 1.3);
      await tester.tap(find.text('준비 시작'));
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 65));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      final open = tester.getRect(find.widgetWithText(FilledButton, '원문 열기'));
      expect(tester.getRect(find.text('신청 완료 표시')).top, greaterThan(open.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('다른 공고로 바뀌면 막대는 움직이지 않는다', (tester) async {
      final a = summaryOf('a', deadline: dateOnly('2026-12-02'), title: '첫째 공고');
      final b = summaryOf('b', deadline: dateOnly('2026-12-20'), title: '둘째 공고');
      final store = await pump(tester, HomeRepo(saved: [savedOf(a), savedOf(b)]), cases: {
        'a': caseOf('a', CaseState.preparing),
        'b': caseOf('b', CaseState.saved),
      });
      await tester.tap(find.text('신청 완료 표시'));
      await tester.pumpAndSettle();
      expect(store['a']!.state, CaseState.applied);
      // 둘째 공고(저장)는 첫 프레임부터 제 상태: 둘째 막대가 비어 있고 채움 막대가 없다
      expect(find.byKey(const ValueKey('case-step-fill-1')), findsNothing);
      expect(fillOf(tester, 1), 0);
    });
  });

  group('지금 할 일 자리 (§2.3)', () {
    testWidgets('저장 건이 없다가 생기면 카드가 떠오르고 320ms 뒤 제자리·불투명, 새로 고침에는 다시 재생하지 않는다', (tester) async {
      final repo = LatestRepo(recommendations: [rel(summaryOf('c', deadline: dateOnly('2026-12-02'), title: '저장할 공고'))]);
      await pump(tester, repo);
      expect(find.byType(NowCard), findsNothing);
      await tester.tap(find.byTooltip('저장').first);
      for (var i = 0; i < 5 && find.byType(NowCard).evaluate().isEmpty; i++) {
        await tester.pump();
      }
      expect(find.byType(NowCard), findsOneWidget);
      Offset top() => tester.getTopLeft(find.byType(NowCard));
      final start = top();
      Iterable<FadeTransition> fades() =>
          tester.widgetList<FadeTransition>(find.ancestor(of: find.byType(NowCard), matching: find.byType(FadeTransition)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fades().any((f) => f.opacity.value < 1), isTrue);
      await tester.pump(const Duration(milliseconds: 240));
      final settled = top();
      expect(settled.dy, lessThan(start.dy)); // 아래에서 떠올랐다
      expect(fades().every((f) => f.opacity.value == 1), isTrue);
      await tester.pumpAndSettle();
      expect(fillOf(tester, 0), 1); // 첫 막대 '저장'이 찼다

      // 새로 고침(같은 공고·같은 상태): 움직이지 않는다
      await tester.drag(find.byType(ListView).first, const Offset(0, 300));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byKey(const ValueKey('case-step-fill-0')), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(NowCard)), settled);
    });

    Future<ApplicationCaseStore> two(WidgetTester tester) => pump(
      tester,
      HomeRepo(
        saved: [
          savedOf(summaryOf('a', deadline: dateOnly('2026-12-02'), title: '첫째 공고')),
          savedOf(summaryOf('b', deadline: dateOnly('2026-12-20'), title: '둘째 공고')),
        ],
      ),
      cases: {'a': caseOf('a', CaseState.preparing), 'b': caseOf('b', CaseState.saved)},
    );

    testWidgets("'신청 완료 표시' 뒤 700ms 그 공고(셋째 막대 참)를 보인 뒤 다음 공고, 다시 눌러도 기록은 한 번", (tester) async {
      final store = await two(tester);
      await tester.tap(find.text('신청 완료 표시'));
      await tester.pump();
      expect(store['a']!.state, CaseState.applied); // 기록은 바로
      final changed = store['a']!.changedAt;
      // 머무는 동안 다시 눌러도 바뀌지 않는다
      await tester.tap(find.text('신청 완료 표시'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      expect(store['a']!.changedAt, changed);
      expect(store['a']!.state, CaseState.applied);
      expect(findText('첫째 공고'), findsOneWidget);
      expect(fillOf(tester, 2), inExclusiveRange(0, 1)); // 셋째 막대가 차는 중
      await tester.pump(const Duration(milliseconds: 400));
      expect(findText('첫째 공고'), findsOneWidget);
      expect(fillOf(tester, 2), 1);
      await tester.pump(const Duration(milliseconds: 200)); // 700ms 지남
      await tester.pumpAndSettle();
      expect(findText('첫째 공고'), findsNothing);
      expect(findText('둘째 공고'), findsOneWidget);
    });

    testWidgets('700ms 안에 되돌리면 그 공고 카드가 준비 중으로 남는다', (tester) async {
      final store = await two(tester);
      await tester.tap(find.text('신청 완료 표시'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(SnackBarAction, '되돌리기'));
      await tester.pumpAndSettle();
      expect(store['a']!.state, CaseState.preparing);
      expect(findText('첫째 공고'), findsOneWidget);
      expect(fillOf(tester, 2), 0);
    });

    testWidgets('애니메이션 줄이기면 머묾 없이 바로 다음 공고', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await two(tester);
      await tester.tap(find.text('신청 완료 표시'));
      await tester.pump();
      await tester.pump();
      expect(findText('첫째 공고'), findsNothing);
      expect(findText('둘째 공고'), findsOneWidget);
      await tester.pumpAndSettle();
    });
  });

  group('커버 책갈피 (§2.4)', () {
    testWidgets('누른 직후 채운 모양', (tester) async {
      final repo = SlowSaveRepo(recommendations: [rel(summaryOf('c', deadline: dateOnly('2026-12-02')))]);
      await pump(tester, repo);
      expect(bookmarkFilled(tester), isFalse);
      await tester.tap(find.byTooltip('저장').first);
      await tester.pump();
      expect(bookmarkFilled(tester), isTrue); // 서버 응답 전
      repo.gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(NowCard), findsOneWidget);
    });

    testWidgets('저장에 실패하면 선 모양으로 돌아온다', (tester) async {
      await pump(tester, SaveFailsRepo(recommendations: [rel(summaryOf('c', deadline: dateOnly('2026-12-02')))]));
      await tester.tap(find.byTooltip('저장').first);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(bookmarkFilled(tester), isFalse);
    });
  });

  testWidgets('리포트 내 지원 카드: 신청 완료 뒤 700ms 셋째 막대가 찬 카드를 보인 뒤 한 줄 카드', (tester) async {
    final a = summaryOf('a', deadline: seoul('2026-12-01', '10:00'));
    final store = await pumpReport(
      tester,
      repo: FakeCaseRepository(saved: [savedOf(a)]),
      cases: {'a': caseOf('a', CaseState.preparing)},
    );
    Finder steps() => find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').startsWith('진행 '));
    await tester.tap(find.text('신청 완료 표시'));
    await tester.pump();
    expect(store['a']!.state, CaseState.applied);
    await tester.pump(const Duration(milliseconds: 500));
    expect(steps(), findsOneWidget); // 아직 진행 막대 카드
    expect(fillOf(tester, 2), 1);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(steps(), findsNothing); // 한 줄 카드
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first)).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '되돌리기'), findsOneWidget);
  });
}
