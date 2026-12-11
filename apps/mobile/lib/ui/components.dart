import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/application_case.dart';
import '../data/models.dart';
import 'case_view.dart';
import 'format.dart';
import 'icons.dart';
import 'logo.dart';
import 'theme.dart';

/// 칩 색 조합. 색은 테마 토큰에서 고른다.
enum PillTone { chip, neutral, point, urgent, check, done }

/// 지원 건 상태 이름 → 칩 색. 홈 진행 막대와 같은 단계 색: 저장 남색, 준비 중 주황, 신청함 초록 (11/30 팀장).
/// 신청함도 '끝난 건'이지만 회색으로 두지 않는다(저장과 구분이 안 됨). 이번엔 안 함·마감 지남·모집 끝남만 회색
PillTone caseStateTone(String label) => switch (label) {
  final s when s == stateLabels[CaseState.saved] => PillTone.chip,
  final s when s == stateLabels[CaseState.preparing] => PillTone.check,
  final s when s == stateLabels[CaseState.applied] => PillTone.done,
  _ => PillTone.neutral,
};

/// 둥근 칩 (분류·상태·D-day)
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.tone = PillTone.chip});

  final String label;
  final PillTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final (background, foreground) = switch (tone) {
      PillTone.chip => (c.chip, c.onChip),
      PillTone.neutral => (c.neutral, c.sub),
      PillTone.point => (c.point, c.onPoint),
      PillTone.urgent => (c.urgentSoft, c.urgent),
      PillTone.check => (c.checkSoft, c.check),
      // 신청함: 진행 막대의 초록(장학 분류색 값)을 카드 면에 옅게 섞은 면
      PillTone.done => (
        Color.alphaBlend(c.category('scholarship').withValues(alpha: 0.14), c.card),
        c.category('scholarship'),
      ),
    };
    // 상태가 바뀌어 색이 달라지면 220ms에 바뀐다(처음 그릴 때는 그대로)
    return AnimatedContainer(
      duration: GwMotion.of(context, GwMotion.color),
      curve: Curves.easeOutCubic,
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(13)),
      child: Center(
        widthFactor: 1,
        child: Text(
          label,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: foreground),
        ),
      ),
    );
  }
}

/// 7일 이내 마감은 빨강, 그 외 네이비. 확정 마감이 없으면 칩을 만들지 않는다.
Widget? ddayPill(NoticeSummary n, DateTime today) {
  final left = daysLeft(n, today);
  if (left == null) return null;
  final label = left == 0 ? '오늘 마감' : 'D-$left';
  return Pill(label, tone: left <= 7 ? PillTone.urgent : PillTone.chip);
}

/// 홈 목록 줄의 조건 상태: 글자 칩 대신 지름 26 원 아이콘. 색은 [Pill]과 같은 톤
/// (충족 chip·onChip, 확인 필요 checkSoft·check, 미충족 urgentSoft·urgent).
class EligibilityDot extends StatelessWidget {
  const EligibilityDot(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final (background, foreground, icon, label) = switch (status) {
      'met' => (c.chip, c.onChip, Icons.check_rounded, '조건 충족'),
      'not_met' => (c.urgentSoft, c.urgent, Icons.close_rounded, '조건 미충족'),
      _ => (c.checkSoft, c.check, Icons.question_mark_rounded, '확인 필요'),
    };
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Icon(icon, size: 17, weight: 700, color: foreground, semanticLabel: label),
    );
  }
}

/// 목록의 조건 상태 칩. 확인 필요는 대부분의 공고에 붙으므로 회색으로 차분하게 (D-009).
Widget eligibilityPill(String status) => switch (status) {
  'met' => Pill(eligibilityShort(status)),
  _ => Pill(eligibilityShort(status), tone: PillTone.neutral),
};

/// '귀띔' 말풍선 배지. 앱 로고(D-011)를 줄여 쓴다.
class GwBadge extends StatelessWidget {
  const GwBadge({super.key, this.small = false});

  final bool small;

  @override
  Widget build(BuildContext context) => GwLogo(height: small ? 22 : 28);
}

/// 형광펜: 글자 아래쪽 58%만 칠한다. animate면 왼쪽에서 오른쪽으로 그어진다(애니메이션 줄이기 설정을 따름).
/// 색을 주지 않으면 테마의 형광펜 색(다크는 투명한 라임)을 쓴다.
class Marker extends StatelessWidget {
  const Marker(
    this.text, {
    super.key,
    this.style,
    this.color,
    this.animate = false,
    this.delay = Duration.zero,
    this.progress,
  });

  final String text;
  final TextStyle? style;
  final Color? color;
  final bool animate;
  final Duration delay;

  /// 주면 그 진행도(0~1)로 바로 그린다. 바깥 시간표가 긋는 때를 정할 때 쓴다(animate·delay는 무시).
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? context.gw.marker;
    final child = Text(text, style: style);
    if (progress != null) return CustomPaint(painter: _MarkerPainter(color, progress!), child: child);
    if (!animate || MediaQuery.maybeDisableAnimationsOf(context) == true) {
      return CustomPaint(painter: _MarkerPainter(color, 1), child: child);
    }
    final total = 700 + delay.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay.inMilliseconds / total, 1, curve: Curves.easeOutCubic),
      builder: (_, t, c) => CustomPaint(painter: _MarkerPainter(color, t), child: c),
      child: child,
    );
  }
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.color, this.progress);

  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final top = size.height * 0.42;
    canvas.drawRect(Rect.fromLTWH(0, top, size.width * progress, size.height - top), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkerPainter old) => old.progress != progress || old.color != color;
}

