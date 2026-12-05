import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/ui/home_widgets.dart';
import 'package:gwittim/ui/intro.dart';
import 'package:gwittim/ui/intro_scene.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 처음 만들어진 횟수를 센다 (장면이 끝나도 앱 상태가 그대로인지).
class _Probe extends StatefulWidget {
  const _Probe(this.inits);

  final List<int> inits;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.inits.add(1);
  }

  @override
  Widget build(BuildContext context) => const Text('앱 본체');
}

Future<int> _start(
  WidgetTester tester, {
  List<int>? inits,
  VoidCallback? onSeen,
  Size size = const Size(412, 892),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  var seen = 0;
  await tester.pumpWidget(
    Intro(
      scene: true,
      onSceneSeen: onSeen ?? () => seen++,
      child: MaterialApp(home: _Probe(inits ?? [])),
    ),
  );
  await tester.pump(); // 첫 화면을 그린 다음 프레임부터 장면 시계가 돈다
  return seen;
}

/// 장면 시각(ms)까지 보낸다
Future<void> _to(WidgetTester tester, int ms, {int from = 0}) => tester.pump(Duration(milliseconds: ms - from));

double _opacityOf(WidgetTester tester, Finder f) {
  var o = 1.0;
  for (final e in tester.widgetList<Opacity>(find.ancestor(of: f, matching: find.byType(Opacity)))) {
    o *= e.opacity;
  }
  return o;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('본 기록이 없으면 장면이 나오고, 끝나면 기록하고 뒤의 앱이 그대로', (tester) async {
    final inits = <int>[];
    var seen = 0;
    await _start(tester, inits: inits, onSeen: () => seen++);
    expect(find.byType(IntroScene), findsOneWidget);
    expect(find.text('앱 본체'), findsOneWidget);
    await _to(tester, SceneTime.total + 100);
    expect(find.byType(IntroScene), findsNothing);
    expect(seen, 1);
    expect(find.text('앱 본체'), findsOneWidget);
    expect(inits, hasLength(1));
  });

  testWidgets('문구는 정해진 구간에만 보이고, 창은 3.0초 전에 열리고 4.5초 뒤 사라짐', (tester) async {
    await _start(tester);
    await _to(tester, 2500);
    expect(_opacityOf(tester, find.text('여기저기 흩어진 공지')), 1);
    expect(find.text('학교 홈페이지 · 장학공지'), findsOneWidget);
    expect(_opacityOf(tester, find.text('공모전 사이트')), closeTo(1, 0.01));
    expect(find.text('예시 화면 · 누르면 건너뛰기'), findsOneWidget);
    await _to(tester, 3600, from: 2500);
    expect(find.text('여기저기 흩어진 공지'), findsNothing);
    expect(find.text('한곳에'), findsOneWidget);
    await _to(tester, 4600, from: 3600);
    expect(_opacityOf(tester, find.text('공모전 사이트')), 0);
    expect(_opacityOf(tester, find.text('학교 홈페이지 · 공지사항')), 0);
    await _to(tester, 5500, from: 4600);
    expect(find.text('내 조건에 맞는 공고만'), findsOneWidget);
    await _to(tester, 7000, from: 5500);
    expect(find.text('저장하면 마감 전 알림'), findsOneWidget);
    await _to(tester, 9500, from: 7000);
    expect(find.text('까지 챙기기'), findsOneWidget);
    expect(find.text('저장하면 마감 전 알림'), findsNothing);
  });

  testWidgets('4.25초에 7줄이 모이고, 5.1초에 3줄, 6.0초에 커버 카드 3장, 7.8초에 지금 할 일 카드', (tester) async {
    await _start(tester);
    await _to(tester, 4250);
    // 공고 제목은 줄바꿈 자리를 고친 글(keepTitle)이라 낱말로 찾는다
    for (final t in ['수강신청', '도서관', '기숙사', '장학생', '해커톤', '디자인', '창업']) {
      expect(find.textContaining(t), findsWidgets, reason: t);
    }
    final ys = [
      for (final t in ['수강신청', '장학생', '창업']) tester.getTopLeft(find.textContaining(t).last).dy,
    ];
    expect(ys[0] < ys[1] && ys[1] < ys[2], isTrue);
    await _to(tester, 5100, from: 4250);
    expect(_opacityOf(tester, find.textContaining('수강신청').last), lessThan(0.05));
    await _to(tester, 6000, from: 5100);
    expect(find.byType(CoverCard), findsNWidgets(3));
    expect(tester.getTopLeft(find.byType(CoverCard).last).dx, closeTo(16, 0.5)); // 첫 카드(맨 위에 그려짐)
    await _to(tester, 7800, from: 6000);
    expect(tester.getSize(find.byType(NowCard)).width, 380);
    expect(find.text('준비 시작'), findsOneWidget);
    // 9.22초에 준비 시작으로 바뀌고 버튼이 260ms에 나뉜다(now-card-motion): 바뀐 뒤 프레임이 이어져야 한다
    await _to(tester, 9300, from: 7800);
    await _to(tester, 9700, from: 9300);
    expect(find.text('원문 열기'), findsOneWidget);
  });

  testWidgets('로고 구간 뒤에 누르면 0.5초 안에 끝나고 기록, 로고 구간에서는 넘어가지 않음', (tester) async {
    var seen = 0;
    await _start(tester, onSeen: () => seen++);
    await _to(tester, 800);
    await tester.tapAt(const Offset(206, 600));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(IntroScene), findsOneWidget);
    expect(seen, 0);
    await _to(tester, 2000, from: 900);
    await tester.tapAt(const Offset(206, 600));
    await tester.pump(); // 시계가 끝 전환 지점에서 다시 돈다
    await tester.pump(const Duration(milliseconds: 600)); // 끝 전환(0.5초)
    await tester.pump();
    expect(find.byType(IntroScene), findsNothing);
    expect(seen, 1);
  });

  testWidgets('뒤로 가기는 건너뛰기와 같고 앱을 닫지 않음', (tester) async {
    var seen = 0;
    await _start(tester, onSeen: () => seen++);
    await _to(tester, 3000);
    final handled = await tester.binding.handlePopRoute();
    expect(handled, isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byType(IntroScene), findsNothing);
    expect(seen, 1);
  });

  testWidgets('애니메이션 줄이기면 장면 없이 바로 앱, 본 것으로 기록', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    var seen = 0;
    await tester.pumpWidget(
      Intro(
        scene: true,
        onSceneSeen: () => seen++,
        child: MaterialApp(home: _Probe([])),
      ),
    );
    await tester.pump();
    expect(find.byType(IntroScene), findsNothing);
    expect(find.text('앱 본체'), findsOneWidget);
    expect(seen, 1);
  });

  testWidgets('장면 안의 저장·준비·신청은 기기 기록에 남지 않음', (tester) async {
    await _start(tester);
    await _to(tester, SceneTime.total + 100);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });

  for (final size in const [Size(360, 640), Size(412, 892), Size(600, 960)]) {
    testWidgets('${size.width.toInt()}×${size.height.toInt()}에서 넘침 없이 창·판이 화면 안', (tester) async {
      await _start(tester, size: size);
      for (final ms in [2500, 4250, 6000, 7800, 10500]) {
        await _to(tester, ms, from: ms == 2500 ? 0 : [2500, 4250, 6000, 7800][[4250, 6000, 7800, 10500].indexOf(ms)]);
        expect(tester.takeException(), isNull);
      }
      final screen = Offset.zero & size;
      await tester.pump();
      final r = tester.getRect(find.byType(NowCard));
      expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight), isTrue);
    });
  }

  testWidgets('글자 1.3배에서도 넘침 없음(장면 안은 배율 1)', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _start(tester, size: const Size(320, 640));
    await _to(tester, 10500);
    expect(tester.takeException(), isNull);
  });

  testWidgets('다시 보기: 앱 안에서 장면을 다시 틀 수 있음', (tester) async {
    late BuildContext inner;
    await tester.pumpWidget(
      Intro(
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              inner = context;
              return const Text('앱 본체');
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(IntroScene), findsNothing);
    IntroScope.maybeReplayOf(inner)!();
    await tester.pump();
    expect(find.byType(IntroScene), findsOneWidget);
    await tester.pump(const Duration(milliseconds: SceneTime.total + 100));
    expect(find.byType(IntroScene), findsNothing);
  });

  test('시각 상수는 명세 순서대로', () {
    expect(SceneTime.fly < SceneTime.drop && SceneTime.drop < SceneTime.morph, isTrue);
    expect(SceneTime.save < SceneTime.now && SceneTime.now < SceneTime.noti, isTrue);
    expect(SceneTime.prep < SceneTime.done && SceneTime.done < SceneTime.end, isTrue);
    expect(SceneTime.total, 11500);
  });
}
