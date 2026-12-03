import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/ui/notice_filters.dart';
import 'package:gwittim/ui/notices_screen.dart';
import 'package:gwittim/ui/theme.dart';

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

  // D-082: 검색·필터는 도구 칩(면 없이 테두리, 켜지면 cta 테두리 1.5), 전체·분류는 고르기 칩(면). 채워진 칩은 늘 하나
  group('공고 탭 칩 (D-082)', () {
    final c = GwColors.light;
    final chipList = find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal);

    /// 칩 줄(가로 목록) 안의 칩 면(Material). 도구 칩과 고르기 칩 모두 둥근 사각형 모양이다.
    Iterable<Material> chipMaterials(WidgetTester tester) => tester.widgetList<Material>(
      find.descendant(
        of: chipList,
        matching: find.byWidgetPredicate((w) => w is Material && w.shape is RoundedRectangleBorder),
      ),
    );

    Material materialOf(Finder inner) =>
        find.ancestor(of: inner, matching: find.byType(Material)).evaluate().map((e) => e.widget as Material).first;

    BorderSide sideOf(Material m) => (m.shape! as RoundedRectangleBorder).side;

    Future<void> applyInDialog(WidgetTester tester, String label) async {
      await tester.tap(chip('필터'));
      await tester.pumpAndSettle();
      final target = find.descendant(of: find.byType(NoticeFilterDialog), matching: findText(label));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      await tester.tap(find.text('적용'));
      await tester.pumpAndSettle();
    }

    testWidgets('검색어가 없으면 검색 칩은 글자 없이 돋보기만, 화면 읽기 이름은 검색', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpNotices(tester, SampleNoticeRepository());
      expect(findText('검색'), findsNothing); // 보이는 글자 없음
      expect(find.byIcon(Icons.search_rounded), findsOneWidget);
      expect(find.bySemanticsLabel('검색'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('도구 칩은 처음에 line 테두리 1(면 없음), 필터를 켜면 cta 테두리 1.5, 검색 칩은 그대로', (tester) async {
      await pumpNotices(tester, SampleNoticeRepository());
      var tool = materialOf(chip('필터'));
      expect(tool.color, Colors.transparent);
      expect(sideOf(tool).color, c.line);
      expect(sideOf(tool).width, 1);
      expect(sideOf(materialOf(find.byIcon(Icons.search_rounded))).color, c.line);

      await applyInDialog(tester, '조건 충족');
      tool = materialOf(chip('필터 1'));
      expect(tool.color, Colors.transparent); // 켜져도 면은 채우지 않는다
      expect(sideOf(tool).color, c.cta);
      expect(sideOf(tool).width, 1.5);
      expect(sideOf(materialOf(find.byIcon(Icons.search_rounded))).color, c.line);
    });

    testWidgets('정렬만 바꿔도 필터 칩이 켜진 테두리', (tester) async {
      await pumpNotices(tester, SampleNoticeRepository());
      await applyInDialog(tester, '마감 임박순');
      final tool = materialOf(find.descendant(of: chipList, matching: findText('마감 임박순')));
      expect(tool.color, Colors.transparent);
      expect(sideOf(tool).color, c.cta);
      expect(sideOf(tool).width, 1.5);
    });

    testWidgets('채워진(cta 면) 칩은 늘 하나: 처음엔 전체, 필터를 켜도 그대로, 분류를 고르면 그 분류', (tester) async {
      await pumpNotices(tester, SampleNoticeRepository());
      int filled() => chipMaterials(tester).where((m) => m.color == c.cta).length;
      expect(filled(), 1);
      expect(materialOf(chip('전체')).color, c.cta);

      await applyInDialog(tester, '조건 충족');
      expect(filled(), 1);
      expect(materialOf(chip('전체')).color, c.cta);

      final labels = tester
          .widgetList<Text>(find.descendant(of: chipList, matching: find.byType(Text)))
          .map((t) => t.data)
          .whereType<String>()
          .where((t) => t != '전체' && !t.startsWith('필터'))
          .toList();
      expect(labels, isNotEmpty);
      await tester.tap(chip(labels.first));
      await tester.pumpAndSettle();
      expect(filled(), 1);
      expect(materialOf(chip(labels.first)).color, c.cta);
      expect(materialOf(chip('전체')).color, c.chip);
    });
  });
}
