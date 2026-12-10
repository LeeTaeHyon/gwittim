import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'components.dart' show GuideText;
import 'theme.dart';

/// 기능 첫 1회 말풍선 (D-085).
///
/// 기능이 처음 보일 때 그 자리 바로 옆에 짧은 안내를 한 번 띄운다. 누르면 닫히고 다시 뜨지 않는다(기기에만 저장).
/// 따로 넘겨 보는 온보딩 화면은 두지 않는다(D-029). 화면 흐름을 막지 않도록 덮개 없이 화면 안에 끼워 넣는다.
/// [FirstTipScope]가 없으면(샘플·시험) 말풍선은 뜨지 않는다.
abstract final class FirstTipId {
  /// 홈 머리줄 '카톡 공고 넘기기' 아이콘. 홈의 처음 안내 카드를 닫은 뒤에 뜬다
  static const homeShare = 'home_share';

  /// 홈 '지금 할 일' 카드(저장한 공고가 처음 생겼을 때)
  static const homeNow = 'home_now';

  /// 공고 상세 결론 카드(조건 충족·확인 필요·조건 미충족)
  static const reportVerdict = 'report_verdict';

  /// 공고 상세 'AI 상세 분석' 카드. 결론 카드 말풍선을 닫은 뒤에 뜬다
  static const reportAnalysis = 'report_analysis';

  /// 저장함 '카톡에서 넘긴 공고' 묶음
  static const savedShared = 'saved_shared';

  /// 첫 실행 시작 장면(intro-scene-1205-spec). 말풍선이 아니라 본 기록만 같이 쓴다
  static const introScene = 'intro_scene';
}

/// 말풍선 문구(명사형·합쇼체, D-020). 앱에 실제로 있는 동작만 쓴다. 문장 나누기·줄 고르기는 [GuideText]가 한다
const firstTipTexts = {
  FirstTipId.homeShare: '카톡에서 받은 공고를 여기로 넘기면 조건과 마감을 한눈에 볼 수 있습니다.',
  FirstTipId.homeNow: '저장한 공고는 신청할 때까지 여기에 남습니다. 준비 시작이나 신청 완료 표시를 누르면 단계가 바뀝니다.',
  FirstTipId.reportVerdict: '내 정보와 지원 조건을 비교한 결과입니다. 확인 필요는 자동으로 판단하지 못한 조건이라 원문 확인이 필요합니다.',
  FirstTipId.reportAnalysis: 'AI가 내 정보 기준으로 원문을 다시 읽어 할 일까지 정리합니다. 분석에 성공했을 때만 1크레딧이 차감됩니다.',
  FirstTipId.savedShared: '카톡에서 넘긴 공고가 여기 모입니다. 본인만 볼 수 있습니다.',
};

/// 본 말풍선을 기록하는 곳(기기 저장)
abstract class FirstTipStore {
  Future<Set<String>> load();
  Future<void> save(Set<String> seen);
}

class PrefsFirstTipStore implements FirstTipStore {
  static const key = 'first_tips_seen';

  @override
  Future<Set<String>> load() async => {...?(await SharedPreferences.getInstance()).getStringList(key)};

  @override
  Future<void> save(Set<String> seen) async =>
      (await SharedPreferences.getInstance()).setStringList(key, seen.toList()..sort());
}

class MemoryFirstTipStore implements FirstTipStore {
  MemoryFirstTipStore([Set<String>? seen]) : seenNow = {...?seen};

  Set<String> seenNow;

  @override
  Future<Set<String>> load() async => {...seenNow};

  @override
  Future<void> save(Set<String> seen) async => seenNow = {...seen};
}

/// 본 말풍선 목록. 앱을 시작할 때 한 번 읽어 두고([load]) 화면은 동기로 묻는다.
class FirstTips extends ChangeNotifier {
  FirstTips({this.store, Set<String> seen = const {}}) : _seen = {...seen};

  /// 기기 기록. 없으면 이번 실행에만 기억한다
  final FirstTipStore? store;
  final Set<String> _seen;

  /// 기기 기록을 읽는다. 못 읽으면 아무것도 보지 않은 것으로 시작한다
  static Future<FirstTips> load(FirstTipStore store) async {
    try {
      return FirstTips(store: store, seen: await store.load());
    } catch (_) {
      return FirstTips(store: store);
    }
  }

  bool seen(String id) => _seen.contains(id);

