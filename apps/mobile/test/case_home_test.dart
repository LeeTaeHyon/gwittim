// 홈·브리핑: 끝난 지원 건 빼기, '신청 시작' 건수, 홈 한 줄과 브리핑이 같은 목록 (care-loop-impl-spec §7, D-051)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/home_sections.dart';

import 'case_fakes.dart';
import 'finders.dart';

final today = DateTime(2026, 11, 24, 12);

RecommendationEntry rel(NoticeSummary n, {String status = 'met'}) => RecommendationEntry(
  recommendation: Recommendation(noticeId: n.noticeId, score: 50, eligibilityStatus: status, reasonCodes: const ['interest_match']),
  notice: n,
);

RecommendationList listOf(List<NoticeSummary> ns) =>
    RecommendationList(mode: 'personalized', items: [for (final n in ns) rel(n)], generatedAt: today);

void main() {
  final dueNow = summaryOf('due', deadline: dateOnly('2026-11-24'));
  final appliedDue = summaryOf('appliedDue', deadline: dateOnly('2026-11-24'));
  final skippedWeek = summaryOf('skipped', deadline: dateOnly('2026-11-27'));
  final prepWeek = summaryOf('prep', deadline: dateOnly('2026-11-27'));
  final startsNow = summaryOf('start', deadline: dateOnly('2026-12-20'));
  final startsLater = summaryOf('later', deadline: dateOnly('2026-12-20'));

  Map<String, ApplicationCase> cases() => {
    'due': caseOf('due', CaseState.saved),
    'appliedDue': caseOf('appliedDue', CaseState.applied),
    'skipped': caseOf('skipped', CaseState.skipped),
    'prep': caseOf('prep', CaseState.preparing),
    'start': caseOf('start', CaseState.saved, start: seoul('2026-11-24', '09:00')),
    'later': caseOf('later', CaseState.preparing, start: dateOnly('2026-11-25')),
  };

  final saved = [for (final n in [dueNow, appliedDue, skippedWeek, prepWeek, startsNow, startsLater]) savedOf(n)];

  group('홈 계산', () {
    test('끝난 지원 건은 지금 할 일에서 빠짐(추천 목록에 있어도)', () {
      final home = buildHomeSections(listOf([appliedDue, skippedWeek, prepWeek]), saved, today, cases: cases());
      expect(home.now.map((r) => r.id), ['due', 'prep', 'later', 'start']); // 진행 중인 저장 공고만, 마감순
      expect(home.rowIds.contains('skipped'), isFalse);
      expect(home.rowIds.contains('appliedDue'), isFalse);
    });

    test('지원 건 줄에는 지원 건 문구가 붙음', () {
      final home = buildHomeSections(listOf([prepWeek]), saved, today, cases: cases());
      final prep = home.now.firstWhere((r) => r.id == 'prep');
      expect(prep.view!.stateLabel, '준비 중');
      expect(prep.view!.remaining, 'D-3 · 11월 27일 마감');
    });

    test('브리핑 숫자: 오늘 마감은 끝난 지원 건 빼고, 신청 시작은 진행 중 지원 건 중 오늘 시작만', () {
      final home = buildHomeSections(listOf([appliedDue]), saved, today, cases: cases());
      expect(home.nudge.dueToday, 1); // due만 (appliedDue는 신청함)
      expect(home.nudge.startToday, 1); // start만 (later는 내일)
    });

    test('신청 시작은 저장한 공고만 셈(지원 건 기록이 없으면 0)', () {
      final home = buildHomeSections(listOf([]), saved, today);
      expect(home.nudge.startToday, 0);
    });

    test('앞선 실행에서 강조했어도 홈 숫자는 줄지 않음(D-067)', () {
      final home = buildHomeSections(listOf([]), saved, today, cases: cases());
      expect((home.nudge.dueToday, home.nudge.startToday), (1, 1));
    });

    test('리포트에서 이미 본 마감 변경은 변경 카드·건수에 없음', () {
      final changed = savedOf(prepWeek, sameSnapshot: false, snapshot: dateOnly('2026-11-20'));
      final unseen = buildHomeSections(listOf([]), [changed], today, cases: {'prep': caseOf('prep', CaseState.saved)});
      expect(unseen.nudge.changed, 1);
      final seen = buildHomeSections(
        listOf([]),
        [changed],
        today,
        cases: {'prep': caseOf('prep', CaseState.saved, seenDeadline: '2026-11-27')},
      );
      expect(seen.nudge.changed, 0);
      expect(seen.now.single.deadlineChanged, isFalse);
    });
  });

  group('지원 건 저장소의 하루 1번 강조', () {
    test('같은 실행에서는 계속 세고, 다음 실행부터는 그날 다시 세지 않음', () async {
      final storage = MemoryCaseStorage(cases());
      final a = ApplicationCaseStore(storage: storage, now: () => today);
      await a.load();
      await a.markEmphasized(['due'], today);
      expect(a.emphasizedEarlier('due', today), isFalse); // 같은 실행
      await a.flushed;
      final b = ApplicationCaseStore(storage: storage, now: () => today);
      await b.load();
      expect(b.emphasizedEarlier('due', today), isTrue); // 다음 실행, 같은 날
      expect(b.emphasizedEarlier('due', today.add(const Duration(days: 1))), isFalse); // 다음 날
    });
  });

  group('브리핑 (D-051: 홈 한 줄과 같은 목록)', () {
    Briefing brief(
      RecommendationList l,
      List<SavedEntry> s, {
      Map<String, ApplicationCase>? cases,
      String? majorId,
    }) => buildBriefing(buildHomeSections(l, s, today, cases: cases, majorId: majorId), l, today, majorId: majorId);

    test('오늘 마감은 끝난 지원 건(신청함)을 빼고, 신청 시작 소식이 있음', () {
      final b = brief(listOf([appliedDue]), saved, cases: cases());
      expect(b.dueToday.map((r) => r.id), ['due']);
      expect(b.startToday.map((s) => s.notice.noticeId), ['start']);
      expect(b.isEmpty, isFalse);
    });

    test('홈 한 줄 숫자와 브리핑 목록은 같은 계산에서 나온다(오늘 마감 = 오늘 마감, 새 소식 = 나머지 셋의 합)', () {
      final home = buildHomeSections(listOf([appliedDue]), saved, today, cases: cases());
      final b = buildBriefing(home, listOf([appliedDue]), today);
      expect(identical(b.dueToday, home.news.dueToday), isTrue);
      expect(identical(b.startToday, home.news.startToday), isTrue);
      expect(home.nudge.dueToday, b.dueToday.length);
      expect(home.nudge.news, b.startToday.length + b.changed.length + b.fresh.length);
      expect([for (final s in briefingStats(b)) (s.kind, s.count)], [
        (BriefingStatKind.dueToday, home.nudge.dueToday),
        (BriefingStatKind.startToday, home.nudge.startToday),
      ]);
    });

    test('브리핑을 연 뒤 다시 만들어도 줄지 않음(하루 1번 강조 빼기 없음, 자동으로 여는 것만 하루 1번)', () {
      final first = brief(listOf([]), saved, cases: cases());
      final again = brief(listOf([]), saved, cases: cases());
      expect((again.dueToday.length, again.startToday.length), (first.dueToday.length, first.startToday.length));
      expect((first.dueToday.length, first.startToday.length), (1, 1));
    });

    test('말풍선에 신청 시작이 있으면 브리핑도 비어 있지 않음', () {
      final only = [savedOf(startsNow)];
      final c = {'start': caseOf('start', CaseState.saved, start: seoul('2026-11-24', '09:00'))};
      final home = buildHomeSections(listOf([]), only, today, cases: c);
      expect(home.nudge.startToday, 1);
      expect(buildBriefing(home, listOf([]), today).isEmpty, isFalse);
    });

    test('오늘 신청 시작이면서 오늘 마감인 지원 건은 두 소식에 모두 나오고, 확인할 공고 수는 한 번', () {
      final both = summaryOf('both', deadline: dateOnly('2026-11-24'), title: '시작하고 오늘 마감');
      final b = brief(listOf([]), [savedOf(both), savedOf(startsNow)], cases: {
        'both': caseOf('both', CaseState.saved, start: seoul('2026-11-24', '09:00')),
        'start': caseOf('start', CaseState.saved, start: seoul('2026-11-24', '09:00')),
      });
      expect(b.dueToday.map((r) => r.id), ['both']);
      expect(b.startToday.map((s) => s.notice.noticeId), ['both', 'start']);
      expect(distinctNoticeCount(b), 2);
    });

    test('지원 건 기록을 쓰지 않으면 신청 시작은 없고, 오늘 마감은 저장한 공고 그대로', () {
      final b = brief(listOf([]), saved);
      expect(b.dueToday.map((r) => r.id), ['due', 'appliedDue']);
      expect(b.startToday, isEmpty);
    });

    test('졸업생 진로 추천은 끝난 지원 건(신청함)을 고르지 않음', () {
      RecommendationEntry pick(NoticeSummary n) => RecommendationEntry(
        recommendation: Recommendation(
          noticeId: n.noticeId,
          score: 50,
          eligibilityStatus: 'met',
          reasonCodes: const ['major_prior_match'],
        ),
        notice: n,
      );
      final appliedPick = summaryOf('applied pick', deadline: dateOnly('2026-11-26'));
      final openPick = summaryOf('open pick', deadline: dateOnly('2026-11-27'));
      final l = RecommendationList(mode: 'personalized', items: [pick(appliedPick), pick(openPick)], generatedAt: today);
      final b = brief(l, [savedOf(appliedPick)], cases: {'applied pick': caseOf('applied pick', CaseState.applied)}, majorId: 'm');
      expect(b.majorPick?.notice.noticeId, 'open pick');
    });
  });

  testWidgets('홈 브리핑 한 줄에 새 소식, 브리핑에 신청 시작 카드, 지금 할 일 카드에 상태·다음 할 일', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = ApplicationCaseStore(storage: MemoryCaseStorage(cases()), now: () => today);
    final repo = FakeCaseRepository(recommendations: [rel(prepWeek)], saved: [savedOf(prepWeek), savedOf(startsNow)]);
    await tester.pumpWidget(
      GwittimApp(
        repository: repo,
        openUrl: (_) async => true,
        today: today,
        briefingStore: MemoryBriefingStore(alwaysShown: true),
        caseStore: store,
      ),
    );
    await tester.pumpAndSettle();
    expect(findTextContaining('새 소식 1건'), findsOneWidget); // 오늘 신청 시작 1건
    expect(findText('준비 중'), findsWidgets); // 지금 할 일 색 띠의 상태 이름(진행 막대에도 있음)
    expect(findTextContaining('다음: 원문에서 신청 방법 확인'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('오늘의 귀띔')));
    await tester.pumpAndSettle();
    expect(findText('오늘 09:00 신청 시작'), findsOneWidget);
    // 닫고 다시 열어도 같은 소식(하루 1번 강조로 빼지 않음, D-051)
    await tester.tap(find.byTooltip('브리핑 닫기'));
    await tester.pumpAndSettle();
    expect(findTextContaining('새 소식 1건'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('오늘의 귀띔')));
    await tester.pumpAndSettle();
    expect(findText('오늘 09:00 신청 시작'), findsOneWidget);
  });

  testWidgets('브리핑: 오늘 시작하고 내일 마감인 건은 신청 시작 카드에만(저장 곧 마감 카드 없음, D-051)', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final both = summaryOf('both', deadline: dateOnly('2026-11-25'), title: '시작하고 곧 마감');
    final store = ApplicationCaseStore(
      storage: MemoryCaseStorage({'both': caseOf('both', CaseState.saved, start: seoul('2026-11-24', '09:00'))}),
      now: () => today,
    );
    await tester.pumpWidget(
      GwittimApp(
        repository: FakeCaseRepository(saved: [savedOf(both)]),
        openUrl: (_) async => true,
        today: today,
        briefingStore: MemoryBriefingStore(),
        caseStore: store,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('브리핑 닫기'), findsOneWidget);
    expect(findText('저장한 공고'), findsNothing); // 저장 곧 마감 카드는 없앰
    expect(findText('신청 시작'), findsNWidgets(2)); // 머리 숫자 칸 이름과 신청 시작 카드 머리
    expect(findText('오늘 09:00 신청 시작'), findsOneWidget);
    expect(findText('시작하고 곧 마감'), findsOneWidget);
    expect(findText('오늘 마감'), findsNothing); // 내일 마감이라 오늘 마감 소식이 아님
  });
}
