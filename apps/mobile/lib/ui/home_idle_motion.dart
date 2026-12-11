import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'home_sections.dart';

/// 홈 대기 움직임(D-097, idle-home-motion-1211-spec)을 켤지. 앱에서는 늘 켜 둔다.
/// 테스트는 `test/flutter_test_config.dart`가 끄고, 대기 움직임 테스트만 켠다(오래 기다리는 기존 테스트에 끼지 않게).
@visibleForTesting
bool homeIdleMotionEnabled = true;

/// 마지막으로 손을 뗀 뒤(또는 홈을 다 받은 뒤) 움직이기 시작할 때까지
const homeIdleWait = Duration(seconds: 5);

/// 박자. 카드는 홀수 박자(3초 간격), 로고·배지 묶음은 4박자마다(6초 간격)라 둘이 1.5초씩 어긋난다.
const homeIdleBeat = Duration(milliseconds: 1500);

/// 카드 한 칸 넘김
const homeIdleStep = Duration(milliseconds: 450);

/// 마지막 공고 카드에서 처음으로 되감기
const homeIdleRewind = Duration(milliseconds: 700);

/// 귀띔 배지 한 번 튀기(큰 한 번 + 작은 한 번)
const homeIdleBounce = Duration(milliseconds: 480);

/// 머리줄 로고 보내기(웅크렸다 내뱉기)
const homeIdleSend = Duration(milliseconds: 560);

/// 로고가 보내기 시작한 뒤 배지가 받아 튀기 시작할 때까지(로고가 부푼 직후)
const homeIdleReceive = Duration(milliseconds: 330);

/// 로고 보내기 + 배지 받기 한 묶음
final homeIdleCue = homeIdleReceive + homeIdleBounce;

/// 커버 카드 한 칸(카드 폭 + 카드 사이)
const homeCoverStride = homeCoverWidth + homeCoverGap;

/// 귀띔 배지 튀기 [t](0~1)의 위로 뜬 높이(dp)와 크기. 0과 1에서는 제자리(0, 1배).
/// 0~160ms 0→6·1→1.06배(easeOutCubic) → 300ms 0·1배(easeInCubic) → 390ms 2 → 480ms 0.
(double lift, double scale) homeBadgeBounce(double t) {
  final ms = t.clamp(0.0, 1.0) * homeIdleBounce.inMilliseconds;
  double part(double from, double to) => ((ms - from) / (to - from)).clamp(0.0, 1.0);
  if (ms <= 160) {
    final p = Curves.easeOutCubic.transform(part(0, 160));
    return (6 * p, 1 + 0.06 * p);
  }
  if (ms <= 300) {
    final p = Curves.easeInCubic.transform(part(160, 300));
    return (6 * (1 - p), 1.06 - 0.06 * p);
  }
  if (ms <= 390) return (2 * Curves.easeOutCubic.transform(part(300, 390)), 1);
  return (2 * (1 - Curves.easeInCubic.transform(part(390, 480))), 1);
}

/// 머리줄 로고 보내기 [t](0~1)의 크기와 기울기(라디안, +는 시계 방향). 0과 1에서는 제자리(1배, 0).
/// 0~140ms 웅크림 0.9배·−3°(easeInOutCubic) → 260ms 내뱉음 1.1배·+4°(easeOutCubic) → 560ms 제자리(easeOutBack).
(double scale, double angle) homeLogoSend(double t) {
  final ms = t.clamp(0.0, 1.0) * homeIdleSend.inMilliseconds;
  double part(double from, double to) => ((ms - from) / (to - from)).clamp(0.0, 1.0);
  const deg = math.pi / 180;
  if (ms <= 140) {
    final p = Curves.easeInOutCubic.transform(part(0, 140));
    return (1 - 0.1 * p, -3 * p * deg);
  }
  if (ms <= 260) {
    final p = Curves.easeOutCubic.transform(part(140, 260));
    return (0.9 + 0.2 * p, (-3 + 7 * p) * deg);
  }
  final p = Curves.easeOutBack.transform(part(260, 560));
  return (1.1 - 0.1 * p, 4 * (1 - p) * deg);
}

/// 카드 줄의 다음 목표 오프셋. 지금 위치 다음 카드의 시작으로 가고, 더 갈 곳이 없으면 0(되감기).
/// [cards]는 공고 카드 수('더 보기' 카드는 빼고), [max]는 스크롤 끝. 넘길 수 없으면 null.
@visibleForTesting
double? homeStripTarget({required double pixels, required double max, required int cards}) {
  if (cards < 2) return null;
  final end = math.min((cards - 1) * homeCoverStride, max);
  if (end <= 0) return null;
  final next = math.min((((pixels + 0.5) / homeCoverStride).floor() + 1) * homeCoverStride, end);
  return next <= pixels + 0.5 ? 0 : next;
}

