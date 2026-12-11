import 'package:flutter/material.dart';

import '../data/application_case.dart';
import '../data/models.dart';
import 'briefing_data.dart';
import 'case_view.dart';
import 'briefing_stats.dart';
import 'components.dart';
import 'format.dart';
import 'home_sections.dart';
import 'icons.dart';
import 'theme.dart';

typedef OpenNotice = Future<void> Function(NoticeSummary notice, Recommendation? recommendation);

/// 학과 통계 추천에 답한다. 학과 통계 추천을 그만 보이게 됐으면 true (D-021).
typedef AnswerMajorPick = Future<bool> Function(RecommendationEntry entry, bool interested);

/// 귀띔 브리핑 (D-009, D-018). 하루 첫 실행 때 전체 화면으로 보이고, 홈의 '오늘의 귀띔'에서 다시 연다.
/// 조건에 맞는 공고가 있는 소식만 보인다. 문장은 템플릿이다 (사용자별 LLM 생성 아님).
/// 머리는 브랜드 면(네이비 + 라임), 소식 카드는 흰 바탕.
///
/// [arrival]이면(하루 첫 접속 때 자동으로 열린 경우만) 화면 위를 덮는 '귀띔 도착' 장면이 먼저 보이고,
/// 장면이 사라진 뒤에 항목이 떠오른다. 애니메이션 줄이기 설정이면 장면 없이 바로 브리핑.
class BriefingScreen extends StatefulWidget {
  const BriefingScreen({
    super.key,
    required this.briefing,
    required this.today,
    required this.onOpenNotice,
    this.onAnswerMajorPick,
    this.arrival = false,
  });

  final Briefing briefing;
  final DateTime today;
  final OpenNotice onOpenNotice;
  final AnswerMajorPick? onAnswerMajorPick;
  final bool arrival;

  @override
  State<BriefingScreen> createState() => _BriefingScreenState();
}

class _BriefingScreenState extends State<BriefingScreen> {
  /// 도착 장면이 떠 있는지. 처음 그릴 때 정한다(애니메이션 줄이기면 장면 없음).
  bool? _scene;

  Briefing get briefing => widget.briefing;
  DateTime get today => widget.today;
  OpenNotice get onOpenNotice => widget.onOpenNotice;
  AnswerMajorPick? get onAnswerMajorPick => widget.onAnswerMajorPick;

  void _endScene() {
    if (_scene == true) setState(() => _scene = false);
  }

  @override
  Widget build(BuildContext context) {
    _scene ??= widget.arrival && MediaQuery.maybeDisableAnimationsOf(context) != true;
    final scene = _scene!;
    final page = _page(context, started: !scene);
    if (!scene) return page;
    return Stack(
      fit: StackFit.expand,
      children: [
        page,
        _ArrivalScene(day: today, count: distinctNoticeCount(briefing), onDone: _endScene),
      ],
    );
  }

