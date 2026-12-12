import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/auth/auth_gate.dart';
import 'package:gwittim/auth/auth_service.dart';
import 'package:gwittim/auth/google_sign_in_button.dart';
import 'package:gwittim/data/last_recommendations.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/legal.dart';
import 'package:gwittim/ui/profile_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'finders.dart';

class _AccountRepo extends SampleNoticeRepository implements HasLastRecommendations {
  _AccountRepo(this.lastRecommendations);

  @override
  final LastRecommendations lastRecommendations;
}

class FakeAuth implements AuthService {
  FakeAuth({this.failWith, this.completes = true});

  final Object? failWith;

  /// false면 로그인 창이 닫히거나 뜨지 않은 것처럼 false를 돌려준다
  final bool completes;
  final _state = StreamController<bool>.broadcast();
  bool _signedIn = false;
  int signInCalls = 0;

  void start() => _state.add(false);

  @override
  Stream<bool> get signedIn => _state.stream;

  @override
  Future<String?> idToken({bool refresh = false}) async => _signedIn ? 'fake-id-token' : null;

  @override
  Future<bool> signInWithGoogle() async {
    signInCalls++;
    if (failWith != null) throw failWith!;
    if (!completes) return false;
    _signedIn = true;
    _state.add(true);
    return true;
  }

  @override
  Future<void> signOut() async {
    _signedIn = false;
    _guest = false;
    _state.add(false);
  }

  bool _guest = false;
  int guestSignInCalls = 0;
  Object? guestFailsWith;

  /// 게스트 끝내기 순서 확인용: 'data'(서버 삭제) → 'account'(계정 삭제)
  final events = <String>[];

  @override
  bool get isGuest => _signedIn && _guest;

  @override
  String? get displayName => null;

  @override
  Future<void> signInAsGuest() async {
    guestSignInCalls++;
    if (guestFailsWith != null) throw guestFailsWith!;
    _signedIn = true;
    _guest = true;
    _state.add(true);
  }

  /// 탈퇴 때 계정 다시 확인에 응하는지
  bool reauthenticates = true;
  Object? deleteFailsWith;
  int deleteCalls = 0;

  /// 계정을 지운 뒤 끝났다고 돌려주기까지 걸리는 시간. Firebase는 로그인 상태를 먼저 바꾸고
  /// Google 로그아웃을 기다린 뒤에 돌아온다.
  Duration returnsAfter = Duration.zero;

  @override
  Future<bool> deleteAccount(Future<void> Function() deleteData) async {
    deleteCalls++;
    if (!_guest && !reauthenticates) return false; // 게스트는 다시 확인하지 않는다
    await deleteData();
    events.add('data');
    if (deleteFailsWith != null) throw deleteFailsWith!;
    events.add('account');
    _signedIn = false;
    _guest = false;
    _state.add(false);
    if (returnsAfter > Duration.zero) await Future<void>.delayed(returnsAfter);
    return true;
  }
}

