import 'package:flutter/material.dart';

import 'booth.dart';
import 'intro_scene.dart';
import 'logo.dart';
import 'theme.dart';

/// 앱 시작 인트로 (D-011). Android 시작 화면(네이비 바탕만)을 이어받아 말풍선이 꼬리 끝에서 튀어나오고,
/// '귀띔'을 한 획씩 채운 뒤 사라진다. 그동안 앱은 뒤에서 먼저 뜬다.
///
/// [scene]이면(첫 실행) 로고가 흐려지지 않고 시작 장면(intro-scene-1205-spec)으로 이어진다. 장면이 끝나거나
/// 건너뛰면 [onSceneSeen]을 부른다. 다시 보기는 [IntroScope.replay].
class Intro extends StatefulWidget {
  const Intro({
    super.key,
    required this.child,
    this.scene = false,
    this.onSceneSeen,
    this.toLogin = false,
    this.booth,
  });

  final Widget child;

  /// 시연 설정(시연용 빌드만). '시작 장면 반복'이 켜져 있고 로그인 전이면 장면을 계속 튼다(booth-kiosk-build-1218-spec §6)
  final BoothSettings? booth;

  /// 시작 장면을 보일지(본 기록이 없을 때)
  final bool scene;

  /// 장면이 끝났거나 건너뜀. 애니메이션 줄이기라 장면을 건너뛸 때도 부른다
  final VoidCallback? onSceneSeen;

  /// 뒤 화면이 로그인 화면인지. 그러면 장면 끝에서 로고가 로그인 로고 자리로 옮겨 간다
  final bool toLogin;

  /// 인트로 말풍선 높이 (폭 150)
  static const logoHeight = 93.75;

  static const duration = Duration(milliseconds: 1250);

  /// 시작 장면 전체 길이
  static const sceneDuration = Duration(milliseconds: SceneTime.total);

  @override
  State<Intro> createState() => _IntroState();
}

/// 앱 안(내 정보 > 앱 정보)에서 시작 장면을 다시 틀 때 쓴다.
class IntroScope extends InheritedWidget {
  const IntroScope({super.key, required this.replay, required super.child});

  final VoidCallback replay;

  static VoidCallback? maybeReplayOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<IntroScope>()?.replay;

  @override
  bool updateShouldNotify(IntroScope old) => false;
}

class _IntroState extends State<Intro> with TickerProviderStateMixin, WidgetsBindingObserver {
  late final _controller = AnimationController(vsync: this, duration: Intro.duration);