  Widget _page(BuildContext context, {required bool started}) {
    final c = context.gw;
    // 소식 순서 (D-051, ux-feedback-1201-spec §C.3): 오늘 마감 → 신청 시작 → 마감 변경 → 새 공고 → 졸업생 진로 추천
    final sections = <Widget>[
      if (briefing.dueToday.isNotEmpty)
        _DueTodayBubble(rows: briefing.dueToday, onOpen: (r) => _open(context, r.notice, r.recommendation)),
      if (briefing.startToday.isNotEmpty)
        _StartBubble(
          entries: briefing.startToday,
          today: today,
          onOpen: () => _open(context, briefing.startToday.first.notice, null),
        ),
      if (briefing.changed.isNotEmpty) _ChangedBubble(entry: briefing.changed.first, more: briefing.changed.length - 1),
      if (briefing.fresh.isNotEmpty)
        _ListBubble(
          kicker: '새 공고',
          title: '최근 3일 안에 올라온\n맞춤 공고 ',
          entries: briefing.fresh,
          today: today,
          onOpen: (e) => _open(context, e.notice, e.recommendation),
        ),
      if (briefing.majorPick case final m?)
        _MajorPickBubble(
          entry: m,
          today: today,
          onOpen: () => _open(context, m.notice, m.recommendation),
          onAnswer: onAnswerMajorPick,
        ),
    ];
    // 아래 버튼 뒤로 목록이 이어지고, 버튼 위 24는 바탕색으로 흐려진다. 마지막 항목 아래에는 버튼 높이만큼 비운다.
    return Scaffold(
      extendBody: true,
      appBar: GwTopBar(onClose: () => Navigator.of(context).pop(), closeLabel: '브리핑 닫기'),
      // 여백은 Scaffold가 아래 버튼 높이를 더한 MediaQuery에서 읽는다.
      body: Builder(
        builder: (context) => ListView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.paddingOf(context).bottom + 8),
          children: [
            GwRise(
              delay: 0,
              started: started,
              child: _Hero(briefing: briefing, today: today, sweep: widget.arrival, sweepStarted: started),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < sections.length; i++) ...[
              GwRise(delay: 300 + i * 250, started: started, child: sections[i]),
              const SizedBox(height: 14),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: GuideText(
                '추천 순서는 관심사·희망 직무·전공·졸업생 진로·마감 시기 기준입니다. 합격 가능성과는 관계없습니다.',
                style: TextStyle(fontSize: 13, height: 1.6, color: c.muted),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IgnorePointer(
            child: Container(
              height: 24,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [c.bg.withValues(alpha: 0), c.bg],
                ),
              ),
            ),
          ),
          ColoredBox(
            color: c.bg,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('확인')),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, NoticeSummary notice, Recommendation? r) async {
    Navigator.of(context).pop();
    await onOpenNotice(notice, r);
  }
}

TextStyle _kicker(GwColors c) => TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.accent);
TextStyle _title(GwColors c) => TextStyle(fontSize: 21, height: 1.45, fontWeight: FontWeight.w700, color: c.ink);

/// 학과 통계로만 고른 공고를 고른 분야와 구분해 보이는 표시 (D-021)
class MajorPickLabel extends StatelessWidget {
  const MajorPickLabel({super.key});

  @override
  Widget build(BuildContext context) => const Pill('졸업생 진로 추천', tone: PillTone.neutral);
}

/// 학과 통계 추천 (D-021). 학생이 고르지 않은 분야를 앱이 먼저 권하는 것이라, 표시를 붙이고 원하는지 묻는다.
class _MajorPickBubble extends StatefulWidget {
  const _MajorPickBubble({required this.entry, required this.today, required this.onOpen, this.onAnswer});

  final RecommendationEntry entry;
  final DateTime today;
  final VoidCallback onOpen;
  final AnswerMajorPick? onAnswer;

  @override
  State<_MajorPickBubble> createState() => _MajorPickBubbleState();
}

class _MajorPickBubbleState extends State<_MajorPickBubble> {
  /// 답한 뒤 보일 문장
  String? _answered;

