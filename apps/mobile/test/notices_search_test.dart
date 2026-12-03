import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/notices_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

/// 추천 목록 요청 횟수를 센다 (새로 고침이 실제로 다시 받는지).
class CountingRepository extends SampleNoticeRepository {
  int lists = 0;

  @override
  Future<RecommendationList> listRecommendations() {
    lists++;
    return super.listRecommendations();
  }
}

/// 샘플 공고를 [copies]배로 늘린다 (목록이 화면보다 길 때도 같은지 보려고).
class LongRepository extends SampleNoticeRepository {
  LongRepository(this.copies);

  final int copies;

  @override
  Future<RecommendationList> listRecommendations() async {
    final list = await super.listRecommendations();
    return RecommendationList(
      mode: list.mode,
      generatedAt: list.generatedAt,
      items: [
        for (var k = 0; k < copies; k++)
          for (final e in list.items)
            RecommendationEntry(
              recommendation: e.recommendation,
              notice: NoticeSummary(
                noticeId: '${e.notice.noticeId}_$k',
                noticeVersion: e.notice.noticeVersion,
                title: e.notice.title,
                category: e.notice.category,
                sourceUrl: e.notice.sourceUrl,
                published: e.notice.published,
                applicationDeadline: e.notice.applicationDeadline,
                deadlineNote: e.notice.deadlineNote,
                lifecycleStatus: e.notice.lifecycleStatus,
              ),
            ),
      ],
    );
  }
}

Future<void> pumpNotices(WidgetTester tester, SampleNoticeRepository repo) async {
  await tester.runAsync(repo.preload);
  await tester.pumpWidget(
    MaterialApp(
      theme: gwittimTheme(),
      home: Scaffold(
        body: NoticesScreen(repository: repo, openUrl: (_) async => true, today: DateTime(2026, 10, 17)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder chip(String label) => find.ancestor(of: findText(label), matching: find.byType(InkWell)).first;

void main() {
  testWidgets('학교를 고르지 않았으면 안내 한 줄 (rank-0.8)', (tester) async {
    // updateProfile은 runAsync 밖에서 부른다(안에서 만든 Future는 테스트 시계로 끝나지 않음)
    final none = SampleNoticeRepository();
    await none.updateProfile(const UserProfile(majorId: 'mjc.computer_engineering', interestIds: ['software']));
    await pumpNotices(tester, none);
    expect(findText('학교를 고르면 학교 공지도 볼 수 있습니다.'), findsOneWidget);
  });

  testWidgets('학교를 고른 학생에게는 안내 없음', (tester) async {
    final mjc = SampleNoticeRepository();
    await mjc.updateProfile(const UserProfile(universityId: 'mjc', interestIds: ['software']));
    await pumpNotices(tester, mjc);
    expect(findText('학교를 고르면 학교 공지도 볼 수 있습니다.'), findsNothing);
  });

  testWidgets('제목 아래 칩 줄이 늘 있고, 칩·검색으로 거른다 (D-026)', (tester) async {
    await pumpNotices(tester, SampleNoticeRepository());
    expect(findText('나에게 맞는 공고'), findsOneWidget);
    expect(findText('추천순'), findsOneWidget);
    expect(chip('전체').hitTestable(), findsOneWidget); // 당기지 않아도 보인다
    expect(findTextContaining('발표회'), findsOneWidget);

    // 칩이 먼저 나온다 (카드 첫 줄에도 같은 분류 글자가 있음)
    await tester.tap(chip('공모전·경진대회'));
    await tester.pumpAndSettle();
    expect(findText('3건'), findsOneWidget); // 교외 공모전 샘플 포함
    expect(findTextContaining('발표회'), findsNothing);
    expect(findTextContaining('글쓰기 공모전'), findsOneWidget);
    expect(findTextContaining('대학생 아이디어 공모전'), findsOneWidget);

    // 검색 칩 → 검색 칸 (띄어쓰기 무시)
    await tester.tap(find.bySemanticsLabel('검색')); // 검색어가 없으면 돋보기만(D-082)
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '아이디어경진');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(findText('1건'), findsOneWidget);
    expect(findTextContaining('아이디어 경진대회'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '없는말');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(findText('찾는 공고가 없습니다'), findsOneWidget);

    // 검색 닫기 → 칩 줄, '전체' → 처음 목록
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    await tester.tap(chip('전체'));
    await tester.pumpAndSettle();
    expect(findText('추천순'), findsOneWidget);
    expect(findTextContaining('발표회'), findsOneWidget);
  });

  testWidgets('당기면 새로 고침만 한다', (tester) async {
    final repo = CountingRepository();
    await pumpNotices(tester, repo);
    final before = repo.lists;
    await tester.fling(findText('나에게 맞는 공고'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(repo.lists, before + 1);
    expect(findText('나에게 맞는 공고'), findsOneWidget);
    expect(chip('전체').hitTestable(), findsOneWidget);
  });

  // 11/30 팀장: 오른쪽은 포스터 썸네일 자리라 칩을 없애고 마감·조건 상태를 제목 아래 한 줄로
  testWidgets('카드 첫 줄은 분류, 제목 아래 마감 · 조건 상태 한 줄, 칩 없음 (체크 없음)', (tester) async {
    await pumpNotices(tester, LongRepository(1));
    expect(findText('공모전·경진대회'), findsWidgets);
    final line = RegExp(r'(마감|D-\d+) · (조건 충족|확인 필요|조건 미충족)');
    expect(find.byWidgetPredicate((w) => w is RichText && line.hasMatch(w.text.toPlainText())), findsWidgets);
    expect(find.descendant(of: find.byType(NoticeCard), matching: find.byType(Pill)), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(findText('공고에 마감일 없음'), findsNothing);
  });
}