/// 문장 속 형광펜 조각. 짧은 낱말에만 쓴다 (조각 안에서는 줄바꿈되지 않음).
InlineSpan markSpan(String text, TextStyle style, {Color? color}) => WidgetSpan(
  alignment: PlaceholderAlignment.baseline,
  baseline: TextBaseline.alphabetic,
  child: Marker(text, style: style, color: color),
);

/// 섹션이 차례로 올라온다. 애니메이션 줄이기 설정이면 바로 보인다.
/// [started]가 false인 동안(도착 장면)은 숨어서 기다리고, true가 되면 그때부터 올라온다.
class GwRise extends StatelessWidget {
  const GwRise({super.key, required this.delay, required this.child, this.started = true});

  final int delay;
  final Widget child;
  final bool started;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return child;
    if (!started) return Opacity(opacity: 0, child: child);
    final total = delay + 600;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: c),
      ),
      child: child,
    );
  }
}

/// 화면 안에서 그 자리에 생기고 없어지는 것의 움직임 값(motion-gaps-1211). 시간은 ui-style §4 표의
/// 비슷한 줄과 같다: 펼침·접힘은 목록 높이 변화(220ms), 글자 바뀜은 카드 안 내용 바뀜(220ms),
/// 고른 칩 색은 지금 단계 이름 색(220ms).
abstract final class GwMotion {
  /// 켜고 끄면 생기는 칸이 펼쳐지고 접힘
  static const reveal = Duration(milliseconds: 220);

  /// 같은 자리 글자·내용이 바뀜(옛 글이 사라진 뒤 새 글이 나타남)
  static const swap = Duration(milliseconds: 220);

  /// 고른 칩·줄의 바탕·글자 색
  static const color = Duration(milliseconds: 220);

  /// 애니메이션 줄이기 설정이면 0
  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true ? Duration.zero : d;
}

/// 켜고 끄면 그 자리에서 펼쳐지고 접히는 칸. [child]가 null이면 접힌다.
/// 펼칠 때는 높이(가로 [axis]면 폭)가 열리며 내용이 따라 나타나고, 접을 때는 내용이 흐려지며 닫힌다(아래·옆 내용은
/// 밀려나고 돌아온다). 접히는 동안은 마지막 내용을 그리되 누를 수 없고 화면 읽기에서도 빠진다.
/// 처음 그릴 때는 움직이지 않는다([appear]면 처음에도 펼쳐지며 나타남). 애니메이션 줄이기 설정이면 바로 바뀐다.
class GwReveal extends StatefulWidget {
  const GwReveal({
    super.key,
    required this.child,
    this.duration = GwMotion.reveal,
    this.axis = Axis.vertical,
    this.appear = false,
    this.onHidden,
  });

  final Widget? child;
  final Duration duration;
  final Axis axis;

  /// 처음 그릴 때도 접힌 데서 펼쳐지며 나타날지(목록에 새로 생긴 줄)
  final bool appear;

  /// 움직여서 다 접힌 뒤 한 번 부른다(애니메이션 줄이기로 바로 접힌 때는 부르지 않음)
  final VoidCallback? onHidden;

  @override
  State<GwReveal> createState() => _GwRevealState();
}

class _GwRevealState extends State<GwReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final CurvedAnimation _size;
  late final CurvedAnimation _fade;
  Widget? _last;
  bool _silent = false;

  @override
  void initState() {
    super.initState();
    _last = widget.child;
    _c = AnimationController(vsync: this, duration: widget.duration, value: widget.child == null ? 0 : 1)
      ..addStatusListener((s) {
        if (s != AnimationStatus.dismissed || !mounted) return;
        // 다 접히면 마지막 내용을 트리에서 뺀다
        setState(() => _last = null);
        if (!_silent) widget.onHidden?.call();
      });
    _size = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    _fade = CurvedAnimation(parent: _c, curve: const Interval(0.3, 1, curve: Curves.easeOutCubic));
    _appearPending = widget.appear && widget.child != null;
    if (_appearPending) _c.value = 0;
  }

  bool _appearPending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // MediaQuery는 initState에서 읽을 수 없어 여기서 시작한다
    if (!_appearPending) return;
    _appearPending = false;
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(GwReveal old) {
    super.didUpdateWidget(old);
    _c.duration = widget.duration;
    final show = widget.child != null;
    if (show) _last = widget.child;
    if (show == (old.child != null)) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _silent = true;
      _c.value = show ? 1 : 0;
      _silent = false;
      if (!show) _last = null;
    } else if (show) {
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _size.dispose();
    _fade.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child ?? _last;
    if (child == null) return const SizedBox.shrink();
    final leaving = widget.child == null;
    final vertical = widget.axis == Axis.vertical;
    return IgnorePointer(
      ignoring: leaving,
      child: ExcludeSemantics(
        excluding: leaving,
        child: SizeTransition(
          sizeFactor: _size,
          axis: widget.axis,
          // 시작 쪽에 붙인다(가운데 정렬이면 좁은 내용이 펼치는 동안 가운데로 밀려 보임)
          alignment: vertical ? AlignmentDirectional.topStart : AlignmentDirectional.centerStart,
          child: FadeTransition(opacity: _fade, child: child),
        ),
      ),
    );
  }
}