/// 로그인 화면의 예시 장면은 계속 되풀이되어 pumpAndSettle이 끝나지 않는다. 화면 전환이 끝날 만큼만 진행한다.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  Future<_AccountRepo> loaded(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _AccountRepo(LastRecommendations(prefs, const {}, () => 'user'));
    await tester.runAsync(repo.preload);
    return repo;
  }

  testWidgets('로그인 전에는 로그인 화면, 로그인하면 앱 본체와 토큰 공급자', (tester) async {
    final auth = FakeAuth();
    final repo = await loaded(tester);
    Future<String?> Function()? captured;
    await tester.pumpWidget(
      AuthGate(
        auth: auth,
        repositoryFor: (tp) {
          captured = tp;
          return repo;
        },
        openUrl: (_) async => true,
        briefingStore: MemoryBriefingStore(alwaysShown: true),
      ),
    );
    auth.start();
    await settle(tester);
    expect(find.text('Google 계정으로 시작하기'), findsOneWidget);

    await tester.tap(find.text('Google 계정으로 시작하기'));
    await settle(tester);
    expect(find.text('오늘'), findsOneWidget); // 하단 탭
    expect(await captured!(), 'fake-id-token');

    // 로그아웃은 내 정보 설정의 계정 칸에 있다 (D-010)
    await tester.tap(find.byTooltip('내 정보'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('로그아웃'),
      300,
      scrollable: find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first,
    );
    await settle(tester);
    expect(find.text('Google 계정으로 로그인됨'), findsOneWidget);
    await repo.lastRecommendations.save('{}');
    await tester.tap(find.text('로그아웃'));
    await settle(tester);
    expect(repo.lastRecommendations.prefs.containsKey(LastRecommendations.key), isFalse);
    expect(find.text('Google 계정으로 시작하기'), findsOneWidget);
  });

  Future<FakeAuth> signIn(WidgetTester tester, NoticeRepository repo, {FakeAuth? auth, BriefingStore? store}) async {
    auth ??= FakeAuth();
    await tester.pumpWidget(
      AuthGate(
        auth: auth,
        repositoryFor: (_) => repo,
        openUrl: (_) async => true,
        briefingStore: store ?? MemoryBriefingStore(alwaysShown: true),
      ),
    );
    auth.start();
    await settle(tester);
    await tester.tap(find.text('Google 계정으로 시작하기'));
    await settle(tester);
    return auth;
  }

  testWidgets('첫 로그인(프로필 없음)이면 안내 화면 → 세 단계 입력, 저장하면 홈으로', (tester) async {
    final repo = SampleNoticeRepository(personalized: false);
    await tester.runAsync(repo.preload);
    await signIn(tester, repo);

    expect(find.byType(ProfileEditScreen), findsOneWidget);
    expect(find.text('맞춤 공고를 위한\n몇 가지 질문'), findsOneWidget);
    expect(findText('성적·학번은 묻지 않습니다'), findsOneWidget);
    await tester.tap(find.text('시작하기'));
    await settle(tester);
    expect(find.text('학적'), findsWidgets);
    expect(findText('미입력 항목은 지원 조건에 "확인 필요"로 표시됩니다.\n선택한 칸을 다시 누르면 선택이 해제됩니다.'), findsOneWidget);

    // 첫 단계에서 뒤로 가면 안내 화면으로 돌아간다
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('시작하기'), findsOneWidget);
    await tester.tap(find.text('시작하기'));
    await settle(tester);

    await tester.tap(find.text('다음'));
    await settle(tester);
    await tester.tap(find.text('다음'));
    await settle(tester);
    await tester.tap(find.text('저장하기'));
    await settle(tester);

    expect(find.byType(ProfileEditScreen), findsNothing);
    expect(find.text('프로필이 저장되었습니다.'), findsOneWidget);
    expect(await repo.getProfile(), isNotNull);
  });

  testWidgets('안내 화면에서 나중에 입력(또는 뒤로 가기)이면 홈에 남고 다시 띄우지 않는다', (tester) async {
    final repo = SampleNoticeRepository(personalized: false);
    await tester.runAsync(repo.preload);
    await signIn(tester, repo);
    await tester.tap(find.text('나중에 입력'));
    await settle(tester);
    expect(find.byType(ProfileEditScreen), findsNothing);
    // 첫 탐색: 곧 마감되는 공고가 먼저, 프로필 안내는 그 아래 한 줄이고 누르면 다시 열 수 있다 (ux-feedback-1201-spec §C.4)
    final line = findText('프로필 입력하고 맞춤 추천 받기');
    expect(line, findsOneWidget);
    expect(tester.getTopLeft(line).dy, greaterThan(tester.getTopLeft(find.text('곧 마감되는 공고')).dy));
    expect(await repo.getProfile(), isNull);
    await tester.ensureVisible(line);
    await settle(tester);
    await tester.tap(line);
    await settle(tester);
    expect(find.byType(ProfileScreen), findsOneWidget); // 이전 '프로필 입력' 버튼과 같은 곳

    final other = SampleNoticeRepository(personalized: false);
    await tester.runAsync(other.preload);
    await signIn(tester, other);
    await tester.binding.handlePopRoute(); // 안내 화면에서 뒤로 가기 = 저장하지 않고 닫기
    await settle(tester);
    expect(find.byType(ProfileEditScreen), findsNothing);
  });

  testWidgets('프로필이 있거나 읽지 못하면 자동으로 띄우지 않는다', (tester) async {
    final withProfile = await loaded(tester);
    await signIn(tester, withProfile);
    expect(find.byType(ProfileEditScreen), findsNothing);

    final failing = _ProfileFailingRepository();
    await tester.runAsync(failing.preload);
    await signIn(tester, failing);
    expect(find.byType(ProfileEditScreen), findsNothing);
  });

  Future<void> tapWithdraw(WidgetTester tester) async {
    await tester.tap(find.byTooltip('내 정보'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('탈퇴하기'),
      300,
      scrollable: find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first,
    );
    await settle(tester);
    await tester.tap(find.text('탈퇴하기'));
    await settle(tester);
  }

  testWidgets('탈퇴: 확인 창에서 취소하면 그대로, 탈퇴하면 데이터·기기 답을 지우고 로그인 화면으로 (D-024)', (tester) async {
    final repo = await loaded(tester);
    await tester.runAsync(() => repo.saveNotice('n_synthetic_0004'));
    final store = MemoryBriefingStore(alwaysShown: true);
    await store.saveMajorPicks(const MajorPickState(decided: {'n_synthetic_0001': false}, declineStreak: 1));
    final auth = await signIn(tester, repo, store: store);

    await repo.lastRecommendations.save('{}');
    await tapWithdraw(tester);
    expect(find.text('탈퇴하시겠습니까?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await settle(tester);
    expect(auth.deleteCalls, 0);
    expect(repo.lastRecommendations.prefs.containsKey(LastRecommendations.key), isTrue);
    expect(await repo.getProfile(), isNotNull);

    await tester.tap(find.text('탈퇴하기'));
    await settle(tester);
    await tester.tap(find.text('탈퇴'));
    await settle(tester);
    expect(auth.deleteCalls, 1);
    expect(repo.lastRecommendations.prefs.containsKey(LastRecommendations.key), isFalse);
    expect(await repo.getProfile(), isNull);
    expect(await repo.listSaved(), isEmpty);
    expect((await store.majorPicks()).decided, isEmpty);
    expect(find.text('Google 계정으로 시작하기'), findsOneWidget);
    expect(find.text('탈퇴 완료'), findsOneWidget);
    expect(findText('프로필과 저장한 공고를 모두 삭제했습니다.\n\n그동안 귀띔을 이용해 주셔서 감사합니다.'), findsOneWidget);
  });

  testWidgets('탈퇴 완료 팝업: 로그인 화면으로 바뀐 뒤에 끝나도 한 번 뜨고, 다음 로그아웃에는 뜨지 않는다', (tester) async {
    final repo = await loaded(tester);
    final auth = await signIn(tester, repo, auth: FakeAuth()..returnsAfter = const Duration(milliseconds: 500));
    await tapWithdraw(tester);
    await tester.tap(find.text('탈퇴'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Google 계정으로 시작하기'), findsOneWidget);
    expect(find.text('탈퇴 완료'), findsNothing); // 아직 끝나지 않았다
    await settle(tester);
    expect(find.text('탈퇴 완료'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await settle(tester);
    expect(find.text('탈퇴 완료'), findsNothing);

    // 새로 시작했다가(프로필이 없어 첫 입력 안내가 뜬다) 로그아웃하면 팝업 없이 로그인 화면
    await tester.tap(find.text('Google 계정으로 시작하기'));
    await settle(tester);
    expect(find.byType(ProfileEditScreen), findsOneWidget);
    await auth.signOut();
    await settle(tester);
    expect(find.text('Google 계정으로 시작하기'), findsOneWidget);
    expect(find.text('탈퇴 완료'), findsNothing);
  });

  testWidgets('탈퇴: 계정 다시 확인을 취소하면 아무것도 지우지 않는다', (tester) async {
    final repo = await loaded(tester);
    final auth = await signIn(tester, repo, auth: FakeAuth()..reauthenticates = false);
    await tapWithdraw(tester);
    await tester.tap(find.text('탈퇴'));
    await settle(tester);
    expect(auth.deleteCalls, 1);
    expect(await repo.getProfile(), isNotNull);
    expect(find.byType(ProfileScreen), findsOneWidget);
  });

  testWidgets('탈퇴 실패는 상세 없이 안내하고 로그인 상태로 남는다', (tester) async {
    final repo = await loaded(tester);
    await signIn(tester, repo, auth: FakeAuth()..deleteFailsWith = Exception('requires-recent-login'));
    await tapWithdraw(tester);
    await tester.tap(find.text('탈퇴'));
    await settle(tester);
    expect(findText('탈퇴하지 못했습니다. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.textContaining('requires-recent-login'), findsNothing);
    expect(find.byType(ProfileScreen), findsOneWidget);
  });

  testWidgets('로그인 화면: 공식 Google 버튼, 성적·학번 안내, 약관 문구, 알림 약속 없음', (tester) async {
    final auth = FakeAuth();
    await tester.pumpWidget(
      AuthGate(auth: auth, repositoryFor: (_) => SampleNoticeRepository(), openUrl: (_) async => true),
    );
    auth.start();
    await settle(tester);

    expect(find.bySemanticsLabel('귀띔'), findsOneWidget); // 직접 그린 로고 (D-011)
    expect(find.text('귀띔이 맞춤 공고를\n먼저 안내해 드립니다'), findsOneWidget);
    expect(find.byType(GoogleSignInButton), findsOneWidget);
    expect(find.descendant(of: find.byType(GoogleSignInButton), matching: find.byType(GoogleLogo)), findsOneWidget);
    expect(find.text('성적·학번은 묻지 않습니다'), findsOneWidget);
    expect(find.text('시작하면 이용약관과 개인정보 처리방침에 동의한 것으로 봅니다'), findsOneWidget);
    expect(find.textContaining('알림'), findsNothing);
    expect(find.textContaining('알려'), findsNothing);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, GwColors.light.loginBg);
  });

  testWidgets('로그인 화면: 이용약관·개인정보 처리방침을 누르면 문서가 열리고, 못 열면 안내한다 (D-030)', (tester) async {
    final auth = FakeAuth();
    final opened = <Uri>[];
    var ok = true;
    await tester.pumpWidget(
      AuthGate(
        auth: auth,
        repositoryFor: (_) => SampleNoticeRepository(),
        openUrl: (url) async {
          opened.add(url);
          return ok;
        },
      ),
    );
    auth.start();
    await settle(tester);

    await tester.tapOnText(find.textRange.ofSubstring('이용약관'));
    await tester.tapOnText(find.textRange.ofSubstring('개인정보 처리방침'));
    await settle(tester);
    expect(opened, [termsUrl, privacyUrl]);
    expect(find.text('문서를 열지 못했습니다.'), findsNothing);

    ok = false;
    await tester.tapOnText(find.textRange.ofSubstring('이용약관'));
    await settle(tester);
    expect(find.text('문서를 열지 못했습니다.'), findsOneWidget);
    expect(auth.signInCalls, 0);
  });

  testWidgets('다크 설정이면 로그인 바탕도 다크', (tester) async {
    final auth = FakeAuth();
    await tester.pumpWidget(
      AuthGate(
        auth: auth,
        repositoryFor: (_) => SampleNoticeRepository(),
        openUrl: (_) async => true,
        themeController: ThemeController(initial: ThemeMode.dark),
      ),
    );
    auth.start();
    await settle(tester);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, const Color(0xFF0F1222));
  });

  testWidgets('로그인 실패는 상세 없이 안내', (tester) async {
    final auth = FakeAuth(failWith: Exception('PlatformException(sign_in_failed, 10: DEVELOPER_ERROR)'));
    await tester.pumpWidget(
      AuthGate(auth: auth, repositoryFor: (_) => SampleNoticeRepository(), openUrl: (_) async => true),
    );
    auth.start();
    await settle(tester);
    await tester.tap(find.text('Google 계정으로 시작하기'));
    await settle(tester);
    expect(findText('로그인에 실패했습니다. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.textContaining('DEVELOPER_ERROR'), findsNothing);
  });

  testWidgets('로그인이 끝나지 않고 돌아오면 계정 확인 안내', (tester) async {
    final auth = FakeAuth(completes: false);
    await tester.pumpWidget(
      AuthGate(auth: auth, repositoryFor: (_) => SampleNoticeRepository(), openUrl: (_) async => true),
    );
    auth.start();
    await settle(tester);
    await tester.tap(find.text('Google 계정으로 시작하기'));
    await settle(tester);
    expect(findText('로그인을 마치지 못했습니다. 기기에 Google 계정이 있는지 확인해 주세요.'), findsOneWidget);
    // 로그인 화면에 남고, 알림이 사라지면 다시 누를 수 있다
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await tester.tap(find.text('Google 계정으로 시작하기'));
    await tester.pump();
    expect(auth.signInCalls, 2);
  });

  testWidgets('장면 1 말풍선: 입력 중 표시 뒤에 하나씩 튀어나오고, 다 나온 뒤 흐려진다', (tester) async {
    final auth = FakeAuth();
    await tester.pumpWidget(
      AuthGate(auth: auth, repositoryFor: (_) => SampleNoticeRepository(), openUrl: (_) async => true),
    );
    auth.start();
    await tester.pump();
    final typing = find.byKey(const ValueKey('typing'));
    double opacityOf(String text) => tester
        .widgetList<Opacity>(find.ancestor(of: find.textContaining(text), matching: find.byType(Opacity)))
        .fold(1.0, (o, w) => o * w.opacity);
    final buttonTop = tester.getTopLeft(find.byType(GoogleSignInButton)).dy;

    await tester.pump(const Duration(milliseconds: 500)); // 첫 말풍선 입력 중
    expect(typing, findsOneWidget);
    expect(opacityOf('장학생 선발 공고'), 0);
    expect(find.text('장학생 선발 공고 · D-6'), findsOneWidget); // 안 보여도 화면 읽기에는 남는다

    await tester.pump(const Duration(milliseconds: 1000)); // 1.5초: 첫 말풍선 도착, 둘째 입력 중
    expect(opacityOf('장학생 선발 공고'), 1);
    expect(opacityOf('관심 분야와 관련된 공고'), 0);
    expect(typing, findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2500)); // 4초: 셋 다 보인다
    expect(typing, findsNothing);
    for (final t in ['장학생 선발 공고', '관심 분야와 관련된 공고', '발표회 마감이']) {
      expect(opacityOf(t), 1);
    }
    expect(tester.getTopLeft(find.byType(GoogleSignInButton)).dy, buttonTop); // 아래 버튼은 움직이지 않는다

    await tester.pump(const Duration(milliseconds: 2700)); // 6.7초: 흐려짐
    expect(opacityOf('장학생 선발 공고'), lessThan(0.1));
    await tester.pump(const Duration(milliseconds: 800)); // 다음 장면
    expect(typing, findsNothing);
    expect(tester.hasRunningAnimations, isTrue);
  });

  /// 안 보이는 장면(자리만 차지)에 있거나 흐린 글자는 보이지 않는 것으로 친다.
  bool shown(WidgetTester tester, String text) {
    final f = find.textContaining(text);
    final hidden = find.ancestor(of: f, matching: find.byWidgetPredicate((w) => w is Visibility && !w.visible));
    if (hidden.evaluate().isNotEmpty) return false;
    return tester
        .widgetList<Opacity>(find.ancestor(of: f, matching: find.byType(Opacity)))
        .every((o) => o.opacity > 0.9);
  }

  Future<void> pumpSignIn(WidgetTester tester) async {
    final auth = FakeAuth();
    await tester.pumpWidget(
      AuthGate(auth: auth, repositoryFor: (_) => SampleNoticeRepository(), openUrl: (_) async => true),
    );
    auth.start();
    await tester.pump();
  }

  testWidgets('소개 장면: 말풍선 → 체크리스트 → 관심 분야로 바뀌는 추천 순서, 버튼 자리는 그대로', (tester) async {
    await pumpSignIn(tester);
    final buttonTop = tester.getTopLeft(find.byType(GoogleSignInButton)).dy;
    Finder box(int i, String state) => find.byKey(ValueKey('box-$i-$state'));

    await tester.pump(const Duration(milliseconds: 4000));
    expect(shown(tester, '장학생 선발 공고'), isTrue);
    expect(shown(tester, '지원 전 체크리스트'), isFalse);

    // 장면 2: 카드가 아래에서 올라오고, 조건 줄은 빈 칸으로 먼저 보인다
    await tester.pump(const Duration(milliseconds: 3400)); // 7.4초
    final cardTop = tester.getTopLeft(find.text('지원 전 체크리스트')).dy;
    await tester.pump(const Duration(milliseconds: 400)); // 7.8초
    expect(tester.getTopLeft(find.text('지원 전 체크리스트')).dy, lessThan(cardTop)); // 올라오는 중
    expect(shown(tester, '공지에서 직접 확인'), isTrue);
    for (var i = 0; i < 3; i++) {
      expect(box(i, 'off'), findsOneWidget);
    }
    expect(
      find.byType(Transform).evaluate().every((e) {
        final t = (e.widget as Transform).transform;
        return t.getMaxScaleOnAxis() <= 1.0001; // 카드가 커지며 나오지 않는다
      }),
      isTrue,
    );

    await tester.pump(const Duration(milliseconds: 900)); // 8.7초: 첫 줄만 체크
    expect(box(0, 'on'), findsOneWidget);
    expect(box(1, 'off'), findsOneWidget);
    expect(box(2, 'off'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2300)); // 11초: 모두 체크
    for (var i = 0; i < 3; i++) {
      expect(box(i, 'on'), findsOneWidget);
    }
    expect(shown(tester, '2개 충족'), isTrue);
    expect(shown(tester, '장학생 선발 공고'), isFalse);
    expect(tester.getTopLeft(find.byType(GoogleSignInButton)).dy, buttonTop);

    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    await tester.pump(const Duration(milliseconds: 3800)); // 14.8초: 장면 3 카드가 다 올라옴, 아직 원래 순서
    expect(shown(tester, '관심 분야에 맞춘 공고 추천'), isTrue);
    expect(y('AI 해커톤 참가자 모집'), greaterThan(y('교내 디자인 공모전')));
    await tester.pump(const Duration(milliseconds: 2700)); // 17.5초: 관심 분야 칩을 고른 뒤
    expect(y('AI 해커톤 참가자 모집'), lessThan(y('교내 디자인 공모전')));
    expect(shown(tester, '관심 분야 '), isTrue);
    expect(tester.getTopLeft(find.byType(GoogleSignInButton)).dy, buttonTop);

    await tester.pump(const Duration(milliseconds: 4000)); // 21.5초: 다시 장면 1
    expect(shown(tester, '관심 분야에 맞춘 공고 추천'), isFalse);
    expect(find.byKey(const ValueKey('typing')), findsOneWidget);
    expect(find.byKey(const ValueKey('progress-0')), findsNothing); // 진행 표시는 없다
    expect(find.textContaining('알림'), findsNothing); // 어느 장면도 알림을 약속하지 않는다
  });

  testWidgets('소개 장면을 누르면 다음 장면으로 넘어간다', (tester) async {
    await pumpSignIn(tester);
    await tester.pump(const Duration(milliseconds: 2000));
    await tester.tap(find.text('장학생 선발 공고 · D-6'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(shown(tester, '지원 전 체크리스트'), isTrue);
    expect(tester.hasRunningAnimations, isTrue); // 넘어간 뒤에도 계속 돈다
  });

  testWidgets('애니메이션 줄이기 설정이면 장면이 멈춰 있고, 누를 때만 넘어간다', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final auth = FakeAuth();
    await tester.pumpWidget(
      AuthGate(auth: auth, repositoryFor: (_) => SampleNoticeRepository(), openUrl: (_) async => true),
    );
    auth.start();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('typing')), findsNothing);
    expect(find.text('발표회 마감 3일 연장'), findsOneWidget);
    final opacities = tester.widgetList<Opacity>(
      find.ancestor(of: find.text('발표회 마감 3일 연장'), matching: find.byType(Opacity)),
    );
    expect(opacities.every((o) => o.opacity == 1), isTrue);

    await tester.tap(find.text('장학생 선발 공고 · D-6'));
    await tester.pump();
    expect(shown(tester, '공지에서 직접 확인'), isTrue); // 움직이지 않고 다 보인 채로 넘어간다
    expect(tester.hasRunningAnimations, isFalse);
  });

  Future<FakeAuth> signInGuest(WidgetTester tester, NoticeRepository repo, {FakeAuth? auth}) async {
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
    await tester.tap(find.text('로그인 없이 둘러보기'));
    await settle(tester);
    return auth;
  }

  Future<void> openAccount(WidgetTester tester, String target) async {
    await tester.tap(find.byTooltip('내 정보'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text(target),
      300,
      scrollable: find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first,
    );
    await settle(tester);
  }

  testWidgets('게스트: 로그인 화면의 둘러보기 버튼과 30일 안내, 누르면 게스트로 들어간다 (D-054)', (tester) async {
    final repo = await loaded(tester);
    final auth = FakeAuth();
    await tester.pumpWidget(AuthGate(auth: auth, repositoryFor: (_) => repo, openUrl: (_) async => true));
    auth.start();
    await settle(tester);
    expect(find.text('로그인 없이 둘러보기'), findsOneWidget);
    expect(find.text('게스트 정보는 30일 뒤 삭제됩니다.'), findsOneWidget);
    expect(find.textContaining('동의한 것으로 봅니다'), findsOneWidget);

    await tester.tap(find.text('로그인 없이 둘러보기'));
    await settle(tester);
    expect(auth.guestSignInCalls, 1);
    expect(auth.signInCalls, 0);
    expect(auth.isGuest, isTrue);
    expect(find.text('오늘'), findsOneWidget); // 하단 탭
  });

  testWidgets('게스트 로그인 실패는 상세 없이 안내하고 로그인 화면에 남는다', (tester) async {
    final auth = FakeAuth()..guestFailsWith = Exception('operation-not-allowed');
    await tester.pumpWidget(
      AuthGate(auth: auth, repositoryFor: (_) => SampleNoticeRepository(), openUrl: (_) async => true),
    );
    auth.start();
    await settle(tester);
    await tester.tap(find.text('로그인 없이 둘러보기'));
    await settle(tester);
    expect(findText('로그인에 실패했습니다. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.textContaining('operation-not-allowed'), findsNothing);
    expect(find.text('Google 계정으로 시작하기'), findsOneWidget);
  });

  testWidgets('게스트의 내 정보 계정 칸: 게스트 끝내기만, 로그아웃·탈퇴 없음', (tester) async {
    final repo = await loaded(tester);
    await signInGuest(tester, repo);
    await openAccount(tester, '게스트 끝내기');
    expect(find.text('게스트로 이용 중'), findsOneWidget);
    expect(find.text('게스트 끝내기'), findsOneWidget);
    expect(find.text('로그아웃'), findsNothing);
    expect(find.text('탈퇴하기'), findsNothing);
    expect(find.text('Google 계정으로 로그인됨'), findsNothing);
  });

  testWidgets('게스트 끝내기: 확인 창 → 서버 삭제 → 계정 삭제, 기기 답도 지우고 완료 팝업 없이 로그인 화면', (tester) async {
    final repo = await loaded(tester);
    await tester.runAsync(() => repo.saveNotice('n_synthetic_0004'));
    final store = MemoryBriefingStore(alwaysShown: true);
    await store.saveMajorPicks(const MajorPickState(decided: {'n_synthetic_0001': false}, declineStreak: 1));
    final auth = FakeAuth();
    await tester.pumpWidget(
      AuthGate(auth: auth, repositoryFor: (_) => repo, openUrl: (_) async => true, briefingStore: store),
    );
    auth.start();
    await settle(tester);
    await tester.tap(find.text('로그인 없이 둘러보기'));
    await settle(tester);
    await openAccount(tester, '게스트 끝내기');

    await tester.tap(find.text('게스트 끝내기'));
    await settle(tester);
    expect(find.text('게스트를 끝내시겠습니까?'), findsOneWidget);
    expect(findText('저장한 공고와 내 정보가 삭제됩니다.'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await settle(tester);
    expect(auth.deleteCalls, 0);

    await tester.tap(find.text('게스트 끝내기'));
    await settle(tester);
    await tester.tap(find.text('끝내기'));
    await settle(tester);
    expect(auth.events, ['data', 'account']);
    expect(await repo.getProfile(), isNull);
    expect(await repo.listSaved(), isEmpty);
    expect((await store.majorPicks()).decided, isEmpty);
    expect(find.text('Google 계정으로 시작하기'), findsOneWidget);
    expect(find.text('탈퇴 완료'), findsNothing);
  });

  testWidgets('게스트 끝내기 실패는 상세 없이 안내하고 게스트로 남는다', (tester) async {
    final repo = await loaded(tester);
    await signInGuest(tester, repo, auth: FakeAuth()..deleteFailsWith = Exception('network'));
    await openAccount(tester, '게스트 끝내기');
    await tester.tap(find.text('게스트 끝내기'));
    await settle(tester);
    await tester.tap(find.text('끝내기'));
    await settle(tester);
    expect(findText('게스트를 끝내지 못했습니다. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.textContaining('network'), findsNothing);
    expect(find.byType(ProfileScreen), findsOneWidget);
  });

  group('로그인 화면 크기 맞춤', () {
    // (폭, 높이, 글자 배율, 스크롤 없이 들어가야 하는지). 위아래 시스템 막대 24씩.
    for (final (w, h, scale, fits) in [
      (360.0, 640.0, 1.0, false),
      (360.0, 760.0, 1.0, true),
      (360.0, 780.0, 1.0, true),
      (412.0, 915.0, 1.0, true),
      (412.0, 915.0, 1.3, true),
      (360.0, 780.0, 1.3, false),
      (412.0, 915.0, 2.0, true), // 앱 전체 상한 1.3배(maxTextScale)
    ]) {
      testWidgets('$w×$h 글자 $scale배: 버튼과 약관은 늘 보이고${fits ? ', 스크롤 없음' : ''}', (tester) async {
        tester.view.physicalSize = Size(w * 3, h * 3);
        tester.view.devicePixelRatio = 3;
        tester.view.padding = const FakeViewPadding(top: 72, bottom: 72);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpSignIn(tester);
        await settle(tester);

        final bottom = h - 24;
        expect(tester.getRect(find.byType(GoogleSignInButton)).bottom, lessThanOrEqualTo(bottom));
        expect(tester.getRect(find.text('로그인 없이 둘러보기')).bottom, lessThanOrEqualTo(bottom));
        expect(tester.getRect(find.textContaining('동의한 것으로 봅니다')).bottom, lessThanOrEqualTo(bottom));
        final over = tester.state<ScrollableState>(find.byType(Scrollable).first).position.maxScrollExtent;
        if (fits) expect(over, 0);
        expect(tester.takeException(), isNull);

        // 줄여 맞춘 뒤에도 소개 장면은 계속 돈다
        await tester.pump(const Duration(milliseconds: 3000));
        expect(shown(tester, '발표회 마감이'), isTrue);
        expect(tester.hasRunningAnimations, isTrue);
      });
    }
  });
}

/// 프로필 읽기만 실패하는 저장소. 프로필이 없는지 알 수 없으므로 안내하지 않아야 한다.
class _ProfileFailingRepository extends SampleNoticeRepository {
  _ProfileFailingRepository() : super(personalized: false);

  @override
  Future<UserProfile?> getProfile() async => throw const RepositoryException(RepositoryErrorKind.unavailable);
}
