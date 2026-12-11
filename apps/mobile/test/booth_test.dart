import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/auth/auth_gate.dart';
import 'package:gwittim/auth/google_sign_in_button.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/reminders.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/ui/booth.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/first_tips.dart';
import 'package:gwittim/ui/intro.dart';
import 'package:gwittim/ui/intro_scene.dart';
import 'package:gwittim/ui/profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_gate_test.dart' show FakeAuth, settle;
import 'finders.dart';

/// 시연 채우기 부름을 세고, [refillFails]면 서버 설정이 꺼진 것처럼 404를 낸다
class _RefillRepo extends SampleNoticeRepository {
  int refills = 0;
  RepositoryErrorKind? refillFails;

  @override
  Future<Credits> demoRefillCredits() async {
    refills++;
    if (refillFails case final kind?) throw RepositoryException(kind, fromServer: true);
    return super.demoRefillCredits();
  }
}

class _Notifier implements ReminderNotifier {
  List<PlannedReminder>? last;
  @override
  Future<void> replaceAll(List<PlannedReminder> plan) async => last = plan;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late BoothSettings booth;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    boothUi = true;
    booth = BoothSettings.instance = BoothSettings();
  });
  tearDown(() {
    boothUi = const bool.fromEnvironment('GWITTIM_DEMO');
    BoothSettings.instance = BoothSettings();
  });

  Future<_RefillRepo> loaded(WidgetTester tester) async {
    final repo = _RefillRepo();
    await tester.runAsync(repo.preload);
    return repo;
  }

  Future<FakeAuth> gate(WidgetTester tester, NoticeRepository repo, {FakeAuth? auth}) async {
    auth ??= FakeAuth();
    await tester.pumpWidget(
      AuthGate(
        auth: auth,
        repositoryFor: (_) => repo,
        openUrl: (_) async => true,
        briefingStore: MemoryBriefingStore(alwaysShown: true),
      ),
    );
    auth.start();
    await settle(tester);
    return auth;
  }

  Future<void> openProfile(WidgetTester tester, String target) async {
    await tester.tap(find.byTooltip('내 정보'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text(target),
      300,
      scrollable: find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first,
    );
    await settle(tester);
  }

  group('게스트로만 시작 (§3)', () {
    testWidgets('켜면 Google 버튼이 회색으로 남고, 누르면 로그인 창 없이 안내', (tester) async {
      await booth.setGuestOnly(true);
      final repo = await loaded(tester);
      final auth = await gate(tester, repo);
      final button = tester.widget<GoogleSignInButton>(find.byType(GoogleSignInButton));
      expect(button.blockedLook, isTrue);
      await tester.tap(find.text('Google 계정으로 시작하기'));
      await settle(tester);
      expect(auth.signInCalls, 0);
      expect(findText('시연 모드라 Google 로그인을 쓸 수 없습니다. 로그인 없이 둘러보기로 시작합니다.'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '로그인 없이 둘러보기'), findsOneWidget);
    });

    testWidgets('끄면 지금처럼 Google 로그인', (tester) async {
      final repo = await loaded(tester);
      final auth = await gate(tester, repo);
      expect(tester.widget<GoogleSignInButton>(find.byType(GoogleSignInButton)).blockedLook, isFalse);
      await tester.tap(find.text('Google 계정으로 시작하기'));
      await settle(tester);
      expect(auth.signInCalls, 1);
    });

    testWidgets('시연 빌드가 아니면 켜져 있어도 쓰지 않는다', (tester) async {
      boothUi = false;
      await booth.setGuestOnly(true);
      final repo = await loaded(tester);
      final auth = await gate(tester, repo);
      await tester.tap(find.text('Google 계정으로 시작하기'));
      await settle(tester);
      expect(auth.signInCalls, 1);
    });
  });

  group('게스트 크레딧 (§4)', () {
    testWidgets('게스트로 들어오면 시연 채우기를 한 번 불러 5개', (tester) async {
      final repo = await loaded(tester)..debugSetBalance(3);
      await gate(tester, repo);
      await tester.tap(find.text('로그인 없이 둘러보기'));
      await settle(tester);
      expect(repo.refills, 1);
      expect((await repo.getCredits()).balance, Credits.max);
      expect(booth.refillOff, isFalse);
    });

    testWidgets('Google 계정은 채우지 않는다', (tester) async {
      final repo = await loaded(tester);
      await gate(tester, repo);
      await tester.tap(find.text('Google 계정으로 시작하기'));
      await settle(tester);
      expect(repo.refills, 0);
    });

    testWidgets('서버 시연 채우기가 꺼져 있으면(404) 오류 창 없이 들어가고 설정 칸에 꺼짐 표시', (tester) async {
      final repo = await loaded(tester)..refillFails = RepositoryErrorKind.notFound;
      await gate(tester, repo);
      await tester.tap(find.text('로그인 없이 둘러보기'));
      await settle(tester);
      expect(booth.refillOff, isTrue);
      expect(find.byType(SnackBar), findsNothing);
      await openProfile(tester, '시연 초기화');
      expect(findText('서버 시연 채우기 꺼짐'), findsOneWidget);
    });

    testWidgets('통신 실패는 꺼짐으로 보지 않는다', (tester) async {
      final repo = await loaded(tester)..refillFails = RepositoryErrorKind.unavailable;
      await gate(tester, repo);
      await tester.tap(find.text('로그인 없이 둘러보기'));
      await settle(tester);
      expect(booth.refillOff, isFalse);
    });
  });

  group('시연 설정 칸·초기화 (§2·§5)', () {
    testWidgets('게스트: 확인 창 → 계정 삭제 → 기기 기록 지움, 화면·시연 설정은 남고 로그인 화면으로', (tester) async {
      SharedPreferences.setMockInitialValues({
        'application_cases': '{}',
        'todo_checks': '{}',
        'first_tips_seen': ['intro_scene'],
        'reminder_enabled': false,
        'major_picks': '{}',
        'theme_mode': 'dark',
        BoothSettings.loopKey: true,
      });
      final repo = await loaded(tester);
      final auth = await gate(tester, repo);
      await tester.tap(find.text('로그인 없이 둘러보기'));
      await settle(tester);
      await openProfile(tester, '시연 초기화');
      expect(find.text('게스트로만 시작'), findsOneWidget);
      expect(find.text('시작 장면 반복'), findsOneWidget);

      await tester.tap(find.text('시연 초기화'));
      await settle(tester);
      expect(find.text('처음 상태로 되돌리시겠습니까?'), findsOneWidget);
      await tester.tap(find.text('되돌리기'));
      await settle(tester);

      expect(auth.deleteCalls, 1);
      expect(auth.events, ['data', 'account']);
      expect(find.text('로그인 없이 둘러보기'), findsOneWidget);
      expect(booth.signedOut, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('application_cases'), isNull);
      expect(prefs.getString('todo_checks'), isNull);
      expect(prefs.getStringList('first_tips_seen'), isNull);
      expect(prefs.getString('major_picks'), isNull);
      expect(prefs.getBool('reminder_enabled'), isTrue);
      expect(prefs.getString('theme_mode'), 'dark');
      expect(prefs.getBool(BoothSettings.loopKey), isTrue);
    });

    testWidgets('취소하면 아무것도 지우지 않는다', (tester) async {
      final repo = await loaded(tester);
      final auth = await gate(tester, repo);
      await tester.tap(find.text('로그인 없이 둘러보기'));
      await settle(tester);
      await openProfile(tester, '시연 초기화');
      await tester.tap(find.text('시연 초기화'));
      await settle(tester);
      await tester.tap(find.text('취소'));
      await settle(tester);
      expect(auth.deleteCalls, 0);
      expect(auth.isGuest, isTrue);
    });

    testWidgets('Google 계정이면 초기화를 막고 안내만', (tester) async {
      final repo = await loaded(tester);
      final auth = await gate(tester, repo);
      await tester.tap(find.text('Google 계정으로 시작하기'));
      await settle(tester);
      await openProfile(tester, '시연 초기화');
      expect(findText('게스트로 시작한 뒤 씁니다.'), findsOneWidget);
      await tester.tap(find.text('시연 초기화'));
      await settle(tester);
      expect(find.text('처음 상태로 되돌리시겠습니까?'), findsNothing);
      expect(auth.deleteCalls, 0);
    });

    testWidgets('켬끔은 기기에 남는다', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final loaded = await BoothSettings.load();
      await loaded.setGuestOnly(true);
      await loaded.setLoop(true);
      final again = await BoothSettings.load();
      expect(again.guestOnly, isTrue);
      expect(again.loop, isTrue);
    });

    testWidgets('시연 빌드가 아니면 시연 설정 칸이 없다', (tester) async {
      boothUi = false;
      final repo = await loaded(tester);
      await gate(tester, repo);
      await tester.tap(find.text('로그인 없이 둘러보기'));
      await settle(tester);
      await openProfile(tester, '오픈소스 라이선스');
      expect(find.text('시연 설정'), findsNothing);
      expect(find.text('시연 초기화'), findsNothing);
    });
  });

  group('시연용 프로필 (§10)', () {
    const first = '명지전문대학 컴퓨터공학과 2학년';
    const second = '숭의여자대학교 시각디자인과 2학년';

    Future<SampleNoticeRepository> fresh(WidgetTester tester) async {
      final repo = SampleNoticeRepository(personalized: false);
      await tester.runAsync(repo.preload);
      return repo;
    }

    testWidgets('첫 입력 안내에 3개, 누르면 세 단계 없이 그 값으로 저장하고 홈으로', (tester) async {
      final repo = await fresh(tester);
      await gate(tester, repo);
      await tester.tap(find.text('로그인 없이 둘러보기'));
      await settle(tester);
      expect(find.byType(ProfileEditScreen), findsOneWidget);
      await tester.scrollUntilVisible(find.text('명지전문대학 일본어과 1학년'), 200,
          scrollable: find.descendant(of: find.byType(ProfileEditScreen), matching: find.byType(Scrollable)).first);
      expect(find.text(first), findsOneWidget);
      expect(find.text(second), findsOneWidget);
      expect(find.text('AI·데이터 · 소프트웨어 개발 · 창업'), findsOneWidget);

      await tester.tap(find.text(first));
      await settle(tester);
      expect(find.byType(ProfileEditScreen), findsNothing);
      final saved = await repo.getProfile();
      expect(saved?.majorId, 'mjc.computer_engineering');
      expect(saved?.grade, 2);
      expect(saved?.enrollmentStatus, 'enrolled');
      expect(saved?.interestIds, ['ai_data', 'software', 'startup']);
      expect(saved?.targetRoleIds, ['data_ai', 'software_developer']);
    });

    testWidgets('내 정보 시연 설정에서 바꾸면 저장하고 지금 프로필에 체크', (tester) async {
      final repo = await fresh(tester);
      await gate(tester, repo);
      await tester.tap(find.text('로그인 없이 둘러보기'));
      await settle(tester);
      await tester.tap(find.text('나중에 입력'));
      await settle(tester);
      await openProfile(tester, second);
      expect(find.text('시연용 프로필'), findsOneWidget);
      await tester.tap(find.text(second));
      await settle(tester);
      expect(find.text('시연용 프로필로 바꿨습니다.'), findsOneWidget);
      expect((await repo.getProfile())?.majorId, 'sewu.visual_design');
      final row = find.ancestor(of: find.text(second), matching: find.byType(InkWell)).first;
      expect(find.descendant(of: row, matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
    });

    testWidgets('Google 계정이면 내 정보에 프리셋이 없다(프로필을 덮어쓰지 않음)', (tester) async {
      final repo = await loaded(tester);
      await gate(tester, repo);
      await tester.tap(find.text('Google 계정으로 시작하기'));
      await settle(tester);
      await openProfile(tester, '시연 초기화');
      expect(find.text('시연용 프로필'), findsNothing);
      expect(find.text(first), findsNothing);
    });

    testWidgets('시연 빌드가 아니면 첫 입력 안내에 프리셋이 없다', (tester) async {
      boothUi = false;
      final repo = await fresh(tester);
      await gate(tester, repo);
      await tester.tap(find.text('로그인 없이 둘러보기'));
      await settle(tester);
      expect(find.byType(ProfileEditScreen), findsOneWidget);
      expect(find.text('시연용 프로필로 바로 시작'), findsNothing);
      expect(find.text(first), findsNothing);
    });
  });
  test('기기 초기화: 알림 예약을 모두 거두고 첫 안내 기록을 지운다', () async {
    SharedPreferences.setMockInitialValues({'reminder_timings': ['dayOf'], 'agent_chips': '{}'});
    final notifier = _Notifier();
    final reminders = ReminderService(notifier: notifier, prefs: MemoryReminderPrefs());
    final tips = FirstTips(store: MemoryFirstTipStore({'intro_scene'}), seen: {'intro_scene'});
    await resetBoothDevice(reminders: reminders, tips: tips);
    expect(notifier.last, isEmpty);
    expect(reminders.enabled, isTrue);
    expect(tips.seen('intro_scene'), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('reminder_timings'), isNull);
    expect(prefs.getString('agent_chips'), isNull);
  });

  group('시작 장면 반복 (§6)', () {
    Future<void> start(WidgetTester tester, BoothSettings b, {bool scene = false}) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Intro(scene: scene, booth: b, child: const MaterialApp(home: Text('로그인 화면'))),
      );
      await tester.pump();
    }

    const cycle = Duration(milliseconds: SceneTime.total + 1000 + 200);

    testWidgets('켜져 있고 로그인 전이면 끝나도 다시 처음부터, 본 기록은 남기지 않는다', (tester) async {
      await booth.setLoop(true);
      booth.signedOut = true;
      var seen = 0;
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Intro(scene: true, onSceneSeen: () => seen++, booth: booth, child: const MaterialApp(home: Text('로그인 화면'))),
      );
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(cycle);
        expect(find.byType(IntroScene), findsOneWidget);
      }
      expect(seen, 0);
      // 정리: 눌러서 멈춤
      await tester.tapAt(const Offset(206, 600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('로고 구간에서도 누르면 흐려지며 로그인 화면, 다음 로그아웃 때 다시', (tester) async {
      await booth.setLoop(true);
      booth.signedOut = true;
      await start(tester, booth);
      await tester.pump(const Duration(milliseconds: 300)); // 로고 구간(건너뛰기 전 구간)
      await tester.tapAt(const Offset(206, 600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.byType(IntroScene), findsNothing);
      expect(find.text('로그인 화면'), findsOneWidget);
      // 손을 안 대도 다시 돌지 않는다
      await tester.pump(cycle);
      expect(find.byType(IntroScene), findsNothing);
      // 로그인 → 로그아웃(초기화)하면 다시
      booth.signedOut = false;
      booth.signedOut = true;
      await tester.pump();
      expect(find.byType(IntroScene), findsOneWidget);
      await tester.tapAt(const Offset(206, 600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('로그인 상태면 돌지 않는다', (tester) async {
      await booth.setLoop(true);
      booth.signedOut = false;
      await start(tester, booth);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(IntroScene), findsNothing);
    });

    testWidgets('꺼져 있으면 돌지 않는다', (tester) async {
      booth.signedOut = true;
      await start(tester, booth);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(IntroScene), findsNothing);
    });
  });
}
