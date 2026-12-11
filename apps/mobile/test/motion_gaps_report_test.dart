// 공고 상세에서 사용자 동작 뒤 툭 바뀌던 곳의 움직임 (motion-gaps)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/ui/icons.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'case_fakes.dart';
import 'report_verdict_test.dart' show pumpReport, rec, reportNotice;

const _grade = ConditionResult(field: 'grade', status: 'unknown', evidence: '2~3학년', unknownReason: 'profile_missing');
const _majorMet = ConditionResult(field: 'major_id', status: 'met', evidence: '컴퓨터공학과');
const _uniMet = ConditionResult(field: 'university_id', status: 'met', evidence: '명지전문대');

/// 글자를 품은 가장 가까운 펼침 칸의 높이
double _revealHeight(WidgetTester tester, Finder text) =>
    tester.getSize(find.ancestor(of: text, matching: find.byType(SizeTransition)).first).height;

void _reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

Future<ApplicationCaseStore> _pumpCase(WidgetTester tester, {required bool saved}) async {
  tester.view.physicalSize = const Size(360, 740) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final today = DateTime(2026, 11, 24, 12);
  final a = summaryOf('a', deadline: seoul('2026-12-01', '10:00'), title: '2026 대학생 아이디어 공모전 참가팀 모집');
  final repo = FakeCaseRepository(saved: saved ? [savedOf(a)] : const [], notices: {'a': noticeOf(a, description: '설명')});
  final store = ApplicationCaseStore(
    storage: MemoryCaseStorage(saved ? {'a': caseOf('a', CaseState.saved)} : const {}),
    now: () => today,
  );
  await store.load();
  await tester.pumpWidget(
    ApplicationCaseScope(
      notifier: store,
      child: MaterialApp(
        theme: gwittimTheme(),
        home: ReportScreen(
          repository: CaseTrackingRepository(repo, store),
          noticeId: 'a',
          openUrl: (_) async => true,
          today: today,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

void main() {
  const ms80 = Duration(milliseconds: 80);

  group('충족 줄 접기·펼치기', () {
    Future<void> pump(WidgetTester tester) => pumpReport(
      tester,
      reportNotice(),
      recommendation: rec('needs_check', results: const [_majorMet, _uniMet, _grade]),
    );

    testWidgets('펼칠 때 높이가 열리고, 접을 때 닫힌 뒤에 빠진다', (tester) async {
      await pump(tester);
      expect(find.text('명지전문대'), findsNothing);
      await tester.tap(find.text('충족 2개'));
      await tester.pump();
      await tester.pump(ms80);
      expect(find.text('충족 2개'), findsOneWidget, reason: '글자가 서로 흐려지는 중이라 옛 글자가 아직 있음');
      expect(find.text('접기'), findsOneWidget);
      final mid = _revealHeight(tester, find.text('명지전문대'));
      await tester.pumpAndSettle();
      final full = _revealHeight(tester, find.text('명지전문대'));
      expect(mid, greaterThan(0));
      expect(mid, lessThan(full), reason: '80ms에는 아직 덜 열림');
      expect(find.text('충족 2개'), findsNothing);

      await tester.tap(find.text('접기'));
      await tester.pump();
      await tester.pump(ms80);
      expect(find.text('명지전문대'), findsOneWidget, reason: '접히는 중에는 아직 있음');
      expect(_revealHeight(tester, find.text('명지전문대')), lessThan(full));
      await tester.pumpAndSettle();
      expect(find.text('명지전문대'), findsNothing);
    });

    testWidgets('애니메이션 줄이기면 바로 바뀐다', (tester) async {
      _reduceMotion(tester);
      await pump(tester);
      await tester.tap(find.text('충족 2개'));
      await tester.pump();
      expect(find.text('명지전문대'), findsOneWidget);
      expect(find.text('충족 2개'), findsNothing);
      await tester.tap(find.text('접기'));
      await tester.pump();
      expect(find.text('명지전문대'), findsNothing);
    });
  });

  group('저장·저장 취소', () {
    testWidgets('저장하면 내 지원 카드가 펼쳐지며 나타나고 아이콘이 교차한다', (tester) async {
      final store = await _pumpCase(tester, saved: false);
      expect(find.text('내 지원'), findsNothing);
      final icon = find.descendant(of: find.byTooltip('저장'), matching: find.byType(GwIcon));
      expect(icon, findsOneWidget);
      await tester.tap(find.byTooltip('저장'));
      await tester.pump();
      await tester.pump(ms80);
      expect(store['a'], isNotNull);
      expect(find.text('내 지원'), findsOneWidget);
      final mid = _revealHeight(tester, find.text('내 지원'));
      expect(find.descendant(of: find.byTooltip('저장 취소'), matching: find.byType(GwIcon)), findsNWidgets(2), reason: '아이콘 교차 중');
      await tester.pumpAndSettle();
      expect(mid, lessThan(_revealHeight(tester, find.text('내 지원'))));
      expect(find.descendant(of: find.byTooltip('저장 취소'), matching: find.byType(GwIcon)), findsOneWidget);
    });

    testWidgets('저장 취소하면 카드가 접힌 뒤 사라진다', (tester) async {
      final store = await _pumpCase(tester, saved: true);
      final full = _revealHeight(tester, find.text('내 지원'));
      await tester.tap(find.byTooltip('저장 취소'));
      await tester.pump();
      await tester.pump(ms80);
      expect(store['a'], isNull);
      expect(find.text('내 지원'), findsOneWidget, reason: '접히는 중');
      expect(_revealHeight(tester, find.text('내 지원')), lessThan(full));
      await tester.pumpAndSettle();
      expect(find.text('내 지원'), findsNothing);
    });

    testWidgets('애니메이션 줄이기면 카드가 바로 생기고 사라진다', (tester) async {
      _reduceMotion(tester);
      await _pumpCase(tester, saved: false);
      await tester.tap(find.byTooltip('저장'));
      await tester.pump();
      await tester.pump();
      expect(find.text('내 지원'), findsOneWidget);
      expect(find.descendant(of: find.byTooltip('저장 취소'), matching: find.byType(GwIcon)), findsOneWidget);
      await tester.tap(find.byTooltip('저장 취소'));
      await tester.pump();
      await tester.pump();
      expect(find.text('내 지원'), findsNothing);
    });
  });
}
