import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/api_repository.dart';
import '../data/reminders.dart';
import '../data/repository.dart';
import '../main.dart';
import '../share/share_services.dart';
import '../ui/booth.dart';
import '../ui/briefing_data.dart';
import '../ui/common.dart';
import '../ui/format.dart';
import '../ui/legal.dart';
import '../ui/logo.dart';
import '../ui/skeleton.dart';
import '../ui/theme.dart';
import 'auth_service.dart';
import 'google_sign_in_button.dart';
import 'sign_in_demo.dart';

/// 로그인 전에는 로그인 화면, 로그인 후에는 서버 API를 쓰는 앱 본체.
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.auth,
    required this.repositoryFor,
    required this.openUrl,
    this.briefingStore,
    this.themeController,
    this.share,
    this.reminders,
  });

  final AuthService auth;

  /// 기기 마감 알림 예약(D-061)
  final ReminderService? reminders;

  /// 로그인된 사용자의 토큰 공급자로 실제 Repository를 만든다.
  final NoticeRepository Function(TokenProvider tokenProvider) repositoryFor;
  final OpenUrl openUrl;

  /// 테스트에서 바꿔 끼운다. 기본은 기기 저장소.
  final BriefingStore? briefingStore;

  /// 화면(테마) 설정. 로그인 화면도 같은 설정을 따른다.
  final ThemeController? themeController;

  /// 카카오톡 공고 넘기기 (D-058). 로그인 전에 받은 공유는 로그인 뒤 이어서 처리한다.
  final ShareServices? share;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  ThemeController? _ownTheme;

  /// 로그인 한 번에 저장소 하나. 다시 그릴 때마다 새로 만들면 받아 둔 응답(CachedNoticeRepository)을 잃는다.
  NoticeRepository? _repository;

  /// 탈퇴가 끝났으면 로그인 화면이 완료 팝업을 한 번 띄운다.
  /// 계정을 지우면 로그인 상태가 먼저 바뀌어 내 정보 화면이 사라지므로 여기서 기억한다.
  bool _deleted = false;

  Future<bool> _deleteAccount(NoticeRepository repository) async {
    // 게스트 끝내기(D-054)는 '탈퇴 완료' 팝업을 띄우지 않는다. 계정을 지우면 isGuest가 바뀌므로 먼저 읽어 둔다.
    final guest = widget.auth.isGuest;
    final done = await widget.auth.deleteAccount(repository.deleteAccountData);
    if (done && !guest && mounted) setState(() => _deleted = true);
    return done;
  }

  NoticeRepository _newRepository() {
    final repository = widget.repositoryFor(widget.auth.idToken);
    // 시연 빌드의 게스트는 들어오자마자 크레딧을 5까지 채운다(booth-kiosk-build-1218-spec §4)
    if (boothUi && widget.auth.isGuest) boothRefill(repository, BoothSettings.instance);
    return repository;
  }

  ThemeController get _theme => widget.themeController ?? (_ownTheme ??= ThemeController());

  @override
  void dispose() {
    _ownTheme?.dispose();
    super.dispose();
  }

  /// 불러오는 중·로그인 화면·앱 사이를 오갈 때 새 화면이 위에서 320ms에 흐려진 상태로 나타난다. 옛 화면은 그 밑에
  /// 그대로 있다가 빠진다(둘 다 흐리면 사이로 검은 바탕이 비침). 애니메이션 줄이기면 바로 바뀐다.
  static Widget _fadeIn(Widget child, Animation<double> animation) => AnimatedBuilder(
    animation: animation,
    builder: (_, child) => Opacity(
      opacity: switch (animation.status) {
        AnimationStatus.forward => animation.value,
        _ => 1,
      },
      child: child,
    ),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    // 앱(MaterialApp) 바깥이라 MediaQuery가 없을 수 있어 기기 설정을 직접 읽는다
    final still =
        MediaQuery.maybeDisableAnimationsOf(context) ??
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    return StreamBuilder<bool>(
      stream: widget.auth.signedIn,
      builder: (context, snapshot) {
        final (id, app) = _screen(snapshot);
        final keyed = KeyedSubtree(key: ValueKey(id), child: app);
        if (still) return keyed;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: _fadeIn,
          child: keyed,
        );
      },
    );
  }

  (String, Widget) _screen(AsyncSnapshot<bool> snapshot) {
    if (!snapshot.hasData) {
      // 로그인 화면과 같은 테마를 써야 테마 전환 애니메이션이 깨지지 않는다.
      return (
        'loading',
        GwMaterialApp(
          themeController: _theme,
          home: const Scaffold(body: Center(child: GwLoadingLogo())),
        ),
      );
    }
    final signedIn = snapshot.data!;
    // 시연 설정의 시작 장면 반복은 로그인 전에만 돈다(booth-kiosk-build-1218-spec §6). 그리는 중에 알리지 않는다
    if (boothUi) {
      WidgetsBinding.instance.addPostFrameCallback((_) => BoothSettings.instance.signedOut = !signedIn);
    }
    if (!signedIn) _repository = null;
    if (signedIn) {
      final repository = _repository ??= _newRepository();
      return (
        'in',
        GwittimApp(
          repository: repository,
          openUrl: widget.openUrl,
          onSignOut: widget.auth.signOut,
          onDeleteAccount: () => _deleteAccount(repository),
          guest: widget.auth.isGuest,
          displayName: widget.auth.displayName,
          briefingStore: widget.briefingStore,
          themeController: _theme,
          share: widget.share,
          reminders: widget.reminders,
        ),
      );
    }
    return (
      'out',
      GwMaterialApp(
        themeController: _theme,
        home: SignInScreen(
          auth: widget.auth,
          openUrl: widget.openUrl,
          accountDeleted: _deleted,
          onDeletedShown: () => _deleted = false,
        ),
      ),
    );
  }
}

