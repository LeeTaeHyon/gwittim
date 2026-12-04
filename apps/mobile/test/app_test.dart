import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/briefing_screen.dart';
import 'package:gwittim/ui/briefing_stats.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/home_screen.dart';
import 'package:gwittim/ui/home_sections.dart';
import 'package:gwittim/ui/icons.dart';
import 'package:gwittim/ui/home_widgets.dart' show PosterFill;
import 'package:gwittim/ui/notices_screen.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

class FailingRepository implements NoticeRepository {
  @override
  Future<RecommendationList> searchNotices({String query = '', String? category}) => listRecommendations();

  int calls = 0;

  @override
  Future<RecommendationList> listRecommendations() async {
    calls++;
    throw const RepositoryException(RepositoryErrorKind.unavailable);
  }

  @override
  Future<Recommendation?> getEligibility(String noticeId) async => null;

  @override
  Future<Notice?> getNotice(String noticeId) async => null;

  @override
  Future<Map<String, String>> categoryNames() async => {};

  @override
  Future<UserProfile?> getProfile() async => null;

  @override
  Future<void> updateProfile(UserProfile profile) async {}

  @override
  Future<void> deleteAccountData() async {}

  @override
  Future<List<DictionaryItem>> dictionary(String name) async => [];

  @override
  Future<Map<String, List<String>>> majorInterests() async => {};

  @override
  Future<List<SavedEntry>> listSaved() async => [];

  @override
  Future<void> saveNotice(String noticeId) async {}

  @override
  Future<void> deleteSaved(String noticeId) async {}
  @override
  Future<AnalysisResponse> requestAnalysis({
    required String noticeId,
    required String requestId,
    AnalysisChips chips = const AnalysisChips(),
  }) => throw UnimplementedError();

  @override
  Future<ExternalSearchResult> requestExternalSearch({
    required String requestId,
    String? category,
    List<String> interests = const [],
    String? period,
    List<String> regions = const [],
    String query = '',
  }) => throw UnimplementedError();

  @override
  Future<AnalysisResponse?> getAnalysis(String noticeId) async => null;

  @override
  Future<Credits> getCredits() => throw const RepositoryException(RepositoryErrorKind.unavailable);

  @override
  Future<Credits> demoRefillCredits() => throw const RepositoryException(RepositoryErrorKind.unavailable);
}

/// 처음엔 정상, offline을 켜면 목록 요청이 연결 오류로 실패한다 (비행기 모드 새로고침).
class OfflineAfterLoad extends SampleNoticeRepository {
  bool offline = false;

  @override
  Future<RecommendationList> listRecommendations() =>
      offline ? Future.error(const RepositoryException(RepositoryErrorKind.unavailable)) : super.listRecommendations();

  @override
  Future<List<SavedEntry>> listSaved() =>
      offline ? Future.error(const RepositoryException(RepositoryErrorKind.unavailable)) : super.listSaved();
}

/// 에셋 읽기는 실제 비동기라 fake async 밖(runAsync)에서 미리 읽는다.
Future<SampleNoticeRepository> loaded(WidgetTester tester, {bool personalized = true}) async {
  final repo = SampleNoticeRepository(personalized: personalized);
  await tester.runAsync(repo.preload);
  return repo;
}

/// 화면 밖이면 먼저 보이게 한 뒤 누른다.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

const projectTitle = '[합성 샘플] 컴퓨터공학과 프로젝트 발표회 참가자 모집';
const firstComeTitle = '[합성 샘플] 해외 연수 프로그램 모집 (선착순)';

DateInfo day(String date) => DateInfo(date: date, time: null, timezone: null, precision: 'date', evidence: date);

NoticeSummary summary(String id, {String? deadline, String? note, String lifecycle = 'open', String? published}) =>
    NoticeSummary(
      noticeId: id,
      noticeVersion: 1,
      title: id,
      category: 'contest',
      sourceUrl: 'https://example.invalid/$id',
      published: published == null ? null : day(published),
      applicationDeadline: deadline == null ? null : day(deadline),
      deadlineNote: note,
      lifecycleStatus: lifecycle,
    );

RecommendationEntry entry(
  String id, {
  String? deadline,
  List<String> reasons = const [],
  String status = 'needs_check',
  String? published,
  String lifecycle = 'open',
}) => RecommendationEntry(
  recommendation: Recommendation(noticeId: id, score: null, eligibilityStatus: status, reasonCodes: reasons),
  notice: summary(id, deadline: deadline, published: published, lifecycle: lifecycle),
);

Notice notice({
  List<EligibilityCondition> conditions = const [],
  List<String> unresolved = const [],
  List<String> preferred = const [],
  bool unrestricted = false,
  bool complete = true,
}) => Notice(
  summary: summary('n'),
  description: null,
  applicationStart: null,
  activityPeriod: null,
  eligibility: Eligibility(
    conditions: conditions,
    unresolved: [for (final u in unresolved) UnresolvedItem(u), for (final u in preferred) UnresolvedItem(u, '우대 사항')],
    extractionComplete: complete,
    explicitlyUnrestricted: unrestricted,
    unrestrictedEvidence: unrestricted ? '누구나' : null,
  ),
  lastVerifiedAt: null,
);

/// 공고 하나만 돌려주는 저장소 (리포트 화면 확인용)
class OneNoticeRepository extends FailingRepository {
  OneNoticeRepository(this.notice);

  final Notice notice;

  @override
  Future<Notice?> getNotice(String noticeId) async => notice;
}

class _RecordingRepository extends OneNoticeRepository {
  _RecordingRepository(super.notice);

  final requested = <String>[];

  @override
  Future<Notice?> getNotice(String noticeId) async {
    requested.add(noticeId);
    return this.notice;
  }
}

