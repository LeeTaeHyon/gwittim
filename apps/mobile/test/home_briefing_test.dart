import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'package:gwittim/ui/home_widgets.dart';
import 'package:gwittim/ui/notices_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

final today = DateTime(2026, 10, 17);

DateInfo day(String date) => DateInfo(date: date, time: null, timezone: null, precision: 'date', evidence: date);

NoticeSummary summary(
  String id, {
  String? deadline,
  String category = 'contest',
  String? published,
  String? sourceUrl = 'https://example.invalid/x',
  String lifecycle = 'open',
}) => NoticeSummary(
  noticeId: id,
  noticeVersion: 1,
  title: id,
  category: category,
  sourceUrl: sourceUrl,
  published: published == null ? null : day(published),
  applicationDeadline: deadline == null ? null : day(deadline),
  deadlineNote: null,
  lifecycleStatus: lifecycle,
);

RecommendationEntry entry(
  String id, {
  String? deadline,
  List<String> reasons = const [],
  String status = 'needs_check',
  String category = 'contest',
  String? published,
  String? sourceUrl = 'https://example.invalid/x',
  String lifecycle = 'open',
}) => RecommendationEntry(
  recommendation: Recommendation(noticeId: id, score: null, eligibilityStatus: status, reasonCodes: reasons),
  notice: summary(
    id,
    deadline: deadline,
    category: category,
    published: published,
    sourceUrl: sourceUrl,
    lifecycle: lifecycle,
  ),
);

/// 저장한 공고. [was]를 주지 않으면 저장 뒤 마감이 바뀌지 않은 공고다.
SavedEntry savedOne(String id, {String? deadline, String? was}) => SavedEntry(
  saved: SavedNotice(
    noticeId: id,
    savedAt: today,
    savedNoticeVersion: 1,
    savedDeadlineSnapshot: (was ?? deadline) == null ? null : day(was ?? deadline!),
  ),
  notice: summary(id, deadline: deadline),
);

RecommendationList list(List<RecommendationEntry> items, {bool personalized = true}) =>
    RecommendationList(mode: personalized ? 'personalized' : 'latest', items: items, generatedAt: today);

const interest = ['interest_match'];

Future<SampleNoticeRepository> loaded(WidgetTester tester) async {
  final repo = SampleNoticeRepository();
  await tester.runAsync(repo.preload);
  return repo;
}

void reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

void bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// 추천 목록·저장 목록만 바꿔 끼운 샘플 저장소. 프로필은 샘플 그대로(맞춤이면 컴퓨터공학과, 최신 모드면 없음).
class ListRepo extends SampleNoticeRepository {
  ListRepo(this.items, {this.saved = const [], super.personalized});

  final List<RecommendationEntry> items;
  final List<SavedEntry> saved;

  @override
  Future<RecommendationList> listRecommendations() async => list(items, personalized: personalized);

  @override
  Future<List<SavedEntry>> listSaved() async => saved;
}

/// 언제 '연 것'으로 기록했는지 남기는 저장소. 처음부터 오늘 연 것으로 답해 도착 장면이 뜨지 않는다.
class _RecordingStore extends MemoryBriefingStore {
  _RecordingStore() : super(alwaysShown: true);

  final marked = <DateTime>[];

  @override
  Future<void> markShown(DateTime day) {
    marked.add(day);
    return super.markShown(day);
  }
}

Future<void> pumpApp(WidgetTester tester, BriefingStore store) async {
  await tester.pumpWidget(
    GwittimApp(repository: await loaded(tester), openUrl: (_) async => true, today: today, briefingStore: store),
  );
}

Future<void> pumpHome(WidgetTester tester, ListRepo repo, {BriefingStore? store}) async {
  await tester.runAsync(repo.preload);
  await tester.pumpWidget(const SizedBox()); // 같은 테스트에서 다시 부르면 홈을 새로 만든다
  await tester.pumpWidget(
    GwittimApp(
      repository: repo,
      openUrl: (_) async => true,
      today: today,
      briefingStore: store ?? MemoryBriefingStore(alwaysShown: true),
    ),
  );
  await tester.pumpAndSettle();
}