/// 홈 대기 움직임의 시계. 홈 화면이 조건을 알려 주고, 이 시계가 타이머·카드 줄 스크롤·로고·배지 움직임을 맡는다.
///
/// - [ready]: 홈 탭이 보이고, 위에 다른 화면이 없고, 앱이 앞에 있고, 다 받았고, 애니메이션 줄이기가 꺼져 있는지
/// - [stripCards]: 지금 넘길 수 있는 주 카드 줄의 공고 카드 수(줄이 안 보이거나 화면 읽기 중이면 0)
/// - [canCue]: 로고가 보내고 배지가 받을 수 있는지(브리핑이 있고 로고와 캡슐이 둘 다 보임)
class HomeIdleMotion {
  HomeIdleMotion({
    required TickerProvider vsync,
    required this.ready,
    required this.stripCards,
    required this.canCue,
  }) : _cue = AnimationController(vsync: vsync, duration: homeIdleCue) {
    final cue = homeIdleCue.inMilliseconds;
    send = CurvedAnimation(parent: _cue, curve: Interval(0, homeIdleSend.inMilliseconds / cue));
    bounce = CurvedAnimation(parent: _cue, curve: Interval(homeIdleReceive.inMilliseconds / cue, 1));
  }

  final bool Function() ready;
  final int Function() stripCards;
  final bool Function() canCue;

  /// 주 카드 줄(7일 안 목록)에만 붙인다. '다음 마감' 한 장 줄에는 붙이지 않는다.
  final ScrollController strip = ScrollController();

  /// 로고 보내기 → 배지 받기 한 묶음. 쉴 때는 0.
  final AnimationController _cue;

  /// 0~1. [homeLogoSend]로 바꿔 그린다(묶음의 0~560ms).
  late final CurvedAnimation send;

  /// 0~1. [homeBadgeBounce]로 바꿔 그린다(묶음의 330~810ms).
  late final CurvedAnimation bounce;

  /// 지금 닿아 있는 포인터
  final Set<int> _pointers = {};
  Timer? _wait;
  Timer? _beats;
  int _beat = 0;
  bool _moving = false;

  /// 마지막으로 본 대기 조건. false → true가 되면 5초를 새로 센다.
  bool _wasReady = false;
  bool _disposed = false;

  /// 조건이 바뀌었을 수 있을 때 부른다. 깨졌으면 멈추고, 다시 맞으면 5초를 새로 센다. 그대로면 아무것도 안 한다.
  /// 닿아 있는 포인터는 그대로 둔다: 받는 중에 손가락을 댄 채로 받기가 끝나도 움직이지 않게(뗌·취소는 누를 때 잡힌
  /// 경로로 오고, 화면을 덮으면 Navigator가 취소를 보낸다).
  void update() {
    if (_disposed) return;
    final ok = homeIdleMotionEnabled && ready();
    if (!ok) {
      _wasReady = false;
      _halt();
      return;
    }
    if (_wasReady) return;
    _wasReady = true;
    _schedule();
  }

  /// 처음부터 다시 센다(홈 불러오기가 끝났을 때).
  void restart() {
    _wasReady = false;
    _halt();
    update();
  }

  void pointerDown(int pointer) {
    if (_disposed) return;
    _pointers.add(pointer);
    _halt();
  }

  void pointerUp(int pointer) {
    if (_disposed) return;
    _pointers.remove(pointer);
    if (_pointers.isEmpty) _schedule();
  }

  /// 휠·트랙패드처럼 누르고 떼는 것이 따로 없는 손댐
  void touched() {
    if (_disposed) return;
    _halt();
    if (_pointers.isEmpty) _schedule();
  }

  /// 앱이 뒤로 갈 때: 뒤로 간 동안 손 뗌을 못 받아 영영 멈춘 채로 남지 않게 닿아 있는 포인터를 잊는다.
  void releasePointers() => _pointers.clear();

  void dispose() {
    _disposed = true;
    _pointers.clear();
    _wait?.cancel();
    _beats?.cancel();
    strip.dispose();
    send.dispose();
    bounce.dispose();
    _cue.dispose();
  }

  void _schedule() {
    _wait?.cancel();
    _beats?.cancel();
    _beats = null;
    if (_disposed || !homeIdleMotionEnabled || _pointers.isNotEmpty || !_wasReady) return;
    _wait = Timer(homeIdleWait, _start);
  }

  void _start() {
    _wait = null;
    if (_pointers.isNotEmpty) return; // 손을 떼면 다시 센다
    if (!homeIdleMotionEnabled || !ready()) {
      update(); // 조건이 깨진 것으로 기록해 두어, 다시 맞을 때 5초를 새로 센다
      return;
    }
    _beat = 0;
    _beats = Timer.periodic(homeIdleBeat, (_) => _tick());
    _tick();
  }

  void _tick() {
    if (_pointers.isNotEmpty) {
      _halt();
      return;
    }
    if (!homeIdleMotionEnabled || !ready()) {
      update();
      return;
    }
    final n = _beat++;
    if (n % 4 == 0 && canCue()) _cue.forward(from: 0);
    if (n.isOdd) _step();
  }

  void _step() {
    if (_moving || strip.positions.length != 1) return;
    final p = strip.position;
    final target = homeStripTarget(pixels: p.pixels, max: p.maxScrollExtent, cards: stripCards());
    if (target == null) return;
    _moving = true;
    strip
        .animateTo(target, duration: target == 0 ? homeIdleRewind : homeIdleStep, curve: Curves.easeOutCubic)
        .whenComplete(() => _moving = false);
  }

  /// 멈춤: 타이머를 끊고, 넘기던 카드는 그 자리에, 움직이던 로고·배지는 제자리로.
  void _halt() {
    _wait?.cancel();
    _wait = null;
    _beats?.cancel();
    _beats = null;
    if (_moving && strip.positions.length == 1) strip.jumpTo(strip.offset);
    _moving = false;
    if (_cue.isAnimating || _cue.value != 0) {
      _cue.stop();
      _cue.value = 0;
    }
  }
}