  /// 아직 보지 않았고 [after]를 모두 봤으면 띄운다(한 화면에 하나씩)
  bool shows(String id, {Iterable<String> after = const []}) => !seen(id) && after.every(seen);

  /// 닫음. 그 기능을 직접 써도 부른다(예: 넘기기 아이콘을 누름)
  Future<void> markSeen(String id) async {
    if (!_seen.add(id)) return;
    notifyListeners();
    try {
      await store?.save(_seen);
    } catch (_) {
      // 기기 저장을 못 써도 이번 실행에는 다시 띄우지 않는다
    }
  }

  /// 본 기록을 모두 지운다(시연 초기화, booth-kiosk-build-1218-spec §5)
  Future<void> resetAll() async {
    if (_seen.isEmpty) return;
    _seen.clear();
    notifyListeners();
    try {
      await store?.save(_seen);
    } catch (_) {}
  }
}

class FirstTipScope extends InheritedNotifier<FirstTips> {
  const FirstTipScope({super.key, required FirstTips super.notifier, required super.child});

  static FirstTips? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FirstTipScope>()?.notifier;

  static FirstTips? read(BuildContext context) => context.getInheritedWidgetOfExactType<FirstTipScope>()?.notifier;
}

/// 기능 옆에 끼워 넣는 첫 1회 말풍선. 안 띄울 때는 높이 0이라 자리를 차지하지 않는다.
///
/// [pointsUp]이면 말풍선이 기능 아래에 있고 꼬리가 위(기능)를 가리킨다. 아니면 기능 위에서 아래를 가리킨다.
/// 꼬리 가운데는 [arrowStart](시작 쪽에서) 또는 [arrowEnd](끝 쪽에서) 떨어진 자리. [padding]은 띄울 때만 둔다.
class FirstTip extends StatelessWidget {
  const FirstTip({
    super.key,
    required this.id,
    this.after = const [],
    this.enabled = true,
    this.pointsUp = true,
    this.arrowStart = 32,
    this.arrowEnd,
    this.padding = EdgeInsets.zero,
  });

  final String id;
  final Iterable<String> after;

  /// 지금 그 기능이 보이는가(false면 띄우지 않음)
  final bool enabled;
  final bool pointsUp;
  final double arrowStart;
  final double? arrowEnd;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tips = FirstTipScope.maybeOf(context);
    final show = enabled && tips != null && tips.shows(id, after: after);
    final text = firstTipTexts[id];
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedSize(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: show && text != null
          ? Padding(
              padding: padding,
              child: _Bubble(
                text: text,
                pointsUp: pointsUp,
                arrowStart: arrowStart,
                arrowEnd: arrowEnd,
                onClose: () => tips.markSeen(id),
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.text,
    required this.pointsUp,
    required this.arrowStart,
    required this.arrowEnd,
    required this.onClose,
  });

  final String text;
  final bool pointsUp;
  final double arrowStart;
  final double? arrowEnd;
  final VoidCallback onClose;

  static const _arrowWidth = 16.0;
  static const _arrowHeight = 8.0;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final arrow = Padding(
      padding: arrowEnd == null
          ? EdgeInsetsDirectional.only(start: arrowStart - _arrowWidth / 2)
          : EdgeInsetsDirectional.only(end: arrowEnd! - _arrowWidth / 2),
      child: Align(
        alignment: arrowEnd == null ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
        child: CustomPaint(
          size: const Size(_arrowWidth, _arrowHeight),
          painter: _ArrowPainter(color: c.cta, up: pointsUp),
        ),
      ),
    );
    final body = Material(
      color: c.cta,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onClose,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 10, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: GuideText(
                    text,
                    style: TextStyle(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: c.onCta),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.close_rounded, size: 18, color: c.onCta.withValues(alpha: 0.8)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Semantics(
      key: const ValueKey('first-tip'),
      container: true,
      button: true,
      label: text,
      hint: '눌러서 닫기',
      onTap: onClose,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: pointsUp ? [arrow, body] : [body, arrow],
      ),
    );
  }
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter({required this.color, required this.up});

  final Color color;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final path = up
        ? (Path()
            ..moveTo(0, size.height)
            ..lineTo(size.width / 2, 0)
            ..lineTo(size.width, size.height))
        : (Path()
            ..moveTo(0, 0)
            ..lineTo(size.width / 2, size.height)
            ..lineTo(size.width, 0));
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.color != color || old.up != up;
}