/// 홈 줄에서 [title] 공고의 메타 줄(제목 바로 아래 글)
Finder metaOf(String title) => find.descendant(
  of: find.ancestor(of: findText(title), matching: find.byType(Column)).first,
  matching: find.byWidgetPredicate((w) => w is Text && w.textSpan != null && w.data == null),
);

String plain(WidgetTester tester, Finder f) =>
    tester.widget<Text>(f).textSpan!.toPlainText().replaceAll('⁠', '').replaceAll(' ', ' ');

/// 화면에 그려진 대로 줄마다 나눈 글(보이지 않는 문자는 빼고, 줄바꿈 없는 공백은 일반 공백으로).
List<String> visualLines(WidgetTester tester, Finder text) {
  final p = tester.renderObject<RenderParagraph>(find.descendant(of: text, matching: find.byType(RichText)));
  final s = p.text.toPlainText();
  final lines = <double, StringBuffer>{};
  double? top;
  for (var i = 0; i < s.length; i++) {
    final boxes = p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1));
    if (boxes.isNotEmpty) top = boxes.first.top;
    if (top != null) lines.putIfAbsent(top, StringBuffer.new).write(s[i]);
  }
  return [for (final b in lines.values) b.toString().replaceAll('⁠', '').replaceAll(' ', ' ').trim()];
}

