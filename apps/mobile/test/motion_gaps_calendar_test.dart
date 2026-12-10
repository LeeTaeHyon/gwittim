import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';

import 'finders.dart';

// motion-gaps-1211: 달력 화면의 '툭 바뀌던 곳'(고른 날 목록, 달 넘기기)의 움직임
final today = DateTime(2026, 10, 17);
const projectTitle = '[합성 샘플] 컴퓨터공학과 프로젝트 발표회 참가자 모집';

Future<void> openCalendar(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = SampleNoticeRepository();
  await tester.runAsync(repo.preload);
  await tester.pumpWidget(
    GwittimApp(
      repository: repo,
      openUrl: (_) async => true,
      today: today,
      briefingStore: MemoryBriefingStore(alwaysShown: true),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('달력'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('날짜를 누르면 새 목록이 흐려진 채 나타나고 제목이 서로 바뀐다', (tester) async {
    await openCalendar(tester);
    expect(find.text('10월 17일(토) 마감'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('day-10-30')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    // 중간: 새 목록 줄은 반쯤 투명, 제목은 옛것과 새것이 함께 보임
    final fades = find
        .ancestor(of: findText(projectTitle), matching: find.byType(FadeTransition))
        .evaluate()
        .map((e) => (e.widget as FadeTransition).opacity.value);
    expect(fades.any((v) => v > 0 && v < 1), isTrue);
    expect(find.text('10월 30일(금) 마감'), findsOneWidget);
    expect(find.text('10월 17일(토) 마감'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('10월 17일(토) 마감'), findsNothing);
    expect(findText(projectTitle), findsOneWidget);
  });

  testWidgets('달을 옮기면 새 격자만 오른쪽에서 밀려 들어오고 옛 격자는 바로 사라진다', (tester) async {
    await openCalendar(tester);
    final before = tester.getCenter(find.byKey(const ValueKey('day-10-17'))).dx;

    await tester.tap(find.byTooltip('다음 달'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const ValueKey('day-10-30')), findsNothing);
    final during = tester.getCenter(find.byKey(const ValueKey('day-11-14'))).dx;
    expect(find.text('2026년 10월'), findsOneWidget); // 달 이름은 옛것이 흐려지는 중
    expect(find.text('2026년 11월'), findsOneWidget);

    await tester.pumpAndSettle();
    final after = tester.getCenter(find.byKey(const ValueKey('day-11-14'))).dx;
    expect(after, closeTo(before, 0.5)); // 같은 요일(토) 칸 자리
    expect(during, greaterThan(after + 5)); // 아직 오른쪽에 있다
    expect(find.text('2026년 10월'), findsNothing);

    // 이전 달로 가면 반대편(왼쪽)에서 온다
    await tester.tap(find.byTooltip('이전 달'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getCenter(find.byKey(const ValueKey('day-10-17'))).dx, lessThan(before - 5));
    await tester.pumpAndSettle();
  });

  testWidgets('애니메이션 줄이기: 달·날짜가 바로 바뀜', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await openCalendar(tester);
    final before = tester.getCenter(find.byKey(const ValueKey('day-10-17'))).dx;

    await tester.tap(find.byKey(const ValueKey('day-10-30')));
    await tester.pump();
    expect(find.text('10월 30일(금) 마감'), findsOneWidget);
    expect(find.text('10월 17일(토) 마감'), findsNothing);
    expect(findText(projectTitle), findsOneWidget);

    await tester.tap(find.byTooltip('다음 달'));
    await tester.pump();
    expect(find.text('2026년 11월'), findsOneWidget);
    expect(find.text('2026년 10월'), findsNothing);
    expect(tester.getCenter(find.byKey(const ValueKey('day-11-14'))).dx, closeTo(before, 0.5));
  });
}
