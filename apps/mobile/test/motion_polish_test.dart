// 움직임 다듬기 (docs/motion-polish-spec.md §9 시험 1~11)
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/agent_flow.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/calendar_screen.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/shell_nav.dart';
import 'package:gwittim/ui/theme.dart';

import 'case_fakes.dart';
import 'finders.dart';

final today = DateTime(2026, 11, 24, 12);

/// 추천·저장 응답에 지연을 줄 수 있는 가짜 저장소. [delays]는 listRecommendations 호출마다 하나씩 꺼내 쓴다.
class _Repo extends FakeCaseRepository {
  _Repo({super.recommendations, super.saved, super.notices});

  final delays = <Duration>[];
  Completer<AnalysisResponse>? analysisCompleter;
  List<DictionaryItem> experience = const [];

  @override
  Future<RecommendationList> listRecommendations() async {
    if (delays.isNotEmpty) await Future<void>.delayed(delays.removeAt(0));
    return super.listRecommendations();
  }

  @override
  Future<List<DictionaryItem>> dictionary(String name) async => name == 'experience_chips' ? experience : const [];

  @override
  Future<AnalysisResponse> requestAnalysis({
    required String noticeId,
    required String requestId,
    AnalysisChips chips = const AnalysisChips(),
  }) => analysisCompleter!.future;
}

const _report = AnalysisReport(
  fit: '- 맞음: 학교가 맞습니다.\n- 확인 필요: 학년',
  eligibility: '확인 필요: 대상 확인',
  todo: '- 신청서 작성\n- 포트폴리오 준비\n- 제출',
  skills: '파이썬\n기획',
);

AnalysisResponse _response({bool fromCache = false}) =>
    AnalysisResponse(noticeId: 'a', report: _report, expiresAt: DateTime(2026, 12, 30), fromCache: fromCache);

Widget _app(Widget home) => MaterialApp(theme: gwittimTheme(), home: home);