/// 360 폭 폰, 기기 글자 크기 [scale]배 (앱 안에서는 1.3배까지만 커진다)
void phone360(WidgetTester tester, double scale) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  group('겹치지 않는 공고 수와 숫자 칸', () {
    /// 앱과 같은 순서로 홈 구성 → 브리핑 (D-051)
    Briefing brief(List<RecommendationEntry> items, List<SavedEntry> saved) =>
        buildBriefing(buildHomeSections(list(items), saved, today), list(items), today);

    test('같은 공고가 여러 소식에 있어도 한 건으로 센다', () {
      final b = brief(
        [
          entry('겹침', deadline: '2026-10-17', reasons: interest, published: '2026-10-16'),
          entry('임박', deadline: '2026-10-21', reasons: interest), // 7일 안이지만 오늘 마감이 아니라 소식이 아니다
          entry('직무', reasons: ['role_match']), // 진로 관련 기회 소식은 없앰
          entry('관련없음', deadline: '2026-10-17'), // 맞춤 추천이라 오늘 마감 후보가 아니다
        ],
        [savedOne('겹침', deadline: '2026-10-17'), savedOne('바뀜', deadline: '2026-10-25', was: '2026-10-22')],
      );
      expect(b.dueToday.map((r) => r.id), ['겹침']);
      expect(b.fresh.map((e) => e.notice.noticeId), ['겹침']);
      expect(b.changed.map((e) => e.notice.noticeId), ['바뀜']);
      // 겹침, 바뀜 (소식별 합 3건이 아니라 2건)
      expect(distinctNoticeCount(b), 2);
    });

    test('졸업생 진로 추천은 수에는 넣고 숫자 칸에는 넣지 않는다', () {
      final e = entry('추천', deadline: '2026-10-20', reasons: ['major_prior_match']);
      final b = Briefing(majorPick: e);
      expect(distinctNoticeCount(b), 1);
      expect(briefingStats(b), isEmpty);
    });

    test('칸은 오늘 마감 → 신청 시작 → 마감 변경 → 새 공고, 0건은 빼고 넷 모두 (홈 새 소식 합과 맞게)', () {
      final one = entry('a', deadline: '2026-10-20', reasons: interest);
      final s = savedOne('s', deadline: '2026-10-17');
      final b = Briefing(
        dueToday: [HomeRow(notice: s.notice, saved: s)],
        startToday: [savedOne('t', deadline: '2026-10-30')],
        changed: [savedOne('c', deadline: '2026-10-25', was: '2026-10-22')],
        fresh: [one, entry('b', reasons: interest)],
      );
      expect([for (final s in briefingStats(b)) (s.kind, s.count)], [
        (BriefingStatKind.dueToday, 1),
        (BriefingStatKind.startToday, 1),
        (BriefingStatKind.changed, 1),
        (BriefingStatKind.fresh, 2),
      ]);
      // 오늘 마감이 0건이면 그 칸만 빠진다
      final c = Briefing(fresh: [one], changed: b.changed);
      expect([for (final s in briefingStats(c)) s.kind], [BriefingStatKind.changed, BriefingStatKind.fresh]);
    });

    testWidgets('머리의 숫자 칸: 0건 칸이 없고 이름과 N건, 마감 임박·저장 곧 마감·진로 관련 칸은 없다', (tester) async {
      final s = savedOne('s', deadline: '2026-10-17');
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: BriefingScreen(
            briefing: Briefing(
              dueToday: [HomeRow(notice: s.notice, saved: s), HomeRow(notice: summary('t', deadline: '2026-10-17'))],
              fresh: [entry('n', reasons: interest)],
            ),
            today: today,
            onOpenNotice: (_, _) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder inRow(String text) => find.descendant(of: find.byType(BriefingStatRow), matching: find.text(text));
      expect(inRow('오늘 마감'), findsOneWidget);
      expect(inRow('새 공고'), findsOneWidget);
      expect(inRow('2건'), findsOneWidget);
      expect(inRow('1건'), findsOneWidget);
      for (final gone in ['신청 시작', '마감 변경', '마감 임박', '저장 곧 마감', '진로 관련']) {
        expect(inRow(gone), findsNothing, reason: gone);
      }
      // 카드 순서: 오늘 마감 → 새 공고 (D-051)
      expect(
        tester.getTopLeft(find.textContaining('오늘 신청이 마감되는')).dy,
        lessThan(tester.getTopLeft(find.textContaining('최근 3일 안에 올라온')).dy),
      );
    });
  });

  group('홈 구성 계산 (D-067)', () {
    HomeSections build(
      List<RecommendationEntry> items, {
      List<SavedEntry> saved = const [],
      bool personalized = true,
      MajorPickState picks = const MajorPickState(),
    }) => buildHomeSections(
      list(items, personalized: personalized),
      saved,
      today,
      picks: picks,
      majorId: 'm',
    );

    List<String> ids(List<HomeRow> rows) => [for (final r in rows) r.id];

    test('저장한 공고는 지금 할 일로 가고, 이번 주·새 맞춤·그 밖의 맞춤 구역에는 나오지 않는다(홈에 한 번만)', () {
      final h = build(
        [
          entry('겹침', deadline: '2026-10-19', reasons: interest, published: '2026-10-16'),
          entry('새것', deadline: '2026-11-20', reasons: interest, published: '2026-10-17'),
          entry('먼 것', deadline: '2026-11-30', reasons: ['role_match']),
        ],
        saved: [savedOne('겹침', deadline: '2026-10-19')],
      );
      expect(ids(h.now), ['겹침']);
      expect(h.week, isEmpty);
      expect(h.next, isNull);
      expect(ids(h.fresh), ['새것']);
      expect(ids(h.later), ['먼 것']);
      expect(h.rowIds, ['겹침', '새것', '먼 것']);
      expect(h.rowIds.toSet(), hasLength(h.rowIds.length));
      final row = h.now.single;
      expect(row.saved, isNotNull); // 저장 정보와 추천 정보를 함께 담는다
      expect(row.recommendation, isNotNull);
      expect(row.fresh, isTrue);
    });

    test('이번 주 맞춤 기회: 7일 안만, 마감순, 같은 날이면 추천 순서. 저장한 공고는 지금 할 일로', () {
      final h = build(
        [
          entry('8일', deadline: '2026-10-25', reasons: interest),
          entry('같은 날 앞', deadline: '2026-10-20', reasons: interest),
          entry('같은 날 뒤', deadline: '2026-10-20', reasons: interest),
          entry('오늘', deadline: '2026-10-17', reasons: interest),
          entry('7일', deadline: '2026-10-24', reasons: interest),
          entry('6일', deadline: '2026-10-23', reasons: interest),
          entry('관련 없음', deadline: '2026-10-18'), // 맞춤 추천이면 관련 공고만 후보
        ],
        saved: [
          savedOne('저장만', deadline: '2026-10-20'), // 추천 목록에 없는 저장 공고
          savedOne('같은 날 뒤', deadline: '2026-10-20'),
        ],
      );
      expect(ids(h.week), ['오늘', '같은 날 앞', '6일', '7일']);
      expect(ids(h.now), ['저장만', '같은 날 뒤']); // 같은 날·같은 상태·같은 저장 시각이면 목록 순서
      expect(h.next, isNull);
      expect(h.now.firstWhere((r) => r.id == '저장만').recommendation, isNull);
    });

    test('가로 목록은 최대 10장이고 넘치면 더 보기 카드가 붙는다', () {
      final items = [for (var i = 0; i < 12; i++) entry('임박 $i', deadline: '2026-10-${17 + (i % 7)}', reasons: interest)];
      final h = build(items);
      expect(h.week, hasLength(12));
      expect(h.weekShown, hasLength(homeWeekMax));
      expect(h.weekHasMore, isTrue);
      expect(build(items.take(10).toList()).weekHasMore, isFalse);
    });

    test('졸업생 진로 추천도 7일 안이면 이번 주 구역에, 관심 없다고 한 공고는 빼고 (D-021)', () {
      final items = [
        entry('통계', deadline: '2026-10-19', reasons: ['major_prior_match']),
        entry('통계 싫음', deadline: '2026-10-18', reasons: ['major_prior_match']),
      ];
      final declined = const MajorPickState().answer('통계 싫음', false, 'm', today);
      final h = build(items, picks: declined);
      expect(ids(h.week), ['통계']);
      expect(h.week.single.majorPick, isTrue);
    });

    test('7일 안이 없으면 8~14일 안 가장 가까운 1건이 다음 마감, 그것도 없으면 둘 다 비어 문구 카드', () {
      final next = build([
        entry('15일', deadline: '2026-11-01', reasons: interest),
        entry('13일', deadline: '2026-10-30', reasons: interest),
        entry('9일', deadline: '2026-10-26', reasons: interest),
      ]);
      expect(next.next?.id, '9일');
      expect(next.week, isEmpty);
      expect(next.weekEmpty, isFalse);

      final none = build([entry('15일', deadline: '2026-11-01', reasons: interest)]);
      expect(none.next, isNull);
      expect(none.weekEmpty, isTrue);
    });

    test('가로 목록에 있는 공고는 새 맞춤 공고에서 빠지고, 새 맞춤 공고는 3건까지 추천 순서대로', () {
      final h = build([
        entry('새 임박', deadline: '2026-10-18', reasons: interest, published: '2026-10-17'),
        entry('새 먼 것', deadline: '2026-11-20', reasons: interest, published: '2026-10-15'),
        entry('오래된 것', deadline: '2026-11-20', reasons: interest, published: '2026-10-14'),
        entry('관련 없는 새것', published: '2026-10-17'),
      ]);
      expect(ids(h.week), ['새 임박']);
      expect(h.week.single.fresh, isTrue);
      expect(ids(h.fresh), ['새 먼 것']);

      final many = build([for (var i = 1; i <= 5; i++) entry('새$i', reasons: interest, published: '2026-10-16')]);
      expect(ids(many.fresh), ['새1', '새2', '새3']);
      expect(many.nudge.fresh, 5); // 새 소식 숫자는 전체 수
    });

    test('그 밖의 맞춤 공고에는 7일 안 후보(화면 밖 포함)와 관련 이유 없는 공고가 없다', () {
      final h = build([
        for (var i = 1; i <= 12; i++) entry('임박$i', deadline: '2026-10-${17 + (i % 7)}', reasons: interest),
        entry('관련 없음', deadline: '2026-12-01'),
        entry('통계', deadline: '2026-12-01', reasons: ['major_prior_match']),
        entry('먼 것', deadline: '2026-12-01', reasons: ['major_match']),
        entry('마감일 없음', reasons: ['role_match']),
      ]);
      expect(h.week, hasLength(12));
      expect(ids(h.later), ['먼 것', '마감일 없음']);
    });

    test('관련 공고가 없으면 그 밖의 맞춤 공고를 채우지 않는다', () {
      final h = build([entry('관련 없음', deadline: '2026-12-01'), entry('또', deadline: '2026-12-02')]);
      expect(h.later, isEmpty);
      expect(h.fresh, isEmpty);
    });

    test('마감일이 없거나 모집 중이 아닌 공고는 이번 주 구역에 없다', () {
      final h = build([
        entry('선착순', reasons: interest),
        entry('마감됨', deadline: '2026-10-18', reasons: interest, lifecycle: 'closed'),
        entry('미상', deadline: '2026-10-18', reasons: interest, lifecycle: 'unknown'),
        entry('지난 마감', deadline: '2026-10-16', reasons: interest),
      ]);
      expect(h.week, isEmpty);
      expect(h.next, isNull);
    });

    test('최신 모드: 새 맞춤·그 밖의 맞춤 구역 없이 목록 전체가 후보, 오늘 마감 숫자는 가로 목록과 지금 할 일을 센다', () {
      final h = build(
        [
          for (var i = 0; i < 5; i++) entry('최신$i', deadline: '2026-10-${17 + i}', published: '2026-10-17'),
          entry('먼 것', deadline: '2026-12-01'),
        ],
        saved: [savedOne('저장 오늘', deadline: '2026-10-17')],
        personalized: false,
      );
      expect(h.personalized, isFalse);
      expect(h.week, hasLength(5));
      expect(ids(h.now), ['저장 오늘']);
      expect(h.fresh, isEmpty);
      expect(h.later, isEmpty);
      expect(h.nudge.dueToday, 2); // 저장 오늘 + 최신0
      expect(h.nudge.fresh, 0);
    });

    test('브리핑 숫자: 오늘 마감은 지금 할 일·이번 주 구역의 오늘 마감(졸업생 진로 추천 포함), 새 소식은 세 내역의 합', () {
      final items = [
        entry('오늘 관련', deadline: '2026-10-17', reasons: interest),
        entry('오늘 통계', deadline: '2026-10-17', reasons: ['major_prior_match']),
        entry('오늘 무관', deadline: '2026-10-17'), // 맞춤 추천이라 후보가 아니다
        entry('새것', reasons: ['role_match'], published: '2026-10-16'),
      ];
      final saved = [
        savedOne('오늘 관련', deadline: '2026-10-17'),
        savedOne('저장 오늘', deadline: '2026-10-17'),
        savedOne('바뀜', deadline: '2026-10-30', was: '2026-10-28'),
      ];
      final h = build(items, saved: saved);
      expect(h.nudge.dueToday, 3); // 저장 둘 + 졸업생 진로 추천
      expect(h.nudge.changed, 1);
      expect(h.nudge.startToday, 0);
      expect(h.nudge.fresh, 1);
      expect(h.nudge.news, 2);
      // 같은 날 다시 불러도 같다(앱을 다시 열었다고 줄지 않는다)
      final again = build(items, saved: saved);
      expect((again.nudge.dueToday, again.nudge.news), (3, 2));
      // 숫자가 있으면 브리핑도 비어 있지 않고, 브리핑 목록 길이가 숫자와 같다(D-051)
      final b = buildBriefing(h, list(items), today, majorId: 'm');
      expect(b.isEmpty, isFalse);
      expect(b.dueToday.length, h.nudge.dueToday);
      expect(b.startToday.length + b.changed.length + b.fresh.length, h.nudge.news);

      final quiet = build([entry('먼 것', deadline: '2026-10-22', reasons: interest)]);
      expect((quiet.nudge.dueToday, quiet.nudge.news), (0, 0));
    });

    test('추천 이유 표기: 하나면 낱말 그대로, 둘 이상이면 줄여 잇는다', () {
      Recommendation rec(List<String> codes) =>
          Recommendation(noticeId: 'x', score: null, eligibilityStatus: 'met', reasonCodes: codes);
      expect(homeReason(rec(['interest_match']), personalized: true), '관심 분야');
      expect(homeReason(rec(['role_match', 'deadline_timing']), personalized: true), '희망 직무');
      expect(homeReason(rec(['major_match']), personalized: true), '전공');
      expect(homeReason(rec(['major_match', 'interest_match']), personalized: true), '관심·전공');
      expect(homeReason(rec(['role_match', 'major_match']), personalized: true), '직무·전공');
      expect(homeReason(rec(['interest_match', 'role_match']), personalized: true), '관심·직무');
      expect(
        homeReason(rec(['interest_match', 'role_match', 'major_match', 'major_prior_match']), personalized: true),
        '관심·직무·전공',
      );
      expect(homeReason(rec(['major_prior_match']), personalized: true), '');
      expect(homeReason(rec(['interest_match']), personalized: false), '');
      expect(homeReason(null, personalized: true), '');
    });
  });

  group('브리핑 한 줄과 도착 장면', () {
    testWidgets('도착 장면 뒤 브리핑을 닫으면 홈에 말풍선, 오늘 연 것으로 기록', (tester) async {
      final store = MemoryBriefingStore();
      await pumpApp(tester, store);
      await tester.pumpAndSettle();
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(findTextContaining('새 소식'), findsOneWidget); // 샘플: 브리핑 한 줄(오늘 마감·새 소식 숫자)
      expect(find.text('오늘의 귀띔'), findsOneWidget);
      expect(await store.shownOn(today), isTrue);
    });

    testWidgets('도착 장면: 말풍선 → 날짜 → 확인할 공고 N건 → 사라진 뒤 브리핑, 화면 읽기 이름', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, MemoryBriefingStore());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final scene = find.byWidgetPredicate(
        (w) => w is Semantics && (w.properties.label ?? '').startsWith('오늘의 귀띔 도착, 확인할 공고 '),
      );
      expect(scene, findsOneWidget);
      expect(findTextContaining('· 오늘의 귀띔'), findsOneWidget);
      expect(find.text('10월 17일 토요일 · 오늘의 귀띔'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2600)); // 장면이 거의 끝남
      await tester.pump(const Duration(milliseconds: 300));
      expect(scene, findsNothing);
      expect(find.byType(BriefingScreen), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('주요 소식'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('도착 장면의 확인할 공고 N건, 브리핑 머리 숫자, 홈 한 줄이 같은 목록에서 나온다 (D-051)', (tester) async {
      final semantics = tester.ensureSemantics();
      final repo = ListRepo(
        [
          entry('오늘 가', deadline: '2026-10-17', reasons: interest),
          entry('오늘 나', deadline: '2026-10-17', reasons: interest, published: '2026-10-17'), // 오늘 마감이면서 새 공고
          entry('새것', reasons: interest, published: '2026-10-16'),
          entry('사흘 뒤', deadline: '2026-10-20', reasons: interest), // 7일 안이지만 소식이 아니다
        ],
        saved: [savedOne('오늘 가', deadline: '2026-10-17'), savedOne('바뀜', deadline: '2026-10-30', was: '2026-10-28')],
      );
      await tester.runAsync(repo.preload);
      await tester.pumpWidget(
        GwittimApp(repository: repo, openUrl: (_) async => true, today: today, briefingStore: MemoryBriefingStore()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // 오늘 가·오늘 나·바뀜·새것 (소식별 합 5건이 아니라 4건)
      expect(
        find.byWidgetPredicate((w) => w is Semantics && w.properties.label == '오늘의 귀띔 도착, 확인할 공고 4건'),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      Finder inRow(String text) => find.descendant(of: find.byType(BriefingStatRow), matching: find.text(text));
      expect(inRow('오늘 마감'), findsOneWidget);
      expect(inRow('마감 변경'), findsOneWidget);
      expect(inRow('새 공고'), findsOneWidget);
      expect(inRow('2건'), findsNWidgets(2)); // 오늘 마감 2, 새 공고 2
      expect(inRow('1건'), findsOneWidget); // 마감 변경 1
      await tester.tap(find.byTooltip('브리핑 닫기'));
      await tester.pumpAndSettle();
      expect(findText('오늘 마감 2건 · 새 소식 3건'), findsOneWidget); // 새 소식 = 마감 변경 1 + 새 공고 2
      semantics.dispose();
    });

    testWidgets('장면 아무 곳이나 누르면 바로 브리핑', (tester) async {
    tester.view.physicalSize = const Size(411, 891); // 기본 시험 화면(800폭)은 최대 너비(D-064)를 넘어 폰 너비로 고정
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
      await pumpApp(tester, MemoryBriefingStore());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(findTextContaining('· 오늘의 귀띔'), findsOneWidget);
      await tester.tapAt(const Offset(40, 300));
      await tester.pump();
      expect(findTextContaining('· 오늘의 귀띔'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('주요 소식'), findsOneWidget);
    });

    testWidgets('애니메이션 줄이기면 장면 없이 바로 브리핑', (tester) async {
      reduceMotion(tester);
      await pumpApp(tester, MemoryBriefingStore());
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(findTextContaining('· 오늘의 귀띔'), findsNothing);
      expect(find.byType(BriefingScreen), findsOneWidget);
      expect(find.text('주요 소식'), findsOneWidget);
    });

    testWidgets('브리핑 한 줄: 오늘 마감과 새 소식 숫자, 오늘 마감 숫자만 urgent, 화면 읽기 이름', (tester) async {
      bigScreen(tester);
      final semantics = tester.ensureSemantics();
      await pumpHome(
        tester,
        ListRepo(
          [
            entry('오늘 하나', deadline: '2026-10-17', reasons: interest),
            entry('오늘 둘', deadline: '2026-10-17', reasons: ['role_match'], published: '2026-10-16'),
            entry('새것', deadline: '2026-11-20', reasons: interest, published: '2026-10-15'),
          ],
          saved: [savedOne('바뀜', deadline: '2026-11-30', was: '2026-11-25')],
        ),
      );
      final line = findText('오늘 마감 2건 · 새 소식 3건'); // 새 소식 = 마감 변경 1 + 새 맞춤 공고 2
      expect(line, findsOneWidget);
      expect(find.bySemanticsLabel('오늘의 귀띔, 오늘 마감 2건, 새 소식 3건, 브리핑 열기'), findsOneWidget);
      final colors = <String, Color?>{};
      tester.widget<Text>(line).textSpan!.visitChildren((s) {
        if (s is TextSpan && s.text != null && RegExp(r'^\d+건$').hasMatch(s.text!)) colors[s.text!] = s.style?.color;
        return true;
      });
      expect(colors['2건'], GwColors.light.urgent);
      expect(colors['3건'], isNull);
      // 캡슐: card 면, 알약 모양, 누르는 영역 48
      final face = tester.widget<Material>(find.ancestor(of: line, matching: find.byType(Material)).first);
      expect(face.color, GwColors.light.card);
      expect(face.shape, isA<StadiumBorder>());
      expect(find.text('오늘의 귀띔'), findsOneWidget);
      expect(
        tester.getSize(find.ancestor(of: line, matching: find.byType(GestureDetector)).first).height,
        greaterThanOrEqualTo(48),
      );
      semantics.dispose();
    });

    testWidgets('숫자가 0이면 "오늘 마감 없음", "새 소식 없음"', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpHome(tester, ListRepo([entry('먼 것', deadline: '2026-10-22', reasons: interest)]));
      expect(findText('오늘 마감 없음 · 새 소식 없음'), findsOneWidget);
      // 7일 안 마감만 있으면 달라진 것이 없어 브리핑이 비고, 한 줄은 버튼이 아니다(D-051: 마감 임박 소식 없음)
      expect(find.bySemanticsLabel('오늘의 귀띔, 오늘 마감 없음, 새 소식 없음'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('브리핑 열기')), findsNothing);
      semantics.dispose();
    });

    testWidgets('브리핑이 비어 있으면 화살표 없이 글로만(버튼 아님)', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpHome(tester, ListRepo(const []));
      expect(findText('오늘 마감 없음 · 새 소식 없음'), findsOneWidget);
      expect(find.bySemanticsLabel('오늘의 귀띔, 오늘 마감 없음, 새 소식 없음'), findsOneWidget);
      expect(find.descendant(of: find.byType(HomeBriefCapsule), matching: find.byIcon(Icons.chevron_right_rounded)), findsNothing);
      semantics.dispose();
    });

    testWidgets('한 줄을 누르면 도착 장면 없이 브리핑이 열리고, 연 것으로 기록', (tester) async {
      final store = _RecordingStore();
      await pumpHome(
        tester,
        ListRepo([entry('새것', reasons: interest, published: '2026-10-17')]),
        store: store,
      );
      expect(store.marked, isEmpty);
      await tester.tap(find.byType(HomeBriefCapsule));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(BriefingScreen), findsOneWidget);
      expect(findTextContaining('· 오늘의 귀띔'), findsNothing);
      expect(store.marked, [today]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(findText('오늘 마감 없음 · 새 소식 1건'), findsOneWidget); // 닫아도 숫자는 그대로
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('폭 360·기기 글자 $scale배에서 브리핑 한 줄이 넘치지 않는다', (tester) async {
        phone360(tester, scale);
        await pumpHome(
          tester,
          ListRepo([
            entry('오늘 하나', deadline: '2026-10-17', reasons: interest),
            entry('새것', reasons: interest, published: '2026-10-17'),
          ]),
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(HomeBriefCapsule), findsOneWidget);
      });
    }

    testWidgets('공고 탭 카드는 상태 원·칩 없이 글 줄, 포스터가 없으면 썸네일도 분류 아이콘도 없음 (11/30)', (tester) async {
      bigScreen(tester);
      await pumpApp(tester, MemoryBriefingStore(alwaysShown: true));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(HomeScreen), matching: find.byType(NoticeCard)), findsNothing);
      await tester.tap(find.text('공고'));
      await tester.pumpAndSettle();
      final tabCards = find.descendant(of: find.byType(NoticesScreen), matching: find.byType(NoticeCard));
      expect(tabCards, findsWidgets);
      expect(find.descendant(of: tabCards, matching: find.byType(EligibilityDot)), findsNothing);
      expect(find.descendant(of: tabCards, matching: find.byIcon(Icons.emoji_events_rounded)), findsNothing);
      expect(find.descendant(of: tabCards, matching: find.byType(Pill)), findsNothing);
      expect(find.descendant(of: tabCards, matching: find.byType(PosterFill)), findsNothing);
    });
  });

  testWidgets('글꼴 2배에서 섹션 제목이 어절 중간에서 끊기지 않고 오른쪽 글이 아랫줄로 간다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3; // 폭 360
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: MediaQuery(
          data: const MediaQueryData(size: Size(360, 800), textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SectionTitle('다가오는 마감', trailing: Text('맞춤 공고 · 앞으로 2주')),
            ),
          ),
        ),
      ),
    );
    final title = tester.getRect(find.text('다가오는 마감'));
    final trailing = tester.getRect(find.text('맞춤 공고 · 앞으로 2주'));
    expect(title.height, lessThan(19 * 2 * 1.6)); // 한 줄
    expect(trailing.top, greaterThanOrEqualTo(title.bottom - 1)); // 아랫줄
  });
}
