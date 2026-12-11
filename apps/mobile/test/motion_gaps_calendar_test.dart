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
    // 중간: 새 목록 줄은 반쯤 투명, 제목은 옛것이 사라지는 중(새것은 뒤 절반에 나타남)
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
    expect(find.text('2026년 10월'), findsOneWidget); // 달 이름은 옛것이 사라지는 중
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

  testWidgets('옆으로 밀어 달을 넘길 때 오른쪽 위 \'N월 마감\' 글과 달 이름이 겹쳐 보이지 않는다', (tester) async {
    await openCalendar(tester);
    double opacity(Finder f) => f.evaluate().isEmpty
        ? 0
        : tester.widget<Opacity>(find.ancestor(of: f, matching: find.byType(Opacity)).first).opacity;
    final oldHead = findTextContaining('10월 마감');
    final newHead = findTextContaining('11월 마감');
    final oldMonth = find.text('2026년 10월');
    final newMonth = find.text('2026년 11월');
    expect(oldHead, findsOneWidget);

    await tester.fling(find.byKey(const ValueKey('day-10-14')), const Offset(-300, 0), 1500);
    await tester.pump();
    var sawNew = false;
    for (var ms = 0; ms < 400; ms += 20) {
      await tester.pump(const Duration(milliseconds: 20));
      final (a, b) = (opacity(oldHead), opacity(newHead));
      final (m, n) = (opacity(oldMonth), opacity(newMonth));
      expect(a == 0 || b == 0, isTrue, reason: '$ms ms 머리: $a / $b');
      expect(m == 0 || n == 0, isTrue, reason: '$ms ms 달 이름: $m / $n');
      sawNew = sawNew || b > 0;
    }
    expect(sawNew, isTrue);
    await tester.pumpAndSettle();
    expect(oldHead, findsNothing);
    expect(newHead, findsOneWidget);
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
