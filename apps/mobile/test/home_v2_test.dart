// 홈 개편 (D-067, home-v2-spec): 지금 할 일 카드, 커버 카드 가로 목록, 추천 이유 상세 조회, 포스터 채움, 구역 배치
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/cached_repository.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/home_screen.dart';
import 'package:gwittim/ui/home_sections.dart';
import 'package:gwittim/ui/home_widgets.dart';
import 'package:gwittim/ui/skeleton.dart';
import 'package:gwittim/ui/theme.dart';

import 'case_fakes.dart';
import 'finders.dart';

final today = DateTime(2026, 11, 30, 12);

RecommendationEntry rel(NoticeSummary n, {String status = 'needs_check', List<String> reasons = const ['interest_match']}) =>
    RecommendationEntry(
      recommendation: Recommendation(noticeId: n.noticeId, score: 1, eligibilityStatus: status, reasonCodes: reasons),
      notice: n,
    );

/// 공고 상세·사전·프로필을 시험에서 정하는 저장소
class HomeRepo extends FakeCaseRepository {
  HomeRepo({super.recommendations, super.saved, this.detail, this.profile});

  /// 공고 상세를 만드는 함수. null이면 기본 상세.
  Future<Notice?> Function(String id)? detail;
  UserProfile? profile;

  @override
  Future<Notice?> getNotice(String noticeId) => detail != null ? detail!(noticeId) : super.getNotice(noticeId);

  @override
  Future<UserProfile?> getProfile() async => profile ?? await super.getProfile();

  @override
  Future<List<DictionaryItem>> dictionary(String name) async => switch (name) {
    'interests' => const [DictionaryItem('ai', 'AI·데이터')],
    'roles' => const [DictionaryItem('r1', '전자·전기 엔지니어')],
    'majors' => const [DictionaryItem('ee', '전자공학과')],
    _ => const [],
  };
}

class SlowHomeRepo extends HomeRepo {
  final recommendationsGate = Completer<RecommendationList>();
  final savedGate = Completer<List<SavedEntry>>();
  final profileGate = Completer<UserProfile?>();
  var savedAsked = false;
  var profileAsked = false;

  @override
  Future<RecommendationList> listRecommendations() => recommendationsGate.future;

  @override
  Future<List<SavedEntry>> listSaved() {
    savedAsked = true;
    return savedGate.future;
  }

  @override
  Future<UserProfile?> getProfile() {
    profileAsked = true;
    return profileGate.future;
  }
}

/// 머리줄 버튼이 눌리는지(불러오는 동안은 보이되 막힘)
bool headerEnabled(WidgetTester tester, String tooltip) =>
    tester.widget<IconButton>(find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton))).onPressed != null;

Notice detailOf(NoticeSummary s, {List<String> interests = const [], String? poster, String? sourceId}) => Notice(
  summary: s,
  sourceId: sourceId,
  description: null,
  applicationStart: null,
  activityPeriod: null,
  eligibility: const Eligibility(
    conditions: [],
    unresolved: [],
    extractionComplete: true,
    explicitlyUnrestricted: false,
    unrestrictedEvidence: null,
  ),
  lastVerifiedAt: null,
  interestTags: interests,
  posterUrl: poster,
);

/// D-082: 저장·준비 중 지원 건이 없는 맞춤 모드에서는 이번 주 추천 순서 1위(없으면 다음 마감 1건)이 첫 할 일 카드로 올라가
/// 가로 목록에서 빠진다. 커버 카드·가로 목록을 검사하는 시험은 [holdNow]로 마감이 먼 저장 건 하나를 넣어 카드가 안 뜨게 한다.
final heldNotice = summaryOf('held', deadline: dateOnly('2027-01-31'), title: '챙기는 공고');