  Future<void> _answer(bool interested) async {
    final stopped = await widget.onAnswer!(widget.entry, interested);
    if (!mounted) return;
    setState(
      () => _answered = interested
          ? '답변 감사합니다. 졸업생 진로 추천을 계속 표시합니다.'
          : stopped
          ? "'관심 없음'이 이어져 졸업생 진로 추천은 $majorPickPauseDays일 동안 나오지 않습니다."
          : '이 공고는 다시 추천하지 않습니다.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final n = widget.entry.notice;
    final left = daysLeft(n, widget.today)!;
    final due = n.applicationDeadline!.day;
    return GwCard(
      bubble: true,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MajorPickLabel(),
          const SizedBox(height: 10),
          Text(keepTitle(n.title), style: _title(c), maxLines: 3, overflow: TextOverflow.ellipsis),
          Text(
            '${due.month}월 ${due.day}일 마감 · ${left == 0 ? '오늘' : 'D-$left'}',
            style: _title(c).copyWith(color: c.urgent),
          ),
          const SizedBox(height: 6),
          GuideText(
            '직접 고른 분야는 아니지만, 같은 학과 졸업생이 많이 가는 분야의 공고입니다.',
            style: TextStyle(fontSize: 14, height: 1.5, color: c.sub),
          ),
          const SizedBox(height: 4),
          Text('커리어넷 학과정보 통계(2020 조사) 기준', style: captionStyle(context)),
          const SizedBox(height: 16),
          SoftButton(label: '공고 보기', onPressed: widget.onOpen),
          if (widget.onAnswer != null) ...[
            const SizedBox(height: 16),
            Divider(height: 1, thickness: 1, color: c.line),
            const SizedBox(height: 14),
            // 답하면 질문·버튼이 답 한 줄로 서로 흐려지며 바뀌고 카드 높이가 따라 줄어든다
            GwSwap(
              id: _answered,
              child: switch (_answered) {
                final text? => Text(keepAll(text), style: TextStyle(fontSize: 14, height: 1.5, color: c.sub)),
                null => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '이런 추천을 계속 받으시겠습니까?',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.body),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SoftButton(label: '관심 있음', icon: null, onPressed: () => _answer(true)),
                        SoftButton(label: '관심 없음', icon: null, onPressed: () => _answer(false)),
                      ],
                    ),
                  ],
                ),
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// 브리핑 머리: 네이비 면 위에 귀띔 배지·날짜, 흰 제목('주요 소식'은 라임 면), 소식마다 반투명 배지.
class _Hero extends StatelessWidget {
  const _Hero({required this.briefing, required this.today, this.sweep = false, this.sweepStarted = true});

  final Briefing briefing;
  final DateTime today;

  /// '주요 소식' 라임 면을 왼쪽에서 오른쪽으로 칠한다 (도착 장면 뒤). [sweepStarted]가 true가 되면 시작.
  final bool sweep;
  final bool sweepStarted;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final headline = TextStyle(fontSize: 26, height: 1.4, fontWeight: FontWeight.w700, color: c.loginInk);
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      decoration: BoxDecoration(color: c.hero, borderRadius: Gw.bubble),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const GwBadge(),
              const SizedBox(width: 8),
              Text(
                briefingDay(today),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.loginSub),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // 소식 종류 수는 공고 수로 오해되기 쉬워 세지 않는다.
          Text.rich(
            TextSpan(
              style: headline,
              children: [
                const TextSpan(text: '오늘의 '),
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: LimeFace('주요 소식', style: headline, animate: sweep, started: sweepStarted),
                ),
              ],
            ),
          ),
          if (briefingStats(briefing).isNotEmpty) ...[const SizedBox(height: 14), BriefingStatRow(briefing: briefing)],
        ],
      ),
    );
  }
}

/// 하루 첫 접속 '귀띔 도착' 장면 (약 2.75초). hero 면이 브리핑 화면 전체를 덮는다.
/// 200ms 뒤 라임 말풍선이 꼬리 쪽에서 커지며 나타나고(아주 살짝 넘침), 안에서 '…' 점 셋이 깜빡인다 →
/// 1.1초 날짜 줄, 1.3초 '확인할 공고 N건'이 흐리게 나타남 → 2.3초부터 450ms 동안 장면이 흐려지며 사라진다.
/// 아무 곳이나 누르면 바로 넘어간다.
class _ArrivalScene extends StatefulWidget {
  const _ArrivalScene({required this.day, required this.count, required this.onDone});

  final DateTime day;
  final int count;
  final VoidCallback onDone;

  @override
  State<_ArrivalScene> createState() => _ArrivalSceneState();
}

