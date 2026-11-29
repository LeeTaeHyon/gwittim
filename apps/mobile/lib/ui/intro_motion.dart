import 'package:flutter/material.dart';

import 'theme.dart';

// 로그인 소개 장면(lib/auth/sign_in_demo.dart)과 상세 분석 카드·달력 말풍선이 함께 쓰는 등장 문법.
// 로그인 화면의 동작은 그대로이고, 같은 함수를 여기서 가져다 쓴다.

/// 살짝 넘쳤다 돌아오는 등장 곡선 (시작 인트로의 말풍선과 같은 느낌)
const gwPop = Cubic(0.34, 1.4, 0.64, 1);

/// start부터 length 동안 0→1
double gwSpan(double ms, double start, double length) => ((ms - start) / length).clamp(0.0, 1.0);

/// 말풍선 모서리 (왼쪽 아래만 작게: 꼬리 자리)
const gwBubbleRadius = BorderRadius.only(
  topLeft: Radius.circular(20),
  topRight: Radius.circular(20),
  bottomRight: Radius.circular(20),
  bottomLeft: Radius.circular(6),
);

/// 말풍선이 꼬리 쪽에서 톡 튀어나온다. [alignment]는 커지는 기준(기본 왼쪽 아래 꼬리).
Widget gwPopIn(double p, Widget child, {Alignment alignment = Alignment.bottomLeft}) => Opacity(
  opacity: Curves.easeOut.transform((p * 2).clamp(0.0, 1.0)),
  alwaysIncludeSemantics: true,
  child: Transform.scale(scale: 0.6 + 0.4 * gwPop.transform(p), alignment: alignment, child: child),
);

/// 카드가 아래에서 올라오며 나타난다.
Widget gwRiseIn(double p, Widget child) => Opacity(
  opacity: Curves.easeOut.transform(p),
  alwaysIncludeSemantics: true,
  child: Transform.translate(offset: Offset(0, 24 * (1 - Curves.easeOutCubic.transform(p))), child: child),
);

/// 말풍선이 오기 전의 '…' 입력 중 표시. 점 세 개가 차례로 밝아진다. [t]는 표시가 시작된 뒤 지난 ms.
/// [color]를 주지 않으면 로그인 소개 장면의 카드 바탕(loginCard)이다.
class GwTypingBubble extends StatelessWidget {
  const GwTypingBubble({super.key, required this.t, this.color});

  final double t;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return ExcludeSemantics(
      child: Container(
        key: const ValueKey('typing'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: color ?? c.loginCard, borderRadius: gwBubbleRadius),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.muted.withValues(
                    alpha: 0.35 + 0.65 * (1 - (((t / 400 - i * 0.2) % 1) - 0.3).abs() / 0.7).clamp(0.0, 1.0),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// '…' 입력 중 표시의 보임 정도: 600ms 동안 150ms에 걸쳐 나타났다 사라진다. [t]는 시작 뒤 지난 ms.
double gwTypingOpacity(double t) =>
    t < 0 || t >= 600 ? 0.0 : (t / 150).clamp(0.0, 1.0) * ((600 - t) / 150).clamp(0.0, 1.0);