/// 열쇠(Key)가 있는 줄들의 목록. 사용자가 지우거나 저장해 줄이 빠지면 그 줄이 접히며 흐려지고(220ms) 아래 줄이
/// 올라오며, 새로 생긴 줄은 펼쳐지며 나타난다. 처음 그릴 때와, 한 번에 4줄 이상 바뀔 때(새로 고침으로 목록이 크게
/// 바뀜)는 움직이지 않고 바로 바꾼다. 애니메이션 줄이기 설정이면 바로 바뀐다.
/// [children]은 모두 서로 다른 key를 가져야 한다. 줄 사이 간격은 [gap]으로 준다(빠지는 줄은 제 간격과 함께 접힘).
class GwKeyedFlex extends StatefulWidget {
  const GwKeyedFlex({
    super.key,
    required this.children,
    this.direction = Axis.vertical,
    this.gap = 0,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final List<Widget> children;
  final Axis direction;
  final double gap;
  final CrossAxisAlignment crossAxisAlignment;

  /// 이보다 많이 바뀌면 움직이지 않는다
  static const maxAnimatedChanges = 3;

  @override
  State<GwKeyedFlex> createState() => _GwKeyedFlexState();
}

class _KeyedEntry {
  _KeyedEntry(this.key, this.child, {this.appear = false});

  final Key key;
  Widget child;
  bool leaving = false;
  final bool appear;
}

class _GwKeyedFlexState extends State<GwKeyedFlex> {
  late List<_KeyedEntry> _entries = _fresh();

  List<_KeyedEntry> _fresh() => [for (final c in widget.children) _KeyedEntry(c.key!, c)];

  @override
  void didUpdateWidget(GwKeyedFlex old) {
    super.didUpdateWidget(old);
    assert(widget.children.every((c) => c.key != null), 'GwKeyedFlex의 줄에는 key가 있어야 합니다');
    final next = widget.children;
    final nextKeys = {for (final c in next) c.key!};
    final shown = {for (final e in _entries) if (!e.leaving) e.key};
    final changes = shown.where((k) => !nextKeys.contains(k)).length + nextKeys.where((k) => !shown.contains(k)).length;
    if (changes == 0) {
      // 줄은 그대로: 내용만 새로
      final byKey = {for (final c in next) c.key!: c};
      for (final e in _entries) {
        if (byKey[e.key] case final c?) e.child = c;
      }
      final order = [for (final e in _entries) if (!e.leaving) e.key];
      if (order.length == next.length && List.generate(order.length, (i) => order[i] == next[i].key).every((x) => x)) {
        return;
      }
    }
    if (changes > GwKeyedFlex.maxAnimatedChanges || MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _entries = _fresh();
      return;
    }
    // 새 순서대로 늘어놓되, 빠지는 줄은 원래 자리에 남겨 접는다
    final prev = {for (final e in _entries) e.key: e};
    final emitted = <Key>{};
    final out = <_KeyedEntry>[];
    var ni = 0;
    void emitUntil(Key? stop) {
      while (ni < next.length) {
        final c = next[ni];
        final k = c.key!;
        if (k == stop) return;
        ni++;
        if (!emitted.add(k)) continue;
        final e = prev[k];
        out.add(e == null ? _KeyedEntry(k, c, appear: true) : (e..child = c..leaving = false));
      }
    }

    for (final e in _entries) {
      if (!nextKeys.contains(e.key)) {
        out.add(e..leaving = true);
        continue;
      }
      if (emitted.contains(e.key)) continue;
      emitUntil(e.key);
      if (ni < next.length) {
        e
          ..child = next[ni]
          ..leaving = false;
        ni++;
        emitted.add(e.key);
        out.add(e);
      }
    }
    emitUntil(null);
    _entries = out;
  }

  @override
  Widget build(BuildContext context) {
    final vertical = widget.direction == Axis.vertical;
    final lastShown = _entries.lastIndexWhere((e) => !e.leaving);
    final d = GwMotion.of(context, GwMotion.reveal);
    return Flex(
      direction: widget.direction,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: widget.crossAxisAlignment,
      children: [
        for (final (i, e) in _entries.indexed)
          GwReveal(
            // 줄의 key를 그대로 쓰면 find.byKey 등에서 줄과 겹쳐 잡히므로 감싼 key를 쓴다
            key: ValueKey<Key>(e.key),
            axis: widget.direction,
            appear: e.appear,
            onHidden: () {
              if (mounted) setState(() => _entries.remove(e));
            },
            child: e.leaving
                ? null
                : AnimatedPadding(
                    duration: d,
                    curve: Curves.easeOutCubic,
                    padding: i < lastShown
                        ? (vertical ? EdgeInsets.only(bottom: widget.gap) : EdgeInsetsDirectional.only(end: widget.gap))
                        : EdgeInsets.zero,
                    child: e.child,
                  ),
          ),
      ],
    );
  }
}

/// 크기가 바뀌면 220ms에 따라 바뀐다(아래·옆 내용이 툭 튀지 않게). 애니메이션 줄이기면 그대로 그린다.
/// 0초 AnimatedSize는 레이아웃 중에 자기를 다시 더럽혀 단언에 걸리므로, 시간을 0으로 두지 않고 아예 빼고 그린다.
class GwSize extends StatelessWidget {
  const GwSize({super.key, required this.child, this.alignment = AlignmentDirectional.topStart});

  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return child;
    return AnimatedSize(duration: GwMotion.reveal, curve: Curves.easeOutCubic, alignment: alignment, child: child);
  }
}

/// 같은 자리 글자·내용이 바뀔 때(220ms) 옛 글이 앞 절반에 흐려져 사라지고, 새 글이 뒤 절반에 나타난다.
/// 두 글이 겹쳐 보이지 않는다(12/11 팀장: 달력을 넘길 때 오른쪽 위 글자가 겹침). 크기는 따라 바뀐다.
/// [id]가 바뀌어야 움직인다. 처음 그릴 때는 움직이지 않고, 애니메이션 줄이기 설정이면 바로 바뀐다.
class GwSwap extends StatelessWidget {
  const GwSwap({
    super.key,
    required this.id,
    required this.child,
    this.alignment = AlignmentDirectional.topStart,
  });

  final Object? id;
  final Widget child;
  final AlignmentGeometry alignment;

  /// 들어오는 쪽은 0→1, 나가는 쪽은 1→0으로 같은 값이 흐르므로 0.5 위에서만 보이게 하면 차례로 바뀐다
  static double _through(double t) => t <= 0.5 ? 0 : Curves.easeOutCubic.transform((t - 0.5) * 2);