class _ArrivalSceneState extends State<_ArrivalScene> with SingleTickerProviderStateMixin {
  static const _totalMs = 2750;
  late final AnimationController _c =
      AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: _totalMs),
        )
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) widget.onDone();
        })
        ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// 시작 [from]ms부터 [length]ms 동안 0→1 (곡선 적용)
  double _seg(double ms, double from, double length, Curve curve) =>
      curve.transform(((ms - from) / length).clamp(0.0, 1.0));

  /// 깜빡임: 1초 주기, 가운데에서 가장 옅음
  double _blink(double ms, double delay) {
    if (ms < delay) return 1;
    final p = ((ms - delay) / 1000) % 1;
    return p < 0.5 ? 1 - 0.75 * (p / 0.5) : 0.25 + 0.75 * ((p - 0.5) / 0.5);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Semantics(
      label: '오늘의 귀띔 도착, 확인할 공고 ${widget.count}건',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onDone,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final ms = _c.value * _totalMs;
            return Opacity(
              opacity: 1 - _seg(ms, 2300, 450, Curves.ease),
              child: Material(
                color: c.hero,
                child: SizedBox.expand(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // 꼬리(왼쪽 아래)를 기준으로 0→1배
                      Transform.scale(
                        scale: _seg(ms, 200, 450, const Cubic(0.34, 1.25, 0.64, 1)),
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
                          decoration: BoxDecoration(color: c.lime, borderRadius: Gw.bubble),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 0; i < 3; i++) ...[
                                if (i > 0) const SizedBox(width: 5),
                                Opacity(
                                  opacity: _blink(ms, 200 + i * 150.0),
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(color: c.limeInk, shape: BoxShape.circle),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Opacity(
                        opacity: _seg(ms, 1100, 400, Curves.ease),
                        child: Text(
                          '${briefingDay(widget.day)} · 오늘의 귀띔',
                          style: TextStyle(fontSize: 14, color: c.loginSub),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Opacity(
                        opacity: _seg(ms, 1300, 400, Curves.ease),
                        child: Text(
                          '확인할 공고 ${widget.count}건',
                          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: c.loginInk),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 신청 시작 카드 문구: '오늘 09:00 신청 시작'(시각이 없으면 '오늘 신청 시작', 시각을 추정하지 않음).
String _startTodayText(ApplicationCase? kase) {
  final start = kase?.applicationStart;
  return start != null && start.hasTime ? '오늘 ${start.time} 신청 시작' : '오늘 신청 시작';
}

/// 오늘 마감 소식 (D-051): 홈 한 줄의 '오늘 마감'과 같은 목록. 저장한 공고 먼저 → 추천 순서, 3건까지 줄로 보인다.
/// 칩은 마감 시각이 있으면 '17:00', 없으면 '오늘'(시각을 추정하지 않음). 저장한 공고는 제목 오른쪽에 책갈피.
class _DueTodayBubble extends StatelessWidget {
  const _DueTodayBubble({required this.rows, required this.onOpen});

  final List<HomeRow> rows;
  final void Function(HomeRow) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return GwCard(
      bubble: true,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('오늘 마감', style: _kicker(c).copyWith(color: c.urgent)),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              style: _title(c),
              children: [
                const TextSpan(text: '오늘 신청이 마감되는\n공고 '),
                markSpan('${rows.length}건', _title(c)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          for (final r in rows.take(briefingCardRows))
            InkWell(
              onTap: () => onOpen(r),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    _Chip(r.notice.applicationDeadline?.time ?? '오늘'),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        r.notice.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.body),
                      ),
                    ),
                    if (r.saved != null) ...[
                      const SizedBox(width: 6),
                      GwIcon(GwGlyph.saved, filled: true, size: 16, color: c.muted, semanticLabel: '저장한 공고'),
                    ],
                  ],
                ),
              ),
            ),
          if (rows.length > briefingCardRows)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '외 ${rows.length - briefingCardRows}건은 달력 탭에서 볼 수 있습니다',
                style: captionStyle(context),
              ),
            ),
        ],
      ),
    );
  }
}

/// 소식 카드 줄 앞의 칩 (오늘 마감·새 공고 공용)
class _Chip extends StatelessWidget {
  const _Chip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Container(
      constraints: const BoxConstraints(minWidth: 52),
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.chip, borderRadius: BorderRadius.circular(13)),
      child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.onChip)),
    );
  }
}