/// 로그인 화면 (D-010). 소개 문구에서 알림을 약속하지 않는다 (푸시 알림은 P0 제외).
class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.auth,
    required this.openUrl,
    this.accountDeleted = false,
    this.onDeletedShown,
  });

  final AuthService auth;

  /// 약관·처리방침 문서를 연다.
  final OpenUrl openUrl;

  /// 방금 탈퇴했으면 true. 완료 팝업을 한 번 띄우고 [onDeletedShown]을 부른다.
  final bool accountDeleted;
  final VoidCallback? onDeletedShown;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _busy = false;

  final _scroll = ScrollController();
  final _demoKey = GlobalKey();

  /// 화면에 다 들어가지 않을 때 줄이는 단계: 0 그대로, 1 여백을 줄임, 2 소개 장면도 줄임(최대 0.65배).
  /// 그래도 넘치는 아주 작은 화면·큰 글자에서만 스크롤한다.
  int _fit = 0;
  double _demoScale = 1;
  double _demoHeight = 0;

  /// 화면 크기·글자 크기가 바뀌면 처음부터 다시 맞춘다.
  (Size, double)? _fittedFor;

  @override
  void initState() {
    super.initState();
    if (widget.accountDeleted) _showDeletedLater();
  }

  @override
  void didUpdateWidget(SignInScreen old) {
    super.didUpdateWidget(old);
    // 로그인 화면으로 바뀐 뒤에 탈퇴가 끝났다고 알려 오는 경우
    if (widget.accountDeleted && !old.accountDeleted) _showDeletedLater();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showDeletedLater() {
    widget.onDeletedShown?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showDeleted();
    });
  }

  /// 탈퇴 완료 팝업. 탈퇴 확인 창과 같은 모양.
  Future<void> _showDeleted() {
    final c = context.gw;
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          '탈퇴 완료',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink),
        ),
        content: Text(
          keepAll('프로필과 저장한 공고를 모두 삭제했습니다.\n\n그동안 귀띔을 이용해 주셔서 감사합니다.'),
          style: TextStyle(fontSize: 15, height: 1.5, color: c.body),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('확인'))],
      ),
    );
  }

  void _fitLater() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _fit == 2) return;
      final over = _scroll.position.maxScrollExtent;
      if (over <= 0.5) return;
      if (_fit == 0) {
        setState(() => _fit = 1);
        _fitLater();
        return;
      }
      final natural = _demoKey.currentContext?.size?.height ?? 0;
      if (natural <= 0) return;
      setState(() {
        _fit = 2;
        _demoHeight = natural;
        _demoScale = ((natural - over) / natural).clamp(0.65, 1.0);
      });
    });
  }

  /// 로그인 없이 둘러보기 (D-054). 실패하면 Google 로그인 실패와 같은 방식으로 안내한다.
  Future<void> _signInAsGuest() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.auth.signInAsGuest();
    } catch (_) {
      // 상세 오류는 화면에 보여주지 않는다 (SPEC §10)
      messenger.showSnackBar(SnackBar(content: Text(keepAll('로그인에 실패했습니다. 잠시 후 다시 시도해 주세요.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      // false: 사용자가 창을 닫았거나, 기기에 Google 계정이 없어 창이 뜨지 않은 경우(둘을 구분할 수 없음)
      if (!await widget.auth.signInWithGoogle()) {
        messenger.showSnackBar(SnackBar(content: Text(keepAll('로그인을 마치지 못했습니다. 기기에 Google 계정이 있는지 확인해 주세요.'))));
      }
    } catch (_) {
      // 상세 오류는 화면에 보여주지 않는다 (SPEC §10)
      messenger.showSnackBar(SnackBar(content: Text(keepAll('로그인에 실패했습니다. 잠시 후 다시 시도해 주세요.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _googleBlocked() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(keepAll('시연 모드라 Google 로그인을 쓸 수 없습니다. 로그인 없이 둘러보기로 시작합니다.'))),
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final guestOnly = boothUi && BoothSettings.instance.guestOnly;
    return AnnotatedRegion(
      value: statusBarStyle(Brightness.dark), // 로그인 바탕은 라이트·다크 모두 어둡다
      child: Scaffold(
        backgroundColor: c.loginBg,
        // Google 버튼과 약관 줄은 늘 화면 아래에 둔다. 위쪽(로고·소개)이 화면보다 길면 위쪽만 스크롤한다.
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final key = (box.biggest, MediaQuery.textScalerOf(context).scale(16));
                      if (key != _fittedFor) {
                        _fittedFor = key;
                        _fit = 0;
                        _demoScale = 1;
                        _fitLater();
                      }
                      Widget demo = KeyedSubtree(key: _demoKey, child: const SignInDemo());
                      if (_fit == 2 && _demoScale < 1) {
                        demo = SizedBox(
                          height: _demoHeight * _demoScale,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topLeft,
                            child: SizedBox(width: box.maxWidth, child: demo),
                          ),
                        );
                      }
                      return SingleChildScrollView(
                        controller: _scroll,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: box.maxHeight),
                          child: IntrinsicHeight(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(height: _fit == 0 ? 60 : 12),
                                const Align(alignment: Alignment.centerLeft, child: GwLogo(height: 56)),
                                SizedBox(height: _fit == 0 ? 28 : 16),
                                Semantics(
                                  header: true,
                                  child: Text(
                                    '귀띔이 맞춤 공고를\n먼저 안내해 드립니다',
                                    // 30pt 제목이라 큰 글자 설정에서는 1.2배까지만 키운다. 더 키우면 두 줄이 세 줄로 넘어간다.
                                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                                    style: TextStyle(
                                      fontSize: 30,
                                      height: 1.38,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.9,
                                      color: c.loginInk,
                                    ),
                                  ),
                                ),
                                SizedBox(height: _fit == 0 ? 14 : 8),
                                Text(
                                  // 추천은 관련도 순이라 '마감 순'이라고 쓰지 않는다.
                                  keepAll('학교 공지 중 나에게 맞는 공고를 골라 지원 조건·마감과 함께 정리합니다.'),
                                  style: TextStyle(fontSize: 16, height: 1.6, color: c.loginSub),
                                ),
                                SizedBox(height: _fit == 0 ? 36 : 16),
                                // 앱이 하는 일을 보여 주는 장면: 소식 말풍선 → 지원 전 체크리스트 → 관심 분야로 바뀌는 추천 순서
                                demo,
                                const Spacer(),
                                SizedBox(height: _fit == 0 ? 36 : 12),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                // 시연 설정 '게스트로만 시작'(booth-kiosk-build-1218-spec §3): 버튼은 자리에 두고 회색으로, 누르면 안내만
                if (guestOnly)
                  GoogleSignInButton(
                    label: 'Google 계정으로 시작하기',
                    onPressed: _busy ? null : _googleBlocked,
                    blockedLook: true,
                  )
                else
                  GoogleSignInButton(label: 'Google 계정으로 시작하기', onPressed: _busy ? null : _signIn),
                SizedBox(height: guestOnly ? 10 : 2),
                // 게스트(익명 계정, D-054): 크레딧 3개, 30일 뒤 삭제
                if (guestOnly)
                  OutlinedButton(
                    onPressed: _busy ? null : _signInAsGuest,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.loginInk,
                      side: BorderSide(color: c.loginInk, width: 1.5),
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(48),
                      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    child: const Text('로그인 없이 둘러보기'),
                  )
                else
                  TextButton(
                    onPressed: _busy ? null : _signInAsGuest,
                    style: TextButton.styleFrom(
                      foregroundColor: c.loginInk,
                      minimumSize: const Size.fromHeight(40),
                      padding: EdgeInsets.zero,
                      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    child: const Text('로그인 없이 둘러보기'),
                  ),
                if (guestOnly) const SizedBox(height: 6),
                Text(
                  '게스트 정보는 30일 뒤 삭제됩니다.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, height: 1.3, color: c.loginSub),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 15, color: c.loginSub),
                    const SizedBox(width: 6),
                    Text('성적·학번은 묻지 않습니다', style: TextStyle(fontSize: 13, color: c.loginSub)),
                  ],
                ),
                const SizedBox(height: 10),
                _TermsLine(color: c.loginSub, linkColor: c.loginInk, openUrl: widget.openUrl),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 이용약관·개인정보 처리방침 동의 문구. 밑줄 친 두 말을 누르면 공개 문서가 열린다 (D-030).
class _TermsLine extends StatefulWidget {
  const _TermsLine({required this.color, required this.linkColor, required this.openUrl});

  final Color color;
  final Color linkColor;
  final OpenUrl openUrl;

  @override
  State<_TermsLine> createState() => _TermsLineState();
}

class _TermsLineState extends State<_TermsLine> {
  late final _terms = TapGestureRecognizer()..onTap = () => openLegal(context, widget.openUrl, termsUrl);
  late final _privacy = TapGestureRecognizer()..onTap = () => openLegal(context, widget.openUrl, privacyUrl);

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final linkColor = widget.linkColor;
    final link = TextStyle(color: linkColor, decoration: TextDecoration.underline, decorationColor: linkColor);
    return Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 12, height: 1.6, color: widget.color),
        children: [
          const TextSpan(text: '시작하면 '),
          TextSpan(text: '이용약관', style: link, recognizer: _terms),
          const TextSpan(text: '과 '),
          TextSpan(text: '개인정보 처리방침', style: link, recognizer: _privacy),
          const TextSpan(text: '에 동의한 것으로 봅니다'),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