  @override
  Widget build(BuildContext context) {
    final key = ValueKey(id);
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return KeyedSubtree(key: key, child: child);
    return AnimatedSize(
      duration: GwMotion.swap,
      curve: Curves.easeOutCubic,
      alignment: alignment,
      child: AnimatedSwitcher(
        duration: GwMotion.swap,
        transitionBuilder: (child, animation) => AnimatedBuilder(
          animation: animation,
          builder: (_, child) => Opacity(opacity: _through(animation.value), child: child),
          child: child,
        ),
        layoutBuilder: (current, previous) =>
            Stack(alignment: alignment, fit: StackFit.passthrough, children: [...previous, ?current]),
        child: KeyedSubtree(key: key, child: child),
      ),
    );
  }
}

/// 내용이 통째로 바뀔 때(불러오는 중 → 결과, 오류 → 다시 불러오기, 고른 날의 목록) 새 내용만 220ms에 흐려진 상태로
/// 나타난다. 옛 내용은 바로 감춘다(두 장을 겹쳐 흐리면 큰 화면에서 프레임이 끊김, ui-style §4 탭 화면 전환).
/// 높이는 바로 바뀐다. [id]가 바뀌어야 움직인다. 애니메이션 줄이기면 바로 바뀐다.
class GwFade extends StatelessWidget {
  const GwFade({super.key, required this.id, required this.child});

  final Object? id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final keyed = KeyedSubtree(key: ValueKey(id), child: child);
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return keyed;
    return AnimatedSwitcher(
      duration: GwMotion.swap,
      switchInCurve: Curves.easeOutCubic,
      layoutBuilder: (current, previous) => current ?? const SizedBox.shrink(),
      child: keyed,
    );
  }
}

/// 같은 자리 아이콘이 바뀔 때(빈 책갈피 ↔ 채운 책갈피, ⌄ ↔ 체크) 새 아이콘이 0.6배에서 커지며 나타나고 옛 아이콘은
/// 작아지며 흐려진다(220ms, 튀지 않음). [id]가 바뀌어야 움직인다. 애니메이션 줄이기면 바로 바뀐다.
class GwIconSwap extends StatelessWidget {
  const GwIconSwap({super.key, required this.id, required this.child});

  final Object? id;
  final Widget child;

  static final _scale = Tween<double>(begin: 0.6, end: 1);

  @override
  Widget build(BuildContext context) {
    final keyed = KeyedSubtree(key: ValueKey(id), child: child);
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return keyed;
    return AnimatedSwitcher(
      duration: GwMotion.swap,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOutCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: _scale.animate(animation), child: child),
      ),
      child: keyed,
    );
  }
}

/// 펼침 화살표(⌄). 펼치면 반 바퀴 돌아 ⌃가 된다(220ms). 애니메이션 줄이기면 바로 바뀐다.
class GwChevron extends StatelessWidget {
  const GwChevron({super.key, required this.open, this.size = 18, this.color});

  final bool open;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? 0.5 : 0,
    duration: GwMotion.of(context, GwMotion.swap),
    curve: Curves.easeOutCubic,
    child: Icon(Icons.expand_more_rounded, size: size, color: color),
  );
}

/// 카드. bubble이면 말풍선 모양.
class GwCard extends StatelessWidget {
  const GwCard({
    super.key,
    required this.child,
    this.bubble = false,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
  });

  final Widget child;
  final bool bubble;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = bubble ? Gw.bubble : BorderRadius.circular(20);
    return Material(
      color: context.gw.card,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// 화면 위쪽의 연두 말풍선 (귀띔 배지 + 한 줄 + 보조 문장). 저장·프로필 화면에서 쓴다.
class TipBubble extends StatelessWidget {
  const TipBubble({super.key, required this.title, this.detail, this.onTap});

  final String title;
  final String? detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    const radius = BorderRadius.only(
      topLeft: Radius.circular(22),
      topRight: Radius.circular(22),
      bottomRight: Radius.circular(22),
      bottomLeft: Radius.circular(6),
    );
    return Material(
      color: c.summary,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const GwBadge(small: true),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: c.body),
                          ),
                        ),
                      ],
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: 6),
                      GuideText(detail!, style: TextStyle(fontSize: 13, height: 1.55, color: c.sub)),
                    ],
                  ],
                ),
              ),
              if (onTap != null) ...[const SizedBox(width: 8), Icon(Icons.chevron_right_rounded, size: 20, color: c.muted)],
            ],
          ),
        ),
      ),
    );
  }
}

/// 카드 안 작은 보조 버튼 ("공고 보기 >")
class SoftButton extends StatelessWidget {
  const SoftButton({super.key, required this.label, required this.onPressed, this.icon = Icons.chevron_right_rounded});

  final String label;
  final VoidCallback onPressed;

  /// 글자 뒤 아이콘. null이면 글자만.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: c.chip,
        foregroundColor: c.onChip,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: const StadiumBorder(),
        textStyle: Theme.of(context).textTheme.labelLarge!
            .copyWith(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 글이 바뀌면('입력하기' → '고치기') 서로 흐려지며 폭이 따라 바뀐다
          GwSwap(id: label, alignment: Alignment.center, child: Text(label)),
          if (icon != null) ...[const SizedBox(width: 2), Icon(icon, size: 18)],
        ],
      ),
    );
  }
}