  // 처음 잠깐은 바탕만 둔다. 앱이 뒤에서 첫 화면을 그리느라 프레임이 밀려도 등장이 끊기지 않게.
  late final _pop = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.06, 0.32, curve: Cubic(0.34, 1.36, 0.64, 1)), // 끝에서 아주 살짝 넘쳤다 돌아온다
  );
  late final _popScale = Tween(begin: 0.4, end: 1.0).animate(_pop);
  late final _popOpacity = CurvedAnimation(parent: _controller, curve: const Interval(0.06, 0.2));
  late final _reveal = CurvedAnimation(parent: _controller, curve: const Interval(0.26, 0.7));
  late final _exit = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.78, 1, curve: Curves.easeOut),
  );
  late final _fade = ReverseAnimation(_exit);

  /// 시작 장면 시계(0~1, 11.5초). 장면을 보일 때만 돈다
  AnimationController? _scene;
  var _started = false;
  var _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.booth?.addListener(_onBooth);
  }

  // ───────── 시연 설정의 반복 (booth-kiosk-build-1218-spec §6) ─────────

  /// 지금 덮고 있는 장면이 반복 모양인가(네이비 바탕 위, 로그인 자리로 가지 않음, 언제 눌러도 멈춤)
  var _loopStyle = false;

  /// 반복이 도는 중인가
  var _looping = false;

  /// 눌러서 로그인 화면으로 넘어가면 다음 로그아웃 전까지 다시 틀지 않는다
  var _loopArmed = true;

  /// 도는 반복을 끊는 표. 바뀌면 앞의 반복은 멈춘다
  var _loopRun = 0;

  /// 장면 끝에서 다음 반복까지 머무는 시간
  static const loopHold = Duration(seconds: 1);

  void _onBooth() {
    final booth = widget.booth!;
    if (booth.signedOut == false) _loopArmed = true;
    if (_started && mounted && booth.loopActive && _loopArmed && !_looping) _startLoop();
  }

  bool get _loopWanted => widget.booth?.loopActive == true && _loopArmed;

  void _startLoop() {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return;
    _scene ??= AnimationController(vsync: this, duration: Intro.sceneDuration);
    _skipFade.value = 0;
    setState(() {
      _done = false;
      _loopStyle = true;
      _looping = true;
    });
    _runLoop(++_loopRun);
  }

  Future<void> _runLoop(int run) async {
    final scene = _scene!;
    bool live() => mounted && _looping && run == _loopRun;
    try {
      while (live()) {
        scene.value = 0;
        await scene.animateTo(SceneTime.end / SceneTime.total).orCancel;
        await Future<void>.delayed(loopHold);
        if (!live()) return;
        // 끝까지 틀면 내용이 흐려지고 밑의 네이비 바탕만 남는다. 거기서 로고부터 다시
        await scene.forward().orCancel;
      }
    } on TickerCanceled {
      // 눌러서 멈춤
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // 애니메이션 줄이기 설정이면 인트로 없이 바로 앱을 보인다. 장면도 본 것으로 기록한다.
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _done = true;
      if (widget.scene) widget.onSceneSeen?.call();
      return;
    }
    // 첫 화면을 다 그린 뒤 시작한다. 뒤의 앱이 첫 화면을 만드는 동안(디버그 빌드는 몇 초) 시계가 먼저 흐르면
    // 그려지는 프레임 없이 인트로가 끝나 버린다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_loopWanted) {
        // 시연 설정의 반복이 첫 실행 장면보다 먼저다. 반복은 본 기록을 남기지 않는다
        _startLoop();
      } else if (widget.scene) {
        _playScene();
      } else {
        _controller.forward().whenComplete(() {
          if (mounted) setState(() => _done = true);
        });
      }
    });
  }

  void _playScene() {
    final scene = _scene ??= AnimationController(vsync: this, duration: Intro.sceneDuration);
    setState(() {}); // 장면 시계가 생겼으니 바탕만 있던 첫 프레임을 장면으로 바꾼다
    scene.value = 0;
    scene.forward().whenComplete(_sceneEnded);
  }

  var _seenCalled = false;
  void _sceneEnded() {
    if (!mounted || _loopStyle) return; // 반복이 이어받은 경우
    if (_scene?.value != 1) return; // 멈춘 경우(다시 보기 등)
    setState(() => _done = true);
    _markSeen();
  }

  void _markSeen() {
    if (_seenCalled) return;
    _seenCalled = true;
    widget.onSceneSeen?.call();
  }

  /// 로고 구간 뒤에 누르거나 뒤로 가기: 끝 전환 지점으로 가서 끝낸다
  void _skip() {
    final scene = _scene;
    if (scene == null || _done || _skipFade.isAnimating) return;
    if (_looping) {
      // 반복은 언제 눌러도 그 자리에서 흐려지며 로그인 화면으로
      _looping = false;
      _loopArmed = false;
      _loopRun++;
      scene.stop();
      _skipFade.forward(from: 0).whenComplete(() {
        if (mounted) setState(() => _done = true);
      });
      return;
    }
    final t = scene.value * SceneTime.total;
    if (t < SceneTime.skippableFrom || t >= SceneTime.end) return;
    _markSeen();
    // 보던 화면에서 멈춘 채로 흐려진다(끝 장면으로 건너가면 보지 않은 장면이 잠깐 비침)
    scene.stop();
    _skipFade.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _done = true);
    });
  }

  /// 건너뛰기 흐려짐(0→1)
  late final _skipFade = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));

  /// 내 정보 > 앱 정보 '시작 장면 다시 보기'
  void _replay() {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return;
    _skipFade.value = 0;
    setState(() {
      _done = false;
      _replaying = true;
      _loopStyle = false;
    });
    _playScene();
  }

  var _replaying = false;

  @override
  Future<bool> didPopRoute() async {
    // 장면이 덮고 있는 동안 뒤로 가기는 건너뛰기와 같다(앱을 닫지 않음)
    if (_scene != null && !_done) {
      _skip();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.booth?.removeListener(_onBooth);
    _loopRun++;
    _pop.dispose();
    _popOpacity.dispose();
    _reveal.dispose();
    _exit.dispose();
    _controller.dispose();
    _scene?.dispose();
    _skipFade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    // 테마 밖이라 고정 색을 쓴다: 앱 아이콘과 같은 네이비 바탕(라이트 로그인 바탕과 같음)과 라임 로고.
    return IntroScope(
      replay: _replay,
      child: Stack(
        fit: StackFit.expand,
        textDirection: TextDirection.ltr,
        children: [
          widget.child,
          if (!_done && scene != null)
            AnnotatedRegion(
              value: statusBarStyle(Brightness.dark),
              child: FadeTransition(
                opacity: ReverseAnimation(_skipFade),
                child: _loopStyle
                    ? Stack(
                        fit: StackFit.expand,
                        textDirection: TextDirection.ltr, // MaterialApp 바깥이라 방향을 직접 준다
                        children: [
                          ColoredBox(color: GwColors.light.loginBg),
                          IntroScene(progress: scene, toLogin: false, onSkip: _skip, skipAnytime: true),
                        ],
                      )
                    : IntroScene(
                        progress: scene,
                        // 다시 보기는 앱 안에서 트는 것이라 로그인 화면으로 가지 않는다
                        toLogin: widget.toLogin && !_replaying,
                        onSkip: _skip,
                      ),
              ),
            )
          else if (!_done && widget.scene)
            // 장면 시계가 돌기 전 첫 프레임: 바탕만
            ColoredBox(color: GwColors.light.loginBg)
          else if (!_done)
            AnnotatedRegion(
              value: statusBarStyle(Brightness.dark),
              // 잠깐 보이는 장식이라 화면 읽기에서는 빼고, 뒤의 앱을 읽게 한다.
              child: ExcludeSemantics(
                child: FadeTransition(
                  opacity: _fade,
                  child: ColoredBox(
                    color: GwColors.light.loginBg,
                    child: Center(
                      // 말풍선은 꼬리 끝(왼쪽 아래)을 기준으로 커진다.
                      child: ScaleTransition(
                        scale: _popScale,
                        alignment: Alignment.bottomLeft,
                        child: FadeTransition(
                          opacity: _popOpacity,
                          child: GwLogo(height: Intro.logoHeight, reveal: _reveal),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
