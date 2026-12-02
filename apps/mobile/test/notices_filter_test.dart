import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/ui/notice_filters.dart';
import 'package:gwittim/ui/notices_screen.dart';

import 'finders.dart';
import 'notices_search_test.dart' show chip, pumpNotices;

final _today = DateTime(2026, 10, 17);

DateInfo _day(String date) =>
    DateInfo(date: date, time: null, timezone: null, precision: 'date', evidence: '');

RecommendationEntry _entry(
  String id, {
  String status = 'met',
  String? deadline,
  String? url = 'https://www.mjc.ac.kr/notice/1',
  String lifecycle = 'open',
}) => RecommendationEntry(
  recommendation: Recommendation(noticeId: id, score: null, eligibilityStatus: status, reasonCodes: const []),
  notice: NoticeSummary(
    noticeId: id,
    noticeVersion: 1,
    title: id,
    category: 'contest',
    sourceUrl: url,
    published: null,
    applicationDeadline: deadline == null ? null : _day(deadline),
    deadlineNote: null,
    lifecycleStatus: lifecycle,
  ),
);

List<String> _ids(List<RecommendationEntry> items) => [for (final e in items) e.notice.noticeId];

/// 학교 밖 공고 1건만 오는 저장소
class _OneExternal extends SampleNoticeRepository {
  @override
  Future<RecommendationList> listRecommendations() async => RecommendationList(
    mode: 'personalized',
    generatedAt: DateTime.utc(2026, 10, 17),
    items: [_entry('외부 공모전', deadline: '2026-10-20', url: 'https://www.wevity.com/x')],
  );
}