/// 고르는 칩 (상세 분석 질문, 학교 밖 기회 찾기, 프로필 관심 분야·희망 직무).
/// 보이는 칩은 높이 36·테두리 1이고, 위아래 4씩도 누르는 영역이라 누를 수 있는 높이는 44다.
/// 고르면 cta 면. 체크 아이콘은 두지 않는다(폭이 바뀌어 줄바꿈이 달라지지 않게).
/// 여러 개는 [AnswerChipWrap]으로 늘어놓는다.
class AnswerChip extends StatelessWidget {
  const AnswerChip({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Semantics(
      button: true,
      selected: selected,
      // 칩 위아래 여백을 눌러도 고른다. 칩 위를 누르면 안쪽 InkWell이 받아 물결이 보인다.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          // 고르고 풀 때 바탕·테두리·글자 색이 220ms에 바뀐다(처음 그릴 때는 그대로)
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: selected ? 1 : 0),
            duration: GwMotion.of(context, GwMotion.color),
            curve: Curves.easeOutCubic,
            builder: (context, t, _) {
              final shape = StadiumBorder(side: BorderSide(color: Color.lerp(c.line, c.cta, t)!));
              return Material(
                color: Color.lerp(c.card, c.cta, t),
                shape: shape,
                animationDuration: Duration.zero,
                child: InkWell(
                  customBorder: shape,
                  onTap: onTap,
                  // 글자 폭만큼만 차지한다(Container에 alignment를 주면 Wrap 안에서 한 줄을 다 채워 칩이 세로로 쌓였음)
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color.lerp(c.body, c.onCta, t),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// [AnswerChip] 묶음. 가로 간격 8, 줄 사이 8(칩 안 위아래 여백 4씩이라 runSpacing은 0).
class AnswerChipWrap extends StatelessWidget {
  const AnswerChipWrap({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, children: children);
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing, this.count});

  final String text;
  final Widget? trailing;

  /// 제목 옆 건수(남색 굵은 숫자, 11/30 팀장: '이번 주 맞춤 기회 11'). 바로 아래 목록의 공고 수와 같아야 한다.
  final int? count;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final text = Text.rich(
      TextSpan(
        text: this.text,
        children: [
          if (count case final n?) TextSpan(text: ' $n', style: TextStyle(color: c.onChip)),
        ],
      ),
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink, letterSpacing: -0.4),
    );
    // 건수가 바뀌면(저장·신청 완료) 옛 숫자가 흐려지며 바뀐다
    final title = GwSwap(id: count, child: text);
    if (trailing == null) return Row(children: [Expanded(child: title)]);
    // 큰 글꼴에서 제목과 오른쪽 글이 한 줄에 안 들어가면 오른쪽 글을 아랫줄로 보낸다.
    // Row + Expanded면 제목 칸이 좁아져 '다가오는 마/감'처럼 어절 중간에서 끊긴다.
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 2,
        children: [title, trailing!],
      ),
    );
  }
}

/// 탭 화면 맨 위 제목 ("저장한 공고", "내 프로필")
class ScreenHeader extends StatelessWidget {
  const ScreenHeader(this.title, {super.key, this.trailing, this.action});

  final String title;
  final String? trailing;

  /// 오른쪽 끝 버튼(저장함의 '카톡 공고 넘기기' 아이콘 등). 있으면 오른쪽 여백을 줄여 누르는 영역(48)이 가장자리에 붙는다.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return SizedBox(
      height: 64,
      child: Padding(
        padding: EdgeInsets.only(left: 24, right: action == null ? 24 : 12),
        child: Row(
          children: [
            // 제목은 늘 한 줄로 온전히 보인다. 자리가 모자라면 오른쪽 건수 글자가 줄어든다(D-095)
            Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: c.ink),
              ),
            ),
            if (trailing == null)
              const Spacer()
            else
              // 건수·달이 바뀌면(지우기·저장 취소·달 넘김) 옛 글이 사라진 뒤 새 글이 나타난다
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: GwSwap(
                        id: trailing,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(trailing!, style: TextStyle(fontSize: 14, color: c.muted)),
                      ),
                    ),
                  ),
                ),
              ),
            if (action case final a?) ...[const SizedBox(width: 4), a],
          ],
        ),
      ),
    );
  }
}

/// 캡션 (13, 보조 글자)
/// 학교를 고르지 않은 학생에게 보이는 한 줄 (홈·공고 탭). 학교 공지는 같은 학교 학생에게만 보인다 (rank-0.8, D-043)
class SchoolHint extends StatelessWidget {
  const SchoolHint({super.key});

  static const text = '학교를 고르면 학교 공지도 볼 수 있습니다.';

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: Text(keepAll(text), style: captionStyle(context)),
  );
}

