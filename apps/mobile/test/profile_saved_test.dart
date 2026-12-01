import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/notices_screen.dart';
import 'package:gwittim/ui/profile_screen.dart';
import 'package:gwittim/ui/saved_screen.dart';

import 'finders.dart';

Future<SampleNoticeRepository> loaded(WidgetTester tester, {bool personalized = true}) async {
  final repo = SampleNoticeRepository(personalized: personalized);
  await tester.runAsync(repo.preload);
  return repo;
}

DateInfo day(String d) => DateInfo(date: d, time: null, timezone: null, precision: 'date', evidence: 'e');

SavedEntry entry(String id, {String? deadline, required DateTime savedAt, DateInfo? snapshot}) => SavedEntry(
  saved: SavedNotice(noticeId: id, savedAt: savedAt, savedNoticeVersion: 1, savedDeadlineSnapshot: snapshot),
  notice: NoticeSummary(
    noticeId: id,
    noticeVersion: 1,
    title: id,
    category: 'contest',
    sourceUrl: 'https://example.invalid',
    published: null,
    applicationDeadline: deadline == null ? null : day(deadline),
    deadlineNote: null,
    lifecycleStatus: 'open',
  ),
);

final noBriefing = MemoryBriefingStore(alwaysShown: true);

void main() {
  final today = DateTime(2026, 10, 17);

  test('마감일 목록: 마감 빠른 순, 마감 미상은 뒤', () {
    final sorted = sortByDeadline([
      entry('none', savedAt: DateTime(2026, 10, 3)),
      entry('late', deadline: '2026-11-02', savedAt: DateTime(2026, 10, 1)),
      entry('soon', deadline: '2026-10-20', savedAt: DateTime(2026, 10, 2)),
    ]);
    expect([for (final e in sorted) e.notice.noticeId], ['soon', 'late', 'none']);
  });

  test('저장 이후 마감 변경 감지', () {
    final today2 = DateTime(2026, 10, 1);
    expect(entry('a', deadline: '2026-10-30', savedAt: today2, snapshot: day('2026-10-28')).deadlineChanged, isTrue);
    expect(entry('a', deadline: '2026-10-30', savedAt: today2, snapshot: day('2026-10-30')).deadlineChanged, isFalse);
    expect(entry('a', savedAt: today2).deadlineChanged, isFalse);
  });

  testWidgets('프로필을 입력하면 피드가 맞춤 추천으로 바뀐다', (tester) async {
    final repo = await loaded(tester, personalized: false);
    await tester.pumpWidget(
      GwittimApp(repository: repo, openUrl: (_) async => true, today: today, briefingStore: noBriefing),
    );
    await tester.pumpAndSettle();
    expect(findText('프로필 입력하고 맞춤 추천 받기'), findsOneWidget); // 최신 모드 홈의 프로필 안내 한 줄

    await tester.tap(find.byTooltip('내 정보'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('입력하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('소프트웨어 개발'));
    await tester.pump();
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장하기'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget); // 저장하면 내 정보로 돌아온다

    final profile = await repo.getProfile();
    expect(profile!.universityId, isNull); // 학교는 기본값 없이 비어 있다
    expect(profile.interestIds, ['software']);
    expect(profile.majorId, isNull); // 선택하지 않은 항목은 추정하지 않음

    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(findText('프로필 입력하고 맞춤 추천 받기'), findsNothing); // 맞춤 추천이면 안내 한 줄 없음
  });

  testWidgets('상세에서 저장 → 저장 탭에 마감 변경 안내 → 저장 취소 → 다시 열면 빈 목록', (tester) async {
    final repo = await loaded(tester);
    final cases = ApplicationCaseStore(storage: MemoryCaseStorage(), now: () => today);
    await tester.pumpWidget(
      GwittimApp(repository: repo, openUrl: (_) async => true, today: today, briefingStore: noBriefing, caseStore: cases),
    );
    await tester.pumpAndSettle();

    const title = '[합성 샘플] 컴퓨터공학과 프로젝트 발표회 참가자 모집';
    await tester.ensureVisible(findText(title).last);
    await tester.pumpAndSettle();
    await tester.tap(findText(title).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('저장'));
    await tester.pumpAndSettle();
    expect(find.text('공고가 저장되었습니다.'), findsOneWidget);
    expect(find.byTooltip('저장 취소'), findsOneWidget);

    // 저장 이후 공고 마감이 바뀐 상황: 저장 당시 10/28, 최신 10/30
    repo.debugReplaceSavedSnapshot('n_synthetic_0004', {
      'date': '2026-10-28',
      'time': '17:00',
      'timezone': 'Asia/Seoul',
      'precision': 'minute',
      'evidence': '2026. 10. 28.(수) 17:00까지',
    });

    // 리포트는 지금 마감(10/30)을 보여 줬으므로 '본 마감'도 10/30이다. 그 전에 본 마감이 10/28이었다고 맞춘다(D-052)
    await cases.markDeadlineSeen('n_synthetic_0004', DateInfo.fromJson(const {
      'date': '2026-10-28',
      'time': '17:00',
      'timezone': 'Asia/Seoul',
      'precision': 'minute',
      'evidence': '2026. 10. 28.(수) 17:00까지',
    }));
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장함'));
    await tester.pumpAndSettle();
    expect(findText(title), findsOneWidget);
    expect(find.text('1건'), findsOneWidget);
    expect(find.text('그 이후'), findsOneWidget); // 10/17(토) 기준 10/30은 다다음 주
    expect(findText('D-13 · 10월 30일 17:00 마감 · 행사'), findsOneWidget);
    expect(find.text('마감일이 바뀐 공고 1개'), findsOneWidget);
    expect(findText('$title · 10월 28일(수) 17:00 → 10월 30일(금) 17:00'), findsOneWidget);
    expect(find.text('마감일 바뀜'), findsOneWidget);
    expect(find.text('저장 당시 10월 28일(수) 17:00'), findsOneWidget);

    Finder inSaved(Finder f) => find.descendant(of: find.byType(SavedScreen), matching: f);
    await tester.tap(inSaved(find.byTooltip('저장 취소')));
    await tester.pumpAndSettle();
    expect(find.text('저장이 취소되었습니다.'), findsOneWidget);
    expect(inSaved(find.byTooltip('저장')), findsOneWidget); // 다시 켤 수 있게 남겨 둔다
    expect(find.text('0건'), findsOneWidget);

    await tester.tap(find.text('오늘'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장함'));
    await tester.pumpAndSettle();
    expect(find.text('저장된 공고가 없습니다'), findsOneWidget);

    // 빈 화면의 '공고 둘러보기'는 공고 탭으로 간다
    await tester.tap(find.text('공고 둘러보기'));
    await tester.pumpAndSettle();
    expect(find.byType(NoticesScreen), findsOneWidget);
    expect(find.byType(SavedScreen), findsNothing);
  });
}
