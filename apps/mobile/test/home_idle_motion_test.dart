// 홈 대기 움직임 (D-097, idle-home-motion-1211-spec): 손을 뗀 뒤 5초가 지나면 주 카드 줄을 3초마다 한 칸씩 넘기고
// (끝에서 처음으로 되감음), 6초마다 머리줄 로고가 무언가 보내면 '오늘의 귀띔' 배지가 받은 듯 튄다.
// 박자: T 로고(560ms)·T+0.33초 배지(480ms), T+1.5초 카드, T+4.5초 카드, T+6초 로고·배지 …
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/home_idle_motion.dart';
import 'package:gwittim/ui/home_screen.dart';
import 'package:gwittim/ui/home_sections.dart';
import 'package:gwittim/ui/home_widgets.dart';
import 'package:gwittim/ui/theme.dart';

import 'case_fakes.dart';

final today = DateTime(2026, 11, 30, 12);

const stride = homeCoverWidth + homeCoverGap; // 248

RecommendationEntry rel(NoticeSummary n) => RecommendationEntry(
  recommendation: Recommendation(noticeId: n.noticeId, score: 1, eligibilityStatus: 'needs_check', reasonCodes: const ['interest_match']),
  notice: n,
);

/// 7일 안 마감 [n]건. [dueToday]면 첫 건이 오늘 마감이라 브리핑을 열 수 있다.
List<RecommendationEntry> weekOf(int n, {bool dueToday = true}) => [
  for (var i = 0; i < n; i++)
    rel(summaryOf('w$i', deadline: dateOnly(i == 0 && dueToday ? '2026-11-30' : '2026-12-0${2 + i % 5}'))),
];

/// 마감이 먼 맞춤 공고(아래 '그 밖의 맞춤 공고' 줄)
List<RecommendationEntry> laterOf(int n) => [
  for (var i = 0; i < n; i++) rel(summaryOf('l$i', deadline: dateOnly('2027-01-${10 + i % 15}'))),
];

class IdleRepo extends FakeCaseRepository {
  IdleRepo({super.recommendations});

  /// 있으면 추천 목록이 이것이 끝날 때까지 기다린다(느린 다시 받기)
  Completer<void>? gate;

  @override
  Future<RecommendationList> listRecommendations() async {
    final g = gate;
    if (g != null) await g.future;
    return super.listRecommendations();
  }
}

Widget appOf(IdleRepo repo, {bool active = true}) => MaterialApp(
  theme: gwittimTheme(),
  home: Scaffold(
    body: HomeScreen(
      repository: repo,
      openUrl: (_) async => true,
      briefingStore: MemoryBriefingStore(alwaysShown: true),
      today: today,
      active: active,
      onShowAll: () {}, // 7일 안이 10건을 넘으면 끝에 '공고 탭에서 더 보기' 카드
    ),
  ),
);