/// 안내 문장(캡션·말풍선·설정 설명). 두 문장 이상이거나 두 줄 이상이 될 수 있는 안내 글에 쓴다.
/// - 문장마다 새 줄에서 시작한다(문장이 줄 중간에서 시작하지 않게).
/// - 한 문장이 여러 줄이면 줄 길이를 고르게 맞춘다(끝 줄에 한두 어절만 남거나 '할 / 일까지'처럼 끊기지 않게).
/// - 줄바꿈은 어절 단위([keepAll]).
/// 화면 읽기는 전체 글을 한 번에 읽는다. 테스트에서는 문장 단위로 찾는다(`findText`).
class GuideText extends StatelessWidget {
  const GuideText(this.text, {super.key, this.style, this.textAlign});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final sentences = guideSentences(text).map(keepAll).toList();
    final align = textAlign ?? DefaultTextStyle.of(context).textAlign ?? TextAlign.start;
    final centered = align == TextAlign.center;
    return Semantics(
      label: text.replaceAll(nbsp, ' '),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final effective = DefaultTextStyle.of(context).style.merge(style);
          final scaler = MediaQuery.textScalerOf(context);
          final direction = Directionality.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              for (final s in sentences)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: _balancedWidth(s, effective, scaler, direction, box.maxWidth)),
                  child: Text(s, style: style, textAlign: align),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 줄 수가 늘지 않는 가장 좁은 폭. 한 줄이거나 폭이 정해지지 않았으면 그대로.
  static double _balancedWidth(String s, TextStyle style, TextScaler scaler, TextDirection direction, double maxWidth) {
    if (!maxWidth.isFinite || maxWidth <= 0) return maxWidth;
    final painter = TextPainter(text: TextSpan(text: s, style: style), textDirection: direction, textScaler: scaler);
    int linesAt(double w) {
      painter.layout(maxWidth: w);
      return painter.computeLineMetrics().length;
    }

    final lines = linesAt(maxWidth);
    if (lines < 2) {
      painter.dispose();
      return maxWidth;
    }
    var lo = maxWidth / lines, hi = maxWidth;
    while (hi - lo > 1) {
      final mid = (lo + hi) / 2;
      if (linesAt(mid) <= lines) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    painter.dispose();
    return hi.ceilToDouble().clamp(0, maxWidth).toDouble();
  }
}

TextStyle captionStyle(BuildContext context) => TextStyle(fontSize: 13, height: 1.6, color: context.gw.muted);

/// 하단 탭 하나. 고르면 채운 아이콘을 쓴다.
typedef GwTab = ({GwGlyph glyph, String label});

/// 고른 탭 아이콘 아래 라임 점의 위쪽 위치 (아이콘 8~32, 이름 42~)
const _dotTop = 35.0;

/// 바닥에 붙은 하단 탭 막대. 고른 탭은 채운 아이콘과 진한 색·굵은 글자, 아이콘 아래 라임 점으로 구분한다.
/// 누르면 아이콘 둘레가 칠해졌다가 천천히 사라지고, 색과 아이콘은 부드럽게 바뀐다. 점은 고른 탭으로
/// 옮겨 가며 가로로 늘었다 줄어든다(애니메이션 줄이기 설정을 따름).
class GwTabBar extends StatefulWidget {
  const GwTabBar({super.key, required this.tabs, required this.selected, required this.onSelect});

  final List<GwTab> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  State<GwTabBar> createState() => _GwTabBarState();
}

class _GwTabBarState extends State<GwTabBar> with SingleTickerProviderStateMixin {
  /// 누르고 있는 탭
  int? _pressed;

  /// 점이 떠난 탭
  late int _from = widget.selected;
  late final _dot = AnimationController(vsync: this, duration: const Duration(milliseconds: 320), value: 1);

  @override
  void didUpdateWidget(GwTabBar old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected) return;
    _from = old.selected;
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _dot.value = 1;
    } else {
      _dot.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _dot.dispose();
    super.dispose();
  }