Future<ApplicationCaseStore> pump(
  WidgetTester tester,
  HomeRepo repo, {
  Map<String, ApplicationCase> cases = const {},
  bool settle = true,
  bool holdNow = false,
  NoticeRepository Function(HomeRepo inner)? wrap,
}) async {
  if (holdNow) {
    repo.saved = [...repo.saved, savedOf(heldNotice)];
    cases = {...cases, 'held': caseOf('held', CaseState.saved)};
  }
  tester.view.physicalSize = const Size(1080, 2600);
  tester.view.devicePixelRatio = 3; // 폭 360
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox()); // 같은 시험에서 다시 부르면 홈을 새로 만든다
  final store = ApplicationCaseStore(storage: MemoryCaseStorage(cases), now: () => today);
  await tester.pumpWidget(
    GwittimApp(
      repository: wrap?.call(repo) ?? repo,
      openUrl: (_) async => true,
      today: today,
      briefingStore: MemoryBriefingStore(alwaysShown: true),
      caseStore: store,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return store;
}

void main() {
  RecommendationList listOf(List<RecommendationEntry> items, {bool personalized = true}) =>
      RecommendationList(mode: personalized ? 'personalized' : 'latest', items: items, generatedAt: today);

  testWidgets('서버 대기 중 머리줄을 쓰고 저장 목록·프로필이 늦어도 추천을 먼저 읽는다', (tester) async {
    final repo = SlowHomeRepo();
    await pump(tester, repo, settle: false);
    expect(find.byTooltip('내 정보'), findsOneWidget);
    expect(find.byType(HomeSkeleton), findsOneWidget);
    // 추천을 받기 전에 저장 목록·프로필도 이미 물었다(병렬)
    expect(repo.savedAsked, isTrue);
    expect(repo.profileAsked, isTrue);
    // 불러오는 동안 연 화면 때문에 첫 프로필 안내·브리핑을 건너뛰지 않게 머리줄 버튼은 막혀 있다
    expect(headerEnabled(tester, '내 정보'), isFalse);

    final n = summaryOf('early', title: '먼저 도착한 공고', deadline: dateOnly('2026-12-03'));
    repo.recommendationsGate.complete(listOf([rel(n)]));
    await tester.pump();
    await tester.pump();
    expect(find.byType(HomeSkeleton), findsNothing);
    expect(findText(n.title), findsOneWidget);
    expect(find.byTooltip('저장'), findsNothing);
    expect(find.text('저장'), findsNothing); // 저장 목록을 받기 전에는 첫 할 일 카드를 띄우지 않는다
    expect(find.byType(HomeBriefCapsule), findsNothing);
    expect(headerEnabled(tester, '내 정보'), isFalse);

    repo.savedGate.complete([]);
    repo.profileGate.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(HomeBriefCapsule), findsOneWidget);
    expect(headerEnabled(tester, '내 정보'), isTrue);
    // D-082: 저장 건이 없으면 이 공고는 커버 카드(책갈피 '저장') 대신 첫 할 일 카드로 올라간다
    expect(find.byTooltip('저장'), findsNothing);
    expect(find.text('저장'), findsOneWidget);
  });

  testWidgets('미리보기 목록은 끝난 지원 건과 마감이 지난 공고를 보이지 않는다', (tester) async {
    final repo = SlowHomeRepo();
    final past = summaryOf('past', title: '마감 지난 공고', deadline: dateOnly('2026-11-28'));
    final done = summaryOf('done', title: '신청한 공고', deadline: dateOnly('2026-12-04'));
    final open = summaryOf('open', title: '남은 공고', deadline: dateOnly('2026-12-05'));
    await pump(tester, repo, settle: false, cases: {'done': caseOf('done', CaseState.applied)});
    repo.recommendationsGate.complete(listOf([rel(past), rel(done), rel(open)]));
    await tester.pump();
    await tester.pump();
    expect(find.byType(HomeSkeleton), findsNothing);
    expect(findText(open.title), findsOneWidget);
    expect(findText(past.title), findsNothing);
    expect(findText(done.title), findsNothing);
    repo.savedGate.complete([]);
    repo.profileGate.complete(null);
    await tester.pumpAndSettle();
  });

  group('지금 할 일 1건 고르기 (§5.1)', () {
    List<String> order(List<(NoticeSummary, CaseState)> items, {List<DateTime>? savedAt}) {
      final saved = [
        for (final (i, (n, _)) in items.indexed)
          SavedEntry(
            saved: SavedNotice(
              noticeId: n.noticeId,
              savedAt: savedAt?[i] ?? DateTime(2026, 11, 20),
              savedNoticeVersion: 1,
              savedDeadlineSnapshot: n.applicationDeadline,
            ),
            notice: n,
          ),
      ];
      final cases = {for (final (n, s) in items) n.noticeId: caseOf(n.noticeId, s)};
      final h = buildHomeSections(listOf(const []), saved, today, cases: cases);
      return [for (final r in h.now) r.id];
    }

    test('남은 날이 적은 것 → 같은 날이면 시각이 이른 것(시각 없는 것은 그날 맨 뒤) → 준비 중 → 저장 순서, 마감일 없는 것은 맨 뒤', () {
      final late = summaryOf('late', deadline: dateOnly('2026-12-05'));
      final none = summaryOf('none');
      final noTime = summaryOf('noTime', deadline: dateOnly('2026-12-02'));
      final early = summaryOf('early', deadline: seoul('2026-12-02', '09:00'));
      final prep = summaryOf('prep', deadline: dateOnly('2026-12-03'));
      final save = summaryOf('save', deadline: dateOnly('2026-12-03'));
      expect(
        order([
          (none, CaseState.saved),
          (late, CaseState.saved),
          (noTime, CaseState.saved),
          (early, CaseState.saved),
          (save, CaseState.saved),
          (prep, CaseState.preparing),
        ]),
        ['early', 'noTime', 'prep', 'save', 'late', 'none'],
      );
    });

    test('끝난 지원 건(신청함·안 함)은 후보에서 빠진다', () {
      final a = summaryOf('a', deadline: dateOnly('2026-12-01'));
      final b = summaryOf('b', deadline: dateOnly('2026-12-02'));
      expect(order([(a, CaseState.applied), (b, CaseState.saved)]), ['b']);
    });
  });

  test('첫 할 일 후보는 가로 목록 중 추천 순서 1위, 가로 목록은 마감 순 그대로 (D-082, 12/11)', () {
    final top = summaryOf('top', deadline: dateOnly('2026-12-06'));
    final soon = summaryOf('soon', deadline: dateOnly('2026-12-01'));
    final mid = summaryOf('mid', deadline: dateOnly('2026-12-03'));
    final h = buildHomeSections(listOf([rel(top), rel(mid), rel(soon)]), const [], today);
    expect([for (final r in h.week) r.id], ['soon', 'mid', 'top']);
    expect(h.weekTop?.id, 'top');
    expect(buildHomeSections(listOf(const []), const [], today).weekTop, isNull);
  });

  group('지금 할 일 카드', () {
    testWidgets('저장: 준비 시작(폭 전체), 준비 중: 원문 열기 + 신청 완료 표시, 신청 완료 표시 뒤 다음 건이 올라오고 되돌릴 수 있다', (tester) async {
      final first = summaryOf('first', deadline: dateOnly('2026-12-02'), title: '첫째 공고');
      final second = summaryOf('second', deadline: dateOnly('2026-12-20'), title: '둘째 공고');
      final repo = HomeRepo(saved: [savedOf(first), savedOf(second)]);
      final store = await pump(tester, repo, cases: {
        'first': caseOf('first', CaseState.saved),
        'second': caseOf('second', CaseState.saved),
      });
      expect(findText('첫째 공고'), findsOneWidget);
      expect(find.text('지금 할 일'), findsOneWidget);
      expect(findText('D-2 · 12월 2일 마감'), findsOneWidget);
      expect(find.text('준비 시작'), findsOneWidget);
      expect(find.text('신청 완료 표시'), findsNothing);
      expect(findTextContaining('그 외 저장한 공고 1건 · 다음 마감 12월 20일'), findsOneWidget);
      // 7일 안이면 남은 날 배지가 연빨강 면 + urgent 글자 (11/30: 빨간 띠는 없앰)
      final badge = tester.widget<Container>(
        find.ancestor(of: findText('D-2 · 12월 2일 마감'), matching: find.byType(Container)).first,
      );
      expect((badge.decoration! as BoxDecoration).color, GwColors.light.urgentSoft);

      await tester.tap(find.text('준비 시작'));
      await tester.pumpAndSettle();
      expect(store['first']!.state, CaseState.preparing);
      expect(find.text('원문 열기'), findsOneWidget);
      expect(find.text('신청 완료 표시'), findsOneWidget);
      expect(find.text('이번엔 안 함'), findsNothing); // 홈에는 두지 않는다

      await tester.tap(find.text('신청 완료 표시'));
      await tester.pumpAndSettle();
      expect(store['first']!.state, CaseState.applied);
      expect(find.text('신청 완료로 표시했습니다.'), findsOneWidget);
      expect(findText('둘째 공고'), findsOneWidget); // 다음 건이 올라온다
      expect(findText('첫째 공고'), findsNothing);
      // 7일 밖은 남은 날 배지가 chip 면(연빨강 아님)
      final calm = tester.widget<Container>(
        find.ancestor(of: findText('D-20 · 12월 20일 마감'), matching: find.byType(Container)).first,
      );
      expect((calm.decoration! as BoxDecoration).color, GwColors.light.chip);

      await tester.tap(find.widgetWithText(SnackBarAction, '되돌리기'));
      await tester.pumpAndSettle();
      expect(store['first']!.state, CaseState.preparing);
      expect(findText('첫째 공고'), findsOneWidget);
    });

    testWidgets('준비 중이고 열 링크가 없으면 신청 완료 표시 한 개(폭 전체)', (tester) async {
      final n = summaryOf('x', deadline: dateOnly('2026-12-02'), sourceUrl: null, title: '알림톡 공고');
      await pump(tester, HomeRepo(saved: [savedOf(n)]), cases: {'x': caseOf('x', CaseState.preparing)});
      expect(find.text('신청 완료 표시'), findsOneWidget);
      expect(find.text('원문 열기'), findsNothing);
      expect(find.text('준비 시작'), findsNothing);
    });

    testWidgets('그 외 저장한 공고는 누르면 펼치고(최대 5줄, 넘치면 저장함에서 모두 보기), 접으면 돌아온다', (tester) async {
      final all = [for (var i = 0; i < 8; i++) summaryOf('s$i', deadline: dateOnly('2026-12-${10 + i}'), title: '공고 $i')];
      await pump(tester, HomeRepo(saved: [for (final n in all) savedOf(n)]), cases: {
        for (final n in all) n.noticeId: caseOf(n.noticeId, CaseState.saved),
      });
      expect(findTextContaining('그 외 저장한 공고 7건'), findsOneWidget);
      expect(findText('공고 1'), findsNothing);
      await tester.tap(findTextContaining('그 외 저장한 공고 7건'));
      await tester.pumpAndSettle();
      for (var i = 1; i <= 5; i++) {
        expect(findText('공고 $i'), findsOneWidget);
      }
      expect(findText('공고 6'), findsNothing);
      expect(find.text('저장함에서 모두 보기'), findsOneWidget);
      await tester.tap(findTextContaining('그 외 저장한 공고 7건'));
      await tester.pumpAndSettle();
      expect(findText('공고 1'), findsNothing);
    });

    testWidgets('지원 건이 없으면 카드를 숨긴다', (tester) async {
      await pump(tester, HomeRepo());
      expect(find.text('지금 할 일'), findsNothing);
    });
  });

  group('이번 주 맞춤 기회: 커버 카드', () {
    testWidgets('분류별 면 색(라이트 값), 알림톡은 hero, 마감 알약 글자색, 최대 10장과 더 보기 카드', (tester) async {
      final contest = summaryOf('c', deadline: dateOnly('2026-12-01'), title: '공모전 공고');
      final kakao = summaryOf('k', deadline: dateOnly('2026-12-02'), sourceUrl: null, title: '알림톡 공고');
      final repo = HomeRepo(recommendations: [
        rel(contest),
        rel(kakao),
        for (var i = 0; i < 10; i++) rel(summaryOf('e$i', deadline: dateOnly('2026-12-03'), title: '더미 $i')),
      ]);
      await pump(tester, repo, holdNow: true); // D-082: 첫 할 일 카드가 첫 커버를 가져가지 않게 저장 건을 둔다
      expect(find.byType(CoverCard), findsWidgets);
      Color faceOf(String title) {
        final card = find.ancestor(of: findText(title), matching: find.byType(CoverCard)).first;
        return tester.widget<ColoredBox>(find.descendant(of: card, matching: find.byType(ColoredBox)).first).color;
      }

      expect(faceOf('공모전 공고'), GwColors.light.category('contest'));
      expect(faceOf('알림톡 공고'), GwColors.mjcFace); // 알림톡은 명지 채널
      expect(findText('오늘 마감'), findsNothing); // 11/30 기준 12/1은 D-1
      expect(findText('D-1'), findsOneWidget);
      // 12장 중 10장 + 더 보기 카드(끝까지 넘겨야 보임)
      // 제목 오른쪽은 '전체 보기'(공고 탭, 11/30 팀장). 이 시험엔 그 밖의 맞춤 공고가 없어 하나뿐
      expect(find.text('앞으로 7일 · 12건'), findsNothing);
      expect(find.text('전체 보기'), findsOneWidget);
      await tester.fling(find.byType(CoverStrip), const Offset(-6000, 0), 6000);
      await tester.pumpAndSettle();
      expect(find.text('공고 탭에서 더 보기'), findsOneWidget);
    });

    // D-082: 저장 없는 맞춤 모드는 마감이 가장 가까운 첫 건이 첫 할 일 카드이고 커버 카드는 그 다음 건부터다.
    // 시험 목적(커버 카드에서 저장 → 지금 할 일로 이동, 가로 목록에서 빠짐)은 둘째 건의 커버 카드로 지킨다.
    testWidgets('저장 버튼을 누르면 그 공고는 지금 할 일로 옮겨 가고 가로 목록에서 빠진다', (tester) async {
      final repo = HomeRepo(
        recommendations: [
          rel(summaryOf('a', deadline: dateOnly('2026-12-01'), title: '첫 할 일 공고')),
          rel(summaryOf('c', deadline: dateOnly('2026-12-02'), title: '저장할 공고')),
          rel(summaryOf('d', deadline: dateOnly('2026-12-03'), title: '남을 공고')),
        ],
      );
      await pump(tester, repo);
      expect(find.text('지금 할 일'), findsNothing);
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(find.descendant(of: find.byType(CoverCard), matching: findText('첫 할 일 공고')), findsNothing);
      await tester.tap(find.byTooltip('저장').first); // 커버 카드 첫 장 = 저장할 공고
      await tester.pumpAndSettle();
      expect(repo.saved.map((s) => s.notice.noticeId), ['c']);
      expect(find.text('지금 할 일'), findsOneWidget);
      expect(find.byType(FirstStepCard), findsNothing); // 저장 건이 생겼으니 첫 할 일 카드는 내려간다
      expect(find.descendant(of: find.byType(CoverCard), matching: findText('저장할 공고')), findsNothing);
      expect(find.descendant(of: find.byType(CoverCard), matching: findText('남을 공고')), findsOneWidget);
    });

    testWidgets('최신 모드: 곧 마감되는 공고, 조건·이유 없이 분류 이름만', (tester) async {
      final n = summaryOf('a', deadline: dateOnly('2026-12-02'), title: '최신 공고');
      final repo = _LatestRepo(recommendations: [rel(n)]);
      await pump(tester, repo);
      expect(findText('곧 마감되는 공고 1'), findsOneWidget); // 제목 옆 건수(11/30)
      expect(find.text('확인 필요'), findsNothing);
      expect(find.text('공모전'), findsWidgets);
    });

    testWidgets('7일 안이 없으면 다음 마감 1장, 그것도 없으면 문구 카드', (tester) async {
      final n = summaryOf('a', deadline: dateOnly('2026-12-08'), title: '다음 공고');
      await pump(tester, HomeRepo(recommendations: [rel(n)]), holdNow: true); // D-082: 저장 건이 있으면 다음 마감은 가로 목록 1장
      expect(find.text('다음 마감'), findsOneWidget);
      expect(find.byType(CoverCard), findsOneWidget);
      await pump(tester, HomeRepo());
      expect(findText('맞춤 공고 중 앞으로 2주 안에 마감되는 공고가 없습니다.'), findsOneWidget);
    });
  });

  group('추천 이유 상세 조회 (§6.2)', () {
    final n = summaryOf('a', deadline: dateOnly('2026-12-02'), title: '이유 공고');
    const profile = UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: ['ai'], targetRoleIds: ['r1']);

    testWidgets('상세 조회가 끝나지 않아도 첫 프레임이 그려지고 처음 문구가 보인다', (tester) async {
      final never = Completer<Notice?>();
      final repo = HomeRepo(recommendations: [rel(n)], detail: (_) => never.future, profile: profile);
      await pump(tester, repo, settle: false, holdNow: true); // D-082: 저장 건을 둬 첫 할 일 카드가 이 공고를 가져가지 않게(이하 holdNow 모두 같은 이유)
      expect(findText('이유 공고'), findsOneWidget);
      expect(find.text('관심 분야'), findsOneWidget); // 처음 문구
      await tester.pump(const Duration(seconds: 6)); // 5초 넘기면 포기
      expect(find.text('관심 분야'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('실패하면 처음 문구 그대로, 오류 표시 없음', (tester) async {
      final repo = HomeRepo(recommendations: [rel(n)], detail: (_) async => throw Exception('x'), profile: profile);
      await pump(tester, repo, holdNow: true);
      expect(find.text('관심 분야'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('성공하면 실제로 맞은 프로필 정보 한 조각(관심 → 직무 → 전공 순)', (tester) async {
      final repo = HomeRepo(
        recommendations: [rel(n, reasons: const ['interest_match', 'role_match', 'major_match'])],
        detail: (id) async => detailOf(n, interests: ['ai']),
        profile: profile,
      );
      await pump(tester, repo, holdNow: true);
      expect(find.text('관심 분야 AI·데이터'), findsOneWidget);
    });

    testWidgets('겹친 것이 없으면 처음 문구, 늦게 온 다른 버전 결과는 버린다', (tester) async {
      final repo = HomeRepo(
        recommendations: [rel(n)],
        detail: (id) async => detailOf(summaryOf('a', deadline: dateOnly('2026-12-02'), title: '이유 공고', version: 2), interests: ['ai']),
        profile: profile,
      );
      await pump(tester, repo, holdNow: true);
      expect(find.text('관심 분야'), findsOneWidget);
      expect(find.text('관심 분야 AI·데이터'), findsNothing);
    });

    test('detailedReason: 전공·직무·관심 각각, 빈 것은 건너뜀', () {
      final notice = detailOf(n, interests: ['ai']);
      final names = {
        'interests': {'ai': 'AI·데이터'},
        'roles': {'r1': '전자·전기 엔지니어'},
        'majors': {'ee': '전자공학과'},
      };
      Recommendation r(List<String> codes) =>
          Recommendation(noticeId: 'a', score: 1, eligibilityStatus: 'met', reasonCodes: codes);
      expect(detailedReason(r(['major_match']), notice, profile, names), isNull); // 공고 related_majors가 비어 있음
      expect(detailedReason(r(['role_match', 'interest_match']), notice, profile, names), '관심 분야 AI·데이터');
      expect(detailedReason(r(['interest_match']), notice, const UserProfile(interestIds: ['other']), names), isNull);
      expect(detailedReason(null, notice, profile, names), isNull);
      // parts: 한 번 찾아 이름만(공고 탭 카드 첫 줄, A.1)·머리말 붙은 문구 둘 다. 전공은 둘 다 '… 전공'
      expect(detailedReasonParts(r(['interest_match']), notice, profile, names)?.name, 'AI·데이터');
      final roleNotice = Notice(
        summary: n,
        sourceId: null,
        description: null,
        applicationStart: null,
        activityPeriod: null,
        eligibility: notice.eligibility,
        lastVerifiedAt: null,
        relatedRoles: const ['r1'],
        relatedMajors: const ['ee'],
      );
      expect(detailedReason(r(['role_match']), roleNotice, profile, names), '희망 직무 전자·전기 엔지니어');
      expect(
        detailedReasonParts(r(['role_match']), roleNotice, profile, names),
        (name: '전자·전기 엔지니어', spoken: '희망 직무 전자·전기 엔지니어'),
      );
      expect(detailedReason(r(['major_match']), roleNotice, profile, names), '전자공학과 전공');
      expect(detailedReasonParts(r(['major_match']), roleNotice, profile, names)?.name, '전자공학과 전공');
      expect(detailedReasonParts(r(['interest_match']), notice, const UserProfile(interestIds: ['other']), names)?.name, isNull);
    });
  });

  group('학교 공지는 학교 커버 (§6.1)', () {
    NoticeSummary at(String? url, {String category = 'contest'}) => NoticeSummary(
      noticeId: 'x',
      noticeVersion: 1,
      title: '공고',
      category: category,
      sourceUrl: url,
      published: null,
      applicationDeadline: dateOnly('2026-12-02'),
      deadlineNote: null,
      lifecycleStatus: 'open',
    );

    test('학교 판별: 주소가 mjc.ac.kr·sewu.ac.kr로 끝나면 그 학교, 알림톡은 명지, 교외·잘못된 주소는 없음', () {
      expect(schoolOf(at('https://www.mjc.ac.kr/bbs/1')), School.mjc);
      expect(schoolOf(at('https://mjc.ac.kr/x')), School.mjc);
      expect(schoolOf(at('https://www.sewu.ac.kr/x')), School.sewu);
      expect(schoolOf(at(null)), School.mjc);
      expect(schoolOf(at('https://example.com/notmjc.ac.kr')), isNull);
      expect(schoolOf(at('https://evilmjc.ac.kr/x')), isNull);
      expect(schoolOf(at('not a url')), isNull);
    });

    test('커버 면: 학교색 → 아니면 분류색, 심볼 이미지는 학교별', () {
      final c = GwColors.light;
      expect(coverFaceOf(c, at('https://www.mjc.ac.kr/a')), GwColors.mjcFace);
      expect(coverFaceOf(c, at('https://www.sewu.ac.kr/a')), GwColors.sewuFace);
      expect(coverFaceOf(c, at('https://example.com/a', category: 'job')), GwColors.light.category('job'));
      expect(School.mjc.symbol, 'assets/school/mjc_symbol_white.png');
      expect(School.sewu.symbol, 'assets/school/sewu_emblem_white.png');
    });

    testWidgets('명지 공지 커버: 학교색 면, 분류 아이콘 대신 심볼 이미지, 왼쪽 아래 글 "명지전문대학 · 공모전"', (tester) async {
      final n = at('https://www.mjc.ac.kr/a');
      final s = summaryOf('m', deadline: dateOnly('2026-12-02'), sourceUrl: 'https://www.mjc.ac.kr/a', title: '명지 공고');
      await pump(tester, HomeRepo(recommendations: [rel(s)]), holdNow: true);
      expect(n.isKakao, isFalse);
      expect(find.byIcon(Icons.emoji_events_rounded), findsNothing);
      expect(find.byType(PosterFill), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      expect(findText('명지전문대학 · 공모전'), findsOneWidget);
    });

    testWidgets('포스터가 있으면 포스터가 우선(심볼 없음)', (tester) async {
      final s = summaryOf('m', deadline: dateOnly('2026-12-02'), sourceUrl: 'https://www.mjc.ac.kr/a', title: '명지 공고');
      await pump(
        tester,
        HomeRepo(recommendations: [rel(s)], detail: (_) async => detailOf(s, poster: 'https://example.invalid/p.png')),
        holdNow: true,
      );
      expect(find.byType(PosterFill), findsOneWidget);
      expect(find.byType(Image), findsOneWidget); // 포스터 이미지 하나뿐
      expect(find.byWidgetPredicate((w) => w is Image && w.image is AssetImage), findsNothing);
    });
  });

  group('교외 공고 출처 표기와 포스터 디코드 크기', () {
    final n = summaryOf('w', deadline: dateOnly('2026-12-02'), title: '교외 공고');

    testWidgets('상세를 받은 뒤 커버 왼쪽 아래 글이 "위비티 · 공모전", 받기 전·못 받으면 분류 이름만', (tester) async {
      await pump(tester, HomeRepo(recommendations: [rel(n)], detail: (_) async => detailOf(n, sourceId: 'wevity_contest')), holdNow: true);
      expect(findText('위비티 · 공모전'), findsOneWidget);

      await pump(tester, HomeRepo(recommendations: [rel(n)], detail: (_) async => throw Exception('x')), holdNow: true);
      expect(findText('위비티 · 공모전'), findsNothing);
      expect(findText('공모전'), findsWidgets);
    });

    testWidgets('포스터 이미지는 cacheWidth(보이는 폭 × 기기 픽셀 비율)로 디코드한다', (tester) async {
      await pump(
        tester,
        HomeRepo(recommendations: [rel(n)], detail: (_) async => detailOf(n, poster: 'https://example.invalid/p.png')),
        holdNow: true,
      );
      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as ResizeImage;
      expect(provider.width, (homeCoverWidth * 3).ceil()); // 시험 화면 비율 3
    });
  });

  group('포스터 채움 (§6.1·§7)', () {
    final n = summaryOf('a', deadline: dateOnly('2026-12-02'), title: '포스터 공고');

    testWidgets('포스터가 없으면 색 면과 큰 아이콘, 있으면 포스터 층과 위아래 띠(아이콘 없음), 화면 읽기에서 이미지는 뺀다', (tester) async {
      await pump(tester, HomeRepo(recommendations: [rel(n)]), holdNow: true);
      expect(find.byType(PosterFill), findsNothing);
      expect(find.byIcon(Icons.emoji_events_rounded), findsOneWidget);
      expect(find.byKey(const ValueKey('cover-save-backdrop')), findsNothing); // 색 면 위 저장 아이콘은 그대로

      await pump(
        tester,
        HomeRepo(recommendations: [rel(n)], detail: (_) async => detailOf(n, poster: 'https://example.invalid/p.png')),
        holdNow: true,
      );
      expect(find.byType(PosterFill), findsOneWidget);
      expect(find.byIcon(Icons.emoji_events_rounded), findsNothing);
      // 흰 포스터에서도 보이게 저장 아이콘 뒤에 반투명 검정 원(11/30)
      expect(find.byKey(const ValueKey('cover-save-backdrop')), findsOneWidget);
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.fit, BoxFit.cover);
      expect(image.alignment, Alignment.topCenter);
      expect(find.ancestor(of: find.byType(Image), matching: find.byType(ExcludeSemantics)), findsWidgets);
    });

    testWidgets('색 썸네일 줄도 같은 방법으로 포스터를 채운다', (tester) async {
      final fresh = summaryOf('f', deadline: dateOnly('2026-12-30'), title: '새 공고');
      final entry = RecommendationEntry(
        recommendation: const Recommendation(noticeId: 'f', score: 1, eligibilityStatus: 'met', reasonCodes: ['interest_match']),
        notice: NoticeSummary(
          noticeId: 'f',
          noticeVersion: 1,
          title: '새 공고',
          category: 'contest',
          sourceUrl: 'https://example.com/n',
          published: dateOnly('2026-11-30'),
          applicationDeadline: fresh.applicationDeadline,
          deadlineNote: null,
          lifecycleStatus: 'open',
        ),
      );
      await pump(
        tester,
        HomeRepo(recommendations: [entry], detail: (_) async => detailOf(entry.notice, poster: 'https://example.invalid/p.png')),
      );
      expect(find.byType(HomeThumbRow), findsOneWidget);
      expect(find.descendant(of: find.byType(HomeThumbRow), matching: find.byType(PosterFill)), findsOneWidget);
    });

    // D-082: 새 맞춤 공고·마감이 먼 맞춤 공고를 한 구역으로, 새 공고가 먼저이고 꼬리는 '새 공고'.
    // 포스터가 없으면 분류색 면 대신 회색 자리(chip)
    testWidgets('그 밖의 맞춤 공고 한 구역: 새 공고 먼저(꼬리 "새 공고"), 포스터 없으면 회색 자리', (tester) async {
      NoticeSummary at(String id, {String? published}) => NoticeSummary(
        noticeId: id,
        noticeVersion: 1,
        title: '공고 $id',
        category: 'contest',
        sourceUrl: 'https://example.com/$id',
        published: published == null ? null : dateOnly(published),
        applicationDeadline: dateOnly('2026-12-30'),
        deadlineNote: null,
        lifecycleStatus: 'open',
      );
      await pump(tester, HomeRepo(recommendations: [rel(at('old')), rel(at('new', published: '2026-11-29'))]));
      expect(find.text('새 맞춤 공고'), findsNothing);
      expect(find.text('마감이 먼 맞춤 공고'), findsNothing);
      expect(find.text('그 밖의 맞춤 공고'), findsOneWidget);
      final rows = tester.widgetList<HomeThumbRow>(find.byType(HomeThumbRow)).toList();
      expect([for (final r in rows) r.row.notice.noticeId], ['new', 'old']);
      expect([for (final r in rows) r.fresh], [true, false]);
      String meta(String id) => tester
          .widgetList<Text>(find.descendant(of: find.byWidget(rows.firstWhere((r) => r.row.notice.noticeId == id)), matching: find.byType(Text)))
          .map((t) => (t.data ?? t.textSpan!.toPlainText(includeSemanticsLabels: false)).replaceAll('⁠', '').replaceAll(' ', ' '))
          .last;
      expect(meta('new'), '12월 30일 · 새 공고');
      expect(meta('old'), '12월 30일 · 공모전');
      final faces = tester
          .widgetList<Container>(find.descendant(of: find.byType(HomeThumbRow), matching: find.byType(Container)))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color)
          .toSet();
      expect(faces, {GwColors.light.chip});
    });

    // 12/2(A.2): 관련 이유가 있어도 줄 꼬리는 분류 이름. '관심 분야'·'관심·직무' 같은 이유는 화면 읽기에만
    testWidgets('색 썸네일 줄 꼬리는 늘 분류 이름', (tester) async {
      final semantics = tester.ensureSemantics();
      final n = summaryOf('f', deadline: dateOnly('2026-12-30'), title: '새 공고');
      await pump(tester, HomeRepo(recommendations: [rel(n, reasons: ['interest_match', 'role_match'])]));
      final row = find.byType(HomeThumbRow);
      expect(row, findsOneWidget);
      final texts = [
        for (final t in tester.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text))))
          (t.data ?? t.textSpan!.toPlainText(includeSemanticsLabels: false)).replaceAll('⁠', '').replaceAll(' ', ' '),
      ];
      expect(texts, contains('12월 30일 · 공모전'));
      expect(texts.where((t) => t.contains('관심') || t.contains('직무')), isEmpty);
      // 화면 읽기: 보이는 분류도 읽고, 추천 이유는 그대로
      expect(find.bySemanticsLabel(RegExp(r'^새 공고, 12월 30일, 공모전, 관심·직무 관련')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('그 외 저장한 공고 줄은 화면 읽기도 다음 할 일(분류 아님)', (tester) async {
      final semantics = tester.ensureSemantics();
      final all = [for (var i = 0; i < 2; i++) summaryOf('s$i', deadline: dateOnly('2026-12-${10 + i}'), title: '공고 $i')];
      await pump(tester, HomeRepo(saved: [for (final n in all) savedOf(n)]), cases: {
        for (final n in all) n.noticeId: caseOf(n.noticeId, CaseState.saved),
      });
      await tester.tap(findTextContaining('그 외 저장한 공고 1건'));
      await tester.pumpAndSettle();
      final row = find.byType(HomeThumbRow);
      expect(row, findsOneWidget);
      final meta = tester
          .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
          .map((t) => (t.data ?? t.textSpan!.toPlainText(includeSemanticsLabels: false)).replaceAll('⁠', '').replaceAll(' ', ' '))
          .firstWhere((t) => t.contains(' · '));
      String bare(String s) => s.replaceAll(RegExp(r'[\s ⁠]'), ''); // keepAll의 줄바꿈 막는 글자 빼고 비교
      final next = bare(meta.split('·').last);
      expect(next, isNotEmpty);
      final label = tester.getSemantics(row).label;
      expect(label, startsWith('공고 1, '));
      expect(bare(label), endsWith(',$next'));
      expect(label, isNot(contains('공모전')));
      semantics.dispose();
    });
  });

  // D-082: 저장·준비 중 지원 건이 없는 맞춤 모드에서만 지금 할 일 자리에 첫 할 일 카드
  group('첫 할 일 카드 (D-082)', () {
    NoticeSummary at(String id, String deadline, {String? title}) => summaryOf(id, deadline: dateOnly(deadline), title: title ?? '공고 $id');
    Finder inCover(String title) => find.descendant(of: find.byType(CoverCard), matching: findText(title));
    const emptyWeek = '맞춤 공고 중 앞으로 2주 안에 마감되는 공고가 없습니다.';

    testWidgets('맞춤 모드·저장 없음: 이번 주 추천 순서 1위가 카드(마감이 더 가까운 것이 있어도), 문구, 가로 목록에서는 빠진다', (tester) async {
      final repo = HomeRepo(recommendations: [rel(at('b', '2026-12-03')), rel(at('a', '2026-12-02')), rel(at('c', '2026-12-04'))]);
      await pump(tester, repo);
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(find.text('첫 할 일'), findsOneWidget);
      expect(find.text('지금 할 일'), findsNothing);
      expect(findText('저장하면 이 카드에 신청까지 할 일이 나옵니다'), findsOneWidget);
      expect(find.text('저장'), findsOneWidget);
      // 추천 순서 1위 b(12/11 마감 순 → 추천 순). 같은 제목은 홈에 한 번(가로 목록에서 빠짐)
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findText('공고 b')), findsOneWidget);
      expect(findText('공고 b'), findsOneWidget);
      expect(inCover('공고 b'), findsNothing);
      // 나머지는 가로 목록에 그대로(마감 순), 제목 옆 건수도 남은 건수
      expect(inCover('공고 a'), findsOneWidget);
      expect(inCover('공고 c'), findsOneWidget);
      expect(find.byType(CoverCard), findsNWidgets(2));
      expect(find.text('이번 주 맞춤 기회 2'), findsOneWidget); // 제목 옆 건수는 카드로 올라간 1건을 뺀 수
    });

    testWidgets('프로필을 바꾸면(캐시 저장소 거쳐) 첫 할 일도 새 추천 1위로 바뀐다', (tester) async {
      final repo = HomeRepo(
        recommendations: [rel(at('a', '2026-12-03')), rel(at('b', '2026-12-02'))],
        profile: const UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: ['ai']),
      );
      late CachedNoticeRepository cached;
      await pump(tester, repo, wrap: (inner) => cached = CachedNoticeRepository(inner));
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findText('공고 a')), findsOneWidget);
      repo.recommendations = [rel(at('c', '2026-12-04')), rel(at('b', '2026-12-02'))];
      repo.profile = const UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: ['ai', 'x']);
      await cached.updateProfile(repo.profile!);
      await tester.state<HomeScreenState>(find.byType(HomeScreen)).reload();
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findText('공고 c')), findsOneWidget);
    });
    testWidgets('이번 주가 없으면 다음 마감 1건이 카드, 다음 마감 구역은 없다', (tester) async {
      final repo = HomeRepo(recommendations: [rel(at('x', '2026-12-10')), rel(at('n', '2026-12-08'))]);
      await pump(tester, repo);
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findText('공고 n')), findsOneWidget);
      expect(findText('공고 n'), findsOneWidget);
      expect(find.text('다음 마감'), findsNothing);
      expect(find.byType(CoverCard), findsNothing);
      expect(findText(emptyWeek), findsNothing);
    });

    testWidgets('이번 주가 그 1건뿐이면 가로 목록 구역도 빈 문구도 없다', (tester) async {
      await pump(tester, HomeRepo(recommendations: [rel(at('a', '2026-12-02'))]));
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(findTextContaining('이번 주 맞춤 기회'), findsNothing);
      expect(find.byType(CoverStrip), findsNothing);
      expect(find.byType(CoverCard), findsNothing);
      expect(findText(emptyWeek), findsNothing);
      expect(findTextContaining('마감되는 공고가 없습니다'), findsNothing);
    });

    testWidgets('추천이 하나도 없으면 카드 없이 기존 빈 문구', (tester) async {
      await pump(tester, HomeRepo());
      expect(find.byType(FirstStepCard), findsNothing);
      expect(findText(emptyWeek), findsOneWidget);
    });

    testWidgets('저장·준비 중 지원 건이 있으면 카드가 안 뜨고 첫 건은 가로 목록에 남는다', (tester) async {
      final repo = HomeRepo(recommendations: [rel(at('a', '2026-12-02')), rel(at('b', '2026-12-03'))]);
      await pump(tester, repo, holdNow: true);
      expect(find.byType(FirstStepCard), findsNothing);
      expect(find.text('첫 할 일'), findsNothing);
      expect(find.text('지금 할 일'), findsOneWidget);
      expect(inCover('공고 a'), findsOneWidget);
      expect(inCover('공고 b'), findsOneWidget);
    });

    testWidgets('준비 중 지원 건만 있어도 카드가 안 뜬다', (tester) async {
      final repo = HomeRepo(recommendations: [rel(at('a', '2026-12-02'))], saved: [savedOf(heldNotice)]);
      await pump(tester, repo, cases: {'held': caseOf('held', CaseState.preparing)});
      expect(find.byType(FirstStepCard), findsNothing);
      expect(find.text('지금 할 일'), findsOneWidget);
      expect(inCover('공고 a'), findsOneWidget);
    });

    testWidgets('최신 모드(프로필 미룸)에서는 카드가 안 뜬다', (tester) async {
      final repo = _LatestRepo(recommendations: [rel(at('a', '2026-12-02'))]);
      await pump(tester, repo);
      expect(find.byType(FirstStepCard), findsNothing);
      expect(find.text('첫 할 일'), findsNothing);
      expect(find.text('곧 마감되는 공고 1'), findsOneWidget);
      expect(inCover('공고 a'), findsOneWidget);
    });

    testWidgets('저장 버튼을 누르면 같은 자리가 지금 할 일 카드가 되고, 그 공고는 홈에 한 번', (tester) async {
      final repo = HomeRepo(recommendations: [rel(at('a', '2026-12-02')), rel(at('b', '2026-12-03'))]);
      final store = await pump(tester, repo);
      final top = tester.getTopLeft(find.byType(FirstStepCard)).dy;
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(repo.saved.map((s) => s.notice.noticeId), ['a']);
      expect(store['a']?.state, CaseState.saved);
      expect(find.byType(FirstStepCard), findsNothing);
      expect(find.byType(NowCard), findsOneWidget);
      expect(find.text('지금 할 일'), findsOneWidget);
      expect(find.text('첫 할 일'), findsNothing);
      expect(tester.getTopLeft(find.byType(NowCard)).dy, top); // 같은 자리
      expect(findText('공고 a'), findsOneWidget);
      expect(find.descendant(of: find.byType(NowCard), matching: findText('공고 a')), findsOneWidget);
      expect(inCover('공고 b'), findsOneWidget);
    });
  });

  // D-082: 아래 구역 줄의 구체 이유(B안): 두 줄 이상이 같은 이유면 구역 제목 아래 한 번, 다른 이유만 줄 셋째 줄
  group('그 밖의 맞춤 공고 이유 한 줄 (D-082)', () {
    const profile = UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: ['ai'], targetRoleIds: ['r1']);
    const aiReason = '관심 분야 AI·데이터';
    const roleReason = '희망 직무 전자·전기 엔지니어';
    // 마감이 2주보다 멀어 이번 주·다음 마감에 걸리지 않고 아래 구역에만 나온다
    NoticeSummary far(String id) => summaryOf(id, deadline: dateOnly('2026-12-30'), title: '먼 공고 $id');

    /// 줄마다 상세에서 나올 이유: ai = 관심 분야 일치, role = 희망 직무 일치, none = 겹침 없음
    HomeRepo repoOf(Map<String, String> kinds, {bool latest = false}) {
      final summaries = {for (final id in kinds.keys) id: far(id)};
      Future<Notice?> detail(String id) async {
        final s = summaries[id];
        if (s == null) return null;
        return switch (kinds[id]) {
          'ai' => detailOf(s, interests: ['ai']),
          'role' => Notice(
            summary: s,
            sourceId: null,
            description: null,
            applicationStart: null,
            activityPeriod: null,
            eligibility: detailOf(s).eligibility,
            lastVerifiedAt: null,
            relatedRoles: const ['r1'],
          ),
          _ => detailOf(s),
        };
      }

      final recs = [for (final s in summaries.values) rel(s, reasons: const ['interest_match', 'role_match'])];
      return latest
          ? _LatestRepo(recommendations: recs)
          : HomeRepo(recommendations: recs, detail: detail, profile: profile);
    }

    String? reasonOfRow(WidgetTester tester, String id) =>
        tester.widgetList<HomeThumbRow>(find.byType(HomeThumbRow)).firstWhere((r) => r.row.notice.noticeId == id).reason;

    testWidgets('줄 전부가 같은 이유면 제목 아래 "<이유> 관련" 한 줄, 줄마다 이유는 없다', (tester) async {
      await pump(tester, repoOf({'a': 'ai', 'b': 'ai', 'c': 'ai'}));
      expect(findText('그 밖의 맞춤 공고'), findsOneWidget);
      expect(findText('$aiReason 관련'), findsOneWidget);
      expect(findTextContaining('건'), findsNothing); // 전부이면 건수를 붙이지 않는다
      expect(find.byType(HomeThumbRow), findsNWidgets(3));
      for (final id in ['a', 'b', 'c']) {
        expect(reasonOfRow(tester, id), isNull);
      }
      expect(findText(aiReason), findsNothing); // 줄에서 되풀이하지 않는다
      // 제목 바로 아래
      expect(tester.getTopLeft(findText('$aiReason 관련')).dy, greaterThan(tester.getTopLeft(findText('그 밖의 맞춤 공고')).dy));
    });

    // 홈 아래 구역은 새 공고 3 + 그 밖 3줄까지라 한 번에 보이는 줄은 최대 6, 여기서는 3줄씩 본다
    testWidgets('일부만 같으면 "<이유> 관련 N건", 같은 줄은 이유 없음, 다른 이유 줄만 셋째 줄', (tester) async {
      await pump(tester, repoOf({'a': 'ai', 'b': 'ai', 'c': 'role'}));
      expect(findText('$aiReason 관련 2건'), findsOneWidget);
      expect(reasonOfRow(tester, 'a'), isNull);
      expect(reasonOfRow(tester, 'b'), isNull);
      expect(reasonOfRow(tester, 'c'), roleReason);
      expect(findText(roleReason), findsOneWidget);
    });

    testWidgets('겹친 이유가 없는 줄은 이유를 비운다(만들지 않음)', (tester) async {
      await pump(tester, repoOf({'a': 'ai', 'b': 'ai', 'c': 'none'}));
      expect(findText('$aiReason 관련 2건'), findsOneWidget);
      expect(reasonOfRow(tester, 'c'), isNull);
      expect(findTextContaining('희망 직무'), findsNothing);
    });

    testWidgets('같은 이유가 1줄뿐이면 구역 줄 없이 그 줄에만 이유', (tester) async {
      await pump(tester, repoOf({'a': 'ai', 'b': 'role', 'c': 'none'}));
      expect(findTextContaining(' 관련'), findsNothing);
      expect(reasonOfRow(tester, 'a'), aiReason);
      expect(reasonOfRow(tester, 'b'), roleReason);
      expect(reasonOfRow(tester, 'c'), isNull);
    });

    testWidgets('이유가 하나도 없으면 구역 줄도 셋째 줄도 없다', (tester) async {
      await pump(tester, repoOf({'a': 'none', 'b': 'none'}));
      expect(find.byType(HomeThumbRow), findsNWidgets(2));
      expect(findTextContaining(' 관련'), findsNothing);
      expect(findTextContaining('관심 분야'), findsNothing);
      expect(findTextContaining('희망 직무'), findsNothing);
      expect(reasonOfRow(tester, 'a'), isNull);
      expect(reasonOfRow(tester, 'b'), isNull);
    });

    testWidgets('최신 모드는 이유를 만들지 않는다(구역 줄·셋째 줄 없음)', (tester) async {
      await pump(tester, repoOf({'a': 'ai', 'b': 'ai'}, latest: true));
      expect(findTextContaining(' 관련'), findsNothing);
      for (final r in tester.widgetList<HomeThumbRow>(find.byType(HomeThumbRow))) {
        expect(r.reason, isNull);
      }
    });
  });

  // Codex 검토 지적 5건의 회귀 시험(D-082)
  group('첫 할 일·이유 회귀 (D-082)', () {
    const profile = UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: ['ai'], targetRoleIds: ['r1']);
    const aiReason = '관심 분야 AI·데이터';
    const roleReason = '희망 직무 전자·전기 엔지니어';

    NoticeSummary sum(String id, String deadline, {String? published, int version = 1}) => NoticeSummary(
      noticeId: id,
      noticeVersion: version,
      title: '공고 $id',
      category: 'contest',
      sourceUrl: 'https://example.com/$id',
      published: published == null ? null : dateOnly(published),
      applicationDeadline: dateOnly(deadline),
      deadlineNote: null,
      lifecycleStatus: 'open',
    );

    Notice roleDetail(NoticeSummary s) => Notice(
      summary: s,
      sourceId: null,
      description: null,
      applicationStart: null,
      activityPeriod: null,
      eligibility: detailOf(s).eligibility,
      lastVerifiedAt: null,
      relatedRoles: const ['r1'],
    );

    String meta(WidgetTester tester, HomeThumbRow row) => tester
        .widgetList<Text>(find.descendant(of: find.byWidget(row), matching: find.byType(Text)))
        .map((t) => (t.data ?? t.textSpan!.toPlainText(includeSemanticsLabels: false)).replaceAll('⁠', '').replaceAll(' ', ' '))
        .last;

    // 1. 첫 할 일을 빼고 가로 목록에서 11번째가 끌어올려지거나 새 공고 구역에 같이 나오면 같은 공고가 홈에 두 번 나온다
    testWidgets('이번 주 후보가 11건 이상이고 11번째가 새 공고여도: 가로 목록 2~10번째(9장), 11번째는 그 밖의 맞춤 공고에 한 번만', (tester) async {
      final items = [
        for (var i = 0; i < 11; i++)
          sum('n$i', '2026-12-0${1 + i ~/ 2}', published: i == 10 ? '2026-11-29' : null), // 마감 12/1~12/6, 같은 날은 추천 순서
      ];
      await pump(tester, HomeRepo(recommendations: [for (final n in items) rel(n)]));
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findText('공고 n0')), findsOneWidget);
      final strip = tester.widget<CoverStrip>(find.byType(CoverStrip));
      expect([for (final r in strip.rows) r.id], [for (var i = 1; i <= 9; i++) 'n$i']);
      expect(strip.onMore, isNotNull); // 더 보기(공고 탭)
      final thumbs = tester.widgetList<HomeThumbRow>(find.byType(HomeThumbRow)).toList();
      expect([for (final r in thumbs) r.row.notice.noticeId], ['n10']);
      expect(thumbs.single.fresh, isTrue);
      // 홈 전체에서 같은 제목은 한 번(가로 목록은 화면 밖 카드를 그리지 않으므로 제목 있는 위젯으로 센다)
      expect(findText('공고 n0'), findsOneWidget);
      expect(findText('공고 n10'), findsOneWidget);
      final ids = [
        for (final r in strip.rows) r.id,
        for (final r in thumbs) r.row.notice.noticeId,
        'n0',
      ];
      expect(ids.toSet().length, ids.length);
    });

    // 2. 새 공고가 3건을 넘으면 넷째가 later로 들어가 '그 밖' 줄 뒤쪽에 섞인다
    testWidgets('새 공고가 4건이면 합친 구역에서 새 공고가 모두 먼저, 모두 꼬리 "새 공고"', (tester) async {
      final recs = [
        rel(sum('l1', '2026-12-30')), // 새 공고가 아닌 관련 공고가 추천 순서로 앞선다
        for (final id in ['f1', 'f2', 'f3', 'f4']) rel(sum(id, '2026-12-30', published: '2026-11-29')),
      ];
      await pump(tester, HomeRepo(recommendations: recs));
      final rows = tester.widgetList<HomeThumbRow>(find.byType(HomeThumbRow)).toList();
      expect([for (final r in rows) r.row.notice.noticeId], ['f1', 'f2', 'f3', 'f4', 'l1']);
      expect([for (final r in rows) r.row.fresh], [true, true, true, true, false]);
      expect([for (final r in rows) r.fresh], [true, true, true, true, false]);
      for (final r in rows.take(4)) {
        expect(meta(tester, r), '12월 30일 · 새 공고');
      }
      expect(meta(tester, rows.last), '12월 30일 · 공모전');
    });

    // 3. 저장 목록을 못 받았으면 저장 건이 없다고 단정하지 않는다
    testWidgets('저장 목록을 못 받으면 첫 할 일 카드를 띄우지 않고 추천은 보인다', (tester) async {
      final repo = _SavedFailsRepo(
        recommendations: [rel(sum('a', '2026-12-02')), rel(sum('b', '2026-12-03'))],
        saved: [savedOf(heldNotice)], // 실제로는 저장 건이 있다
      );
      await pump(tester, repo);
      expect(find.byType(FirstStepCard), findsNothing);
      expect(find.text('첫 할 일'), findsNothing);
      expect(find.text('저장'), findsNothing);
      expect(find.text('지금 할 일'), findsNothing); // 저장 목록을 못 읽었으니 지금 할 일도 없다
      expect(find.descendant(of: find.byType(CoverCard), matching: findText('공고 a')), findsOneWidget);
      expect(find.descendant(of: find.byType(CoverCard), matching: findText('공고 b')), findsOneWidget);
    });

    // 4. 프로필(관심 분야·희망 직무)이 바뀐 뒤에는 이전 프로필로 만든 이유를 버린다
    testWidgets('프로필을 바꾼 뒤 reload하면 이전 이유가 사라지고 새 프로필 기준 이유만 보인다', (tester) async {
      final n = sum('a', '2026-12-02');
      final repo = HomeRepo(
        recommendations: [rel(n, reasons: const ['interest_match', 'role_match'])],
        detail: (_) async => Notice(
          summary: n,
          sourceId: null,
          description: null,
          applicationStart: null,
          activityPeriod: null,
          eligibility: detailOf(n).eligibility,
          lastVerifiedAt: null,
          interestTags: const ['ai'],
          relatedRoles: const ['r1'],
        ),
        profile: profile,
      );
      await pump(tester, repo, holdNow: true); // 이유를 가로 목록 커버 카드에서 본다
      expect(findText(aiReason), findsOneWidget);

      repo.profile = const UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: [], targetRoleIds: ['r1']);
      final home = tester.state<HomeScreenState>(find.byType(HomeScreen));
      home.reload();
      await tester.pumpAndSettle();
      expect(findText(aiReason), findsNothing);
      expect(findText(roleReason), findsOneWidget);

      // 겹친 것이 없는 프로필이면 이유 없음(처음 문구)
      repo.profile = const UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: ['other'], targetRoleIds: ['other']);
      home.reload();
      await tester.pumpAndSettle();
      expect(findText(aiReason), findsNothing);
      expect(findText(roleReason), findsNothing);
    });

    // 5. 같은 id로 noticeVersion만 바뀌면 이유 조회 기록(id:버전)이 달라 다시 조회한다
    testWidgets('첫 할 일 공고가 같은 id로 버전만 바뀌면 상세를 다시 받아 새 이유가 보인다', (tester) async {
      var current = sum('a', '2026-12-02');
      var calls = 0;
      final repo = HomeRepo(
        recommendations: [rel(current, reasons: const ['interest_match', 'role_match'])],
        detail: (id) async {
          calls++;
          return current.noticeVersion == 1 ? detailOf(current, interests: ['ai']) : roleDetail(current);
        },
        profile: profile,
      );
      await pump(tester, repo);
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(findTextContaining(aiReason), findsOneWidget);
      final before = calls;
      expect(before, greaterThan(0));

      current = sum('a', '2026-12-02', version: 2);
      repo.recommendations = [rel(current, reasons: const ['interest_match', 'role_match'])];
      tester.state<HomeScreenState>(find.byType(HomeScreen)).reload();
      await tester.pumpAndSettle();
      expect(calls, greaterThan(before));
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(findTextContaining(roleReason), findsOneWidget);
      expect(findTextContaining(aiReason), findsNothing);
    });

    // ── 2차: 프로필이 바뀐 뒤 이유 경로(D-082) ──
    Notice full(NoticeSummary s, {List<String> interests = const [], List<String> roles = const [], String? poster}) => Notice(
      summary: s,
      sourceId: null,
      description: null,
      applicationStart: null,
      activityPeriod: null,
      eligibility: detailOf(s).eligibility,
      lastVerifiedAt: null,
      interestTags: interests,
      relatedRoles: roles,
      posterUrl: poster,
    );
    const poster = 'https://example.invalid/p.png';
    const both = ['interest_match', 'role_match'];
    const aiAndRole = UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: ['ai'], targetRoleIds: ['r1']);
    const roleOnly = UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: [], targetRoleIds: ['r1']);
    const noOverlap = UserProfile(universityId: 'mjc', majorId: 'ee', interestIds: ['other'], targetRoleIds: ['other']);

    // 카드는 같은 공고·버전이면 스스로 다시 묻지 않으므로 reload가 이미 물었던 공고를 새 프로필로 다시 물어야 한다.
    // 고치기 전: reload가 _reasons만 비우고 다시 묻지 않아 첫 할 일 카드·줄의 이유가 빈 채 남는다(포스터를 받은 줄도 같다).
    testWidgets('같은 공고·버전인 채 프로필만 바뀌면 첫 할 일 카드와 아래 줄의 이유가 새 프로필 기준으로 바뀌고 포스터는 남는다', (tester) async {
      final a = sum('a', '2026-12-02');
      final f = sum('f', '2026-12-30');
      final repo = HomeRepo(
        recommendations: [rel(a, reasons: both), rel(f, reasons: both)],
        detail: (id) async => full(id == 'a' ? a : f, interests: ['ai'], roles: ['r1'], poster: poster),
        profile: aiAndRole,
      );
      await pump(tester, repo);
      expect(find.byType(FirstStepCard), findsOneWidget);
      HomeThumbRow thumb() => tester.widget<HomeThumbRow>(find.byType(HomeThumbRow));
      expect(findTextContaining(aiReason), findsWidgets);
      expect(thumb().reason, aiReason);
      expect(find.descendant(of: find.byType(HomeThumbRow), matching: find.byType(PosterFill)), findsOneWidget);

      repo.profile = roleOnly;
      tester.state<HomeScreenState>(find.byType(HomeScreen)).reload();
      await tester.pumpAndSettle();
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findTextContaining(roleReason)), findsOneWidget);
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findTextContaining(aiReason)), findsNothing);
      expect(thumb().reason, roleReason);
      expect(findTextContaining(aiReason), findsNothing);
      expect(find.descendant(of: find.byType(HomeThumbRow), matching: find.byType(PosterFill)), findsOneWidget); // 포스터는 그대로
    });

    // 고치기 전: 이전 프로필로 시작한 조회가 나중에 끝나면 _reasons에 A 이유를 다시 써 B 기준 이유를 덮는다(세대 번호 없음).
    testWidgets('경쟁: 프로필 A 조회가 늦게 끝나도 B 기준 이유가 남고 A 이유는 다시 나타나지 않는다', (tester) async {
      final a = sum('a', '2026-12-02');
      final held = <Completer<Notice?>>[];
      final repo = HomeRepo(
        recommendations: [rel(a, reasons: both)],
        detail: (_) {
          final c = Completer<Notice?>();
          held.add(c);
          return c.future;
        },
        profile: aiAndRole,
      );
      await pump(tester, repo, settle: false);
      final started = held.length; // A로 시작한 조회들, 붙잡아 둔다
      expect(started, greaterThan(0));

      repo.profile = roleOnly;
      tester.state<HomeScreenState>(find.byType(HomeScreen)).reload();
      await tester.pump();
      await tester.pump();
      expect(held.length, greaterThan(started)); // reload가 B로 다시 조회
      for (final c in held.skip(started)) {
        c.complete(full(a, interests: ['ai'], roles: ['r1']));
      }
      await tester.pumpAndSettle();
      expect(findTextContaining(roleReason), findsOneWidget);

      for (final c in held.take(started)) {
        c.complete(full(a, interests: ['ai'], roles: ['r1'])); // 늦게 끝난 A 조회(A 프로필로는 관심 분야가 겹친다)
      }
      await tester.pumpAndSettle();
      expect(findTextContaining(roleReason), findsOneWidget);
      expect(findTextContaining(aiReason), findsNothing);
    });

    // 고치기 전: A 조회가 늦게 끝나면 B에서 겹침이 없어 비워 둔 자리에 A 이유가 새로 생긴다.
    testWidgets('경쟁: B에서 겹침이 없어 이유가 없으면 늦게 끝난 A 조회로도 이유가 생기지 않는다', (tester) async {
      final a = sum('a', '2026-12-02');
      final held = <Completer<Notice?>>[];
      final repo = HomeRepo(
        recommendations: [rel(a, reasons: both)],
        detail: (_) {
          final c = Completer<Notice?>();
          held.add(c);
          return c.future;
        },
        profile: aiAndRole,
      );
      await pump(tester, repo, settle: false);
      final started = held.length;
      expect(started, greaterThan(0));
      repo.profile = noOverlap;
      tester.state<HomeScreenState>(find.byType(HomeScreen)).reload();
      await tester.pump();
      await tester.pump();
      expect(held.length, greaterThan(started));
      for (final c in held.skip(started)) {
        c.complete(full(a, interests: ['ai'], roles: ['r1']));
      }
      await tester.pumpAndSettle();
      expect(findTextContaining(aiReason), findsNothing);
      expect(findTextContaining(roleReason), findsNothing);

      for (final c in held.take(started)) {
        c.complete(full(a, interests: ['ai'], roles: ['r1']));
      }
      await tester.pumpAndSettle();
      expect(findTextContaining(aiReason), findsNothing);
      expect(findTextContaining(roleReason), findsNothing);
      expect(tester.takeException(), isNull);
    });

    // 고치기 전: refresh는 _reasonAsked만 비우고 아무도 다시 묻지 않거나, 다시 물어도 겹침 없음이면 예전 이유를 지우지 못한다.
    testWidgets('같은 프로필에서 당겨서 새로 고침 뒤 상세가 겹침 없는 내용으로 바뀌면 예전 이유가 지워진다', (tester) async {
      final a = sum('a', '2026-12-02');
      var overlapping = true;
      final repo = HomeRepo(
        recommendations: [rel(a, reasons: both)],
        detail: (_) async => overlapping ? full(a, interests: ['ai']) : full(a),
        profile: aiAndRole,
      );
      await pump(tester, repo);
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findTextContaining(aiReason)), findsOneWidget);

      overlapping = false;
      await tester.state<HomeScreenState>(find.byType(HomeScreen)).refresh();
      await tester.pumpAndSettle();
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(findTextContaining(aiReason), findsNothing);
    });

    // ── 3차: 새로 고침 경로의 경쟁(D-082) ──
    HomeScreenState homeState(WidgetTester tester) => tester.state<HomeScreenState>(find.byType(HomeScreen));
    Future<void> settleList(WidgetTester tester) async {
      await tester.pump();
      await tester.pump();
    }

    // c2. 새로 고침 전에 시작해 늦게 끝나는 옛 상세
    // 고치기 전: 새로 고침이 세대 번호를 올리지 않아(프로필 변경 때만) 늦게 끝난 옛 상세의 AI 이유가 새 결과 뒤에 다시 써진다.
    testWidgets('새로 고침 전에 시작한 옛 상세가 늦게 끝나도 새 상세 기준(이유 없음)이 유지된다', (tester) async {
      final a = sum('a', '2026-12-02');
      final gate = _DetailGate((_) => full(a, interests: ['ai']))..hold = true;
      final repo = HomeRepo(recommendations: [rel(a, reasons: both)], detail: gate.call, profile: aiAndRole);
      await pump(tester, repo, settle: false);
      final old = gate.held.length;
      expect(old, greaterThan(0)); // 새로 고침 전에 시작한 조회를 붙잡아 둔다

      final done = homeState(tester).refresh();
      await tester.pumpAndSettle();
      await done;
      expect(gate.held.length, greaterThan(old)); // 새로 고침이 다시 물었다
      for (final c in gate.held.skip(old)) {
        c.complete(full(a)); // 새 상세: 겹침 없음
      }
      await tester.pumpAndSettle();
      expect(findTextContaining(aiReason), findsNothing);

      for (final c in gate.held.take(old)) {
        c.complete(full(a, interests: ['ai'])); // 늦게 끝난 옛 상세(옛 이유)
      }
      await tester.pumpAndSettle();
      expect(findTextContaining(aiReason), findsNothing);
      expect(findTextContaining(roleReason), findsNothing);
    });

    // d. 새로 고침이 목록 조회 실패 → 곧바로 다시 새로 고침 성공
    // 고치기 전: 두 번째 refresh가 _reaskAfterLoad를 현재 _reasonAsked(첫 refresh가 비움)로 덮어써 다시 묻지 않고 예전 이유가 남는다.
    testWidgets('목록 조회가 실패한 새로 고침 뒤 다시 새로 고침이 성공하면 겹침 없는 새 상세로 예전 이유가 사라진다', (tester) async {
      final a = sum('a', '2026-12-02');
      var overlapping = true;
      final repo = _GatedRepo(
        recommendations: [rel(a, reasons: both)],
        detail: (_) async => overlapping ? full(a, interests: ['ai']) : full(a),
        profile: aiAndRole,
      );
      await pump(tester, repo);
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findTextContaining(aiReason)), findsOneWidget);

      repo.failList = true;
      await homeState(tester).refresh();
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(FirstStepCard), matching: findTextContaining(aiReason)), findsOneWidget); // 보이던 내용 유지
      expect(find.byType(SnackBar), findsOneWidget);

      repo.failList = false;
      overlapping = false;
      await homeState(tester).refresh();
      await tester.pumpAndSettle();
      expect(find.byType(FirstStepCard), findsOneWidget);
      expect(findTextContaining(aiReason), findsNothing);
    });

    // e. 새로 고침 중(목록 조회가 끝나기 전) 카드가 다시 상세를 요청하면, 목록이 끝난 뒤 새 목록 기준으로 다시 묻고 옛 응답은 버린다
    // 고치기 전: reload가 새로 고침이면 '받는 동안 물은 것'을 다시 묻지 않아(또는 옛 응답을 gen으로 버리지 않아) 새 목록 기준 이유가 안 나타난다.
    testWidgets('새로 고침 중 다시 요청된 상세: 목록이 끝나면 다시 물어 새 이유가 보이고, 옛 응답은 결과를 바꾸지 않는다', (tester) async {
      final a = sum('a', '2026-12-02');
      final b = sum('b', '2026-12-03');
      final gate = _DetailGate((id) => full(id == 'a' ? a : b, interests: ['ai']));
      final repo = _GatedRepo(
        recommendations: [rel(a, reasons: both), rel(b, reasons: both)],
        detail: gate.call,
        profile: aiAndRole,
      );
      final store = await pump(tester, repo, holdNow: true); // 커버 카드(포스터 없음)가 이유를 보인다
      expect(findText(aiReason), findsNWidgets(2));
      final seen = gate.calls;

      gate.hold = true;
      repo.listGate = Completer<void>();
      final done = homeState(tester).refresh(); // 목록 조회를 붙잡아 둔다
      await settleList(tester);
      await store.recordSaved('zzz'); // 지원 건 기록이 바뀌어 홈이 다시 그려지고, 포스터 없는 커버 카드가 상세를 다시 요청한다
      await tester.pump();
      await tester.pump();
      expect(gate.calls, greaterThan(seen)); // 새로 고침 중 요청이 실제로 일어났다
      final old = gate.held.length;
      expect(old, greaterThan(0));

      repo.listGate!.complete(); // 목록이 먼저 끝난다
      await done;
      await tester.pump();
      expect(gate.held.length, greaterThan(old)); // 받는 동안 물은 것도 새 목록으로 다시 물었다
      for (final c in gate.held.skip(old)) {
        c.complete(full(a, roles: ['r1'])); // 새 상세: 직무만 겹침
      }
      await tester.pumpAndSettle();
      expect(findText(roleReason), findsWidgets);
      expect(findText(aiReason), findsNothing);

      for (final c in gate.held.take(old)) {
        c.complete(full(a, interests: ['ai'])); // 옛 응답
      }
      await tester.pumpAndSettle();
      expect(findText(roleReason), findsWidgets);
      expect(findText(aiReason), findsNothing);
    });

    String? posterUrl(WidgetTester tester) {
      final images = find.byType(Image);
      if (images.evaluate().isEmpty) return null;
      final provider = tester.widget<Image>(images.first).image;
      final inner = provider is ResizeImage ? provider.imageProvider : provider;
      return (inner as NetworkImage).url;
    }

    // f1. 같은 공고·버전에서 새로 고침 뒤 포스터가 바뀜
    // 고치기 전: 새로 고침이 다시 묻지 않았거나 poster만 덮어쓰기라 새 포스터가 안 보였을 수 있다(다시 묻기 경로 자체가 없었음).
    testWidgets('새로 고침 뒤 새 상세의 포스터가 바뀌면 새 포스터가 보인다', (tester) async {
      final a = sum('a', '2026-12-02');
      var url = 'https://example.invalid/p1.png';
      final repo = HomeRepo(
        recommendations: [rel(a, reasons: both)],
        detail: (_) async => full(a, poster: url),
        profile: noOverlap,
      );
      await pump(tester, repo, holdNow: true);
      expect(posterUrl(tester), 'https://example.invalid/p1.png');

      url = 'https://example.invalid/p2.png';
      await homeState(tester).refresh();
      await tester.pumpAndSettle();
      expect(posterUrl(tester), 'https://example.invalid/p2.png');
    });

    // f2. 새 상세에 포스터가 없어짐 + 늦게 끝난 옛 상세(옛 포스터)
    // 고치기 전: 포스터가 null이면 예전 값을 유지하고(poster != null일 때만 씀), 옛 응답의 포스터는 세대로 버리지 않아 되살아난다.
    testWidgets('새 상세에 포스터가 없으면 포스터 없는 커버가 되고, 늦게 끝난 옛 상세의 포스터가 덮지 않는다', (tester) async {
      final a = sum('a', '2026-12-02');
      final gate = _DetailGate((_) => full(a, poster: 'https://example.invalid/p1.png'));
      final repo = _GatedRepo(recommendations: [rel(a, reasons: both)], detail: gate.call, profile: noOverlap);
      final store = await pump(tester, repo, holdNow: true);
      expect(posterUrl(tester), 'https://example.invalid/p1.png');

      gate.hold = true;
      repo.listGate = Completer<void>();
      final done = homeState(tester).refresh();
      await settleList(tester);
      await store.recordSaved('zzz'); // 이유가 없는 커버 카드는 다시 그려질 때 상세를 다시 요청한다
      await tester.pump();
      await tester.pump();
      final old = gate.held.length;
      expect(old, greaterThan(0));

      repo.listGate!.complete();
      await done;
      await tester.pump();
      expect(gate.held.length, greaterThan(old));
      for (final c in gate.held.skip(old)) {
        c.complete(full(a)); // 새 상세: 포스터 없음
      }
      await tester.pumpAndSettle();
      expect(posterUrl(tester), isNull);
      expect(find.byType(PosterFill), findsNothing);

      for (final c in gate.held.take(old)) {
        c.complete(full(a, poster: 'https://example.invalid/old.png')); // 늦게 끝난 옛 상세
      }
      await tester.pumpAndSettle();
      expect(posterUrl(tester), isNull);
      expect(find.byType(PosterFill), findsNothing);
    });

    // ── 4차: 순번·캐시(D-082) ──
    // g. 실제 CachedNoticeRepository로 감싼 저장소
    // 고치기 전: 새로 고침 뒤 다시 물어도 캐시가 진행 중이던 옛 조회를 그대로 돌려줘(안쪽 getNotice 호출 없음) 옛 포스터가 최종이 된다.
    testWidgets('캐시 저장소: 새로 고침 중 시작된 옛 상세를 버리고 안쪽 상세를 다시 받아 새 포스터(없음)가 최종이다', (tester) async {
      final a = sum('a', '2026-12-02');
      final gate = _DetailGate((_) => full(a, poster: 'https://example.invalid/p1.png'));
      final repo = _GatedRepo(recommendations: [rel(a, reasons: both)], detail: gate.call, profile: noOverlap);
      final store = await pump(tester, repo, holdNow: true, wrap: CachedNoticeRepository.new);
      expect(posterUrl(tester), 'https://example.invalid/p1.png');

      gate.hold = true;
      repo.listGate = Completer<void>();
      final done = homeState(tester).refresh();
      await settleList(tester);
      await store.recordSaved('zzz'); // 홈이 다시 그려지고 이유 없는 커버 카드가 상세를 다시 요청한다
      await tester.pump();
      await tester.pump();
      final oldIdx = [for (final (k, _) in gate.held.indexed) k];
      expect(oldIdx, isNotEmpty);
      final callsBefore = gate.perId['a'] ?? 0;

      repo.listGate!.complete();
      await done;
      await tester.pump();
      expect(gate.perId['a'], greaterThan(callsBefore)); // 캐시 재사용이 아니라 안쪽 getNotice가 한 번 더 불렸다
      final old = oldIdx.length;
      for (final c in gate.held.skip(old)) {
        c.complete(full(a)); // 새 응답: 포스터 없음
      }
      await tester.pumpAndSettle();
      expect(posterUrl(tester), isNull);
      for (final c in gate.held.take(old)) {
        c.complete(full(a, poster: 'https://example.invalid/old.png')); // 옛 응답
      }
      await tester.pumpAndSettle();
      expect(posterUrl(tester), isNull);
      expect(find.byType(PosterFill), findsNothing);
    });

    // e2. 새로 고침 도중 처음 요청된 공고(화면 밖이던 커버 카드)도 목록이 끝난 뒤 공고별로 다시 조회된다
    // 고치기 전: 새로 고침 도중 처음 물은 공고는 옛 세대 응답이라 버려지고 다시 묻지 않아 조회가 1번에서 멈추고 이유가 빈다.
    testWidgets('새로 고침 도중 처음 요청된 공고는 목록이 끝난 뒤 getNotice가 다시 불린다(공고별 호출 수)', (tester) async {
      final items = [for (var i = 0; i < 10; i++) sum('z$i', '2026-12-0${1 + i ~/ 2}')];
      final gate = _DetailGate((id) => full(items.firstWhere((n) => n.noticeId == id), interests: ['ai']));
      final repo = _GatedRepo(recommendations: [for (final n in items) rel(n, reasons: both)], detail: gate.call, profile: aiAndRole);
      await pump(tester, repo, holdNow: true);
      expect(gate.perId['z9'] ?? 0, 0); // 마지막 카드는 아직 화면 밖이라 한 번도 묻지 않았다

      gate.hold = true;
      repo.listGate = Completer<void>();
      final done = homeState(tester).refresh();
      await settleList(tester);
      await tester.fling(find.byType(CoverStrip), const Offset(-3000, 0), 3000); // 새로 고침 도중 끝까지 넘긴다
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(gate.perId['z9'], 1); // 도중에 처음 물었다(옛 세대)

      repo.listGate!.complete();
      await done;
      await tester.pump();
      expect(gate.perId['z9'], 2); // 목록이 끝나자 같은 공고를 다시 물었다
      for (final c in gate.held) {
        c.complete(null); // 붙잡은 조회를 모두 끝낸다(5초 제한 타이머가 남지 않게)
      }
      await tester.pumpAndSettle();
    });

    // h. 일반 reload가 느린 사이 새로 고침이 시작되고, 일반 reload의 옛 목록이 먼저 끝난다
    // 고치기 전: 순번이 없어 먼저 끝난 옛 reload가 _data를 덮고 setState한다(이 순서에서는 화면이 같아 보일 수 있다).
    RecommendationEntry relStatus(NoticeSummary n, String status, List<String> codes) =>
        RecommendationEntry(
          recommendation: Recommendation(noticeId: n.noticeId, score: 1, eligibilityStatus: status, reasonCodes: codes),
          notice: n,
        );

    testWidgets('일반 reload의 옛 목록이 먼저 끝나도 화면은 바뀌지 않고, 새로 고침 목록이 끝나면 새 근거로 이유가 다시 계산된다', (tester) async {
      final a = sum('a', '2026-12-02');
      final repo = _GatedRepo(
        recommendations: [relStatus(a, 'needs_check', const ['interest_match'])],
        detail: (_) async => full(a, interests: ['ai'], roles: ['r1']),
        profile: aiAndRole,
      );
      await pump(tester, repo);
      expect(findTextContaining('확인 필요'), findsOneWidget);
      expect(findTextContaining(aiReason), findsOneWidget);

      final g1 = Completer<void>();
      final g2 = Completer<void>();
      repo.gates.addAll([g1, g2]);
      final first = homeState(tester).reload(); // 일반 reload: 옛 목록(확인 필요·관심)
      repo.recommendations = [relStatus(a, 'met', const ['role_match'])]; // 새로 고침 목록: 충족·직무
      final second = homeState(tester).refresh();

      g1.complete(); // 옛 목록이 먼저 끝난다
      await first;
      await tester.pumpAndSettle();
      expect(findTextContaining('확인 필요'), findsOneWidget); // 아직 바뀌지 않음
      expect(findTextContaining(aiReason), findsOneWidget);

      g2.complete();
      await second;
      await tester.pumpAndSettle();
      expect(findTextContaining('조건 충족'), findsOneWidget);
      expect(findTextContaining(roleReason), findsOneWidget); // 새 근거로 다시 계산
      expect(findTextContaining(aiReason), findsNothing);
    });

    // h2. 반대 순서: 새로 고침 목록이 먼저 끝나고 일반 reload의 옛 목록이 늦게 끝난다
    // 고치기 전: 순번이 없어 늦게 끝난 옛 목록이 _data를 덮어 '확인 필요'(옛 근거)로 되돌아간다.
    testWidgets('새로 고침 목록이 먼저 끝난 뒤 늦게 끝난 일반 reload의 옛 목록은 반영되지 않는다', (tester) async {
      final a = sum('a', '2026-12-02');
      final repo = _GatedRepo(
        recommendations: [relStatus(a, 'needs_check', const ['interest_match'])],
        detail: (_) async => full(a, interests: ['ai'], roles: ['r1']),
        profile: aiAndRole,
      );
      await pump(tester, repo);

      final g1 = Completer<void>();
      final g2 = Completer<void>();
      repo.gates.addAll([g1, g2]);
      final first = homeState(tester).reload();
      repo.recommendations = [relStatus(a, 'met', const ['role_match'])];
      final second = homeState(tester).refresh();

      g2.complete(); // 새로 고침 목록이 먼저
      await second;
      await tester.pumpAndSettle();
      expect(findTextContaining('조건 충족'), findsOneWidget);
      expect(findTextContaining(roleReason), findsOneWidget);

      g1.complete(); // 늦게 끝난 옛 목록
      await first;
      await tester.pumpAndSettle();
      expect(findTextContaining('조건 충족'), findsOneWidget);
      expect(findTextContaining('확인 필요'), findsNothing);
      expect(findTextContaining(roleReason), findsOneWidget);
    });

    // ── 5차: 판 변경·프로필 없음 표시(D-082) ──
    // i. 새 목록에서 같은 공고가 2판이 되면 캐시된(진행 중) 1판 상세를 버리고 새 판으로 다시 묻는다
    // 고치기 전: 다시 묻기를 id:판 키로 맞춰 2판 키는 대상이 아니라서, 캐시가 돌려준 1판 응답(판 불일치 → 버려짐)만 받고 이유·포스터가 빈다.
    testWidgets('캐시 저장소: 새로 고침으로 같은 공고가 2판이 되면 안쪽 상세를 다시 받아 2판의 이유·포스터가 보이고, 1판 응답은 못 덮는다', (tester) async {
      final v1 = sum('a', '2026-12-02');
      final v2 = sum('a', '2026-12-02', version: 2);
      final gate = _DetailGate((_) => full(v1, interests: ['ai'])); // 1판: 관심 분야, 포스터 없음
      final repo = _GatedRepo(recommendations: [rel(v1, reasons: both)], detail: gate.call, profile: aiAndRole);
      final store = await pump(tester, repo, holdNow: true, wrap: CachedNoticeRepository.new);
      expect(findText(aiReason), findsOneWidget);
      expect(posterUrl(tester), isNull);

      gate.hold = true;
      repo.recommendations = [rel(v2, reasons: both)]; // 새로 고침 목록 응답은 2판
      repo.listGate = Completer<void>();
      final done = homeState(tester).refresh();
      await settleList(tester);
      await store.recordSaved('zzz'); // 포스터 없는 커버 카드가 다시 그려져 1판 상세를 요청한다(캐시에 들어감)
      await tester.pump();
      await tester.pump();
      final old = gate.held.length;
      expect(old, greaterThan(0));
      final before = gate.perId['a'] ?? 0;
      expect(before, greaterThan(0));

      repo.listGate!.complete();
      await done;
      await tester.pump();
      expect(gate.perId['a'], greaterThan(before)); // 캐시 재사용이 아니라 안쪽 getNotice가 다시 불렸다
      void finish(Iterable<int> idx, Notice? Function(String id) make) {
        for (final k in idx.toList()) {
          gate.held[k].complete(make(gate.heldIds[k]));
        }
      }

      finish(
        [for (var k = old; k < gate.held.length; k++) k],
        (id) => id == 'a' ? full(v2, roles: ['r1'], poster: 'https://example.invalid/p2.png') : null,
      );
      await tester.pumpAndSettle();
      expect(findText(roleReason), findsOneWidget);
      expect(findText(aiReason), findsNothing);
      expect(posterUrl(tester), 'https://example.invalid/p2.png');

      finish(
        [for (var k = 0; k < old; k++) k],
        (id) => id == 'a' ? full(v1, interests: ['ai'], poster: 'https://example.invalid/old.png') : null,
      );
      await tester.pumpAndSettle();
      expect(findText(roleReason), findsOneWidget);
      expect(findText(aiReason), findsNothing);
      expect(posterUrl(tester), 'https://example.invalid/p2.png');
    });

    // j. 늦게 끝난 옛 reload의 getProfile(null)이 프로필 없음 표시를 남겨 프로필 설정 화면을 띄우면 안 된다
    Future<int> setupCalls(
      WidgetTester tester,
      _ProfileGateRepo repo,
      Future<void> Function(HomeScreenState home, List<Completer<UserProfile?>> gates) script,
    ) async {
      var calls = 0;
      final gates = [Completer<UserProfile?>(), Completer<UserProfile?>()];
      repo.profileGates.addAll(gates);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: Scaffold(
            body: HomeScreen(
              repository: repo,
              openUrl: (_) async => true,
              briefingStore: MemoryBriefingStore(),
              today: today,
              onSetupProfile: () async {
                calls++;
              },
            ),
          ),
        ),
      );
      for (var k = 0; k < 5; k++) {
        await tester.pump();
      }
      expect(repo.profileGates.length, 1); // 첫 불러오기가 getProfile에서 멈춰 있다
      final home = tester.state<HomeScreenState>(find.byType(HomeScreen));
      await script(home, gates);
      return calls;
    }

    // 고치기 전: _load가 _profileMissing을 직접 써서, 두 번째 reload가 getProfile을 부른 뒤 늦게 끝난 첫 reload의 null이
    // 플래그를 true로 되돌리고, 순번이 맞는 두 번째 reload가 그 값을 보고 프로필 설정을 띄운다.
    testWidgets('첫 reload의 getProfile이 늦게 null로 끝나도 두 번째 reload가 통신 오류면 프로필 설정을 띄우지 않는다', (tester) async {
      final repo = _ProfileGateRepo();
      final calls = await setupCalls(tester, repo, (home, gates) async {
        home.reload(); // 두 번째 reload
        for (var k = 0; k < 5; k++) {
          await tester.pump();
        }
        expect(repo.profileGates, isEmpty); // 두 번째도 getProfile에서 멈춘다
        gates[0].complete(null); // 첫 reload: 프로필 없음
        await tester.pump();
        await tester.pump();
        gates[1].completeError(Exception('network')); // 두 번째 reload: 통신 오류(미상)
        await tester.pumpAndSettle();
      });
      expect(calls, 0);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('두 번째 reload가 프로필을 받았으면 첫 reload의 늦은 null로도 프로필 설정을 띄우지 않는다', (tester) async {
      final repo = _ProfileGateRepo();
      final calls = await setupCalls(tester, repo, (home, gates) async {
        home.reload();
        for (var k = 0; k < 5; k++) {
          await tester.pump();
        }
        gates[0].complete(null);
        await tester.pump();
        await tester.pump();
        gates[1].complete(aiAndRole);
        await tester.pumpAndSettle();
      });
      expect(calls, 0);
    });

    // 대조: 순번이 맞는 불러오기가 프로필 없음(null)을 받으면 한 번 띄운다
    testWidgets('대조: 가장 나중에 시작한 reload가 프로필 없음을 받으면 프로필 설정을 한 번 띄운다', (tester) async {
      final repo = _ProfileGateRepo();
      final calls = await setupCalls(tester, repo, (home, gates) async {
        gates[0].complete(null); // 두 번째 reload 없이 첫 reload가 마지막
        await tester.pumpAndSettle();
      });
      expect(calls, 1);
    });
  });
}