void _still(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

RecommendationEntry _rec(NoticeSummary n) => RecommendationEntry(
  recommendation: Recommendation(noticeId: n.noticeId, score: 50, eligibilityStatus: 'met', reasonCodes: const ['interest_match']),
  notice: n,
);

/// 한 번에 크게 건너뛰면 애니메이션이 시작 프레임에 머무르므로 잘게 나누어 흘려 보낸다.
Future<void> _elapse(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

double _bar(WidgetTester tester) => tester
    .widget<FractionallySizedBox>(
      find.descendant(of: find.byKey(const ValueKey('analysis-progress')), matching: find.byType(FractionallySizedBox)),
    )
    .widthFactor!;

Widget _action({bool loaded = true, Credits? credits, AnalysisResponse? analysis, bool Function()? wasPlayed, VoidCallback? onPlayed}) => AnalysisAction(
  wasPlayed: wasPlayed,
  onPlayed: onPlayed,
  loaded: loaded,
  credits: credits ?? const Credits(balance: 3, nextRefillAt: null, entries: []),
  analysis: analysis,
  receivedAt: null,
  onStart: () {},
  onOpenResult: () {},
  onOpenCredits: () {},
);

/// 대기 화면을 열고 닫힌 결과를 돌려주는 시작점
class _Launcher {
  AgentWaitResult? result;
  bool closed = false;

  Widget build(NoticeRepositoryLike repo, {AnalysisChips chips = const AnalysisChips(), List<String> hints = const []}) =>
      _app(
        Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(ctx).push<AgentWaitResult>(
                  gwRoute(
                    ctx,
                    (_) => AgentWaitScreen(
                      repository: repo,
                      noticeId: 'a',
                      title: '공고',
                      chips: chips,
                      requestId: 'r1',
                      readingHints: hints,
                    ),
                  ),
                );
                closed = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      );
}

typedef NoticeRepositoryLike = _Repo;

void main() {
  final withDeadline = summaryOf('a', deadline: dateOnly('2026-12-05'), title: '12월 공고');
  final undated = summaryOf('u', title: '마감 없는 공고');
  Notice aNotice() => noticeOf(withDeadline, description: '요약 문장');

  group('1·2 상세 분석 카드', () {
    // 11/30 팀장: 결과를 읽고 바로 원문을 열 수 있게 맨 아래 원문 버튼
  testWidgets('상세 분석 결과 맨 아래 원문 버튼(있을 때만)', (tester) async {
    var opened = 0;
    await tester.pumpWidget(_app(AnalysisReportScreen(response: _response(), source: (label: '원문에서 확인하기', onTap: () => opened++))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('원문에서 확인하기'), 300);
    await tester.tap(find.text('원문에서 확인하기'));
    expect(opened, 1);
    await tester.pumpWidget(_app(AnalysisReportScreen(response: _response())));
    await tester.pumpAndSettle();
    expect(find.text('원문에서 확인하기'), findsNothing);
  });

  testWidgets('1 크레딧 있음: 칩 네 개가 리포트 칸 이름과 같고, 다른 상태는 카드 없음', (tester) async {
      await tester.pumpWidget(_app(Scaffold(body: ListView(children: [_action()]))));
      await tester.pumpAndSettle();
      final chips = find.byKey(const ValueKey('analysis-chips'));
      for (final name in analysisReportSections) {
        expect(find.descendant(of: chips, matching: findText(name)), findsOneWidget);
      }
      expect(findText('내 정보로 다시 읽는 AI 분석'), findsOneWidget);
      // 리포트 화면의 칸 이름과 같다
      await tester.pumpWidget(_app(AnalysisReportScreen(response: _response())));
      await tester.pumpAndSettle();
      for (final name in analysisReportSections) {
        expect(findText(name), findsOneWidget);
      }
      // 받은 분석 있음·크레딧 0: 카드 없음
      await tester.pumpWidget(_app(Scaffold(body: ListView(children: [_action(analysis: _response(fromCache: true))]))));
      await tester.pumpAndSettle();
      expect(findText('내 정보로 다시 읽는 AI 분석'), findsNothing);
      expect(findText('받은 분석 보기'), findsOneWidget);
      await tester.pumpWidget(
        _app(Scaffold(body: ListView(children: [_action(credits: const Credits(balance: 0, nextRefillAt: null, entries: []))]))),
      );
      await tester.pumpAndSettle();
      expect(findText('내 정보로 다시 읽는 AI 분석'), findsNothing);
      expect(findText('크레딧 없음 · 내일 0시 1개 충전'), findsOneWidget);
    });

    double product(WidgetTester tester, Finder f) =>
        tester.widgetList<Opacity>(find.ancestor(of: f, matching: find.byType(Opacity))).fold(1.0, (a, o) => a * o.opacity);

    final chips = find.byKey(const ValueKey('analysis-chips'));
    final preview = find.byKey(const ValueKey('analysis-preview'));
    final beam = find.byKey(const ValueKey('analysis-beam'));
    double chipOpacity(WidgetTester tester, String name) =>
        product(tester, find.descendant(of: chips, matching: findText(name)));

    testWidgets('2·12 화면 밖이면 재생하지 않고, 60% 들어오면 약 3.7초(2배속, analysisScenePlayMs)에 걸쳐 차례로(칩 → 리포트 미리보기 → 빛 띠), 빛 띠는 7초마다', (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // 장면 시간표(카드 0~, 칩 2400~, 미리보기 4900~7300)를 analysisSceneSpeed배 빠르게 재생한다 (ui-round2 E.6)
      expect(analysisSceneSpeed, 2);
      expect(analysisBeamMs, 600);
      final sceneEnd = analysisScenePlayMs;
      var played = false;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ListView(
              children: [const SizedBox(height: 1500), _action(wasPlayed: () => played, onPlayed: () => played = true)],
            ),
          ),
        ),
      );
      await _elapse(tester, 8000);
      expect(beam, findsNothing);
      expect(played, isFalse);
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pump();
      var now = 0;
      Future<void> until(int t) async {
        await _elapse(tester, t - now);
        now = t;
      }

      // 보인 뒤 1초: 카드와 제목은 나왔고 칩은 아직 나오지 않음
      await until(1000);
      expect(played, isTrue);
      expect(chipOpacity(tester, '나와 이 공고'), 0);
      expect(chipOpacity(tester, '필요한 역량'), 0);
      // 1.5초: 첫 칩만. 0.3초 간격으로 2.35초에 4개가 모두 나옴
      await until(1500);
      expect(chipOpacity(tester, '나와 이 공고'), 1);
      expect(chipOpacity(tester, '필요한 역량'), 0);
      await until(2350);
      for (final name in analysisReportSections) {
        expect(chipOpacity(tester, name), 1, reason: name);
      }
      // 리포트 미리보기는 마지막 칩 뒤 0.2초(2.45초)부터
      expect(product(tester, preview), 0);
      expect(beam, findsNothing);
      await until(2800);
      expect(product(tester, preview), 1);
      expect(find.descendant(of: preview, matching: find.byIcon(Icons.check_rounded)), findsNothing);
      // 미리보기에는 칸 이름과 안내 말고 글자가 없다
      final texts = tester.widgetList<Text>(find.descendant(of: preview, matching: find.byType(Text))).map((t) => t.data).toSet();
      expect(texts, {'받게 될 리포트 모양', ...analysisReportSections});
      // 할 일 네모에 체크가 0.15초 간격으로 찍힘(3.4초, 3.55초)
      await until(sceneEnd + 50);
      expect(find.descendant(of: preview, matching: find.byIcon(Icons.check_rounded)), findsNWidgets(2));
      // 장면이 끝나면 두 체크 모두 진하기 1
      await until(sceneEnd + 100);
      for (final icon in find.descendant(of: preview, matching: find.byIcon(Icons.check_rounded)).evaluate()) {
        expect(product(tester, find.byElementPredicate((e) => e == icon)), 1);
      }
      expect(beam, findsNothing); // 장면이 끝나고 0.15초 뒤(3.8초)부터
      await until(sceneEnd + 150 + 300);
      expect(beam, findsOneWidget);
      await until(sceneEnd + 150 + analysisBeamMs + 300);
      expect(beam, findsNothing);
      // 보이는 동안 7초마다 한 번 더
      await until(sceneEnd + 150 + 7000 + 300);
      expect(beam, findsOneWidget);
      await until(sceneEnd + 150 + 7000 + analysisBeamMs + 300);
      expect(beam, findsNothing);
      // 화면 밖으로 나가면 멈추고, 다시 들어와도 처음 장면은 되풀이하지 않는다
      await tester.drag(find.byType(ListView), const Offset(0, 1500));
      await _elapse(tester, 30000);
      expect(beam, findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pump();
      expect(chipOpacity(tester, '필요한 역량'), 1);
      expect(product(tester, preview), 1);
      await tester.pumpAndSettle();
    });
  });

  group('3·4 기다리는 화면', () {
    testWidgets('3 띠는 응답 전 0.9 미만, 응답 뒤 1.0, 약 1.1초 뒤 닫힘', (tester) async {
      final repo = _Repo()..analysisCompleter = Completer();
      final l = _Launcher();
      await tester.pumpWidget(l.build(repo));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _elapse(tester, 10000);
      expect(_bar(tester), allOf(greaterThan(0), lessThan(0.9)));
      await _elapse(tester, 60000);
      expect(_bar(tester), lessThan(0.9));
      repo.analysisCompleter!.complete(_response());
      await tester.pump();
      await _elapse(tester, 700); // 체크 240 + 띠 300 지남
      expect(_bar(tester), closeTo(1.0, 1e-9));
      expect(l.closed, isFalse);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(l.closed, isTrue);
      expect(l.result?.response, isNotNull);
    });

    testWidgets('3 마무리 중에 누르면 바로 닫힘', (tester) async {
      final repo = _Repo()..analysisCompleter = Completer();
      final l = _Launcher();
      await tester.pumpWidget(l.build(repo));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      repo.analysisCompleter!.complete(_response());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(l.closed, isFalse);
      await tester.tap(find.byType(ListView));
      await tester.pumpAndSettle();
      expect(l.closed, isTrue);
    });

    testWidgets('4 읽는 것 칩: 조건 이름은 중복 없이 앞 4개를 1.2초 간격으로, 비면 칩 없음', (tester) async {
      final repo = _Repo()..analysisCompleter = Completer();
      final l = _Launcher();
      await tester.pumpWidget(l.build(repo, hints: const ['학교', '학년', '학교', '전공', '성적', '나이']));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Marker), findsOneWidget);
      expect(find.text('학교'), findsOneWidget);
      expect(find.text('학년'), findsNothing);
      await _elapse(tester, 1200);
      expect(find.text('학년'), findsOneWidget);
      await _elapse(tester, 4000);
      expect(find.byType(Marker), findsNWidgets(4));
      expect(find.text('성적'), findsOneWidget);
      expect(find.text('나이'), findsNothing);
    });

    testWidgets('4 힌트가 비면 칩 없음, 고른 답이 모두 비면 공고 요구 사항 기준 하나', (tester) async {
      final repo = _Repo()..analysisCompleter = Completer();
      final l = _Launcher();
      await tester.pumpWidget(l.build(repo));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Marker), findsNothing);
      expect(find.text('공고 요구 사항 기준'), findsNothing);
      await _elapse(tester, 9500);
      expect(find.text('공고 요구 사항 기준'), findsOneWidget);
    });

    testWidgets('4 고른 답은 질문 화면과 같은 사전 이름으로 보인다', (tester) async {
      final repo = _Repo()
        ..analysisCompleter = Completer()
        ..experience = const [DictionaryItem('python', '파이썬')];
      final l = _Launcher();
      await tester.pumpWidget(l.build(repo, chips: const AnalysisChips(experience: ['python'])));
      await tester.tap(find.text('go'));
      await tester.pump();
      await _elapse(tester, 10000);
      expect(find.text('파이썬'), findsOneWidget);
      expect(find.text('공고 요구 사항 기준'), findsNothing);
    });
  });

  group('5 리포트 등장', () {
    List<double> opacities(WidgetTester tester, String title) => [
      for (final o in tester.widgetList<Opacity>(find.ancestor(of: findText(title), matching: find.byType(Opacity)))) o.opacity,
    ];

    testWidgets('reveal: 시작 직후 칸이 투명하고 1.2초 뒤 모두 보임', (tester) async {
      await tester.pumpWidget(_app(AnalysisReportScreen(response: _response(), reveal: true)));
      for (final t in analysisReportSections) {
        expect(opacities(tester, t).any((o) => o < 1), isTrue, reason: t);
      }
      await _elapse(tester, 1200);
      for (final t in analysisReportSections) {
        expect(opacities(tester, t).every((o) => o == 1), isTrue, reason: t);
      }
      await tester.pumpAndSettle();
    });

    testWidgets('reveal 없음: 첫 프레임부터 보임', (tester) async {
      await tester.pumpWidget(_app(AnalysisReportScreen(response: _response(fromCache: true))));
      for (final t in analysisReportSections) {
        expect(opacities(tester, t).every((o) => o == 1), isTrue, reason: t);
      }
    });
  });

  group('6·10 달력', () {
    Future<(_Repo, CalendarScreenState)> pumpCalendar(WidgetTester tester) async {
      final repo = _Repo(recommendations: [_rec(withDeadline)], notices: {'a': aNotice()});
      await tester.pumpWidget(_app(Scaffold(body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: today))));
      await tester.pumpAndSettle();
      return (repo, tester.state<CalendarScreenState>(find.byType(CalendarScreen)));
    }

    final band = find.byKey(const ValueKey('calendar-marks'));
    final bubble = find.byKey(const ValueKey('calendar-bubble'));

    testWidgets('6 첫 갱신은 띠 없음, 저장 뒤 갱신은 오늘~마감 띠와 말풍선(달은 그대로), 다시 갱신하면 없음', (tester) async {
      final (repo, state) = await pumpCalendar(tester);
      expect(band, findsNothing);
      expect(state.shownSavedIds, isEmpty);
      await repo.saveNotice('a'); // 마감이 다음 달(12월 5일)
      state.reload();
      await tester.pump();
      await tester.pump();
      expect(state.shownMonth, DateTime(2026, 11)); // 달을 옮기지 않음
      expect(state.selectedDay, DateTime(2026, 11, 24));
      expect(state.bandNoticeId, 'a');
      await _elapse(tester, 800);
      expect(band, findsOneWidget);
      await _elapse(tester, 1500);
      expect(bubble, findsOneWidget);
      expect(findText(' D-11 · 12월 5일'), findsOneWidget);
      await _elapse(tester, 1500);
      // 누르면(다음 달) 그 달로 옮기고 그 날을 고른다
      await tester.tap(bubble);
      await tester.pump();
      expect(state.shownMonth, DateTime(2026, 12));
      expect(state.selectedDay, DateTime(2026, 12, 5));
      await tester.pumpAndSettle();
    });

    testWidgets('6 말풍선이 사라진 직후 띠가 걷힌다(다음 달 마감이면 모두 사라짐). 다시 갱신하면 띠도 없음', (tester) async {
      final (repo, state) = await pumpCalendar(tester);
      await repo.saveNotice('a');
      state.reload();
      await tester.pump();
      await _elapse(tester, 3000);
      expect(bubble, findsOneWidget);
      expect(state.bandVisible, isTrue);
      await _elapse(tester, 4500);
      expect(findText(' D-11 · 12월 5일'), findsNothing); // 말풍선은 사라짐
      expect(state.bandVisible, isFalse); // 띠는 걷혀 없어짐(마감이 다음 달이라 이번 달에는 표시도 없음)
      expect(band, findsNothing);
      state.reload();
      await tester.pumpAndSettle();
      expect(band, findsNothing);
      expect(state.bandNoticeId, isNull);
    });

    testWidgets('6 새 것이 여럿이면 가장 가까운 마감 하나만, 이번 달이면 그 날을 고름', (tester) async {
      final near = summaryOf('b', deadline: dateOnly('2026-11-27'), title: '이번 달 공고');
      final repo = _Repo(recommendations: [_rec(withDeadline), _rec(near)], notices: {'a': aNotice(), 'b': noticeOf(near, description: '요약')});
      await tester.pumpWidget(_app(Scaffold(body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: today))));
      await tester.pumpAndSettle();
      final state = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
      await repo.saveNotice('a');
      await repo.saveNotice('b');
      state.reload();
      await tester.pump();
      await tester.pump();
      expect(state.bandNoticeId, 'b');
      expect(state.selectedDay, DateTime(2026, 11, 27));
      expect(state.freshIds, {'a', 'b'});
      await _elapse(tester, 3000);
      expect(findText(' D-3'), findsOneWidget);
      expect(findText(' D-11 · 12월 5일'), findsNothing);
      await tester.pumpAndSettle();
    });

    for (final staleSlow in [true, false]) {
      testWidgets('10 겹친 갱신: 먼저 시작한 갱신은 ${staleSlow ? '늦게' : '일찍'} 와도 버려진다', (tester) async {
        final (repo, state) = await pumpCalendar(tester);
        await repo.saveNotice('a');
        repo.delays.addAll(staleSlow ? [const Duration(milliseconds: 500), const Duration(milliseconds: 100)] : [const Duration(milliseconds: 100), const Duration(milliseconds: 500)]);
        state.reload(moveToNew: false); // 먼저 시작
        state.reload(); // 마지막에 시작
        if (staleSlow) {
          await tester.pump(const Duration(milliseconds: 150));
          expect(state.freshIds, {'a'}); // 마지막 갱신이 적용됨
          await tester.pump(const Duration(milliseconds: 400));
          expect(state.freshIds, {'a'}); // 늦게 온 먼저 시작한 응답은 버림(다시 적용되면 비워짐)
          expect(state.shownSavedIds, {'a'});
        } else {
          await tester.pump(const Duration(milliseconds: 150));
          expect(state.shownSavedIds, isEmpty); // 버려진 응답은 아무것도 바꾸지 않음
          expect(state.freshIds, isEmpty);
          await tester.pump(const Duration(milliseconds: 400));
          expect(state.shownSavedIds, {'a'});
          expect(state.freshIds, {'a'});
        }
        await tester.pumpAndSettle();
      });
    }

    testWidgets('안 보일 때의 갱신은 달을 옮기지 않고, 달력에 들어올 때 새 것으로 형광펜', (tester) async {
      final repo = _Repo(recommendations: [_rec(withDeadline)], notices: {'a': aNotice()});
      var active = false;
      late StateSetter setOuter;
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, set) {
              setOuter = set;
              return Scaffold(
                body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: today, active: active),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final state = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
      final month = state.shownMonth;
      await repo.saveNotice('a');
      state.reload(); // 앱 복귀·프로필 저장 같은 뒤쪽 갱신
      await tester.pumpAndSettle();
      expect(state.shownMonth, month);
      expect(state.freshIds, isEmpty);
      expect(state.bandNoticeId, isNull);
      expect(find.byKey(const ValueKey('calendar-marks')), findsNothing);
      expect(state.shownSavedIds, isEmpty); // 아직 본 것으로 치지 않음
      setOuter(() => active = true); // 달력 탭으로 들어옴
      await tester.pump();
      state.reload();
      await tester.pump();
      await tester.pump();
      expect(state.shownMonth, DateTime(2026, 11)); // 달은 옮기지 않는다
      expect(state.freshIds, {'a'});
      expect(state.bandNoticeId, 'a');
      await _elapse(tester, 1000);
      expect(find.byKey(const ValueKey('calendar-marks')), findsOneWidget);
      await tester.pumpAndSettle();
    });
  });

  group('14 달력 말풍선: 글·위치·다크 띠 색', () {
    // today, 마감일(11월). 맨 위 줄·중간 줄·마지막 줄(범례 쪽)
    for (final (todayDay, dueDay) in [(2, 5), (10, 12), (24, 30)]) {
      testWidgets('14 긴 제목에서도 D-day가 끝까지 보이고, 말풍선은 마감 칸 위(맨 위 줄이거나 오늘 칸을 가리면 아래), 띠 끝은 날짜 동그라미 끝 (오늘 $todayDay일, 마감 $dueDay일)', (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final now = DateTime(2026, 11, todayDay, 12);
        final long = summaryOf(
          'a',
          deadline: dateOnly('2026-11-${dueDay.toString().padLeft(2, '0')}'),
          title: '2026학년도 산학협력 현장실습 지원사업 참여 학생 모집 안내 공고문',
        );
        final repo = _Repo(recommendations: [_rec(long)], notices: {'a': noticeOf(long, description: '요약')});
        await tester.pumpWidget(_app(Scaffold(body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: now))));
        await tester.pumpAndSettle();
        final state = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
        await repo.saveNotice('a');
        state.reload();
        await tester.pump();
        await _elapse(tester, 2500);
        final bubble = find.byKey(const ValueKey('calendar-bubble'));
        expect(bubble, findsOneWidget);
        final days = dueDay - todayDay;
        final suffix = find.descendant(of: bubble, matching: findText(' D-$days'));
        expect(suffix, findsOneWidget);
        final title = tester.widget<Text>(find.descendant(of: bubble, matching: find.byWidgetPredicate((w) => w is Text && w.maxLines == 1 && w.overflow == TextOverflow.ellipsis)));
        expect(title.overflow, TextOverflow.ellipsis);
        // D-day 글자는 말풍선 몸통 안에서 잘리지 않는다
        final body = find.descendant(of: bubble, matching: find.byType(Container)).first;
        expect(tester.getRect(suffix).right, lessThanOrEqualTo(tester.getRect(body).right));
        final cellRect = tester.getRect(find.byKey(ValueKey('day-11-$dueDay')));
        final todayRect = tester.getRect(find.byKey(ValueKey('day-11-$todayDay')));
        final bodyRect = tester.getRect(body);
        if (todayDay == 2 || todayDay == 24) {
          // 마감 칸이 달력 맨 위 줄이거나, 위에 두면 바로 윗줄의 오늘 칸을 가리면 칸 아래(꼬리 위로)
          expect(bodyRect.top, greaterThanOrEqualTo(cellRect.bottom - 3));
          expect(tester.getRect(bubble).overlaps(todayRect), isFalse);
        } else {
          // 기본은 마감 칸 위(꼬리 아래로)
          expect(bodyRect.bottom, lessThanOrEqualTo(cellRect.top + 8));
        }
        // 띠의 왼쪽·오른쪽 끝은 시작·끝 날짜 동그라미(지름 32) 끝과 같고 칸 바깥으로 나가지 않는다
        final bandBox = find.byKey(const ValueKey('calendar-marks'));
        final origin = tester.getTopLeft(bandBox);
        final rects = calendarBandRects(tester.getSize(bandBox).width, 0, todayDay, dueDay);
        expect(origin.dx + rects.first.left, closeTo(todayRect.center.dx - 16, 0.01));
        expect(origin.dx + rects.last.right, closeTo(cellRect.center.dx + 16, 0.01));
        expect(rects.first.center.dy + origin.dy, closeTo(todayRect.top + 20, 0.01)); // 날짜 숫자 가운데
        for (final r in rects) {
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(tester.getSize(bandBox).width));
        }
        await tester.pumpAndSettle();
      });
    }

    final duePill = find.byKey(const ValueKey('due-pill'));

    testWidgets('15 마감 알약: 저장한 진행 중 공고의 마감일 칸에 늘 있고 모두 같은 모양. 신청함·저장 안 한 공고에는 없음', (tester) async {
      final mine = summaryOf('m', deadline: dateOnly('2026-11-26'), title: '내 공고');
      final done = summaryOf('d', deadline: dateOnly('2026-11-27'), title: '신청한 공고');
      final other = summaryOf('o', deadline: dateOnly('2026-11-28'), title: '저장 안 한 공고');
      final repo = _Repo(
        recommendations: [_rec(other)],
        saved: [savedOf(mine), savedOf(done)],
        notices: {'m': noticeOf(mine), 'd': noticeOf(done)},
      );
      final store = ApplicationCaseStore(
        storage: MemoryCaseStorage({'d': caseOf('d', CaseState.applied)}),
        now: () => today,
      );
      await store.load();
      await tester.pumpWidget(
        ApplicationCaseScope(
          notifier: store,
          child: _app(Scaffold(body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: today))),
        ),
      );
      await tester.pumpAndSettle();
      final state = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
      Finder cell(int d) => find.byKey(ValueKey('day-11-$d'));
      // 처음 들어와도 알약이 있다(새 것이 아니라 띠는 없음)
      expect(state.dueDays, {26});
      expect(state.bandVisible, isFalse);
      expect(find.descendant(of: cell(26), matching: duePill), findsOneWidget);
      expect(find.descendant(of: cell(26), matching: findText('마감')), findsOneWidget);
      expect(find.descendant(of: cell(27), matching: duePill), findsNothing); // 신청함
      expect(find.descendant(of: cell(28), matching: duePill), findsNothing); // 저장 안 한 공고
      expect(find.descendant(of: cell(28), matching: find.byKey(const ValueKey('dot-related'))), findsOneWidget);
      // 칸 이름표는 ', 마감 N건'만(다음 마감 같은 말 없음)
      expect(find.bySemanticsLabel(RegExp(r'11월 26일 .*요일, 마감 1건$')), findsOneWidget);
      // 새로 저장하면 띠·말풍선, 그 칸에도 같은 알약. 이미 있던 알약은 그대로 같은 모양
      final n = summaryOf('n', deadline: dateOnly('2026-11-30'), title: '새 공고');
      repo.notices['n'] = noticeOf(n);
      repo.recommendations = [_rec(other), _rec(n)];
      await repo.saveNotice('n');
      state.reload();
      await tester.pump();
      await _elapse(tester, 1500);
      expect(state.bandVisible, isTrue);
      expect(state.dueDays, {26, 30});
      expect(duePill, findsNWidgets(2));
      Color? fill(Finder f) =>
          (tester.widget<Container>(find.descendant(of: f, matching: find.byType(Container)).first).decoration as BoxDecoration).color;
      final c = GwColors.light;
      expect(fill(find.descendant(of: cell(26), matching: duePill)), c.lime);
      expect(fill(find.descendant(of: cell(30), matching: duePill)), c.lime);
      // 말풍선이 사라지고 띠가 걷힌 뒤에도 알약은 그대로 남는다
      await _elapse(tester, 6500);
      expect(state.bandVisible, isFalse);
      expect(duePill, findsNWidgets(2));
      // 다른 탭을 다녀와도(갱신) 알약 모양은 같고 띠는 없다
      state.reload();
      await tester.pumpAndSettle();
      expect(state.bandVisible, isFalse);
      expect(duePill, findsNWidgets(2));
      expect(fill(find.descendant(of: cell(26), matching: duePill)), c.lime);
      await tester.pumpAndSettle();
    });

    testWidgets('15 같은 날 저장 공고가 둘이면 마감 2, 큰 글자 1.3배에서도 칸 밖으로 넘치지 않음', (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final a = summaryOf('a1', deadline: dateOnly('2026-11-26'), title: '공고 하나');
      final b = summaryOf('a2', deadline: dateOnly('2026-11-26'), title: '공고 둘');
      final o = summaryOf('o', deadline: dateOnly('2026-11-26'), title: '맞춤 공고');
      final repo = _Repo(
        recommendations: [_rec(o)],
        saved: [savedOf(a), savedOf(b)],
        notices: {'a1': noticeOf(a), 'a2': noticeOf(b)},
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!),
          home: Scaffold(body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: today)),
        ),
      );
      await tester.pumpAndSettle();
      final cell = find.byKey(const ValueKey('day-11-26'));
      expect(find.descendant(of: cell, matching: findText('마감 2')), findsOneWidget);
      expect(find.descendant(of: cell, matching: find.byKey(const ValueKey('dot-related'))), findsOneWidget);
      final cellRect = tester.getRect(cell);
      final pillRect = tester.getRect(find.descendant(of: cell, matching: duePill));
      expect(pillRect.bottom, lessThanOrEqualTo(cellRect.bottom));
      expect(pillRect.left, greaterThanOrEqualTo(cellRect.left - 0.5));
      expect(pillRect.right, lessThanOrEqualTo(cellRect.right + 0.5));
      expect(tester.takeException(), isNull); // 칸 넘침 없음
    });

    testWidgets('15 애니메이션 줄이기: 4초 뒤 말풍선과 띠가 함께 사라지고 마감 알약만 남음', (tester) async {
      _still(tester);
      final n = summaryOf('n', deadline: dateOnly('2026-11-30'), title: '새 공고');
      final repo = _Repo(recommendations: [_rec(n)], notices: {'n': noticeOf(n)});
      await tester.pumpWidget(_app(Scaffold(body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: today))));
      await tester.pumpAndSettle();
      final state = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
      await repo.saveNotice('n');
      state.reload();
      await tester.pump();
      await tester.pump();
      expect(state.bandVisible, isTrue);
      expect(duePill, findsOneWidget);
      await tester.pump(const Duration(seconds: 4, milliseconds: 100));
      expect(state.bandVisible, isFalse);
      expect(duePill, findsOneWidget);
    });

    // 알약의 화면에 그려진 크기(Transform 반영)
    double pillWidth(WidgetTester tester) {
      final f = find.byKey(const ValueKey('due-pill'));
      return (tester.getBottomRight(f) - tester.getTopLeft(f)).dx;
    }

    testWidgets('16 띠가 1초에 걸쳐 걷히고(0.5초에 일부 남음), 다 걷힌 직후 알약이 한 번 커졌다 0.3초 뒤 1로 돌아옴', (tester) async {
      final n = summaryOf('n', deadline: dateOnly('2026-11-30'), title: '새 공고');
      final repo = _Repo(recommendations: [_rec(n)], notices: {'n': noticeOf(n)});
      await tester.pumpWidget(_app(Scaffold(body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: today))));
      await tester.pumpAndSettle();
      final state = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
      await repo.saveNotice('n');
      state.reload();
      await tester.pump();
      // 말풍선이 사라져 걷히기 시작할 때까지
      for (var i = 0; i < 200 && !state.bandRetracting; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(state.bandRetracting, isTrue);
      final base = tester.getSize(find.byKey(const ValueKey('due-pill'))).width;
      expect(pillWidth(tester), closeTo(base, 0.01)); // 걷히는 동안은 커지지 않음
      await _elapse(tester, 500);
      expect(state.bandVisible, isTrue); // 0.5초에도 띠가 일부 남아 있다
      await _elapse(tester, 400);
      expect(state.bandVisible, isTrue);
      for (var i = 0; i < 20 && state.bandVisible; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(state.bandVisible, isFalse); // 약 1초 뒤 다 걷힘
      // 끝난 직후 알약이 1보다 크고
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 130));
      expect(pillWidth(tester), greaterThan(base * 1.05));
      expect(pillWidth(tester), lessThanOrEqualTo(base * 1.1501));
      // 0.3초 뒤 1로 돌아온다
      await _elapse(tester, 300);
      expect(pillWidth(tester), closeTo(base, 0.01));
      await tester.pumpAndSettle();
    });

    testWidgets('16 애니메이션 줄이기: 알약이 커지지 않음', (tester) async {
      _still(tester);
      final n = summaryOf('n', deadline: dateOnly('2026-11-30'), title: '새 공고');
      final repo = _Repo(recommendations: [_rec(n)], notices: {'n': noticeOf(n)});
      await tester.pumpWidget(_app(Scaffold(body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: today))));
      await tester.pumpAndSettle();
      final state = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
      await repo.saveNotice('n');
      state.reload();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 4, milliseconds: 100));
      expect(state.bandVisible, isFalse);
      final base = tester.getSize(find.byKey(const ValueKey('due-pill'))).width;
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(pillWidth(tester), closeTo(base, 0.01));
      }
    });

    test('마감 알약 글자 대비: 채운 라임 알약 위 limeInk 글자(라이트·다크)', () {
      double lin(int v) {
        final c = v / 255;
        return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
      }

      double lum(Color c) => 0.2126 * lin((c.r * 255).round()) + 0.7152 * lin((c.g * 255).round()) + 0.0722 * lin((c.b * 255).round());
      double contrast(Color a, Color b) {
        final x = lum(a), y = lum(b);
        return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
      }

      expect(contrast(GwColors.dark.limeInk, GwColors.dark.lime), greaterThanOrEqualTo(3));
      expect(contrast(GwColors.light.limeInk, GwColors.light.lime), greaterThanOrEqualTo(3));
    });

    test('다크 띠는 라이트 형광펜보다 진하고 날짜 숫자와 대비 3:1 이상', () {
      double lin(int v) {
        final c = v / 255;
        return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
      }

      double lum(Color c) => 0.2126 * lin((c.r * 255).round()) + 0.7152 * lin((c.g * 255).round()) + 0.0722 * lin((c.b * 255).round());
      double contrast(Color a, Color b) {
        final x = lum(a), y = lum(b);
        return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
      }

      final c = GwColors.dark;
      final band = calendarBandColor(c, Brightness.dark);
      expect(band.a, greaterThan(c.marker.a));
      final blended = Color.alphaBlend(band, c.card);
      expect(contrast(c.body, blended), greaterThanOrEqualTo(3));
      // 카드 바탕과도 구분된다
      expect(contrast(blended, c.card), greaterThan(1.3));
      expect(calendarBandColor(GwColors.light, Brightness.light), GwColors.light.marker);
    });
  });

  group('7 저장 스낵바', () {
    Future<_Repo> pumpReport(
      WidgetTester tester,
      String id, {
      bool scope = true,
      bool savedAlready = false,
    }) async {
      final repo = _Repo(
        notices: {'a': aNotice(), 'u': noticeOf(undated, description: '요약')},
        recommendations: [_rec(withDeadline), _rec(undated)],
        saved: savedAlready ? [savedOf(id == 'a' ? withDeadline : undated)] : const [],
      );
      Widget home = ReportScreen(repository: repo, noticeId: id, openUrl: (_) async => true, today: today);
      if (scope) {
        final nav = ShellNav()..attach(showCalendarFor: (_) {}, isRoot: () => true);
        home = ShellNavScope(nav: nav, child: home);
      }
      await tester.pumpWidget(_app(home));
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('마감일 있는 공고를 저장하면 달력에서 보기가 보인다', (tester) async {
      await pumpReport(tester, 'a');
      await tester.tap(find.byTooltip('저장'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(findText('공고가 저장되었습니다.'), findsOneWidget);
      expect(find.text('달력에서 보기'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 10)); // 저절로 닫힌다(persist: false)
      expect(find.text('달력에서 보기'), findsNothing);
    });

    Future<void> saveAndExpect(WidgetTester tester, String tooltip, String message) async {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(findText(message), findsOneWidget);
      expect(find.text('달력에서 보기'), findsNothing);
    }

    testWidgets('마감일 없는 공고에는 없다', (tester) async {
      await pumpReport(tester, 'u');
      await saveAndExpect(tester, '저장', '공고가 저장되었습니다.');
    });

    testWidgets('저장 취소에는 없다', (tester) async {
      await pumpReport(tester, 'a', savedAlready: true);
      await saveAndExpect(tester, '저장 취소', '저장이 취소되었습니다.');
    });

    testWidgets('스코프가 없으면 없다', (tester) async {
      await pumpReport(tester, 'a', scope: false);
      await saveAndExpect(tester, '저장', '공고가 저장되었습니다.');
    });
  });

  group('8·9 달력에서 보기(앱 구성 그대로)', () {
    Future<NavigatorState> pumpApp(WidgetTester tester, _Repo repo) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        GwittimApp(
          repository: repo,
          openUrl: (_) async => true,
          today: today,
          briefingStore: MemoryBriefingStore(alwaysShown: true),
          caseStore: ApplicationCaseStore(storage: MemoryCaseStorage(), now: () => today),
        ),
      );
      await tester.pumpAndSettle();
      return tester.state<NavigatorState>(find.byType(Navigator).first);
    }

    Future<void> pushReport(WidgetTester tester, NavigatorState nav, _Repo repo) async {
      nav.push(gwRoute(nav.context, (_) => ReportScreen(repository: repo, noticeId: 'a', openUrl: (_) async => true, today: today)));
      await tester.pumpAndSettle();
    }

    testWidgets('8 상세 두 장이 쌓여도 누르면 탭 화면만 남고 달력이 그 마감일을 고른다', (tester) async {
      final repo = _Repo(recommendations: [_rec(withDeadline)], notices: {'a': aNotice()});
      final nav = await pumpApp(tester, repo);
      await pushReport(tester, nav, repo);
      await pushReport(tester, nav, repo);
      await tester.tap(find.byTooltip('저장').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('달력에서 보기'));
      await tester.pump();
      await _elapse(tester, 2500); // 탭 전환 + 띠 + 말풍선이 나올 때까지(말풍선은 약 5.5초 뒤 사라짐)
      expect(nav.canPop(), isFalse);
      final cal = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
      expect(cal.shownMonth, DateTime(2026, 11)); // 달은 오늘이 있는 달 그대로
      expect(cal.selectedDay, DateTime(2026, 11, 24));
      expect(cal.bandNoticeId, 'a');
      expect(find.byKey(const ValueKey('calendar-marks')), findsOneWidget);
      expect(findText(' D-11 · 12월 5일'), findsOneWidget);
    });

    for (final firstSlow in [true, false]) {
      testWidgets('9 달력 탭에서 연 상세에서 저장해도 갱신이 겹쳐도 띠·말풍선 대상은 그 공고, 한 번만 (먼저 시작한 쪽이 ${firstSlow ? '느림' : '빠름'})', (tester) async {
        final dated = summaryOf('a', deadline: dateOnly('2026-11-27'), title: '이번 달 공고');
        final repo = _Repo(recommendations: [_rec(dated)], notices: {'a': noticeOf(dated, description: '요약')});
        final nav = await pumpApp(tester, repo);
        await tester.tap(find.text('달력'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('day-11-27')));
        await tester.pumpAndSettle();
        await tester.tap(findTextContaining('이번 달 공고').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('저장'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        repo.delays.addAll(
          firstSlow ? [const Duration(milliseconds: 600), const Duration(milliseconds: 50)] : [const Duration(milliseconds: 50), const Duration(milliseconds: 600)],
        );
        await tester.tap(find.text('달력에서 보기'));
        await _elapse(tester, 1500); // 지연된 응답이 모두 도착하도록
        await tester.pumpAndSettle();
        expect(nav.canPop(), isFalse);
        final cal = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
        expect(cal.selectedDay, DateTime(2026, 11, 27));
        expect(cal.freshIds, {'a'});
        expect(cal.bandNoticeId, 'a');
        expect(cal.bandVisible, isFalse); // 띠는 걷히고
        expect(find.byKey(const ValueKey('due-pill')), findsOneWidget); // 마감 알약만 남는다
        expect(find.byKey(const ValueKey('fresh-row-a')), findsOneWidget);
      });
    }
  });

  group('11 애니메이션 줄이기: 첫 프레임이 마지막 모습', () {
    testWidgets('상세 분석 카드: 칩이 다 보이고 빛 띠 없음', (tester) async {
      _still(tester);
      await tester.pumpWidget(_app(Scaffold(body: ListView(children: [_action()]))));
      for (final t in analysisReportSections) {
        expect(
          tester.widgetList<Opacity>(find.ancestor(of: findText(t), matching: find.byType(Opacity))).every((o) => o.opacity == 1),
          isTrue,
        );
      }
      expect(
        tester.widgetList<Opacity>(find.ancestor(of: find.byKey(const ValueKey('analysis-preview')), matching: find.byType(Opacity))).every((o) => o.opacity == 1),
        isTrue,
      );
      expect(find.descendant(of: find.byKey(const ValueKey('analysis-preview')), matching: find.byIcon(Icons.check_rounded)), findsNWidgets(2));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('analysis-beam')), findsNothing);
    });

    testWidgets('기다리는 화면: 띠 없음, 응답 오면 바로 닫힘', (tester) async {
      _still(tester);
      final repo = _Repo()..analysisCompleter = Completer();
      final l = _Launcher();
      await tester.pumpWidget(l.build(repo));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('analysis-progress')), findsNothing);
      repo.analysisCompleter!.complete(_response());
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(l.closed, isTrue);
    });

    testWidgets('리포트: reveal이어도 첫 프레임부터 모두 보임', (tester) async {
      _still(tester);
      await tester.pumpWidget(_app(AnalysisReportScreen(response: _response(), reveal: true)));
      for (final t in analysisReportSections) {
        expect(
          tester.widgetList<Opacity>(find.ancestor(of: findText(t), matching: find.byType(Opacity))).every((o) => o.opacity == 1),
          isTrue,
        );
      }
    });

    testWidgets('달력: 새 저장 형광펜이 처음부터 그려져 있음', (tester) async {
      _still(tester);
      final repo = _Repo(recommendations: [_rec(withDeadline)], notices: {'a': aNotice()});
      await tester.pumpWidget(_app(Scaffold(body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: today))));
      await tester.pumpAndSettle();
      final state = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
      await repo.saveNotice('a');
      state.reload();
      await tester.pump();
      await tester.pump();
      // 띠는 처음부터 다 그려져 있고, 말풍선도 '…' 없이 바로 보인다
      expect(find.byKey(const ValueKey('calendar-marks')), findsOneWidget);
      expect(findText(' D-11 · 12월 5일'), findsOneWidget);
      expect(find.byKey(const ValueKey('typing')), findsNothing);
      expect(state.freshIds, {'a'});
    });

    testWidgets('요약 말풍선: 투명하지 않음', (tester) async {
      _still(tester);
      final repo = _Repo(notices: {'a': aNotice()});
      await tester.pumpWidget(_app(ReportScreen(repository: repo, noticeId: 'a', openUrl: (_) async => true, today: today)));
      await tester.pump();
      await tester.pump();
      expect(
        tester.widgetList<Opacity>(find.ancestor(of: findText('한 줄로 말하면'), matching: find.byType(Opacity))).every((o) => o.opacity == 1),
        isTrue,
      );
    });
  });

  testWidgets('4 요약 말풍선: 열 때 한 번만 나타나고 다시 그려도 반복하지 않음', (tester) async {
    final repo = _Repo(notices: {'a': aNotice()});
    await tester.pumpWidget(_app(ReportScreen(repository: repo, noticeId: 'a', openUrl: (_) async => true, today: today)));
    await tester.pump();
    await tester.pump();
    double opacity() => tester
        .widgetList<Opacity>(find.ancestor(of: findText('한 줄로 말하면'), matching: find.byType(Opacity)))
        .fold(1.0, (a, o) => a * o.opacity);
    expect(opacity(), 0);
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    await tester.tap(find.byTooltip('저장'));
    await tester.pump();
    expect(opacity(), 1); // 저장으로 다시 그려져도 반복하지 않음
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });
}