/// 신청 시작 소식 (D-052): 저장한 공고 중 오늘 신청이 시작되는 것.
class _StartBubble extends StatelessWidget {
  const _StartBubble({required this.entries, required this.today, required this.onOpen});

  final List<SavedEntry> entries;
  final DateTime today;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final n = entries.first.notice;
    final kase = ApplicationCaseScope.maybeOf(context)?[n.noticeId];
    final view = caseView(n, kase, now: today);
    return GwCard(
      bubble: true,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('신청 시작', style: _kicker(c)),
          const SizedBox(height: 6),
          Text(keepTitle(n.title), style: _title(c), maxLines: 3, overflow: TextOverflow.ellipsis),
          Text(_startTodayText(kase), style: _title(c).copyWith(color: c.accent)),
          const SizedBox(height: 6),
          Text(keepAll(view.remaining), style: TextStyle(fontSize: 14, color: c.sub)),
          if (entries.length > 1) ...[
            const SizedBox(height: 4),
            Text('저장한 공고 ${entries.length - 1}건도 오늘 신청 시작', style: captionStyle(context)),
          ],
          const SizedBox(height: 16),
          SoftButton(label: '공고 보기', onPressed: onOpen),
        ],
      ),
    );
  }
}

/// 공고 몇 건을 묶어 보이는 소식 (새 공고). [briefingCardRows]건까지 보이고 나머지는 개수만.
class _ListBubble extends StatelessWidget {
  const _ListBubble({
    required this.kicker,
    required this.title,
    required this.entries,
    required this.today,
    required this.onOpen,
  });

  final String kicker;

  /// 끝에 건수가 형광펜으로 붙는다.
  final String title;
  final List<RecommendationEntry> entries;
  final DateTime today;
  final void Function(RecommendationEntry) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return GwCard(
      bubble: true,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(kicker, style: _kicker(c)),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              style: _title(c),
              children: [
                TextSpan(text: title),
                markSpan('${entries.length}건', _title(c)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          for (final e in entries.take(briefingCardRows))
            InkWell(
              onTap: () => onOpen(e),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    _Chip(switch (daysLeft(e.notice, today)) {
                      null => e.notice.deadlineNote == null ? '마감일 없음' : '선착순',
                      0 => '오늘',
                      final d => 'D-$d',
                    }),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        e.notice.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.body),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (entries.length > briefingCardRows)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('외 ${entries.length - briefingCardRows}건은 공고 탭에서 볼 수 있습니다', style: captionStyle(context)),
            ),
        ],
      ),
    );
  }
}

class _ChangedBubble extends StatelessWidget {
  const _ChangedBubble({required this.entry, required this.more});

  final SavedEntry entry;
  final int more;

  @override
  Widget build(BuildContext context) {
    final before = entry.saved.savedDeadlineSnapshot;
    final now = entry.notice.applicationDeadline;
    final c = context.gw;
    return GwCard(
      bubble: true,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('저장한 공고', style: _kicker(c)),
          const SizedBox(height: 6),
          Text(keepTitle('${entry.notice.title}\n${deadlineChangeText(entry)}'), style: _title(c)),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (before != null)
                Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: c.neutral, borderRadius: BorderRadius.circular(16)),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      shortDate(before),
                      style: TextStyle(fontSize: 14, color: c.muted, decoration: TextDecoration.lineThrough),
                    ),
                  ),
                ),
              if (before != null && now != null) Icon(Icons.arrow_forward_rounded, size: 18, color: c.faint),
              if (now != null)
                Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: c.point, borderRadius: BorderRadius.circular(16)),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      shortDate(now),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.onPoint),
                    ),
                  ),
                ),
            ],
          ),
          if (more > 0) ...[
            const SizedBox(height: 10),
            Text('마감일이 바뀐 저장 공고 $more개 더', style: captionStyle(context)),
          ],
        ],
      ),
    );
  }
}
