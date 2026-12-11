import 'dart:async';

import 'package:flutter/material.dart';

import 'components.dart';
import 'logo.dart';
import 'theme.dart';

// 기다리는 화면의 공용 조각: 머리 말풍선·진행 띠·단계 줄·단계가 읽는 것 칩.
// AI 상세 분석(agent_flow, motion-polish-spec §3)과 학교 밖 기회 찾기(D-094)가 같은 모양을 쓴다.

bool _still(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) == true;

/// 점 세 개가 깜빡이는 말풍선 + 지금 단계 글자. 단계가 바뀌면 새 글자는 아래에서 올라오고 앞 글자는 위로 사라진다(320ms).
/// 화면 읽기는 단계 줄이 읽으므로 여기서는 뺀다. [complete]일 때만 글자를 한 번 읽는다.
class WaitHead extends StatelessWidget {
  const WaitHead({super.key, required this.text, required this.complete, this.dots});

  final String text;
  final bool complete;

  /// 말풍선 점의 반복 진행도. 없으면 점이 멈춘다.
  final Animation<double>? dots;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final still = _still(context);
    final style = TextStyle(fontSize: 21, height: 1.4, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: c.ink);
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
      child: Row(
        children: [
          GwBubbleMark(height: 34, color: c.lime, dotColor: c.limeInk, dots: dots),
          const SizedBox(width: 14),
          Expanded(
            child: AnimatedSwitcher(
              duration: still ? Duration.zero : const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeOutCubic,
              layoutBuilder: (current, previous) =>
                  Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
              transitionBuilder: (child, animation) {
                final incoming = child.key == ValueKey(text);
                return AnimatedBuilder(
                  animation: animation,
                  builder: (_, child) => Opacity(
                    opacity: animation.value,
                    // 새 글자는 아래에서 올라오고, 앞 글자는 위로 올라가며 사라진다
                    child: Transform.translate(
                      offset: Offset(0, (incoming ? 8 : -8) * (1 - animation.value)),
                      child: child,
                    ),
                  ),
                  child: child,
                );
              },
              child: Text(text, key: ValueKey(text), style: style),
            ),
          ),
        ],
      ),
    );
    // 단계 줄과 같은 말을 두 번 읽지 않는다. 완료 때만 한 번 읽는다.
    return complete
        ? Semantics(liveRegion: true, container: true, label: text, excludeSemantics: true, child: head)
        : ExcludeSemantics(child: head);
  }
}

/// 4 높이 진행 띠. [progress]는 [animation]이 움직일 때마다 다시 읽는다(0~1).
class WaitBar extends StatelessWidget {
  const WaitBar({super.key, required this.animation, required this.progress});

  final Listenable animation;
  final double Function() progress;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Container(
          height: 4,
          color: c.neutral,
          alignment: Alignment.centerLeft,
          child: AnimatedBuilder(
            animation: animation,
            // heightFactor 1: 자식 없는 ColoredBox는 가장 작은 크기(높이 0)를 골라 띠가 안 보였다
            builder: (_, _) => FractionallySizedBox(
              widthFactor: progress().clamp(0.0, 1.0),
              heightFactor: 1,
              child: ColoredBox(color: c.cta),
            ),
          ),
        ),
      ),
    );
  }
}

class WaitStepLine extends StatelessWidget {
  const WaitStepLine({super.key, required this.index, required this.label, required this.step, required this.last, this.chips});

  final int index;
  final String label;
  final int step;
  final bool last;

  /// 이 단계에서 읽는 것(꾸밈). 줄 아래에 붙고, 줄 높이가 늘면 부드럽게 밀린다.
  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final done = index < step;
    final now = index == step;
    final still = _still(context);
    final change = still ? Duration.zero : const Duration(milliseconds: 320);
    return Container(
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.line)),
      ),
      child: AnimatedSize(
        duration: still ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: change,
                    curve: Curves.easeOutCubic,
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: now ? c.cta : (done ? c.chip : c.neutral)),
                    child: done
                        ? Icon(Icons.check_rounded, size: 17, color: c.onChip)
                        : Text(
                            '${index + 1}',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: now ? c.onCta : c.muted),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: now ? FontWeight.w700 : FontWeight.w400,
                        color: now ? c.ink : (done ? c.sub : c.muted),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (chips != null) Padding(padding: const EdgeInsets.only(left: 38, bottom: 12), child: chips),
          ],
        ),
      ),
    );
  }
}

/// 단계가 읽는 것을 칩으로 하나씩 보인다. 이 위젯이 만들어질 때(단계에 들어갈 때)부터 [interval] 간격으로 나타나고,
/// 지난 단계의 칩은 흐리게 남는다. 글자는 공고·사용자 자료에서 온 말이라 그대로 보이고, 화면 읽기에서는 뺀다(꾸밈).
class WaitStepChips extends StatefulWidget {
  const WaitStepChips({super.key, required this.labels, required this.interval, required this.marked, required this.passed});

  final List<String> labels;
  final Duration interval;

  /// 칩마다 형광펜이 그어지는지(공고 조건 이름)
  final bool marked;
  final bool passed;

  @override
  State<WaitStepChips> createState() => _WaitStepChipsState();
}

class _WaitStepChipsState extends State<WaitStepChips> {
  int _shown = 1;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (t) {
      if (!mounted) return;
      if (_shown >= widget.labels.length) {
        t.cancel();
        return;
      }
      setState(() => _shown++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final style = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: widget.passed ? c.muted : c.sub);
    return ExcludeSemantics(
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final label in widget.labels.take(_shown))
            TweenAnimationBuilder<double>(
              key: ValueKey(label),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              builder: (_, t, child) => Opacity(opacity: t, child: child),
              // 글자 폭만큼의 칩. Container에 alignment를 주면 줄 폭 전체로 늘어나 Center(widthFactor: 1)로 세로만 가운데
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: c.neutral, borderRadius: BorderRadius.circular(14)),
                child: Center(
                  widthFactor: 1,
                  child: widget.marked ? Marker(label, style: style, animate: !widget.passed) : Text(label, style: style),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
