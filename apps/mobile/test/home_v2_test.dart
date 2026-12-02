// 홈 개편 (D-067, home-v2-spec): 지금 할 일 카드, 커버 카드 가로 목록, 추천 이유 상세 조회, 포스터 채움, 구역 배치
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/home_sections.dart';
import 'package:gwittim/ui/home_widgets.dart';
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

Future<ApplicationCaseStore> pump(
  WidgetTester tester,
  HomeRepo repo, {
  Map<String, ApplicationCase> cases = const {},
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(1080, 2600);
  tester.view.devicePixelRatio = 3; // 폭 360
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox()); // 같은 시험에서 다시 부르면 홈을 새로 만든다
  final store = ApplicationCaseStore(storage: MemoryCaseStorage(cases), now: () => today);
  await tester.pumpWidget(
    GwittimApp(
      repository: repo,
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
      expect(findTextContaining('그 외 챙기는 공고 1건 · 다음 마감 12월 20일'), findsOneWidget);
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

    testWidgets('그 외 챙기는 공고는 누르면 펼치고(최대 5줄, 넘치면 저장함에서 모두 보기), 접으면 돌아온다', (tester) async {
      final all = [for (var i = 0; i < 8; i++) summaryOf('s$i', deadline: dateOnly('2026-12-${10 + i}'), title: '공고 $i')];
      await pump(tester, HomeRepo(saved: [for (final n in all) savedOf(n)]), cases: {
        for (final n in all) n.noticeId: caseOf(n.noticeId, CaseState.saved),
      });
      expect(findTextContaining('그 외 챙기는 공고 7건'), findsOneWidget);
      expect(findText('공고 1'), findsNothing);
      await tester.tap(findTextContaining('그 외 챙기는 공고 7건'));
      await tester.pumpAndSettle();
      for (var i = 1; i <= 5; i++) {
        expect(findText('공고 $i'), findsOneWidget);
      }
      expect(findText('공고 6'), findsNothing);
      expect(find.text('저장함에서 모두 보기'), findsOneWidget);
      await tester.tap(findTextContaining('그 외 챙기는 공고 7건'));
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
      await pump(tester, repo);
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

    testWidgets('저장 버튼을 누르면 그 공고는 지금 할 일로 옮겨 가고 가로 목록에서 빠진다', (tester) async {
      final n = summaryOf('c', deadline: dateOnly('2026-12-02'), title: '저장할 공고');
      final repo = HomeRepo(recommendations: [rel(n), rel(summaryOf('d', deadline: dateOnly('2026-12-03'), title: '남을 공고'))]);
      await pump(tester, repo);
      expect(find.text('지금 할 일'), findsNothing);
      await tester.tap(find.byTooltip('저장').first);
      await tester.pumpAndSettle();
      expect(repo.saved.map((s) => s.notice.noticeId), ['c']);
      expect(find.text('지금 할 일'), findsOneWidget);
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
      await pump(tester, HomeRepo(recommendations: [rel(n)]));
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
      await pump(tester, repo, settle: false);
      expect(findText('이유 공고'), findsOneWidget);
      expect(find.text('관심 분야'), findsOneWidget); // 처음 문구
      await tester.pump(const Duration(seconds: 6)); // 5초 넘기면 포기
      expect(find.text('관심 분야'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('실패하면 처음 문구 그대로, 오류 표시 없음', (tester) async {
      final repo = HomeRepo(recommendations: [rel(n)], detail: (_) async => throw Exception('x'), profile: profile);
      await pump(tester, repo);
      expect(find.text('관심 분야'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('성공하면 실제로 맞은 프로필 정보 한 조각(관심 → 직무 → 전공 순)', (tester) async {
      final repo = HomeRepo(
        recommendations: [rel(n, reasons: const ['interest_match', 'role_match', 'major_match'])],
        detail: (id) async => detailOf(n, interests: ['ai']),
        profile: profile,
      );
      await pump(tester, repo);
      expect(find.text('관심 분야 AI·데이터'), findsOneWidget);
    });

    testWidgets('겹친 것이 없으면 처음 문구, 늦게 온 다른 버전 결과는 버린다', (tester) async {
      final repo = HomeRepo(
        recommendations: [rel(n)],
        detail: (id) async => detailOf(summaryOf('a', deadline: dateOnly('2026-12-02'), title: '이유 공고', version: 2), interests: ['ai']),
        profile: profile,
      );
      await pump(tester, repo);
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
      await pump(tester, HomeRepo(recommendations: [rel(s)]));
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
      );
      expect(find.byType(PosterFill), findsOneWidget);
      expect(find.byType(Image), findsOneWidget); // 포스터 이미지 하나뿐
      expect(find.byWidgetPredicate((w) => w is Image && w.image is AssetImage), findsNothing);
    });
  });

  group('교외 공고 출처 표기와 포스터 디코드 크기', () {
    final n = summaryOf('w', deadline: dateOnly('2026-12-02'), title: '교외 공고');

    testWidgets('상세를 받은 뒤 커버 왼쪽 아래 글이 "위비티 · 공모전", 받기 전·못 받으면 분류 이름만', (tester) async {
      await pump(tester, HomeRepo(recommendations: [rel(n)], detail: (_) async => detailOf(n, sourceId: 'wevity_contest')));
      expect(findText('위비티 · 공모전'), findsOneWidget);

      await pump(tester, HomeRepo(recommendations: [rel(n)], detail: (_) async => throw Exception('x')));
      expect(findText('위비티 · 공모전'), findsNothing);
      expect(findText('공모전'), findsWidgets);
    });

    testWidgets('포스터 이미지는 cacheWidth(보이는 폭 × 기기 픽셀 비율)로 디코드한다', (tester) async {
      await pump(
        tester,
        HomeRepo(recommendations: [rel(n)], detail: (_) async => detailOf(n, poster: 'https://example.invalid/p.png')),
      );
      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as ResizeImage;
      expect(provider.width, (homeCoverWidth * 3).ceil()); // 시험 화면 비율 3
    });
  });

  group('포스터 채움 (§6.1·§7)', () {
    final n = summaryOf('a', deadline: dateOnly('2026-12-02'), title: '포스터 공고');

    testWidgets('포스터가 없으면 색 면과 큰 아이콘, 있으면 포스터 층과 위아래 띠(아이콘 없음), 화면 읽기에서 이미지는 뺀다', (tester) async {
      await pump(tester, HomeRepo(recommendations: [rel(n)]));
      expect(find.byType(PosterFill), findsNothing);
      expect(find.byIcon(Icons.emoji_events_rounded), findsOneWidget);
      expect(find.byKey(const ValueKey('cover-save-backdrop')), findsNothing); // 색 면 위 저장 아이콘은 그대로

      await pump(
        tester,
        HomeRepo(recommendations: [rel(n)], detail: (_) async => detailOf(n, poster: 'https://example.invalid/p.png')),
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

    testWidgets('그 외 챙기는 공고 줄은 화면 읽기도 다음 할 일(분류 아님)', (tester) async {
      final semantics = tester.ensureSemantics();
      final all = [for (var i = 0; i < 2; i++) summaryOf('s$i', deadline: dateOnly('2026-12-${10 + i}'), title: '공고 $i')];
      await pump(tester, HomeRepo(saved: [for (final n in all) savedOf(n)]), cases: {
        for (final n in all) n.noticeId: caseOf(n.noticeId, CaseState.saved),
      });
      await tester.tap(findTextContaining('그 외 챙기는 공고 1건'));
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
}

class _LatestRepo extends HomeRepo {
  _LatestRepo({super.recommendations});

  @override
  Future<RecommendationList> listRecommendations() async =>
      RecommendationList(mode: 'latest', items: recommendations, generatedAt: today);
}