class _LatestRepo extends HomeRepo {
  _LatestRepo({super.recommendations});

  @override
  Future<RecommendationList> listRecommendations() async =>
      RecommendationList(mode: 'latest', items: recommendations, generatedAt: today);
}

class _SavedFailsRepo extends HomeRepo {
  _SavedFailsRepo({super.recommendations, super.saved});

  @override
  Future<List<SavedEntry>> listSaved() async => throw Exception('saved');
}

/// 상세 조회를 바로 돌려주거나(기본), [hold]면 Completer로 붙잡아 두는 시험용 조회 함수
class _DetailGate {
  _DetailGate(this.instant);

  final Notice Function(String id) instant;
  bool hold = false;
  int calls = 0;
  final held = <Completer<Notice?>>[];

  /// [held]와 같은 순서로, 붙잡은 조회의 공고 id
  final heldIds = <String>[];

  /// 공고별 조회 횟수
  final perId = <String, int>{};

  Future<Notice?> call(String id) {
    calls++;
    perId[id] = (perId[id] ?? 0) + 1;
    if (!hold) return Future.value(instant(id));
    final c = Completer<Notice?>();
    held.add(c);
    heldIds.add(id);
    return c.future;
  }
}

/// 추천 목록 조회를 실패시키거나 붙잡아 둘 수 있는 저장소
class _GatedRepo extends HomeRepo {
  _GatedRepo({super.recommendations, super.detail, super.profile});

  bool failList = false;
  Completer<void>? listGate;

  /// 부른 차례대로 하나씩 쓰는 목록 응답 문(있으면 [listGate]보다 먼저). 응답 내용은 부른 때의 [recommendations]
  final gates = <Completer<void>>[];

  @override
  Future<RecommendationList> listRecommendations() async {
    if (failList) throw Exception('list');
    final snapshot = recommendations;
    final gate = gates.isNotEmpty ? gates.removeAt(0) : listGate;
    if (gate != null) await gate.future;
    return RecommendationList(mode: 'personalized', items: snapshot, generatedAt: today);
  }
}

/// 프로필 조회를 부른 차례대로 Completer로 붙잡아 두는 저장소(없으면 기본 프로필)
class _ProfileGateRepo extends HomeRepo {
  _ProfileGateRepo();

  final profileGates = <Completer<UserProfile?>>[];

  @override
  Future<UserProfile?> getProfile() => profileGates.isNotEmpty ? profileGates.removeAt(0).future : super.getProfile();
}