/// 홈을 띄우고 다 받을 때까지(시간은 흐르지 않음). 돌아온 뒤가 대기 셈의 시작(T-5초)이다.
Future<void> pumpHome(WidgetTester tester, IdleRepo repo, {bool active = true, double width = 360, double height = 866}) async {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(appOf(repo, active: active));
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

/// 위에 화면이 덮여 홈이 Offstage여도 읽는다
double offsetOf(WidgetTester tester) =>
    tester.widget<CoverStrip>(find.byType(CoverStrip, skipOffstage: false)).controller!.offset;

double maxOf(WidgetTester tester) => tester.widget<CoverStrip>(find.byType(CoverStrip)).controller!.position.maxScrollExtent;

/// 귀띔 배지가 위로 뜬 높이
double liftOf(WidgetTester tester) =>
    -tester.widget<Transform>(find.byKey(const ValueKey('home-brief-badge-bounce'), skipOffstage: false)).transform.getTranslation().y;

/// 머리줄 로고의 (크기, 기울기°). 쉴 때는 (1, 0)
(double, double) logoOf(WidgetTester tester) {
  final rotate = find.byKey(const ValueKey('home-logo-send'), skipOffstage: false);
  final m = tester.widget<Transform>(rotate).transform;
  final scale = tester
      .widget<Transform>(find.descendant(of: rotate, matching: find.byType(Transform), skipOffstage: false).first)
      .transform;
  return (scale.entry(0, 0), math.atan2(m.entry(1, 0), m.entry(0, 0)) * 180 / math.pi);
}

/// 로고가 쉬는지(제자리)
void expectLogoRest(WidgetTester tester) {
  final (scale, angle) = logoOf(tester);
  expect(scale, closeTo(1, 1e-6));
  expect(angle, closeTo(0, 1e-6));
}

/// [ms]만큼 시간을 보낸다. 실제 화면처럼 50ms마다 프레임을 그린다(타이머가 시작한 움직임은 다음 프레임부터 흐른다).
Future<void> wait(WidgetTester tester, int ms) async {
  for (var left = ms; left > 0; left -= 50) {
    await tester.pump(Duration(milliseconds: math.min(50, left)));
  }
}

/// 지금이 대기 셈의 시작(T-5초)인지 50ms 안으로 확인한다: T 직전까지 그대로, T+140ms에 로고 웅크림 끝(0.9배,
/// T가 50ms만 어긋나도 벗어남), T+0.49초에 배지 꼭대기, T+1.45초까지 카드 그대로, T+1.95초에 [next]에 도착.
Future<void> expectStartsIn5s(WidgetTester tester, {required double next}) async {
  final from = offsetOf(tester);
  await wait(tester, 4950);
  expect(offsetOf(tester), from);
  expect(liftOf(tester), 0);
  expectLogoRest(tester);
  await wait(tester, 50 + 140);
  expect(logoOf(tester).$1, closeTo(0.9, 0.005));
  await wait(tester, 350); // T+0.49초
  expect(liftOf(tester), closeTo(6, 0.01));
  await wait(tester, 960); // T+1.45초
  expect(offsetOf(tester), from);
  await wait(tester, 50 + 450); // T+1.5초 출발 → T+1.95초 도착
  expect(offsetOf(tester), closeTo(next, 0.5));
}

/// 눌러도 아무 일이 없는 곳(첫 구역 제목 줄 가운데: 왼쪽 제목 글자와 오른쪽 '전체 보기' 사이)
Offset blank(WidgetTester tester) => tester.getCenter(find.byType(SectionTitle).first);

void main() {
  setUp(() => homeIdleMotionEnabled = true);
  tearDown(() => homeIdleMotionEnabled = false);

  group('계산', () {
    test('다음 칸: 다음 카드 시작으로, 카드 사이면 다음 카드로, 끝이면 0', () {
      expect(homeStripTarget(pixels: 0, max: 900, cards: 5), stride);
      expect(homeStripTarget(pixels: stride, max: 900, cards: 5), 2 * stride);
      expect(homeStripTarget(pixels: 1.3 * stride, max: 900, cards: 5), 2 * stride);
      expect(homeStripTarget(pixels: 3 * stride, max: 900, cards: 5), 900); // 스크롤 끝에서 멈춤
      expect(homeStripTarget(pixels: 900, max: 900, cards: 5), 0); // 되감기
      // '더 보기' 카드는 마지막 공고 카드(9번째 시작) 뒤라 가지 않는다
      expect(homeStripTarget(pixels: 9 * stride, max: 2388, cards: 10), 0);
      expect(homeStripTarget(pixels: 0, max: 900, cards: 1), isNull);
      expect(homeStripTarget(pixels: 0, max: 0, cards: 3), isNull);
    });

    test('로고: 0과 끝은 제자리, 140ms에 0.9배·−3°, 260ms에 1.1배·+4°, 제자리로 올 때 살짝 지나침', () {
      double deg(double r) => r * 180 / math.pi;
      expect(homeLogoSend(0), (1.0, 0.0));
      final (s1, a1) = homeLogoSend(1);
      expect(s1, closeTo(1, 1e-9));
      expect(a1, closeTo(0, 1e-9));
      final (s140, a140) = homeLogoSend(140 / 560);
      expect(s140, closeTo(0.9, 1e-9));
      expect(deg(a140), closeTo(-3, 1e-9));
      final (s260, a260) = homeLogoSend(260 / 560);
      expect(s260, closeTo(1.1, 1e-9));
      expect(deg(a260), closeTo(4, 1e-9));
      final settle = [for (var ms = 270; ms < 560; ms += 10) homeLogoSend(ms / 560).$1];
      expect(settle.reduce(math.min), allOf(lessThan(1), greaterThan(0.98)));
    });

    test('배지: 0과 끝은 제자리, 160ms에 6 위 1.06배, 390ms에 2 위', () {
      expect(homeBadgeBounce(0), (0.0, 1.0));
      expect(homeBadgeBounce(1), (0.0, 1.0));
      final (top, scale) = homeBadgeBounce(160 / 480);
      expect(top, closeTo(6, 1e-9));
      expect(scale, closeTo(1.06, 1e-9));
      expect(homeBadgeBounce(300 / 480).$1, closeTo(0, 1e-9));
      expect(homeBadgeBounce(390 / 480).$1, closeTo(2, 1e-9));
    });
  });

  testWidgets('5초 동안 손을 안 대면 로고가 T에 보내고 배지가 T+0.33초에 받아 튀며, 카드는 T+1.5초에 출발해 T+1.95초에 한 칸에 닿는다', (
    tester,
  ) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    expect(find.bySemanticsLabel(RegExp('브리핑 열기')), findsOneWidget);
    expect(offsetOf(tester), 0);
    await wait(tester, 4900);
    expectLogoRest(tester);
    expect(liftOf(tester), 0);
    await wait(tester, 100); // T: 로고 출발
    await wait(tester, 140); // T+140ms: 웅크림 끝
    var (scale, angle) = logoOf(tester);
    expect(scale, closeTo(0.9, 0.005));
    expect(angle, closeTo(-3, 0.05));
    await wait(tester, 120); // T+260ms: 내뱉음 끝
    (scale, angle) = logoOf(tester);
    expect(scale, closeTo(1.1, 0.005));
    expect(angle, closeTo(4, 0.05));
    await wait(tester, 50); // T+310ms: 배지는 아직
    expect(liftOf(tester), 0);
    await wait(tester, 180); // T+490ms: 배지 꼭대기
    expect(liftOf(tester), closeTo(6, 0.01));
    await wait(tester, 110); // T+600ms: 로고 제자리
    expectLogoRest(tester);
    await wait(tester, 250); // T+0.85초: 배지 끝
    expect(liftOf(tester), 0);
    await wait(tester, 640); // T+1.49초
    expect(offsetOf(tester), 0);
    await wait(tester, 10); // T+1.5초: 카드 출발
    await wait(tester, 100);
    expect(offsetOf(tester), allOf(greaterThan(0), lessThan(stride)));
    await wait(tester, 350); // T+1.95초: 도착
    expect(offsetOf(tester), closeTo(stride, 0.5));
    await wait(tester, 1200); // T+3.15초: 로고·배지는 6초마다라 3초에는 움직이지 않는다
    expectLogoRest(tester);
    expect(liftOf(tester), 0);
    await wait(tester, 330); // T+3.48초
    expect(liftOf(tester), 0);
    await wait(tester, 970); // T+4.45초: 아직 한 칸
    expect(offsetOf(tester), closeTo(stride, 0.5));
    await wait(tester, 50 + 450); // T+4.5초 출발 → 4.95초 도착
    expect(offsetOf(tester), closeTo(2 * stride, 0.5));
    await wait(tester, 1050); // T+6초 로고(첫 주기와 같은 6초 간격)
    await wait(tester, 140);
    expect(logoOf(tester).$1, closeTo(0.9, 0.005));
    await wait(tester, 350); // T+6.49초 배지 꼭대기
    expect(liftOf(tester), closeTo(6, 0.01));
  });

  testWidgets('3초마다 한 칸, 마지막 공고 카드에서 처음으로 되감는다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    await wait(tester, 5000 + 1500 + 750); // 각 박자 출발 0.75초 뒤에 본다
    final seen = <double>[];
    for (var k = 0; k < 4; k++) {
      seen.add(offsetOf(tester));
      if (k < 3) await wait(tester, 3000);
    }
    expect(seen[0], closeTo(stride, 0.5)); // T+2.25초
    expect(seen[1], closeTo(2 * stride, 0.5));
    expect(seen[2], closeTo(3 * stride, 0.5));
    final max = maxOf(tester); // 카드를 다 그린 뒤의 스크롤 끝(처음 값은 어림값)
    expect(max, lessThan(4 * stride)); // 폭 360: 마지막 카드 시작 전에 스크롤 끝
    expect(seen[3], closeTo(max, 0.5)); // T+11.25초: 끝
    // T+13.5초 되감기 출발: 순간 이동이 아니라 700ms 동안 돌아가는 것이 보인다
    await wait(tester, 2300); // T+13.55초
    expect(offsetOf(tester), allOf(greaterThan(1), lessThan(max - 1)));
    await wait(tester, 550); // T+14.1초(600ms): 아직 가는 중
    expect(offsetOf(tester), greaterThan(0.5));
    await wait(tester, 100); // T+14.2초(700ms): 처음
    expect(offsetOf(tester), closeTo(0, 0.01));
    await wait(tester, 2750); // T+16.95초: 다시 처음부터 한 칸
    expect(offsetOf(tester), closeTo(stride, 0.5));
  });

  testWidgets("'더 보기' 카드로는 넘어가지 않는다", (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(12)));
    expect(find.byType(CoverStrip), findsOneWidget);
    await wait(tester, 5000 + 1500 + 750); // 각 박자 출발 0.75초 뒤에 본다(되감기 700ms도 끝남)
    final seen = <double>[];
    for (var k = 0; k < 11; k++) {
      seen.add(offsetOf(tester));
      await wait(tester, 3000);
    }
    expect(maxOf(tester), greaterThan(9 * stride)); // 끝에 더 보기 카드가 있어 더 갈 수는 있다
    expect(seen.reduce((a, b) => a > b ? a : b), closeTo(9 * stride, 0.5));
    expect(seen[8], closeTo(9 * stride, 0.5));
    expect(seen[9], closeTo(0, 0.5));
    expect(seen[10], closeTo(stride, 0.5));
  });

  testWidgets('누르면 이동이 그 자리에서 멈추고, 누른 채로는 움직이지 않으며, 뗀 뒤 5초에 다음 카드 시작으로 간다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    await wait(tester, 5000 + 1500 + 150); // 카드가 가는 중
    final g = await tester.startGesture(blank(tester));
    await tester.pump();
    final held = offsetOf(tester);
    expect(held, allOf(greaterThan(0), lessThan(stride)));
    await wait(tester, 450);
    expect(offsetOf(tester), held);
    // 5초 넘게 누른 채 가만히 있어도 대기로 치지 않는다
    await wait(tester, 8000);
    expect(offsetOf(tester), held);
    expect(liftOf(tester), 0);
    await g.up();
    // 뗀 때부터 5초. 카드 사이에 멈춘 자리에서는 다음 카드 시작으로 간다
    await expectStartsIn5s(tester, next: stride);
  });

  testWidgets('로고가 움직이는 도중 누르면 로고가 바로 제자리로 오고 배지도 튀지 않는다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    await wait(tester, 5000 + 140);
    expect(logoOf(tester).$1, closeTo(0.9, 0.005));
    final g = await tester.startGesture(blank(tester));
    await tester.pump();
    expectLogoRest(tester);
    for (var k = 0; k < 8; k++) {
      await wait(tester, 100); // T+0.33초 배지 차례를 지나도
      expect(liftOf(tester), 0);
      expectLogoRest(tester);
    }
    await g.up();
  });

  testWidgets('배지가 튀는 도중 누르면 바로 제자리로 돌아온다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    await wait(tester, 5000);
    await wait(tester, 450); // T+0.45초: 배지가 받는 중
    expect(liftOf(tester), greaterThan(1));
    final g = await tester.startGesture(blank(tester));
    await tester.pump();
    expect(liftOf(tester), 0);
    await wait(tester, 300);
    expect(liftOf(tester), 0);
    await g.up();
  });

  testWidgets('다시 받는 중에는 움직이지 않고, 받기가 끝난 때부터 5초를 센다', (tester) async {
    final repo = IdleRepo(recommendations: weekOf(5));
    await pumpHome(tester, repo);
    await wait(tester, 5000 + 1500 + 450);
    expect(offsetOf(tester), closeTo(stride, 0.5));
    repo.gate = Completer();
    unawaited(tester.state<HomeScreenState>(find.byType(HomeScreen)).reload());
    await tester.pump();
    await wait(tester, 10000); // 보이던 내용은 그대로지만 받는 중
    expect(find.byType(CoverStrip), findsOneWidget);
    expect(offsetOf(tester), closeTo(stride, 0.5));
    expect(liftOf(tester), 0);
    repo.gate!.complete();
    await tester.pump();
    await tester.pump();
    await expectStartsIn5s(tester, next: 2 * stride); // 받기가 끝난 때부터 5초
  });

  testWidgets('받는 중에 손가락을 대고 있으면 받기가 끝나도 움직이지 않는다', (tester) async {
    final repo = IdleRepo(recommendations: weekOf(5));
    await pumpHome(tester, repo);
    repo.gate = Completer();
    unawaited(tester.state<HomeScreenState>(find.byType(HomeScreen)).reload());
    await tester.pump();
    final g = await tester.startGesture(blank(tester));
    await tester.pump();
    repo.gate!.complete();
    await tester.pump();
    await tester.pump();
    await wait(tester, 10000); // 손가락을 댄 채
    expect(offsetOf(tester), 0);
    expect(liftOf(tester), 0);
    await g.up();
    await expectStartsIn5s(tester, next: stride);
  });

  testWidgets('애니메이션 줄이기면 움직이지 않는다', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    for (var k = 0; k < 40; k++) {
      await wait(tester, 250);
      expect(liftOf(tester), 0);
      expectLogoRest(tester);
    }
    expect(offsetOf(tester), 0);
  });

  testWidgets('화면 읽기 중이면 카드는 넘기지 않고 로고·배지는 움직인다', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    await wait(tester, 5000 + 140);
    expect(logoOf(tester).$1, closeTo(0.9, 0.005));
    await wait(tester, 350);
    expect(liftOf(tester), closeTo(6, 0.01));
    await wait(tester, 10000);
    expect(offsetOf(tester), 0);
  });

  testWidgets('홈 위에 화면을 열면 멈추고, 닫은 뒤 5초에 다시 움직인다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    await wait(tester, 5000 + 1500 + 450);
    expect(offsetOf(tester), closeTo(stride, 0.5));
    final nav = Navigator.of(tester.element(find.byType(HomeScreen)));
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('위 화면')))));
    await wait(tester, 1000);
    expect(find.text('위 화면'), findsOneWidget);
    await wait(tester, 10000);
    expect(offsetOf(tester), closeTo(stride, 0.5)); // 덮인 동안 넘어가지 않았다
    expect(liftOf(tester), 0);
    nav.pop();
    await tester.pump();
    await expectStartsIn5s(tester, next: 2 * stride); // 닫은 때부터 5초
  });

  testWidgets('다른 탭이면(active false) 멈추고, 홈 탭으로 오면 5초 뒤 움직인다', (tester) async {
    final repo = IdleRepo(recommendations: weekOf(5));
    await pumpHome(tester, repo, active: false);
    await wait(tester, 12000);
    expect(offsetOf(tester), 0);
    expect(liftOf(tester), 0);
    await tester.pumpWidget(appOf(repo));
    await expectStartsIn5s(tester, next: stride); // 홈 탭으로 온 때부터 5초
    await tester.pumpWidget(appOf(repo, active: false)); // 다시 다른 탭
    await tester.pump();
    await wait(tester, 10000);
    expect(offsetOf(tester), closeTo(stride, 0.5));
  });

  testWidgets('앱이 뒤로 가면 멈추고, 앞으로 온 뒤 5초에 다시 움직인다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    await wait(tester, 5000 + 1500 + 450);
    expect(offsetOf(tester), closeTo(stride, 0.5));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await wait(tester, 10000);
    expect(offsetOf(tester), closeTo(stride, 0.5));
    expect(liftOf(tester), 0);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await expectStartsIn5s(tester, next: 2 * stride); // 앞으로 온 때부터 5초
  });

  testWidgets('공고 카드가 1장이면 넘기지 않는다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(1)));
    await wait(tester, 12000);
    expect(offsetOf(tester), 0);
  });

  testWidgets('카드가 한 화면에 다 들어오면 넘기지 않는다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(2)), width: 1200);
    expect(maxOf(tester), 0);
    await wait(tester, 12000);
    expect(offsetOf(tester), 0);
  });

  testWidgets("'다음 마감' 한 장 줄에는 컨트롤러를 붙이지 않는다", (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: [rel(summaryOf('n', deadline: dateOnly('2026-12-10')))]));
    expect(find.text('다음 마감'), findsOneWidget);
    expect(tester.widget<CoverStrip>(find.byType(CoverStrip)).controller, isNull);
    await wait(tester, 12000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('브리핑이 비어 있으면 로고·배지는 움직이지 않고, 카드는 그대로 넘어간다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5, dueToday: false)));
    expect(find.bySemanticsLabel(RegExp('브리핑 열기')), findsNothing);
    await wait(tester, 5000 + 140);
    expectLogoRest(tester);
    await wait(tester, 350);
    expect(liftOf(tester), 0);
    await wait(tester, 1010); // T+1.5초: 카드 출발
    await wait(tester, 450);
    expect(offsetOf(tester), closeTo(stride, 0.5));
  });

  testWidgets('홈을 조금 내려 머리줄 로고가 가려지면 로고·배지는 쉬고, 카드는 넘어간다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: [...weekOf(5), ...laterOf(20)]), height: 560);
    final home = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(home.axis, Axis.vertical);
    final logo = tester.getRect(find.byType(GwBadge));
    expect(home.maxScrollExtent, greaterThan(logo.bottom)); // 내린 자리가 되돌아가지 않게 목록이 충분히 길다
    home.jumpTo(logo.bottom - 4); // 로고는 거의 다 위로 가려지고, 캡슐·카드 줄은 보인다
    await tester.pump();
    expect(tester.getRect(find.byType(GwBadge)).bottom, lessThan(logo.height / 2));
    final strip = tester.getRect(find.byType(CoverStrip));
    expect(math.min(strip.bottom, 560) - strip.top, greaterThan(strip.height / 2));
    await wait(tester, 5000 + 140);
    expectLogoRest(tester);
    await wait(tester, 350);
    expect(liftOf(tester), 0);
    await wait(tester, 1010); // T+1.5초: 카드 출발
    await wait(tester, 450);
    expect(offsetOf(tester), closeTo(stride, 0.5));
  });

  testWidgets('홈을 아래로 내려 카드 줄이 안 보이면 넘기지 않고, 다시 보이면 넘긴다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: [...weekOf(5), ...laterOf(20)]), height: 400);
    final home = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(home.axis, Axis.vertical);
    home.jumpTo(home.maxScrollExtent); // 손대지 않고 내림(자동 넘김만 보려고)
    await tester.pump();
    // 카드 줄이 화면(높이 400)에 절반도 안 보인다
    final r = tester.getRect(find.byType(CoverStrip));
    expect(r.bottom - math.max(r.top, 0), lessThan(r.height / 2));
    await wait(tester, 12000);
    expect(offsetOf(tester), 0);
    home.jumpTo(0);
    await tester.pump();
    await wait(tester, 3000 + 450); // 다음 카드 박자 안에
    expect(offsetOf(tester), closeTo(stride, 0.5));
  });

  testWidgets('홈을 닫으면 타이머가 남지 않는다', (tester) async {
    await pumpHome(tester, IdleRepo(recommendations: weekOf(5)));
    await wait(tester, 5000 + 1600);
    await tester.pumpWidget(const SizedBox());
    await wait(tester, 10000);
    expect(tester.takeException(), isNull);
  });
}
