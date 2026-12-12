import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/auth/auth_gate.dart';
import 'package:gwittim/auth/google_sign_in_button.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/agent_data.dart';
import 'package:gwittim/ui/agent_flow.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/home_screen.dart';
import 'package:gwittim/ui/home_widgets.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'app_test.dart' show OneNoticeRepository, notice;
import 'auth_gate_test.dart' show FakeAuth;
import 'finders.dart';
import 'home_briefing_test.dart' show ListRepo, entry, savedOne;
import 'report_verdict_test.dart' show reportNotice, rec;

/// 전역 글꼴 배율 상한. 기기 글자 크기를 최대로 키워도 앱은 [maxTextScale]배까지만 키운다.
void main() {
  final today = DateTime(2026, 10, 17);

  Future<void> pumpApp(WidgetTester tester, {BriefingStore? store}) async {
    final repo = SampleNoticeRepository(today: today);
    await tester.runAsync(repo.preload);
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

  /// 360 폭 폰, 기기 글자 크기 2배
  void smallPhoneBigText(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    tester.view.padding = const FakeViewPadding(top: 72, bottom: 72);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  for (final brightness in Brightness.values) {
    testWidgets('포스터 상세 확대·복귀, 큰 글자 $brightness', (tester) async {
      smallPhoneBigText(tester);
      final base = notice();
      const url = 'https://mjcms.mjc.ac.kr/crosseditor/binary/images/test.png';
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder);
      final picture = recorder.endRecording();
      final image = await tester.runAsync(() => picture.toImage(100, 350));
      picture.dispose();
      final cache = PaintingBinding.instance.imageCache;
      cache.putIfAbsent(
        const NetworkImage(url),
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image!)),
        ),
      );
      addTearDown(() => cache.evict(const NetworkImage(url)));
      final repo = OneNoticeRepository(
        Notice(
          summary: base.summary,
          eligibility: base.eligibility,
          description: null,
          sourceId: 'mjc_www_notice',
          activityPeriod: null,
          applicationStart: null,
          lastVerifiedAt: null,
          posterUrl: url,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(brightness),
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: child!,
          ),
          home: ReportScreen(
            repository: repo,
            noticeId: 'n',
            openUrl: (_) async => true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.bySemanticsLabel('포스터 크게 보기');
      // 포스터는 일정 아래(D-083)라 첫 화면 밖이다. 목록이 그릴 때까지 내려간다
      await tester.scrollUntilVisible(button, 200, scrollable: _vertical.first);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle(); // 스크롤 뒤 포스터의 새 위치가 화면에 반영된 다음 누른다.
      final position = tester.state<ScrollableState>(_vertical.first).position;
      final offset = position.pixels;
      for (final back in [false, true]) {
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<InteractiveViewer>(find.byType(InteractiveViewer))
              .maxScale,
          5,
        );
        final viewer = find.byType(InteractiveViewer);
        final transform = find.descendant(of: viewer, matching: find.byType(Transform)).first;
        final center = tester.getCenter(viewer);
        final left = await tester.startGesture(center - const Offset(30, 0), pointer: 1);
        final right = await tester.startGesture(center + const Offset(30, 0), pointer: 2);
        for (final distance in [55.0, 90.0]) {
          await left.moveTo(center - Offset(distance, 0));
          await right.moveTo(center + Offset(distance, 0));
          await tester.pump();
        }
        await left.up();
        await right.up();
        final zoom = tester.widget<Transform>(transform).transform.clone();
        expect(zoom.getMaxScaleOnAxis(), greaterThan(1));
        await tester.drag(viewer, const Offset(0, -65));
        await tester.pump();
        expect(tester.widget<Transform>(transform).transform, isNot(zoom));
        if (back) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byTooltip('닫기'));
        }
        await tester.pumpAndSettle();
        expect(position.pixels, offset);
        expect(button, findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('포스터를 기다리거나 디코딩에 실패해도 상세 행동을 유지한다', (tester) async {
    const url = 'https://mjcms.mjc.ac.kr/crosseditor/binary/images/invalid.png';
    final frame = Completer<ImageInfo>();
    final cache = PaintingBinding.instance.imageCache;
    cache.putIfAbsent(const NetworkImage(url), () => OneFrameImageStreamCompleter(frame.future));
    addTearDown(() => cache.evict(const NetworkImage(url)));
    final base = notice();
    final repo = OneNoticeRepository(Notice(
      summary: base.summary, eligibility: base.eligibility, description: null,
      activityPeriod: null, applicationStart: null, lastVerifiedAt: null, posterUrl: url,
    ));
    await tester.pumpWidget(MaterialApp(
      theme: gwittimTheme(),
      home: ReportScreen(repository: repo, noticeId: 'n', openUrl: (_) async => true),
    ));
    await tester.pump();
    // 포스터는 일정 아래(D-083)라 첫 화면 밖이다. 내려가 불러오는 자리를 본다
    await tester.scrollUntilVisible(find.bySemanticsLabel('불러오는 중'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.bySemanticsLabel('불러오는 중'), findsWidgets);
    // 체크리스트는 포스터 위(결론 카드 아래)에 있다
    await tester.scrollUntilVisible(find.text('지원 전 체크리스트'), -200, scrollable: find.byType(Scrollable).first);
    expect(find.text('지원 전 체크리스트'), findsOneWidget);
    expect(find.text('포스터 크게 보기'), findsNothing);
    frame.completeError(StateError('decoding failed'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('불러오는 중'), findsNothing);
    expect(find.text('포스터 크게 보기'), findsNothing);
    // 포스터 자리가 사라져도 체크리스트는 그대로 있다
    await tester.scrollUntilVisible(find.text('지원 전 체크리스트'), -200, scrollable: find.byType(Scrollable).first);
    expect(find.text('지원 전 체크리스트'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('360 폭·글자 2배 로그인 화면: Google·둘러보기 버튼과 30일 안내·약관이 넘치지 않는다 ($mode)', (tester) async {
      smallPhoneBigText(tester);
      final auth = FakeAuth();
      await tester.pumpWidget(
        AuthGate(
          auth: auth,
          repositoryFor: (_) => SampleNoticeRepository(),
          openUrl: (_) async => true,
          themeController: ThemeController(initial: mode),
        ),
      );
      auth.start();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      const bottom = 780.0 - 24;
      for (final target in [
        find.byType(GoogleSignInButton),
        find.text('로그인 없이 둘러보기'),
        find.text('게스트 정보는 30일 뒤 삭제됩니다.'),
        find.textContaining('동의한 것으로 봅니다'),
      ]) {
        expect(target, findsOneWidget);
        expect(tester.getRect(target).bottom, lessThanOrEqualTo(bottom));
      }
    });
  }

  testWidgets('기기 글자 크기 2배여도 앱 안에서는 1.3배', (tester) async {
    smallPhoneBigText(tester);
    await pumpApp(tester);
    expect(MediaQuery.textScalerOf(tester.element(find.byType(HomeShell))).scale(10), closeTo(13, 0.001));
  });

  testWidgets('기기 글자 크기가 1.3배보다 작으면 그대로 따른다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.15;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester);
    expect(MediaQuery.textScalerOf(tester.element(find.byType(HomeShell))).scale(10), closeTo(11.5, 0.001));
  });

  // 넘치면(RenderFlex overflow 등) 그 화면 이름과 함께 실패한다.
  testWidgets('360 폭·큰 글자: 브리핑, 네 탭, 내 정보·크레딧·프로필 고치기, 학교 밖 기회 찾기, 공고 리포트가 넘치지 않는다', (tester) async {
    smallPhoneBigText(tester);
    void noOverflow(String where) => expect(tester.takeException(), isNull, reason: where);

    await pumpApp(tester, store: MemoryBriefingStore()); // 하루 첫 실행이라 브리핑이 뜬다
    expect(find.byTooltip('브리핑 닫기'), findsOneWidget);
    await scrollToEnd(tester);
    noOverflow('브리핑');
    await tester.tap(find.byTooltip('브리핑 닫기'));
    await tester.pumpAndSettle();

    for (final tab in ['오늘', '공고', '달력', '저장함']) {
      await tester.tap(find.descendant(of: find.byType(GwTabBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
      await scrollToEnd(tester);
      noOverflow('$tab 탭');
    }

    await tester.tap(find.descendant(of: find.byType(GwTabBar), matching: find.text('오늘')));
    await tester.pumpAndSettle();
    await scrollToEnd(tester, up: true); // 내 정보 버튼은 홈 머리에 있다
    await tester.tap(find.byTooltip('내 정보'));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    noOverflow('내 정보');
    await tester.tap(find.text('크레딧'));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    noOverflow('크레딧');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await scrollToEnd(tester, up: true);
    await tester.tap(find.text('고치기'));
    await tester.pumpAndSettle();
    for (final step in ['학적', '관심 분야', '희망 직무']) {
      await scrollToEnd(tester);
      noOverflow('프로필 고치기 $step');
      if (step != '희망 직무') {
        await tester.tap(find.text('다음'));
        await tester.pumpAndSettle();
      }
    }
    for (var i = 0; i < 4; i++) {
      await tester.binding.handlePopRoute(); // 단계마다 앞으로, 첫 단계에서 닫고, 내 정보도 닫는다
      await tester.pumpAndSettle();
    }

    // 학교 밖 기회 찾기 입구는 공고 탭 칩 줄 아래에 있다 (D-049)
    await tester.tap(find.descendant(of: find.byType(GwTabBar), matching: find.text('공고')));
    await tester.pumpAndSettle();
    await scrollToEnd(tester, up: true);
    await tester.tap(findTextContaining('학교 밖 기회 찾기').hitTestable());
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    noOverflow('학교 밖 기회 찾기');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(GwTabBar), matching: find.text('오늘')));
    await tester.pumpAndSettle();
    await scrollToEnd(tester, up: true);

    // 홈 마감 줄을 눌러 리포트를 연다 (D-050: 홈에는 공고 카드 대신 목록 줄)
    await tester.scrollUntilVisible(findText(_projectTitle), 300, scrollable: _vertical.hitTestable().first);
    await tester.tap(findText(_projectTitle).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(ReportScreen), findsOneWidget);
    await scrollToEnd(tester);
    noOverflow('공고 리포트');
  });

  testWidgets('360 폭·큰 글자: 상세 분석 질문 화면이 넘치지 않는다', (tester) async {
    smallPhoneBigText(tester);
    final repo = SampleNoticeRepository(today: today);
    await tester.runAsync(repo.preload);
    await tester.pumpWidget(
      GwMaterialApp(
        themeController: ThemeController(),
        home: AgentQuestionScreen(repository: repo, store: MemoryAgentChipStore()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('파이썬'), findsOneWidget);
    await scrollToEnd(tester);
    expect(tester.takeException(), isNull);
  });

  // ux-feedback-1201-spec §C: 브리핑 오늘 마감 카드·숫자 칸, 최신 모드(프로필을 미룬) 홈의 프로필 안내 한 줄
  testWidgets('360 폭·큰 글자: 브리핑 오늘 마감 카드·숫자 칸과 최신 모드 홈의 프로필 안내 한 줄이 넘치지 않는다', (tester) async {
    smallPhoneBigText(tester);
    final repo = ListRepo(
      [
        for (var i = 1; i <= 4; i++)
          entry('[합성 샘플] 아주 긴 제목의 오늘 마감 공고 $i번 참가자 모집 안내', deadline: '2026-10-17'),
        entry('[합성 샘플] 다음 주 마감 공고', deadline: '2026-10-22'),
      ],
      saved: [
        savedOne('[합성 샘플] 저장한 긴 제목의 오늘 마감 공고', deadline: '2026-10-17'),
        savedOne('[합성 샘플] 마감이 바뀐 저장 공고', deadline: '2026-10-25', was: '2026-10-22'),
      ],
      personalized: false,
    );
    await tester.runAsync(repo.preload);
    await tester.pumpWidget(
      GwittimApp(repository: repo, openUrl: (_) async => true, today: today, briefingStore: MemoryBriefingStore()),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('브리핑 닫기'), findsOneWidget); // 오늘 마감·마감 변경이 있어 하루 첫 실행에 뜬다
    expect(findTextContaining('오늘 신청이 마감되는'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '브리핑 머리·오늘 마감 카드');
    await scrollToEnd(tester);
    expect(tester.takeException(), isNull, reason: '브리핑 끝');
    await tester.tap(find.byTooltip('브리핑 닫기'));
    await tester.pumpAndSettle();
    final line = findText('프로필 입력하고 맞춤 추천 받기');
    await tester.scrollUntilVisible(
      line,
      200,
      scrollable: find.descendant(of: find.byType(HomeScreen), matching: find.byType(Scrollable)).first,
    );
    await tester.pumpAndSettle();
    expect(line.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '프로필 안내 한 줄');
    await scrollToEnd(tester);
    expect(tester.takeException(), isNull, reason: '최신 모드 홈 끝');
  });

  // home-report-clarity-spec §5: 펼친 이번 주 마감 카드와 리포트 결론 카드
  testWidgets('360 폭·큰 글자: 홈 커버 카드·지금 할 일 카드, 리포트 결론 카드가 넘치지 않는다', (tester) async {
    smallPhoneBigText(tester);
    final repo = ListRepo([
      for (var i = 1; i <= 8; i++)
        entry(
          '[합성 샘플] 아주 긴 제목의 이번 주 마감 공고 $i번 참가자 모집 안내',
          deadline: '2026-10-${16 + i}',
          reasons: const ['interest_match', 'role_match', 'major_match'],
          published: i >= 6 ? '2026-10-16' : null,
        ),
    ], saved: [savedOne('[합성 샘플] 저장한 긴 제목의 공고 하나', deadline: '2026-10-18'), savedOne('[합성 샘플] 저장한 긴 제목의 공고 둘', deadline: '2026-10-19')]);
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
    // 가로 커버 카드를 끝까지 넘기고, 지금 할 일 카드의 '그 외' 펼침까지 연다
    // (큰 글자에서는 지금 할 일 카드가 길어 가로 목록이 화면 아래에 있다)
    await tester.scrollUntilVisible(
      find.byType(CoverStrip),
      300,
      scrollable: find.descendant(of: find.byType(HomeScreen), matching: find.byType(Scrollable)).first,
    );
    await tester.fling(find.byType(CoverStrip), const Offset(-3000, 0), 3000);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '커버 카드 가로 목록');
    final more = findTextContaining('그 외 저장한 공고');
    await tester.ensureVisible(more);
    await tester.tap(more.hitTestable());
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    expect(tester.takeException(), isNull, reason: '홈 끝');

    await tester.pumpWidget(
      GwMaterialApp(
        themeController: ThemeController(),
        home: ReportScreen(
          repository: OneNoticeRepository(
            reportNotice(note: '예산 소진 시까지 선착순으로 접수하며 조기 마감될 수 있음', unresolved: ['직전 학기 평점 3.0 이상']),
          ),
          noticeId: 'n',
          openUrl: (_) async => true,
          today: today,
          recommendation: rec(
            'needs_check',
            results: const [
              ConditionResult(field: 'grade', status: 'unknown', evidence: '2~3학년', unknownReason: 'profile_missing'),
              ConditionResult(field: 'enrollment_status', status: 'unknown', evidence: '재학생', unknownReason: 'profile_missing'),
            ],
            reasons: const ['interest_match', 'role_match', 'major_match'],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(reportVerdictKey), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '리포트 결론 카드');
    await scrollToEnd(tester);
    expect(tester.takeException(), isNull, reason: '리포트 끝까지');
  });
}

const _projectTitle = '[합성 샘플] 컴퓨터공학과 프로젝트 발표회 참가자 모집';

final _vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);

/// 보이는 화면의 세로 스크롤을 끝까지 내리며(up이면 맨 위까지 올리며) 그린다.
Future<void> scrollToEnd(WidgetTester tester, {bool up = false}) async {
  for (var i = 0; i < 40; i++) {
    final visible = _vertical.hitTestable();
    if (visible.evaluate().isEmpty) return;
    final position = tester.state<ScrollableState>(visible.first).position;
    if (up ? position.pixels <= position.minScrollExtent : position.pixels >= position.maxScrollExtent) return;
    await tester.drag(visible.first, Offset(0, up ? 400 : -400));
    await tester.pumpAndSettle();
  }
}