void main() {
  final today = DateTime(2026, 10, 17);
  final noBriefing = MemoryBriefingStore(alwaysShown: true);

  group('샘플 Repository', () {
    test('맞춤 추천 목록을 읽는다', () async {
      final list = await SampleNoticeRepository().listRecommendations();
      expect(list.personalized, isTrue);
      expect(list.items, isNotEmpty);
      expect(list.items.first.notice.noticeId, 'n_synthetic_0004');
      expect(list.items.first.recommendation.conditionResults, isNotEmpty);
    });

    test('프로필이 비면 latest 모드이고 점수가 없다', () async {
      final list = await SampleNoticeRepository(personalized: false).listRecommendations();
      expect(list.personalized, isFalse);
      expect(list.items.every((i) => i.recommendation.score == null), isTrue);
    });

    test('동시에 프로필을 읽어도 같은 프로필을 받는다 (피드·프로필 탭 동시 로드)', () async {
      final repo = SampleNoticeRepository();
      final results = await Future.wait([repo.getProfile(), repo.getProfile()]);
      expect(results.map((p) => p?.majorId), ['mjc.computer_engineering', 'mjc.computer_engineering']);
    });

    test('검토 대기 공고는 상세로 보이지 않는다', () async {
      expect(await SampleNoticeRepository().getNotice('n_synthetic_0005'), isNull);
      expect(await SampleNoticeRepository().getNotice('n_synthetic_0001'), isNotNull);
    });
  });

  testWidgets('샘플 자료로 도는 실행은 왼쪽 위 띠로 표시한다', (tester) async {
    await tester.pumpWidget(const DataSourceBanner(label: '샘플 자료', child: SizedBox()));
    final banner = tester.widget<Banner>(find.byType(Banner).first);
    expect(banner.message, '샘플 자료');
    expect(banner.location, BannerLocation.topStart);
  });

  group('브리핑 내용', () {
    RecommendationList list(List<RecommendationEntry> items, {bool personalized = true}) =>
        RecommendationList(mode: personalized ? 'personalized' : 'latest', items: items, generatedAt: today);

    /// 브리핑은 홈과 같은 소식 목록을 쓴다(D-051). 앱과 같은 순서로 홈 구성 → 브리핑을 만든다.
    Briefing brief(
      RecommendationList l,
      List<SavedEntry> saved, {
      MajorPickState picks = const MajorPickState(),
      String? majorId,
    }) => buildBriefing(
      buildHomeSections(l, saved, today, picks: picks, majorId: majorId),
      l,
      today,
      picks: picks,
      majorId: majorId,
    );

    test('7일 안 마감만 있으면 브리핑은 비고(마감 임박 소식 없음), 저장 후 마감 변경은 센다 (D-051)', () {
      final l = list([
        entry('a', deadline: '2026-10-23', reasons: ['interest_match']),
        entry('b', deadline: '2026-10-20'),
        entry('c', deadline: '2026-11-20', reasons: ['major_match']),
        entry('d'), // 선착순 등 확정 마감 없음
      ]);
      expect(brief(l, const []).isEmpty, isTrue);
      final b = brief(l, [
        SavedEntry(
          saved: SavedNotice(
            noticeId: 's',
            savedAt: today,
            savedNoticeVersion: 1,
            savedDeadlineSnapshot: day('2026-10-27'),
          ),
          notice: summary('s', deadline: '2026-10-30'),
        ),
      ]);
      expect(b.dueToday, isEmpty);
      expect(b.fresh, isEmpty); // 게시일 미상은 새 공고로 보지 않는다
      expect(b.changed.single.notice.noticeId, 's');
      expect(deadlineChangeText(b.changed.single), '마감 3일 연장');
      expect(b.isEmpty, isFalse);
    });

    SavedEntry savedOne(String id, {String? deadline, String lifecycle = 'open'}) => SavedEntry(
      saved: SavedNotice(
        noticeId: id,
        savedAt: today,
        savedNoticeVersion: 1,
        savedDeadlineSnapshot: deadline == null ? null : day(deadline),
      ),
      notice: summary(id, deadline: deadline, lifecycle: lifecycle),
    );

    test('오늘 마감: 저장한 공고 먼저 → 추천 순서, 같은 공고는 한 번, 내일·마감일 없음·모집 중 아님·관련 없음은 빠짐', () {
      final b = brief(
        list([
          entry('관련 오늘 가', deadline: '2026-10-17', reasons: ['interest_match']),
          entry('저장도 함', deadline: '2026-10-17', reasons: ['interest_match']),
          entry('관련 오늘 나', deadline: '2026-10-17', reasons: ['role_match']),
          entry('무관 오늘', deadline: '2026-10-17', reasons: ['deadline_timing']),
          entry('내일', deadline: '2026-10-18', reasons: ['interest_match']),
          entry('마감일 없음', reasons: ['interest_match']),
          entry('마감됨', deadline: '2026-10-17', reasons: ['interest_match'], lifecycle: 'closed'),
          entry('새것', reasons: ['interest_match'], published: '2026-10-15'),
          entry('오래됨', reasons: ['interest_match'], published: '2026-10-14'),
          entry('무관 새것', reasons: ['deadline_timing'], published: '2026-10-17'),
        ]),
        [
          savedOne('저장도 함', deadline: '2026-10-17'),
          savedOne('저장만', deadline: '2026-10-17'),
          savedOne('저장 내일', deadline: '2026-10-18'),
          savedOne('저장 마감됨', deadline: '2026-10-17', lifecycle: 'closed'),
        ],
      );
      expect(b.dueToday.map((r) => r.id), ['저장도 함', '저장만', '관련 오늘 가', '관련 오늘 나']);
      expect([for (final r in b.dueToday) r.saved != null], [true, true, false, false]);
      expect(b.fresh.map((e) => e.notice.noticeId), ['새것']); // 10/15~17 게시, 관련 공고만
      expect(distinctNoticeCount(b), 5);
      expect([for (final s in briefingStats(b)) (s.kind, s.count)], [
        (BriefingStatKind.dueToday, 4),
        (BriefingStatKind.fresh, 1),
      ]);
    });

    test('최신 모드: 오늘 마감은 홈 곧 마감되는 공고와 같은 후보(목록 전체), 새 공고는 없다 (D-067)', () {
      final b = brief(
        list([
          entry('오늘', deadline: '2026-10-17'),
          entry('내일', deadline: '2026-10-18'),
          entry('새것', published: '2026-10-17'),
        ], personalized: false),
        const [],
      );
      expect(b.dueToday.map((r) => r.id), ['오늘']);
      expect(b.fresh, isEmpty);
    });

    test('진로 관련 기회 소식은 없다 (D-051)', () {
      expect(
        brief(list([entry('직무만', reasons: ['role_match'], deadline: '2026-10-19')]), const []).isEmpty,
        isTrue,
      );
    });

    test('졸업생 진로 추천: 7일 안 가장 가까운 것, 오늘 마감에 나온 공고·답한 공고는 빼고 고른다 (D-021)', () {
      final items = [
        entry('통계', deadline: '2026-10-20', reasons: ['major_prior_match']),
        entry('관심', deadline: '2026-10-22', reasons: ['interest_match', 'major_prior_match']),
        entry('통계 가까움', deadline: '2026-10-19', reasons: ['major_prior_match']),
        entry('통계 오늘', deadline: '2026-10-17', reasons: ['major_prior_match']),
        entry('통계 멂', deadline: '2026-11-20', reasons: ['major_prior_match']),
      ];
      const major = 'mjc.business_administration';
      final b = brief(list(items), const [], majorId: major);
      expect(b.dueToday.map((r) => r.id), ['통계 오늘']); // 이번 주 구역의 졸업생 진로 추천도 오늘 마감에 든다 (D-067)
      expect(b.majorPick?.notice.noticeId, '통계 가까움');
      expect([for (final s in briefingStats(b)) s.kind], [BriefingStatKind.dueToday]); // 진로 추천은 숫자 칸에 없다
      expect(distinctNoticeCount(b), 2);
      expect(deadlineCandidates(list(items)).map((e) => e.notice.noticeId), ['관심']);

      final declined = const MajorPickState().answer('통계 가까움', false, major, today);
      expect(brief(list(items), const [], picks: declined, majorId: major).majorPick?.notice.noticeId, '통계');
      // 홈 마감 줄에는 '관심 없음'이라고 한 공고만 빠진다
      expect(majorPicks(list(items), declined, major, today).map((e) => e.notice.noticeId), ['통계', '통계 오늘', '통계 멂']);
    });

    test('학과 통계 추천: 관심 없음이 세 번 이어지면 30일 쉬고, 학과를 바꾸면 다시 본다 (D-021)', () {
      const major = 'mjc.business_administration';
      var s = const MajorPickState();
      s = s.answer('a', false, major, today).answer('b', false, major, today);
      expect(s.declineStreak, 2);
      s = s.answer('c', true, major, today); // 관심 있어요는 이어진 수를 지운다
      expect(s.declineStreak, 0);
      s = s.answer('d', false, major, today).answer('e', false, major, today).answer('f', false, major, today);
      expect(s.allows(major, today), isFalse);
      expect(s.allows(major, today.add(const Duration(days: 29))), isFalse);
      expect(s.allows(major, today.add(const Duration(days: 30))), isTrue);
      expect(s.allows('mjc.computer_engineering', today), isTrue);
      expect(majorPicks(list([entry('x', reasons: ['major_prior_match'])]), s, major, today), isEmpty);
      expect(s.decided, {'a': false, 'b': false, 'c': true, 'd': false, 'e': false, 'f': false});

      final again = MajorPickState.fromJson(s.toJson());
      expect(again.decided, s.decided);
      expect(again.stoppedOn, s.stoppedOn);
      // 다른 학과로 답하면 이전 답은 버린다
      expect(s.answer('g', false, 'mjc.computer_engineering', today).decided, {'g': false});
    });

    test('마감 후보: 맞춤 추천이면 관련 공고만, 최신 모드면 전부', () {
      final items = [
        entry('a', deadline: '2026-10-20', reasons: ['role_match']),
        entry('b', deadline: '2026-10-18', reasons: ['deadline_timing']),
      ];
      expect(deadlineCandidates(list(items)).map((e) => e.notice.noticeId), ['a']);
      expect(deadlineCandidates(list(items, personalized: false)).map((e) => e.notice.noticeId), ['a', 'b']);
    });

    test('전할 소식이 없으면 비어 있다 (최신 모드는 새 공고를 세지 않음)', () {
      final b = brief(
        list([
          entry('a', deadline: '2026-11-20', reasons: ['interest_match']),
          entry('b', published: '2026-10-17'),
        ], personalized: false),
        const [],
      );
      expect(b.isEmpty, isTrue);
    });

    test('마감된·삭제된 저장 공고의 마감 변경은 알리지 않는다', () {
      final b = brief(list(const []), [
        SavedEntry(
          saved: SavedNotice(
            noticeId: 's',
            savedAt: today,
            savedNoticeVersion: 1,
            savedDeadlineSnapshot: day('2026-10-10'),
          ),
          notice: summary('s', deadline: '2026-10-12', lifecycle: 'closed'),
        ),
      ]);
      expect(b.isEmpty, isTrue);
    });
  });

  group('지원 전 체크리스트', () {
    String? none(String _) => null;

    test('조건을 찾지 못하면 제한 없음으로 쓰지 않는다', () {
      final rows = checklistRows(notice(), null, none);
      expect(rows.single.label, '공고에서 지원 조건을 찾지 못했습니다');
      expect(rows.single.state, CheckState.info);
    });

    test('명시적 제한 없음만 누구나', () {
      expect(checklistRows(notice(unrestricted: true), null, none).single.label, '누구나 지원 가능');
    });

    test('성적 조건은 직접 확인하고 성적을 받지 않는다고 안내', () {
      final row = checklistRows(notice(unresolved: ['직전 학기 평점 3.0 이상']), null, none).single;
      expect(row.state, CheckState.check);
      expect(row.note, contains('성적을 받지 않습니다'));
    });

    test('나이 조건은 나이를 받지 않는다고 안내하고 성적은 말하지 않는다', () {
      for (final text in ['참가대상: 5세~13세', '연령 만 19~34세']) {
        final row = checklistRows(notice(unresolved: [text]), null, none).single;
        expect(row.note, contains('나이를 받지 않습니다'), reason: text);
        expect(row.note, isNot(contains('성적')), reason: text);
      }
    });

    test('소득 조건은 소득을 받지 않는다고 안내', () {
      final row = checklistRows(notice(unresolved: ['가구 소득 기준 중위 50% 이하']), null, none).single;
      expect(row.note, contains('소득을 받지 않습니다'));
      expect(row.note, isNot(contains('성적')));
    });

    test('성적과 나이가 함께 있으면 성적·나이 순서로 잇는다', () {
      final row = checklistRows(notice(unresolved: ['평점 3.0 이상, 만 29세 이하']), null, none).single;
      expect(row.note, contains('성적·나이를 받지 않습니다'));
    });

    test('21세기·3세대 같은 말은 나이로 보지 않고 일반 안내', () {
      for (final text in ['21세기 인재상', '3세대 이동통신']) {
        final row = checklistRows(notice(unresolved: [text]), null, none).single;
        expect(row.note, contains('자동으로 비교하지 못했습니다'), reason: text);
      }
    });

    test('성적 줄과 나이 줄은 안내가 달라 각각 묶인다', () {
      final rows = checklistRows(
        notice(unresolved: ['직전 학기 평점 3.0 이상', '5세~13세', '학점 2.5 이상', '만 19~34세']),
        null,
        none,
      );
      expect(rows.map((r) => r.label), ['직접 확인 2개', '직접 확인 2개']);
      expect(rows[0].note, contains('성적을 받지 않습니다'));
      expect(rows[1].note, contains('나이를 받지 않습니다'));
    });

    test('같은 종류 직접 확인 줄은 2개 이상이면 한 줄로 묶는다', () {
      final rows = checklistRows(
        notice(
          conditions: const [EligibilityCondition(field: 'major_id', evidence: '컴퓨터공학과')],
          unresolved: ['직무 관련 자격증 소유자', '직전 학기 평점 3.0 이상', '근무지 인접 거주자 우대', '주말 근무 가능자'],
        ),
        null,
        none,
      );
      // 확인 필요 줄이 안내 줄보다 먼저 (home-report-clarity-spec B2)
      expect(rows.map((r) => r.label), ['직접 확인 3개', '직접 확인', '학과']);
      final grouped = rows[0];
      expect(grouped.evidences, ['직무 관련 자격증 소유자', '근무지 인접 거주자 우대', '주말 근무 가능자']);
      expect(grouped.note, contains('자동으로 비교하지 못했습니다'));
      expect(grouped.count, 3);
      // 성적 조건은 안내가 달라서 따로 남는다 (1개라 묶지 않음)
      expect(rows[1].evidences, ['직전 학기 평점 3.0 이상']);
      expect(rows[1].note, contains('성적을 받지 않습니다'));
    });

    test('우대 사항은 지원 자격 뒤에 따로 묶고 확인 필요 수에 넣지 않는다', () {
      final rows = checklistRows(
        notice(unresolved: ['해외여행 결격 사유가 없는 자', '남자의 경우 병역필 또는 면제자'], preferred: ['외국어 능통자 (토익 850점 이상)', '운전면허 소지자']),
        null,
        none,
      );
      expect(rows.map((r) => r.label), ['직접 확인 2개', '우대 사항 2개']);
      expect(rows.last.state, CheckState.info);
      expect(rows.last.evidences, ['외국어 능통자 (토익 850점 이상)', '운전면허 소지자']);
    });

    testWidgets('묶인 근거가 3개를 넘으면 접어 두고 펼칠 수 있다', (tester) async {
      final repo = OneNoticeRepository(notice(unresolved: ['조건 1', '조건 2', '조건 3', '조건 4', '조건 5'], complete: false));
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: ReportScreen(
            repository: repo,
            noticeId: 'n',
            openUrl: (_) async => true,
            today: today,
            recommendation: const Recommendation(
              noticeId: 'n',
              noticeVersion: 1,
              score: null,
              eligibilityStatus: 'needs_check',
              reasonCodes: ['eligibility_needs_check'],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('직접 확인 5개'), findsOneWidget);
      expect(findText('5개 조건은 직접 확인해 주세요.'), findsOneWidget); // 개수는 묶기 전 조건 수
      expect(find.text('조건 3'), findsOneWidget);
      expect(find.text('조건 4'), findsNothing);
      await tapVisible(tester, find.text('2개 더 보기'));
      expect(find.text('조건 5'), findsOneWidget);
      await tapVisible(tester, find.text('접기'));
      expect(find.text('조건 5'), findsNothing);
    });

    test('서버 판정을 그대로 쓰고 프로필 값 이름을 붙인다', () {
      final rec = Recommendation(
        noticeId: 'n',
        score: 50,
        eligibilityStatus: 'needs_check',
        reasonCodes: const [],
        conditionResults: const [
          ConditionResult(field: 'major_id', status: 'met', evidence: '컴퓨터공학과'),
          ConditionResult(field: 'grade', status: 'unknown', evidence: '2~3학년', unknownReason: 'profile_missing'),
        ],
      );
      final rows = checklistRows(
        notice(
          conditions: const [EligibilityCondition(field: 'major_id', evidence: '컴퓨터공학과')],
        ),
        rec,
        (f) => f == 'major_id' ? '컴퓨터공학과' : null,
      );
      // 확인 필요 줄이 충족 줄보다 먼저 (home-report-clarity-spec B2)
      expect(rows.map((r) => (r.field, r.label)), [('학년', '프로필 미입력'), ('학과', '컴퓨터공학과')]);
      expect(rows.first.state, CheckState.check);
    });

    test('추천 이유 낱말', () {
      final rec = Recommendation(
        noticeId: 'n',
        score: 90,
        eligibilityStatus: 'met',
        reasonCodes: const ['interest_match', 'major_match', 'deadline_timing', 'eligibility_met'],
      );
      final (words, soon) = reasonParts(rec);
      expect(words, ['관심 분야', '전공']);
      expect(soon, isTrue);

      // 학과 통계 (D-020)
      final (prior, _) = reasonParts(
        Recommendation(noticeId: 'n', score: 80, eligibilityStatus: 'met', reasonCodes: const ['major_prior_match']),
      );
      expect(prior, ['학과 졸업생 진로']);
    });
  });

  testWidgets('홈 → 공고 리포트 → 학교 공지 열기', (tester) async {
    tester.view.physicalSize = const Size(800, 2400); // 홈 전체가 한 화면에 보이게
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <Uri>[];
    await tester.pumpWidget(
      GwittimApp(
        repository: await loaded(tester),
        openUrl: (u) async {
          opened.add(u);
          return true;
        },
        today: today,
        briefingStore: noBriefing,
      ),
    );
    await tester.pumpAndSettle();

    // 샘플(10/17)은 7일 안 마감이 없어 8~14일 안 가장 가까운 1건이 다음 마감이다 (D-050).
    // 저장한 공고가 없는 맞춤 모드라 그 1건은 첫 할 일 카드로 올라가고 '다음 마감' 가로 목록은 없다 (D-082)
    expect(find.text('첫 할 일'), findsOneWidget);
    expect(find.text('다음 마감'), findsNothing);
    expect(find.text('앞으로 2주'), findsNothing);
    expect(find.descendant(of: find.byType(HomeScreen), matching: find.byType(NoticeCard)), findsNothing);
    expect(find.textContaining('합격 가능성'), findsNothing); // 홈 끝 문구는 뺐다 (브리핑·리포트에만)
    expect(findText(projectTitle), findsOneWidget); // 같은 공고는 홈에서 한 번만
    expect(findTextContaining('D-13'), findsOneWidget); // 첫 할 일 카드 남은 날 배지 (D-082: 커버 카드 알약 대신)
    expect(findTextContaining('관심 분야 소프트웨어 개발'), findsOneWidget); // 상세 조회로 바뀐 추천 이유(처음 문구는 관심·직무·전공). D-082: 첫 할 일 카드 조건 줄 안에 이어 붙는다
    // 새 맞춤 공고·마감이 먼 맞춤 공고를 합친 구역(D-082): 가로 목록에 이미 나온 공고는 다시 없고, 관련 공고가 이 하나뿐이다
    expect(find.text('그 밖의 맞춤 공고'), findsNothing);
    // 브리핑 한 줄: 오늘 마감 · 새 소식 숫자 (D-067)
    expect(findText('오늘 마감 없음 · 새 소식 1건'), findsOneWidget);
    expect(find.text('브리핑 다시 보기'), findsNothing);
    expect(find.text('맞춤 공고 7건'), findsNothing); // 홈 숫자를 다시 세는 배지는 없앴다 (D-018)
    expect(find.textContaining('0건'), findsNothing); // 0건인 칸은 숨긴다
    expect(find.textContaining('마감일이 정해지지 않은 공고'), findsNothing); // 홈에서는 안내 줄을 뺐다

    await tapVisible(tester, findText(projectTitle));

    expect(find.text('지원 전 체크리스트'), findsOneWidget);
    expect(find.text('조건 충족'), findsOneWidget);
    expect(find.text('학과'), findsOneWidget); // 작은 이름표
    expect(find.text('공고에 적힌 말'), findsWidgets); // 근거는 인용 상자로
    expect(find.textContaining('공고 “'), findsNothing);

    // 샘플은 10/17 확인이라 24시간이 지났다 (D-006): 빨간 글자가 아니라 요약 아래 상자로 보인다.
    final stale = findTextContaining('마지막으로 확인');
    expect(stale, findsOneWidget);
    expect(tester.widget<Text>(stale).style!.color, GwColors.light.body);
    // 원문 확인 안내(_StaleBox)는 일정·포스터 뒤, 관련 공지 앞으로 내려갔다 (D-083)
    expect(tester.getTopLeft(stale).dy, greaterThan(tester.getTopLeft(find.text('지원 전 체크리스트')).dy));
    expect(tester.getTopLeft(stale).dy, greaterThan(tester.getTopLeft(find.text('일정')).dy));
    // 마감 날짜·남은 날은 머리 상태 줄에만 (D-13), 일정에는 날짜와 '신청 마감'만
    expect(
      tester.widget<Semantics>(find.byKey(reportStatusLineKey)).properties.label,
      '모집 중, 10월 30일 17:00 마감, D-13',
    );
    await tester.scrollUntilVisible(find.text('추천 이유'), 200);
    await tester.scrollUntilVisible(find.text('10월 30일(금) 17:00 · 신청 마감'), 200);
    expect(find.text('D-13'), findsNothing);

    await tester.tap(find.text('학교 공지에서 보기'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), contains('mjc.ac.kr/bbs/data/view.do'));
  });

  testWidgets('공고 상세 출처 이름: 숭의 공지는 숭의여대, 출처를 모르면 학교 이름 없이 표시', (tester) async {
    Future<void> show(String? sourceId) async {
      final n = notice();
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: ReportScreen(
            key: UniqueKey(),
            repository: OneNoticeRepository(
              Notice(
                summary: n.summary,
                description: null,
                applicationStart: null,
                activityPeriod: null,
                eligibility: n.eligibility,
                lastVerifiedAt: null,
                sourceId: sourceId,
              ),
            ),
            noticeId: 'n',
            openUrl: (_) async => true,
            today: today,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show('sewu_www_notice');
    expect(find.text('숭의여대 공지사항'), findsOneWidget);
    expect(find.textContaining('명지'), findsNothing);
    await show(null);
    expect(find.text('학교 공지'), findsOneWidget);
    expect(find.textContaining('명지'), findsNothing);
  });

  testWidgets('알림톡 공고: 원문 링크 대신 안내 문구, 발송 시각 표시 (D-019)', (tester) async {
    final base = notice();
    final kakao = Notice(
      summary: NoticeSummary(
        noticeId: 'n',
        noticeVersion: 1,
        title: '[합성 샘플] 겨울방학 영어 회화 프로그램 안내',
        category: 'global',
        sourceUrl: null,
        published: const DateInfo(
          date: '2026-10-15',
          time: '14:05',
          timezone: 'Asia/Seoul',
          precision: 'minute',
          evidence: '카카오톡 수신 2026-10-15 14:05',
        ),
        applicationDeadline: null,
        deadlineNote: null,
        lifecycleStatus: 'unknown',
      ),
      description: null,
      applicationStart: null,
      activityPeriod: null,
      eligibility: base.eligibility,
      lastVerifiedAt: null,
      sourceId: 'mjc_kakao',
    );
    final opened = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: ReportScreen(
          repository: OneNoticeRepository(kakao),
          noticeId: 'n',
          openUrl: (u) async {
            opened.add(u);
            return true;
          },
          today: today,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('명지전문대 카카오톡 알림톡'), findsOneWidget);
    expect(find.text('10월 15일(목) 14:05 발송'), findsOneWidget);
    expect(findText('카카오톡 알림톡으로 받은 공지라 원문 링크가 없습니다.'), findsOneWidget);
    expect(find.text('학교 공지에서 보기'), findsNothing);
    expect(find.textContaining('원문 확인 시각'), findsNothing); // 알림톡은 재확인 안내 없음
    expect(opened, isEmpty);
  });

  testWidgets('폰 알림으로만 받은 알림톡: 본문 일부만 보일 수 있다는 안내 (D-040)', (tester) async {
    final base = notice();
    Notice kakao({required bool preview}) => Notice(
      summary: NoticeSummary(
        noticeId: 'n',
        noticeVersion: 1,
        title: '[합성 샘플] 겨울방학 영어 회화 프로그램 안내',
        category: 'global',
        sourceUrl: null,
        published: null,
        applicationDeadline: null,
        deadlineNote: null,
        lifecycleStatus: 'unknown',
      ),
      description: null,
      applicationStart: null,
      activityPeriod: null,
      eligibility: base.eligibility,
      lastVerifiedAt: null,
      sourceId: 'mjc_kakao',
      bodyPreview: preview,
    );
    const hint = '카카오톡 알림 미리보기로 받은 내용이라 본문 일부만 보일 수 있습니다. 전체 내용은 학교 카카오톡 채널에서 확인해 주십시오.';
    for (final preview in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: ReportScreen(
            key: ValueKey(preview),
            repository: OneNoticeRepository(kakao(preview: preview)),
            noticeId: 'n',
            openUrl: (_) async => true,
            today: today,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(findText(hint), preview ? findsOneWidget : findsNothing);
      expect(findText('카카오톡 알림톡으로 받은 공지라 원문 링크가 없습니다.'), findsOneWidget);
    }
  });

  testWidgets('알림톡 공고: 본문의 신청 사이트 버튼, 관련 학교 공지로 이동 (D-025)', (tester) async {
    final base = notice();
    final kakao = Notice(
      summary: NoticeSummary(
        noticeId: 'n_kakao',
        noticeVersion: 1,
        title: '[합성 샘플] 중간고사 이후 AI 카드뉴스 만들기',
        category: 'contest',
        sourceUrl: null,
        published: null,
        applicationDeadline: null,
        deadlineNote: null,
        lifecycleStatus: 'unknown',
      ),
      description: null,
      applicationStart: null,
      activityPeriod: null,
      eligibility: base.eligibility,
      lastVerifiedAt: null,
      sourceId: 'mjc_kakao',
      applyUrl: 'https://mpu.mjc.ac.kr',
      relatedNotices: const [(noticeId: 'n_board', title: '[합성 샘플] AI 활용 경진대회 참가 안내')],
    );
    final repo = _RecordingRepository(kakao);
    final opened = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: ReportScreen(
          repository: repo,
          noticeId: 'n_kakao',
          openUrl: (u) async {
            opened.add(u);
            return true;
          },
          today: today,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('카카오톡 알림톡으로 받은 공지라 원문 링크가 없습니다.'), findsNothing);
    await tester.tap(find.text('신청 사이트 열기'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), 'https://mpu.mjc.ac.kr');

    await tester.scrollUntilVisible(findText('[합성 샘플] AI 활용 경진대회 참가 안내'), 200);
    expect(find.text('관련 학교 공지'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -600)); // 아래 버튼에 가리지 않게 끝까지
    await tester.pumpAndSettle();
    await tester.tap(findText('[합성 샘플] AI 활용 경진대회 참가 안내'));
    await tester.pumpAndSettle();
    expect(repo.requested.last, 'n_board');
  });

  testWidgets('선착순 공고: 마감 칩 없이 원문 설명, 리포트는 직접 확인과 첨부 안내', (tester) async {
    await tester.pumpWidget(
      GwittimApp(repository: await loaded(tester), openUrl: (_) async => true, today: today, briefingStore: noBriefing),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('공고'));
    await tester.pumpAndSettle();
    final notices = find.descendant(of: find.byType(NoticesScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(findText(firstComeTitle), 200, scrollable: notices);
    expect(findTextContaining('선착순 마감 (정원 도달 시 조기 종료)'), findsOneWidget); // 카드 첫 줄 분류 옆
    await tapVisible(tester, findText(firstComeTitle));

    expect(find.text('확인 필요'), findsOneWidget);
    expect(find.text('직접 확인'), findsOneWidget);
    expect(find.text('학교 공지에서 확인하기'), findsOneWidget);
    expect(findTextContaining('지원 자격을 모두 확인하지 못했습니다'), findsOneWidget);
    expect(find.textContaining('23:59'), findsNothing);
  });

  testWidgets('조건 미발견 공고는 제한 없음으로 보이지 않는다', (tester) async {
    final repo = await loaded(tester);
    await tester.pumpWidget(
      GwittimApp(repository: repo, openUrl: (_) async => true, today: today, briefingStore: noBriefing),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('공고'));
    await tester.pumpAndSettle();
    final notices = find.descendant(of: find.byType(NoticesScreen), matching: find.byType(Scrollable)).first;
    const title = '[합성 샘플] 학습성과 글쓰기 공모전';
    await tester.scrollUntilVisible(findText(title), 200, scrollable: notices);
    await tapVisible(tester, findText(title));
    expect(find.text('누구나 지원 가능'), findsOneWidget); // 이 샘플은 명시적 제한 없음
  });

  testWidgets('브리핑 오늘 마감 카드: 제목의 건수, 칩(시각 또는 오늘), 저장한 공고 표시, 3건 넘으면 안내, 줄을 누르면 공고', (
    tester,
  ) async {
    NoticeSummary due(String id, {String? time}) => NoticeSummary(
      noticeId: id,
      noticeVersion: 1,
      title: id,
      category: 'contest',
      sourceUrl: 'https://example.invalid/x',
      published: null,
      applicationDeadline: DateInfo(
        date: '2026-10-17',
        time: time,
        timezone: time == null ? null : 'Asia/Seoul',
        precision: time == null ? 'date' : 'datetime',
        evidence: '2026-10-17',
      ),
      deadlineNote: null,
      lifecycleStatus: 'open',
    );
    final semantics = tester.ensureSemantics();
    final opened = <String>[];
    final saved = SavedEntry(
      saved: SavedNotice(noticeId: '저장한 공모전', savedAt: today, savedNoticeVersion: 1, savedDeadlineSnapshot: null),
      notice: due('저장한 공모전', time: '17:00'),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: BriefingScreen(
          briefing: Briefing(
            dueToday: [
              HomeRow(notice: saved.notice, saved: saved),
              HomeRow(notice: due('시각 모름 인턴')),
              HomeRow(notice: due('세 번째')),
              HomeRow(notice: due('네 번째')),
            ],
          ),
          today: today,
          onOpenNotice: (n, _) async => opened.add(n.noticeId),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('오늘 마감'), findsWidgets); // 카드 위 작은 글자와 머리 숫자 칸 이름
    expect(findTextContaining('오늘 신청이 마감되는'), findsOneWidget);
    // 머리 숫자 칸 '오늘 마감 4건'(제목 건수와 같음)
    expect(find.descendant(of: find.byType(BriefingStatRow), matching: find.text('4건')), findsOneWidget);
    expect(find.text('17:00'), findsOneWidget); // 시각이 있으면 시각
    expect(find.text('오늘'), findsNWidgets(2)); // 시각이 없으면 '오늘'(추정하지 않음), 3건까지
    expect(find.text('네 번째'), findsNothing);
    expect(findText('외 1건은 달력 탭에서 볼 수 있습니다'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('저장한 공고')), findsOneWidget); // 저장한 공고만 책갈피
    expect(find.text('마감 임박'), findsNothing);
    await tester.tap(find.text('시각 모름 인턴'));
    await tester.pumpAndSettle();
    expect(opened, ['시각 모름 인턴']);
    semantics.dispose();
  });

  testWidgets('브리핑 학과 통계 추천: 안내 표시와 관심 있음·없음 답 (D-021)', (tester) async {
    final answers = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: BriefingScreen(
          briefing: Briefing(majorPick: entry('경영 사무 인턴', deadline: '2026-10-20', reasons: ['major_prior_match'])),
          today: today,
          onOpenNotice: (_, _) async {},
          onAnswerMajorPick: (_, interested) async {
            answers.add(interested);
            return false;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('졸업생 진로 추천'), findsOneWidget); // 카드 표시만 (머리 숫자 칸에는 넣지 않는다)
    expect(findTextContaining('같은 학과 졸업생이 많이 가는 분야'), findsOneWidget);
    // 아래 고정 버튼에 가리지 않게 끝까지 올린다
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('관심 없음'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    expect(findText('이 공고는 다시 추천하지 않습니다.'), findsOneWidget);
    expect(find.text('관심 있음'), findsNothing);
  });

  testWidgets('하루 첫 실행에 브리핑, 같은 날 다시 열면 안 뜬다', (tester) async {
    final store = MemoryBriefingStore();
    final repo = await loaded(tester);
    await tester.pumpWidget(
      GwittimApp(repository: repo, openUrl: (_) async => true, today: today, briefingStore: store),
    );
    await tester.pumpAndSettle();

    expect(find.text('주요 소식'), findsOneWidget);
    expect(find.byType(BriefingScreen), findsOneWidget); // 머리는 네이비, 조건 소식만
    expect(findTextContaining('합격 가능성과는 관계없습니다'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text('첫 할 일'), findsOneWidget); // D-082: 저장 없는 샘플의 다음 마감 1건은 첫 할 일 카드로 올라온다(홈이 그려졌다는 표지)
    expect(findText('오늘 마감 없음 · 새 소식 1건'), findsOneWidget); // 닫은 뒤에도 한 줄에서 다시 열 수 있다

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      GwittimApp(repository: repo, openUrl: (_) async => true, today: today, briefingStore: store),
    );
    await tester.pumpAndSettle();
    expect(find.text('주요 소식'), findsNothing);
  });

  testWidgets('프로필이 비면 곧 마감되는 공고를 먼저, 프로필 안내는 그 아래 한 줄 (ux-feedback-1201-spec §C.4)', (tester) async {
    await tester.pumpWidget(
      GwittimApp(
        repository: await loaded(tester, personalized: false),
        openUrl: (_) async => true,
        today: today,
        briefingStore: MemoryBriefingStore(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('주요 소식'), findsNothing); // 전할 소식이 없으면 브리핑 없음
    expect(findText('프로필을 입력하면 맞춤 추천을 받을 수 있습니다'), findsNothing); // 큰 안내 카드는 없앰
    expect(findText(SchoolHint.text), findsNothing); // 학교 고르기도 프로필 입력에 들어 있어 따로 안내하지 않는다
    expect(find.text('곧 마감되는 공고'), findsOneWidget);
    expect(findText('앞으로 2주 안에 마감되는 공고가 없습니다.'), findsOneWidget); // 최신 샘플은 12월 마감 하나
    final line = findText('프로필 입력하고 맞춤 추천 받기');
    expect(line, findsOneWidget);
    expect(
      tester.getTopLeft(line).dy,
      greaterThan(tester.getTopLeft(findText('앞으로 2주 안에 마감되는 공고가 없습니다.')).dy),
    ); // 첫 구역 바로 아래
    await tapVisible(tester, line);
    expect(find.text('입력한 정보 없음'), findsOneWidget); // 내 정보 요약 카드
  });

  testWidgets('새로고침이 실패하면 목록은 두고 연결 안내를 띄운다', (tester) async {
    final repo = OfflineAfterLoad();
    await tester.runAsync(repo.preload);
    await tester.pumpWidget(
      GwittimApp(repository: repo, openUrl: (_) async => true, today: today, briefingStore: noBriefing),
    );
    await tester.pumpAndSettle();
    // D-082: 저장 없는 샘플의 다음 마감 1건은 '다음 마감' 구역이 아니라 첫 할 일 카드로 올라온다. 표지만 바꿈
    expect(find.text('첫 할 일'), findsOneWidget);

    repo.offline = true;
    await tester.fling(find.text('첫 할 일'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(findText('새로 불러오지 못했습니다. 인터넷 연결을 확인해 주세요.'), findsOneWidget);
    expect(find.text('첫 할 일'), findsOneWidget); // 보이던 내용은 그대로
  });

  testWidgets('오류 시 상세 없이 안내와 재시도', (tester) async {
    final repo = FailingRepository();
    await tester.pumpWidget(
      GwittimApp(repository: repo, openUrl: (_) async => true, today: today, briefingStore: noBriefing),
    );
    await tester.pumpAndSettle();

    final home = find.byType(HomeScreen);
    expect(find.descendant(of: home, matching: find.text('불러오기 실패')), findsOneWidget);
    expect(find.descendant(of: home, matching: findText('잠시 후 다시 시도해 주세요.')), findsOneWidget);
    expect(find.textContaining('RepositoryException'), findsNothing);
    final before = repo.calls; // 홈과 공고 탭이 한 번씩 부른다
    await tester.tap(find.descendant(of: home, matching: find.text('다시 시도')));
    await tester.pumpAndSettle();
    expect(repo.calls, before + 1);
  });

  // 11/30 팀장: 모든 카드에 같은 '관심 분야 연관 공고'가 반복되지 않게, 구체적인 이유가 있을 때만 이유를 쓴다.
  // 12/2(A.1): 이유 칸을 없애고 첫 줄을 '분류 · 이름'으로 합친다. 화면 읽기에는 '관심 분야' 머리말을 남긴다
  testWidgets('공고 카드 추천 이유는 첫 줄 "분류 · 이름", 이유 칸 없음, 없으면 분류만', (tester) async {
    final semantics = tester.ensureSemantics();
    final e = entry('이유 공고', deadline: '2026-10-30');
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: Scaffold(
          body: Column(
            children: [
              NoticeCard(
                entry: e,
                category: '공모전·경진대회',
                today: today,
                onTap: () {},
                reason: 'AI·데이터',
                reasonSpoken: '관심 분야 AI·데이터',
              ),
              NoticeCard(entry: e, category: '채용', today: today, onTap: () {}, reason: '전자공학과 전공'),
              NoticeCard(entry: e, category: '장학금', today: today, onTap: () {}),
            ],
          ),
        ),
      ),
    );
    expect(findText('공모전·경진대회 · AI·데이터'), findsOneWidget);
    expect(findText('채용 · 전자공학과 전공'), findsOneWidget);
    expect(findText('장학금'), findsOneWidget); // 이유가 없으면 분류만
    expect(findTextContaining('관심 분야'), findsNothing); // 카드 글에는 머리말이 없다
    expect(findTextContaining('연관 공고'), findsNothing);
    // chip 면 이유 칸이 없다: 카드 안 Container에 chip 색 면이 없다(포스터가 없으므로)
    final chip = GwColors.light.chip;
    expect(
      find.byWidgetPredicate((w) => w is Container && (w.decoration as BoxDecoration?)?.color == chip),
      findsNothing,
    );
    // 세 층: 첫 줄 · 제목 · 마감·조건 줄
    final card = find.byType(NoticeCard).first;
    expect(find.descendant(of: card, matching: find.byType(Text)), findsNWidgets(3));
    // 화면 읽기: 머리말을 넣어 읽는다
    expect(find.bySemanticsLabel(RegExp('공모전·경진대회, 관심 분야 AI·데이터')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('채용, 전자공학과 전공')), findsOneWidget);
    semantics.dispose();
  });

  // 11/30 팀장: 포스터가 있으면 오른쪽 80 썸네일, 없거나 못 받으면 자리를 없애고 글이 폭 전체를 쓴다
  testWidgets('공고 카드 포스터 썸네일은 오른쪽에만, 못 받으면 사라짐', (tester) async {
    final e = entry('포스터 공고', deadline: '2026-10-30');
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: Scaffold(
          body: Column(
            children: [
              NoticeCard(entry: e, category: '공모전', today: today, onTap: () {}, poster: 'https://example.invalid/p.png'),
            ],
          ),
        ),
      ),
    );
    final thumb = find.byType(PosterFill);
    expect(thumb, findsOneWidget);
    expect(tester.getTopLeft(thumb).dx, greaterThan(tester.getTopRight(findText('포스터 공고')).dx));
    expect(tester.getSize(find.ancestor(of: thumb, matching: find.byType(Container)).first), const Size(80, 80));
    await tester.pumpAndSettle(); // 시험 환경의 네트워크 이미지는 실패한다
    expect(thumb, findsNothing);
  });

  testWidgets('알림톡 공고 줄은 첫 줄에 말풍선 아이콘, 게시판 공고는 아이콘 없음', (tester) async {
    final board = entry('게시판 공고', deadline: '2026-10-30');
    final kakao = RecommendationEntry(
      recommendation: board.recommendation,
      notice: NoticeSummary(
        noticeId: 'k',
        noticeVersion: 1,
        title: '알림톡 공고',
        category: 'contest',
        sourceUrl: null,
        published: null,
        applicationDeadline: day('2026-10-30'),
        deadlineNote: null,
        lifecycleStatus: 'open',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: Scaffold(
          body: Column(
            children: [
              for (final e in [board, kakao]) NoticeCard(entry: e, category: '공모전', today: today, onTap: () {}),
            ],
          ),
        ),
      ),
    );
    // 공고 탭은 상자 없는 구분선 목록이라(D-082) 말풍선 카드 모양 대신 아이콘으로만 가른다
    expect(find.byType(GwCard), findsNothing);
    NoticeCard card(String title) => tester.widget(find.ancestor(of: findText(title), matching: find.byType(NoticeCard)));
    expect(find.descendant(of: find.byWidget(card('게시판 공고')), matching: find.byType(GwIcon)), findsNothing);
    expect(find.descendant(of: find.byWidget(card('알림톡 공고')), matching: find.byType(GwIcon)), findsOneWidget);
    expect(tester.widget<GwIcon>(find.byType(GwIcon)).semanticLabel, '카카오톡 알림톡');
  });
}