void main() {
  group('NoticeFilters.apply', () {
    final items = [
      _entry('a', status: 'needs_check', deadline: '2026-11-30'),
      _entry('b', deadline: '2026-10-20', url: 'https://www.wevity.com/x'),
      _entry('c', status: 'needs_check', url: null), // 알림톡, 마감일 없음
      _entry('d', deadline: '2026-10-20', url: 'https://www.sewu.ac.kr/n/2'),
      _entry('e', deadline: '2026-10-18', url: 'https://linkareer.com/y'),
      _entry('f', status: 'not_met', deadline: '2026-10-24'),
    ];

    test('기본값은 서버 순서 그대로', () {
      expect(_ids(const NoticeFilters().apply(items, _today)), ['a', 'b', 'c', 'd', 'e', 'f']);
      expect(const NoticeFilters().isDefault, isTrue);
    });

    test('마감 임박순: 이른 마감부터, 같은 날은 서버 순서, 마감일 없음은 뒤', () {
      final sorted = const NoticeFilters(sort: NoticeSort.deadline).apply(items, _today);
      expect(_ids(sorted), ['e', 'b', 'd', 'f', 'a', 'c']);
    });

    test('지원 조건: 충족 / 확인 필요 (미충족은 둘 다 아님)', () {
      expect(_ids(const NoticeFilters(eligibility: EligibilityFilter.met).apply(items, _today)), ['b', 'd', 'e']);
      expect(_ids(const NoticeFilters(eligibility: EligibilityFilter.needsCheck).apply(items, _today)), ['a', 'c']);
    });

    test('마감: 7일 안 / 마감일 있음 / 마감일 없음', () {
      expect(_ids(const NoticeFilters(deadline: DeadlineFilter.soon).apply(items, _today)), ['b', 'd', 'e', 'f']);
      expect(_ids(const NoticeFilters(deadline: DeadlineFilter.dated).apply(items, _today)), [
        'a',
        'b',
        'd',
        'e',
        'f',
      ]);
      expect(_ids(const NoticeFilters(deadline: DeadlineFilter.undated).apply(items, _today)), ['c']);
    });

    test('7일 안 마감은 모집 중인 공고만 (마감된 공고·지난 날짜 제외)', () {
      final more = [
        _entry('closed', deadline: '2026-10-19', lifecycle: 'closed'),
        _entry('past', deadline: '2026-10-10'),
        _entry('today', deadline: '2026-10-17'),
        _entry('day8', deadline: '2026-10-25'),
      ];
      expect(_ids(const NoticeFilters(deadline: DeadlineFilter.soon).apply(more, _today)), ['today']);
    });

    test('출처: 학교 공지 / 알림톡 / 학교 밖 (원문 주소로 가림)', () {
      expect(_ids(const NoticeFilters(source: SourceFilter.school).apply(items, _today)), ['a', 'd', 'f']);
      expect(_ids(const NoticeFilters(source: SourceFilter.kakao).apply(items, _today)), ['c']);
      expect(_ids(const NoticeFilters(source: SourceFilter.external).apply(items, _today)), ['b', 'e']);
    });

    test('여러 필터를 함께 고르면 모두 맞는 것만, 고른 수를 센다', () {
      const f = NoticeFilters(
        sort: NoticeSort.deadline,
        eligibility: EligibilityFilter.met,
        source: SourceFilter.external,
      );
      expect(f.count, 2);
      expect(_ids(f.apply(items, _today)), ['e', 'b']);
    });

    test('정렬만 바꾸면 목록을 줄이지 않는다', () {
      const f = NoticeFilters(sort: NoticeSort.deadline);
      expect(f.narrows, isFalse);
      expect(f.isDefault, isFalse);
    });
  });

  group('공고 탭 필터·정렬 화면', () {
    Future<void> openFilters(WidgetTester tester) async {
      await tester.tap(chip('필터'));
      await tester.pumpAndSettle();
      expect(findText('필터·정렬'), findsOneWidget);
    }

    Future<void> pickInDialog(WidgetTester tester, String label) async {
      // 테스트 화면(800×600)은 팝업이 낮아 아래 묶음이 스크롤 안에 있다
      final target = find.descendant(of: find.byType(NoticeFilterDialog), matching: findText(label));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    testWidgets('칩 줄에 필터 칩, 조건 충족만 고르면 그 공고만과 건수', (tester) async {
      final repo = SampleNoticeRepository();
      await pumpNotices(tester, repo);
      final all = (await tester.runAsync(repo.listRecommendations))!.items;
      final met = all.where((e) => e.recommendation.eligibilityStatus == 'met').length;

      await openFilters(tester);
      await pickInDialog(tester, '조건 충족');
      await tester.tap(find.text('적용'));
      await tester.pumpAndSettle();

      expect(findText('필터·정렬'), findsNothing);
      expect(findText('필터 1'), findsOneWidget);
      expect(findText('$met건'), findsOneWidget);
      final cards = tester.widgetList<NoticeCard>(find.byType(NoticeCard, skipOffstage: false));
      expect(cards.every((c) => c.entry.recommendation.eligibilityStatus == 'met'), isTrue);
    });

    testWidgets('마감 임박순을 고르면 제목 오른쪽이 정렬 이름', (tester) async {
      await pumpNotices(tester, SampleNoticeRepository());
      expect(findText('추천순'), findsOneWidget);
      await openFilters(tester);
      await pickInDialog(tester, '마감 임박순');
      await tester.tap(find.text('적용'));
      await tester.pumpAndSettle();
      // 제목 오른쪽과 필터 칩에 함께 보인다
      expect(findText('마감 임박순'), findsNWidgets(2));
      expect(findText('추천순'), findsNothing);
    });

    testWidgets('닫기는 바꾸지 않고, 초기화하면 처음 목록', (tester) async {
      await pumpNotices(tester, SampleNoticeRepository());
      await openFilters(tester);
      await pickInDialog(tester, '학교 밖');
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(findText('추천순'), findsOneWidget);
      expect(findText('필터 1'), findsNothing);

      await openFilters(tester);
      await pickInDialog(tester, '학교 밖');
      await tester.tap(find.text('적용'));
      await tester.pumpAndSettle();
      expect(findText('필터 1'), findsOneWidget);

      await tester.tap(chip('필터 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('초기화'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('적용'));
      await tester.pumpAndSettle();
      expect(findText('추천순'), findsOneWidget);
      expect(chip('필터'), findsOneWidget);
    });

    testWidgets('필터로 다 걸러지면 안내와 필터 초기화 버튼', (tester) async {
      await pumpNotices(tester, _OneExternal());
      await openFilters(tester);
      await pickInDialog(tester, '카카오톡 알림톡');
      await tester.tap(find.text('적용'));
      await tester.pumpAndSettle();
      expect(findText('조건에 맞는 공고가 없습니다'), findsOneWidget);
      expect(findText('0건'), findsOneWidget);
      // 학교 밖 찾기 입구는 그대로 (빈 화면 버튼이 필터 초기화라서)
      expect(findTextContaining('학교 밖 기회 찾기'), findsOneWidget);
      await tester.tap(find.text('필터 초기화'));
      await tester.pumpAndSettle();
      expect(findText('추천순'), findsOneWidget);
      expect(find.byType(NoticeCard), findsOneWidget);
    });
  });
}