  void _select(int i) {
    if (i != widget.selected) HapticFeedback.selectionClick();
    widget.onSelect(i);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3, // 큰 글자 설정에서도 막대 높이 안에 들어가게
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.tab,
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: LayoutBuilder(
              builder: (context, box) {
                final slot = box.maxWidth / widget.tabs.length;
                return Stack(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, tab) in widget.tabs.indexed)
                          Expanded(
                            child: _TabButton(
                              tab,
                              selected: i == widget.selected,
                              pressed: i == _pressed,
                              still: still,
                              onPress: (down) => setState(() => _pressed = down ? i : null),
                              onTap: () => _select(i),
                            ),
                          ),
                      ],
                    ),
                    AnimatedBuilder(
                      animation: _dot,
                      builder: (context, _) {
                        final t = _dot.value;
                        final x = slot * (_from + (widget.selected - _from) * Curves.easeOutCubic.transform(t) + 0.5);
                        final width = 4 + 8 * math.sin(math.pi * t);
                        return Positioned(
                          key: const ValueKey('tab-dot'),
                          top: _dotTop,
                          left: x - width / 2,
                          width: width,
                          height: 4,
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: c.lime, borderRadius: BorderRadius.circular(2)),
                          ),
                        );
                      },
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton(
    this.tab, {
    required this.selected,
    required this.pressed,
    required this.still,
    required this.onPress,
    required this.onTap,
  });

  final GwTab tab;
  final bool selected;
  final bool pressed;

  /// 애니메이션 줄이기 설정
  final bool still;
  final ValueChanged<bool> onPress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    Duration ms(int milliseconds) => still ? Duration.zero : Duration(milliseconds: milliseconds);
    // 누를 때는 빠르게, 뗄 때와 색이 바뀔 때는 천천히
    final change = ms(320);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => onPress(true),
          onTapUp: (_) => onPress(false),
          onTapCancel: () => onPress(false),
          onTap: onTap,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 누르는 동안 아이콘과 이름 둘레가 버튼처럼 둥근 사각형으로 칠해진다. 누르는 자리는 칸 전체.
              AnimatedContainer(
                duration: pressed ? ms(90) : ms(450),
                curve: pressed ? Curves.easeOut : Curves.easeOutCubic,
                width: 72,
                height: 52,
                decoration: BoxDecoration(
                  color: c.tabActive.withValues(alpha: pressed ? 0.10 : 0),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              AnimatedScale(
                scale: pressed ? 0.92 : 1,
                duration: pressed ? ms(120) : ms(360),
                curve: pressed ? Curves.easeOut : Curves.easeOutCubic,
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: selected ? c.tabActive : c.onTab),
                  duration: change,
                  curve: Curves.easeOutCubic,
                  // 아이콘 위치를 정해 두어야 막대에 걸친 점이 아이콘 바로 아래에 온다.
                  builder: (context, color, _) => Column(
                    children: [
                      const SizedBox(height: 8),
                      AnimatedSwitcher(
                        duration: change,
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: GwIcon(tab.glyph, key: ValueKey(selected), filled: selected, color: color),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tab.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 화면이 들어오고 나가는 움직임. 탭 전환과 같은 곡선과 시간(320ms)을 쓴다.
/// 옆 화면(공고 리포트)은 오른쪽에서 48 밀려 들어오며 나타나고, rise면(하루 첫 브리핑) 아래에서 올라온다.
Widget gwTransition(Animation<double> animation, Widget child, {bool rise = false}) {
  return AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final raw = animation.value;
      final t = Curves.easeOutCubic.transform(raw);
      final shift = 48 * (1 - t);
      return Opacity(
        opacity: Curves.easeOut.transform(((raw - 0.1) / 0.9).clamp(0.0, 1.0)),
        child: Transform.translate(offset: rise ? Offset(0, shift) : Offset(shift, 0), child: child),
      );
    },
  );
}

/// 공통 화면 이동. 애니메이션 줄이기 설정이면 바로 바뀐다.
/// iOS(시연 빌드)는 테마의 기본 전환(MaterialPageRoute → CupertinoPageTransitionsBuilder)을 써서
/// 화면 왼쪽 끝에서 밀어 뒤로 갈 수 있다. rise 화면은 아래에서 올라오고 밀어서 닫히지 않는다(닫기로 닫음).
Route<T> gwRoute<T>(BuildContext context, WidgetBuilder builder, {bool rise = false}) {
  if (Theme.of(context).platform == TargetPlatform.iOS) {
    return MaterialPageRoute<T>(builder: builder, fullscreenDialog: rise);
  }
  final duration = MediaQuery.maybeDisableAnimationsOf(context) == true
      ? Duration.zero
      : const Duration(milliseconds: 320);
  return PageRouteBuilder<T>(
    fullscreenDialog: rise,
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (_, animation, _, child) => gwTransition(animation, child, rise: rise),
  );
}

/// 테마의 기본 화면 이동도 gwRoute와 같게 둔다. 아래에 깔린 화면은 움직이지 않는다.
class GwPageTransitions extends PageTransitionsBuilder {
  const GwPageTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => gwTransition(animation, child, rise: route.fullscreenDialog);
}

/// 화면 위 막대. 스크롤하기 전에는 비어 있고, 내용이 막대 밑으로 들어가면 card 바탕과 구분선이 생기며
/// title이 한 줄로 나타난다. onClose가 있으면 오른쪽에 닫기(✕), 없으면 왼쪽에 뒤로(←).
class GwTopBar extends StatefulWidget implements PreferredSizeWidget {
  const GwTopBar({super.key, this.title, this.onClose, this.closeLabel = '닫기', this.actions = const []});

  final String? title;
  final VoidCallback? onClose;
  final String closeLabel;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  State<GwTopBar> createState() => _GwTopBarState();
}

class _GwTopBarState extends State<GwTopBar> {
  ScrollNotificationObserverState? _observer;
  bool _under = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observer?.removeListener(_onScroll);
    _observer = ScrollNotificationObserver.maybeOf(context)?..addListener(_onScroll);
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll(ScrollNotification n) {
    if (n is! ScrollUpdateNotification || n.depth != 0 || n.metrics.axis != Axis.vertical) return;
    final under = n.metrics.extentBefore > 0;
    if (under != _under) setState(() => _under = under);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final change = MediaQuery.maybeDisableAnimationsOf(context) == true
        ? Duration.zero
        : const Duration(milliseconds: 320);
    final iconColor = c.ink;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: statusBarStyle(Theme.of(context).brightness),
      child: AnimatedContainer(
        duration: change,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: c.card.withValues(alpha: _under ? 1 : 0),
          border: Border(
            bottom: BorderSide(color: c.line.withValues(alpha: _under ? 1 : 0)),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                if (widget.onClose == null && (ModalRoute.of(context)?.canPop ?? false))
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: IconButton(
                      tooltip: '뒤로',
                      icon: Icon(Icons.arrow_back_rounded, color: iconColor),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  )
                else
                  const SizedBox(width: 20),
                Expanded(
                  child: AnimatedOpacity(
                    opacity: _under && widget.title != null ? 1 : 0,
                    duration: change,
                    curve: Curves.easeOutCubic,
                    child: Text(
                      widget.title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                  ),
                ),
                ...widget.actions,
                if (widget.onClose case final close?)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: IconButton(
                      tooltip: widget.closeLabel,
                      icon: Icon(Icons.close_rounded, color: iconColor),
                      onPressed: close,
                    ),
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 진행 단계: 저장 → 준비 중 → 신청함
const caseSteps = [CaseState.saved, CaseState.preparing, CaseState.applied];

/// 지원 건 카드 움직임 값(now-card-motion-1205-spec). 단계 막대·버튼·지금 할 일 카드가 함께 쓴다.
abstract final class CaseMotion {
  /// 단계 막대가 참
  static const fill = Duration(milliseconds: 400);

  /// 두 단계를 한 번에 건너뛸 때 다음 막대가 시작하는 간격
  static const stagger = Duration(milliseconds: 200);

  /// 단계가 내려감(되돌리기)·지금 단계 이름 색
  static const drain = Duration(milliseconds: 220);

  /// 버튼 줄이 바뀜(나뉨·서로 흐려짐)
  static const buttons = Duration(milliseconds: 260);

  /// 지금 할 일 카드 등장
  static const enter = Duration(milliseconds: 320);

  /// 카드 안 내용 바뀜
  static const swap = Duration(milliseconds: 220);

  /// 신청 완료 뒤 그 공고를 더 보여 주는 시간
  static const hold = Duration(milliseconds: 700);

  /// 카드 등장 뒤 첫 막대가 차기 시작하는 지연
  static const fillDelay = Duration(milliseconds: 200);
}

/// 지금 단계까지 막대를 채우고 지금 단계 이름만 진하게. 이름은 모든 화면의 상태 이름과 같다.
/// 리포트 '내 지원' 카드와 홈 '지금 할 일' 카드가 함께 쓴다 (home-v2-spec §5.2).
///
/// 이 위젯이 떠 있는 동안 [current]가 바뀌면 막대가 움직인다(now-card-motion-1205-spec §2.1):
/// 올라가면 새 막대가 왼쪽부터 400ms에 차고(건너뛰면 200ms 간격), 내려가면 220ms에 비워진다.
/// 처음 그릴 때는 움직이지 않는다. [fillOnStart]면 200ms 뒤 빈 막대에서 지금 단계까지 찬다.
class CaseSteps extends StatefulWidget {
  const CaseSteps({super.key, required this.current, this.fillOnStart = false});

  final int current;

  /// 처음 그릴 때 빈 막대에서 시작해 지금 단계까지 채울지(지금 할 일 카드가 나타날 때)
  final bool fillOnStart;

  /// 단계마다 다른 색 (11/30 팀장: 한 색이면 단계가 구분되지 않음). 저장 남색, 준비 중 주황(확인 필요와 같은 값),
  /// 신청함 초록(장학 분류색 값을 빌려 씀). 지나온 단계도 제 색을 유지해 어디까지 왔는지 보인다.
  static Color colorOf(GwColors c, int step) => switch (step) {
    0 => c.point,
    1 => c.check,
    _ => c.category('scholarship'),
  };

  @override
  State<CaseSteps> createState() => _CaseStepsState();
}

class _CaseStepsState extends State<CaseSteps> with SingleTickerProviderStateMixin {
  late final AnimationController _ctl = AnimationController(vsync: this);

  /// 막대마다 움직임 시작 값·끝 값·구간(컨트롤러 0~1 중 어디서 움직이는지)
  late List<double> _from = _filled(widget.current);
  late List<double> _to = _from;
  List<Curve> _curves = List.filled(caseSteps.length, Curves.linear);

  static List<double> _filled(int current) => [for (var i = 0; i < caseSteps.length; i++) i <= current ? 1.0 : 0.0];

  double _value(int i) {
    final t = _curves[i].transform(_ctl.value);
    return _from[i] + (_to[i] - _from[i]) * t;
  }

  /// 기기 '애니메이션 줄이기'(build에서 읽어 둠)
  bool _still = false;

  @override
  void initState() {
    super.initState();
    _ctl.value = 1;
    if (widget.fillOnStart) {
      _from = _to = List.filled(caseSteps.length, 0.0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start(_to, _filled(widget.current), delay: CaseMotion.fillDelay);
      });
    }
  }

  @override
  void didUpdateWidget(CaseSteps old) {
    super.didUpdateWidget(old);
    if (old.current != widget.current) {
      _start([for (var i = 0; i < caseSteps.length; i++) _value(i)], _filled(widget.current));
    }
  }

  /// [from] → [to]로 움직임을 시작한다. 차는 막대는 왼쪽부터 차례로, 비는 막대는 한꺼번에.
  void _start(List<double> from, List<double> to, {Duration delay = Duration.zero}) {
    final rising = [for (var i = 0; i < to.length; i++) if (to[i] > from[i]) i];
    final ms = rising.isEmpty
        ? CaseMotion.drain.inMilliseconds
        : delay.inMilliseconds + CaseMotion.stagger.inMilliseconds * (rising.length - 1) + CaseMotion.fill.inMilliseconds;
    final total = ms.toDouble();
    final curves = List<Curve>.filled(to.length, Curves.linear);
    for (var i = 0; i < to.length; i++) {
      final k = rising.indexOf(i);
      if (k >= 0) {
        final begin = delay.inMilliseconds + CaseMotion.stagger.inMilliseconds * k;
        curves[i] = Interval(begin / total, (begin + CaseMotion.fill.inMilliseconds) / total, curve: Curves.easeOutCubic);
      } else if (to[i] < from[i]) {
        curves[i] = Interval(0, CaseMotion.drain.inMilliseconds / total, curve: Curves.easeOutCubic);
      }
    }
    // 컨트롤러가 0부터 다시 움직이며 다시 그린다(setState 없이)
    _from = from;
    _to = to;
    _curves = curves;
    _ctl
      ..duration = _still ? Duration.zero : Duration(milliseconds: ms)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final current = widget.current;
    final still = _still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    return Semantics(
      label: '진행 ${current + 1}/${caseSteps.length}단계, ${stateLabels[caseSteps[current]]}',
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _ctl,
        builder: (context, _) => Row(
          children: [
            for (final (i, s) in caseSteps.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [_bar(c, i), const SizedBox(height: 6), _name(c, i, s, still)],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 빈 막대(chip) 위에 단계색 막대가 왼쪽부터 찬다. 꽉 차면 막대 자체를 단계색으로 칠한다.
  Widget _bar(GwColors c, int i) {
    final v = _value(i).clamp(0.0, 1.0);
    final full = v >= 1;
    return Container(
      height: 4,
      decoration: BoxDecoration(color: full ? CaseSteps.colorOf(c, i) : c.chip, borderRadius: BorderRadius.circular(2)),
      child: full || v <= 0
          ? null
          : Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                key: ValueKey('case-step-fill-$i'),
                widthFactor: v,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: CaseSteps.colorOf(c, i), borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ),
    );
  }

  /// 지금 단계 이름: 색은 220ms에 바뀌고 굵기는 바로 바뀐다(중간 굵기 글꼴이 없음)
  Widget _name(GwColors c, int i, CaseState s, bool still) {
    final now = i == widget.current;
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: now ? CaseSteps.colorOf(c, i) : c.muted),
      duration: still ? Duration.zero : CaseMotion.drain,
      curve: Curves.easeOutCubic,
      builder: (_, color, _) => Text(
        stateLabels[s]!,
        style: TextStyle(fontSize: 13, fontWeight: now ? FontWeight.w700 : FontWeight.w500, color: color),
      ),
    );
  }
}
