import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/application_case.dart';
import 'briefing_data.dart';
import 'case_view.dart';
import 'components.dart';
import 'format.dart';
import 'home_idle_motion.dart' show homeBadgeBounce;
import 'home_sections.dart';
import 'icons.dart';
import 'notices_screen.dart' show categoryIcon;
import 'report_screen.dart' show sourceNames;
import 'theme.dart';
import '../data/models.dart';

// 홈 위젯 (D-067, home-v2-spec): 브리핑 한 줄 캡슐, 지금 할 일 카드, 커버 카드 가로 목록, 색 썸네일 줄.
// 색은 테마 토큰과 분류색만 쓴다. 계산은 home_sections.dart에 있다.

/// 알림톡 공고의 분류 이름
const kakaoCategoryName = '카카오톡 알림톡';

/// 7일 안이면 급한 마감
bool _soon(NoticeSummary n, DateTime today) {
  final left = daysLeft(n, today);
  return left != null && left <= urgentDays;
}

/// 공고를 낸 학교 (포스터가 없는 학교 공지의 커버 선택에 씀)
enum School {
  mjc('명지전문대학', 'assets/school/mjc_symbol_white.png'),
  sewu('숭의여대', 'assets/school/sewu_emblem_white.png');

  const School(this.name, this.symbol);

  /// 커버 왼쪽 아래 글에 붙는 학교 이름
  final String name;

  /// 흰 심볼 이미지
  final String symbol;

  Color get face => this == mjc ? GwColors.mjcFace : GwColors.sewuFace;
}

/// 학교를 공고 원문 주소로 가린다. 알림톡(원문 주소 없음, 명지 채널 D-019)과 주소가 mjc.ac.kr로 끝나면 명지,
/// sewu.ac.kr로 끝나면 숭의. 교외 공고와 학교를 모르는 공고는 null.
School? schoolOf(NoticeSummary n) {
  if (n.isKakao) return School.mjc;
  final host = Uri.tryParse(n.sourceUrl!)?.host.toLowerCase() ?? '';
  bool under(String d) => host == d || host.endsWith('.$d');
  if (under('mjc.ac.kr')) return School.mjc;
  if (under('sewu.ac.kr')) return School.sewu;
  return null;
}

/// 커버·썸네일 면. 학교 공지는 학교 대표색, 나머지는 분류색의 라이트 값(두 테마 모두).
Color coverFaceOf(GwColors c, NoticeSummary n) => schoolOf(n)?.face ?? GwColors.coverFace(n.category);

/// 커버·썸네일에 얹는 그림. 학교 공지는 학교 흰 심볼([schoolOpacity]만큼 투명), 나머지는 분류 아이콘.
Widget coverGlyph(NoticeSummary n, {required double size, required Color color, double schoolOpacity = 1, Color? tint}) {
  final school = schoolOf(n);
  if (school == null) return Icon(categoryIcon(n.category), size: size, color: color);
  return ExcludeSemantics(
    child: Image.asset(
      school.symbol,
      width: size,
      height: size,
      fit: BoxFit.contain,
      // 흰 심볼을 회색 자리 위에 쓸 때는 [tint] 색으로 칠한다
      color: tint,
      colorBlendMode: tint == null ? null : BlendMode.srcIn,
      opacity: AlwaysStoppedAnimation(schoolOpacity),
      errorBuilder: (context, error, stack) => const SizedBox.shrink(),
    ),
  );
}

/// 포스터 윗부분으로 채우는 층 (§6.1). 이미지가 오면 200ms 흐려지며 나타나고(애니메이션 줄이기면 바로),
/// 못 받으면 아무것도 그리지 않아 아래 색 면이 그대로 보인다. 화면 읽기에서는 뺀다.
class PosterFill extends StatelessWidget {
  const PosterFill({super.key, required this.url, required this.width, this.onError});

  final String url;

  /// 이미지를 못 받았을 때(다음 프레임에 한 번). 공고 탭은 썸네일 자리를 없앤다.
  final VoidCallback? onError;

  /// 보이는 폭(논리 픽셀). 기기 픽셀 비율을 곱해 디코드 크기를 줄인다(1~2MB 원본 PNG 대비).
  final double width;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context)).ceil();
    return ExcludeSemantics(
      child: Image.network(
        url,
        cacheWidth: cacheWidth,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        frameBuilder: (context, child, frame, sync) => still || sync
            ? child
            : AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: child,
              ),
        errorBuilder: (context, error, stack) {
          final report = onError;
          if (report != null) WidgetsBinding.instance.addPostFrameCallback((_) => report());
          return const SizedBox.shrink();
        },
      ),
    );
  }
}

String _categoryLabel(Map<String, String> categories, NoticeSummary n) =>
    n.isKakao ? kakaoCategoryName : (categories[n.category] ?? n.category);

/// 커버 왼쪽 아래 글: 학교 공지는 '명지전문대학 · 공모전', 나머지는 분류 이름
String _coverLabel(Map<String, String> categories, NoticeSummary n, String? sourceId) {
  final school = schoolOf(n);
  final base = categories[n.category] ?? n.category;
  if (school != null) return '${school.name} · $base';
  // 교외 공고: 상세를 받은 뒤에만 출처 이름을 붙인다(못 받으면 분류 이름만)
  final source = school == null && sourceId != null ? sourceNames[sourceId] : null;
  return source == null ? _categoryLabel(categories, n) : '$source · $base';
}

/// 조건 상태의 알약 색 (충족 chip, 확인 필요 checkSoft, 미충족 urgentSoft)
({String label, Color bg, Color fg}) eligibilityLook(GwColors c, String status) => switch (status) {
  'met' => (label: '조건 충족', bg: c.chip, fg: c.onChip),
  'not_met' => (label: '조건 미충족', bg: c.urgentSoft, fg: c.urgent),
  _ => (label: '확인 필요', bg: c.checkSoft, fg: c.check),
};

// ───────────────────────── 브리핑 한 줄 (§4) ─────────────────────────

/// 머리줄 아래 흰 캡슐: [오늘의 귀띔] 오늘 마감 N · 새 소식 K ›. [onOpen]이 null이면 브리핑이 비어 있어 글로만 보인다.
class HomeBriefCapsule extends StatelessWidget {
  const HomeBriefCapsule({super.key, required this.nudge, required this.onOpen, this.bounce});

  final HomeNudge nudge;
  final VoidCallback? onOpen;

  /// 홈 대기 중 배지 튀기(D-097) 0~1. 배치는 그대로 두고 배지만 그려지는 자리를 옮긴다. null이면 움직이지 않는다.
  final Animation<double>? bounce;

  static const _noBreak = ' ';

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final due = nudge.dueToday;
    final news = nudge.news;
    final dueSpoken = due > 0 ? '오늘 마감 $due건' : '오늘 마감 없음';
    final newsSpoken = news > 0 ? '새 소식 $news건' : '새 소식 없음';
    final base = TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w500, color: c.body);
    final text = Text.rich(
      TextSpan(
        children: [
          if (due > 0) ...[
            TextSpan(text: '오늘$_noBreak마감$_noBreak'),
            TextSpan(
              text: '$due건',
              style: TextStyle(fontWeight: FontWeight.w700, color: c.urgent),
            ),
          ] else
            TextSpan(text: '오늘$_noBreak마감$_noBreak없음'),
          const TextSpan(text: '$_noBreak· '),
          if (news > 0) ...[
            TextSpan(text: '새$_noBreak소식$_noBreak'),
            TextSpan(text: '$news건', style: const TextStyle(fontWeight: FontWeight.w700)),
          ] else
            TextSpan(text: '새$_noBreak소식$_noBreak없음'),
        ],
      ),
      style: base,
    );
    final still = Container(
      constraints: const BoxConstraints(minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 9),
      // 라임 면 + 남색 글자(브랜드 표식, 라임은 면으로만)
      decoration: BoxDecoration(color: c.lime, borderRadius: BorderRadius.circular(11)),
      alignment: Alignment.center,
      child: Text(
        '오늘의 귀띔',
        style: TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w700, color: c.limeInk),
      ),
    );
    final open = onOpen != null;
    final bounce = this.bounce;
    final badge = bounce == null
        ? still
        : AnimatedBuilder(
            animation: bounce,
            child: still,
            builder: (context, child) {
              final (lift, scale) = homeBadgeBounce(bounce.value);
              return Transform.translate(
                key: const ValueKey('home-brief-badge-bounce'),
                offset: Offset(0, -lift),
                child: Transform.scale(scale: scale, alignment: Alignment.bottomCenter, child: child),
              );
            },
          );
    final capsule = Material(
      color: c.card,
      shape: const StadiumBorder(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.only(left: 10),
        // 폭은 화면 가득(11/30 팀장: 내용만큼이면 오른쪽 빈 곳이 어색함), › 는 오른쪽 끝
        child: AnimatedPadding(
          duration: GwMotion.of(context, GwMotion.reveal),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(right: open ? 12 : 14),
          child: Row(
            children: [
              badge,
              const SizedBox(width: 8),
              // 수가 바뀌면 옛 글이 사라진 뒤 새 글이 나타난다
              Expanded(
                child: GwSwap(id: (due, news), child: text),
              ),
              // 브리핑이 비면 › 가 폭을 접으며 흐려진다
              GwReveal(
                axis: Axis.horizontal,
                child: open
                    ? Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(Icons.chevron_right_rounded, size: 18, color: c.sub),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
    final label = ['오늘의 귀띔', dueSpoken, newsSpoken, if (open) '브리핑 열기'].join(', ');
    // 보이는 높이는 40이고, 열 수 있을 때 누르는 영역은 48이다(위아래 4씩). 열 수 없게 되면 여백이 접힌다.
    // 두 경우가 같은 위젯 구조라 글자·› 움직임이 끊기지 않는다
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        label: label,
        button: open,
        onTap: onOpen,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: open ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
          onTap: onOpen,
          child: AnimatedPadding(
            duration: GwMotion.of(context, GwMotion.reveal),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(vertical: open ? 4 : 0),
            child: Stack(
              children: [
                capsule,
                if (open)
                  Positioned.fill(
                    child: InkWell(customBorder: const StadiumBorder(), onTap: onOpen),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── 지금 할 일 (§5) ─────────────────────────

/// 지금 할 일 색 띠 카드. [row]는 카드에 오르는 1건, [others]는 그 외 챙기는 공고(마감 순).
class NowCard extends StatefulWidget {
  const NowCard({
    super.key,
    required this.row,
    required this.others,
    required this.today,
    required this.categories,
    required this.personalized,
    required this.onOpen,
    required this.onOpenLink,
    this.posterOf,
    this.onNeedDetail,
    this.onShowSaved,
    this.fillOnStart = false,
  });

  final HomeRow row;
  final List<HomeRow> others;
  final DateTime today;
  final Map<String, String> categories;
  final bool personalized;
  final void Function(HomeRow row) onOpen;
  final void Function(String url) onOpenLink;

  /// 그 외 챙기는 공고 썸네일의 포스터 주소·상세 부탁(없으면 색 면만)
  final String? Function(HomeRow row)? posterOf;
  final void Function(HomeRow row)? onNeedDetail;

  /// '저장함에서 모두 보기'. 없으면 그 줄이 없다.
  final VoidCallback? onShowSaved;

  /// 카드가 처음 그려질 때 단계 막대를 빈 막대에서 채우며 시작할지(카드가 새로 나타날 때, 시작 장면)
  final bool fillOnStart;

  @override
  State<NowCard> createState() => _NowCardState();
}

class _NowCardState extends State<NowCard> {
  bool _expanded = false;

  /// 준비 중일 때 연 링크. 신청 완료 뒤 홈이 이 카드를 잠깐 더 보여 줄 때(700ms) 버튼 모양을 그대로 두는 데 쓴다
  String? _lastOpenUrl;

  Future<void> _act(Future<bool> Function(String) action, {String? done}) async {
    final store = ApplicationCaseScope.read(context);
    if (store == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final id = widget.row.id;
    final ok = await action(id);
    if (!ok || done == null) return;
    // 리포트 '내 지원' 카드와 같은 알림: 저절로 닫히고, 앞 알림은 바로 닫는다
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(done),
          persist: false,
          action: SnackBarAction(label: '되돌리기', onPressed: () => store.undo(id)),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final store = ApplicationCaseScope.maybeOf(context);
    final row = widget.row;
    final n = row.notice;
    final view = row.view;
    final kase = store?[row.id];
    final state = row.saved == null ? CaseState.saved : stateOfSaved(row.saved!, kase, widget.today);
    final urgent = _soon(n, widget.today);
    final remaining = view?.remaining ?? remainingText(n, widget.today);
    final changed = row.deadlineChanged ? ' · ${deadlineChangeText(row.saved!)}' : '';
    final next = view?.next;
    // 오늘 마감인데 시각을 모르면 다음 할 일로 시각 확인을 안내한다(시각을 지어내지 않음, 11/30 팀장)
    final deadline = n.applicationDeadline;
    final timeUnknownToday = deadline != null && !deadline.hasTime && daysLeft(n, widget.today) == 0;
    final nextText = timeUnknownToday ? '원문에서 마감 시각 확인' : next?.text;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // '다음:' 칸: 라임을 카드 면에 옅게 섞은 면(라이트 약 #F4FCD6)
    final nextFill = Color.alphaBlend(c.lime.withValues(alpha: dark ? 0.16 : 0.28), c.card);
    // 신청함: 홈이 다음 공고로 넘기기 전 700ms 동안 보여 주는 중(now-card-motion-1205-spec §2.3). 버튼은 준비 중 모양 그대로, 눌리지 않음
    final held = state == CaseState.applied;
    var openUrl = state == CaseState.preparing ? next?.url : null;
    if (state == CaseState.preparing) {
      _lastOpenUrl = openUrl;
    } else if (held) {
      openUrl = _lastOpenUrl;
    }
    final others = widget.others;

    final step = math.max(0, caseSteps.indexOf(state));
    final label = Theme.of(context).textTheme.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0);
    Widget buttons() {
      const doneText = '신청 완료 표시';
      return IgnorePointer(
        ignoring: held,
        child: _NowButtons(
          key: ValueKey(('buttons', row.id)),
          saved: state == CaseState.saved,
          openUrl: openUrl,
          openText: openUrl == kase?.applyUrl ? '신청 사이트 열기' : '원문 열기',
          doneText: doneText,
          label: label,
          onStart: () => _act(store!.startPreparing),
          onOpen: widget.onOpenLink,
          onDone: () => _act(store!.markApplied, done: '신청 완료로 표시했습니다.'),
        ),
      );
    }

    // 맨 아래 '그 외 저장한 공고 N건 · 다음 마감 12월 2일'
    final nextOther = others.where((r) => r.notice.applicationDeadline != null).firstOrNull;
    Widget? moreToggle;
    if (others.isNotEmpty) {
      final sub = TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: c.sub);
      final d = nextOther?.notice.applicationDeadline?.day;
      moreToggle = Semantics(
        button: true,
        expanded: _expanded,
        child: InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    // '· 다음 마감 12월 2일' ↔ '· 접기'가 서로 흐려지며 바뀐다
                    child: GwSwap(
                      id: (others.length, _expanded, d?.month, d?.day),
                      child: Text.rich(
                        TextSpan(
                          style: sub,
                          children: [
                            TextSpan(text: keepAll('그 외 저장한 공고 ${others.length}건')),
                            if (_expanded)
                              const TextSpan(text: ' · 접기')
                            else if (d != null) ...[
                              const TextSpan(text: ' · 다음 마감 '),
                              TextSpan(
                                text: '${d.month}월 ${d.day}일',
                                style: TextStyle(color: _soon(nextOther!.notice, widget.today) ? c.urgent : c.sub),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  GwChevron(open: _expanded, size: 18, color: c.sub),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // 크기 변화 220ms(CaseMotion.swap과 같음). 애니메이션 줄이기면 AnimatedSize를 빼고 바로 그린다(0초 AnimatedSize는 단언에 걸림)
    return GwSize(
      alignment: Alignment.topCenter,
      child: Material(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 머리줄: 남색 '지금 할 일' + 남은 날 배지(7일 안이면 연빨강). 11/30 팀장: 빨간 띠는 경고창 같아 낮춤.
                  // 상태 이름은 아래 진행 막대가 보여 준다
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          '지금 할 일',
                          style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w700, color: c.onChip),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 24),
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: urgent ? c.urgentSoft : c.chip,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              keepAll('$remaining$changed'),
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                                color: urgent ? c.urgent : c.onChip,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Semantics(
                    button: true,
                    child: InkWell(
                      onTap: () => widget.onOpen(row),
                      borderRadius: BorderRadius.circular(8),
                      child: Text(
                        keepTitle(n.title),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 19, height: 1.35, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: c.ink),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // 다른 공고로 바뀌면 막대·버튼은 움직이지 않고 그 공고의 상태 그대로(spec §2.3)
                  CaseSteps(key: ValueKey(('steps', row.id)), current: step, fillOnStart: widget.fillOnStart),
                  if (nextText != null) ...[
                    const SizedBox(height: 12),
                    // 다음 할 일은 연라임 칸으로 감싼다(11/30 팀장: 카드 안 구획)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(color: nextFill, borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        children: [
                          ExcludeSemantics(child: Icon(Icons.schedule_rounded, size: 18, color: c.ink)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: GwSwap(
                              id: nextText,
                              child: Text(
                                keepAll('다음: $nextText'),
                                style: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600, color: c.ink),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (store != null) ...[const SizedBox(height: 10), buttons()],
                ],
              ),
            ),
            if (moreToggle != null) ...[Divider(height: 1, thickness: 1, color: c.line), moreToggle],
            if (_expanded && others.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final r in others.take(homeCaseMoreMax))
                      HomeThumbRow(
                        row: r,
                        categories: widget.categories,
                        today: widget.today,
                        personalized: widget.personalized,
                        caseMeta: true,
                        poster: widget.posterOf?.call(r),
                        onNeedDetail: widget.onNeedDetail,
                        onTap: () => widget.onOpen(r),
                      ),
                    if (others.length > homeCaseMoreMax && widget.onShowSaved != null)
                      _TextLink(label: '저장함에서 모두 보기', onTap: widget.onShowSaved!),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// '지금 할 일' 카드의 버튼 줄. '준비 시작'(저장) → '원문 열기' + '신청 완료 표시'(준비 중)로 바뀔 때
/// 채운 버튼 폭이 전체에서 절반으로 줄며 글자가 서로 흐려지고, 보조 버튼이 오른쪽 12에서 나타난다(260ms).
/// 큰 글자라 위아래로 쌓이는 경우나 버튼 하나만 남는 경우는 260ms 서로 흐려지며 바뀐다.
class _NowButtons extends StatefulWidget {
  const _NowButtons({
    super.key,
    required this.saved,
    required this.openUrl,
    required this.openText,
    required this.doneText,
    required this.label,
    required this.onStart,
    required this.onOpen,
    required this.onDone,
  });

  final bool saved;
  final String? openUrl;
  final String openText;
  final String doneText;
  final TextStyle label;
  final VoidCallback onStart;
  final void Function(String url) onOpen;
  final VoidCallback onDone;

  @override
  State<_NowButtons> createState() => _NowButtonsState();
}

class _NowButtonsState extends State<_NowButtons> with SingleTickerProviderStateMixin {
  /// 0 = '준비 시작' 한 개(전체 폭), 1 = 둘로 나뉨
  late final AnimationController _split = AnimationController(
    vsync: this,
    duration: CaseMotion.buttons,
    value: widget.saved ? 0 : 1,
  );
  late String _openText = widget.openText;

  @override
  void didUpdateWidget(_NowButtons old) {
    super.didUpdateWidget(old);
    if (!widget.saved) _openText = widget.openText;
    if (old.saved == widget.saved) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _split.value = widget.saved ? 0 : 1;
    } else if (widget.saved) {
      _split.reverse();
    } else {
      _split.forward();
    }
  }

  @override
  void dispose() {
    _split.dispose();
    super.dispose();
  }

  Widget _primary(Widget child, VoidCallback onPressed) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      minimumSize: const Size(double.infinity, 44),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      textStyle: widget.label,
    ),
    child: child,
  );

  Widget _text(String t) => Text(t, maxLines: 1, softWrap: false, overflow: TextOverflow.clip);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final openUrl = widget.openUrl;
    final doneText = widget.doneText;
    final soft = SoftButton(label: doneText, onPressed: widget.onDone, icon: null);
    return LayoutBuilder(
      builder: (context, box) {
        // 1:1로 나눈 폭에 두 글자가 들어가지 않으면(큰 글자) 위아래로 쌓는다
        final scaler = MediaQuery.textScalerOf(context);
        double width(String t) {
          final p = TextPainter(
            text: TextSpan(text: t, style: widget.label),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          return p.width;
        }

        final half = (box.maxWidth - 8) / 2;
        final fits = width(_openText) + 36 <= half && width(doneText) + 32 <= half;
        final Widget child;
        if (widget.saved || (openUrl != null && fits)) {
          child = KeyedSubtree(key: const ValueKey('split'), child: _splitRow(half, soft, fits: fits));
        } else if (openUrl == null) {
          child = KeyedSubtree(key: const ValueKey('single'), child: _primary(Text(doneText), widget.onDone));
        } else {
          child = KeyedSubtree(
            key: const ValueKey('stack'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [_primary(Text(_openText), () => widget.onOpen(openUrl)), const SizedBox(height: 8), soft],
            ),
          );
        }
        return AnimatedSwitcher(
          duration: still ? Duration.zero : CaseMotion.buttons,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          layoutBuilder: (current, previous) =>
              Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          child: child,
        );
      },
    );
  }

  /// 나뉘기 전(0)·뒤(1)에는 원래 모양 그대로(버튼 하나 / 1:1 두 버튼). 그 사이만 폭을 줄이며 겹쳐 그린다.
  /// 두 버튼이 1:1로 들어가지 않으면([fits]가 아니면) 나뉘지 않고 '준비 시작' 하나로만 그린다
  /// (큰 글자에서 쌓인 줄로 서로 흐려지며 바뀌는 동안 나가는 쪽이 반 폭에서 넘치지 않게).
  Widget _splitRow(double half, Widget soft, {required bool fits}) {
    return AnimatedBuilder(
      animation: _split,
      builder: (context, _) {
        final url = widget.openUrl;
        void onPrimary() {
          if (widget.saved) {
            widget.onStart();
          } else if (url != null) {
            widget.onOpen(url);
          }
        }

        final v = fits ? _split.value : 0.0;
        if (v <= 0) return _primary(const Text('준비 시작'), onPrimary);
        if (v >= 1) {
          return Row(
            children: [Expanded(child: _primary(Text(_openText), onPrimary)), const SizedBox(width: 8), Expanded(child: soft)],
          );
        }
        final t = Curves.easeOutCubic.transform(v);
        final full = 2 * half + 8;
        return SizedBox(
          width: full,
          child: Stack(
            children: [
              SizedBox(
                width: full + (half - full) * t,
                child: _primary(
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(opacity: 1 - t, child: _text('준비 시작')),
                      Opacity(opacity: t, child: _text(_openText)),
                    ],
                  ),
                  onPrimary,
                ),
              ),
              Positioned(
                left: half + 8 + 12 * (1 - t),
                top: 0,
                bottom: 0,
                width: half,
                child: IgnorePointer(ignoring: widget.saved, child: Opacity(opacity: t, child: soft)),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 저장한 공고가 없을 때 '지금 할 일' 자리의 첫 할 일 카드(D-082). 이번 주 맞춤 기회 중 추천 순서가 가장 앞선 1건을
/// 지금 할 일 카드와 같은 틀(흰 카드 반지름 20, 머리줄 + 남은 날 배지, 제목 19/700)로 올리고, 저장 버튼 하나를 둔다.
/// 저장하면 같은 자리가 진짜 지금 할 일 카드로 바뀐다. 이 공고는 아래 가로 목록에서 빠진다(같은 공고는 홈에 한 번, D-050).
class FirstStepCard extends StatefulWidget {
  const FirstStepCard({
    super.key,
    required this.row,
    required this.today,
    required this.onOpen,
    required this.onSave,
    this.reason,
    this.onNeedDetail,
  });

  final HomeRow row;
  final DateTime today;
  final VoidCallback onOpen;

  /// 저장. 끝나면 성공 여부. 누르면 바로 '저장 중'이 되고, 실패하면 원래 버튼으로 돌아온다
  final Future<bool> Function() onSave;

  /// 실제로 맞은 프로필 정보. 받기 전·없으면 서버 이유 줄임말 대신 줄을 비운다
  final String? reason;
  final void Function(HomeRow row)? onNeedDetail;

  @override
  State<FirstStepCard> createState() => _FirstStepCardState();
}

class _FirstStepCardState extends State<FirstStepCard> {
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final ok = await widget.onSave();
    if (!mounted) return;
    if (!ok) {
      setState(() => _saving = false);
      return;
    }
    // 성공하면 홈이 이 자리를 지금 할 일 카드로 바꾼다. 다시 받기가 실패해 카드가 그대로 남은 때만 버튼을 되돌린다
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _saving = false);
    });
  }

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(FirstStepCard old) {
    super.didUpdateWidget(old);
    // 같은 공고라도 버전이 바뀌면 상세를 다시 받는다(부모는 id·버전으로 이유를 찾는다)
    if (old.row.id != widget.row.id || old.row.notice.noticeVersion != widget.row.notice.noticeVersion) _ask();
  }

  void _ask() {
    final ask = widget.onNeedDetail;
    if (ask == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ask(widget.row);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final row = widget.row;
    final n = row.notice;
    final urgent = _soon(n, widget.today);
    final remaining = row.view?.remaining ?? remainingText(n, widget.today);
    final status = row.recommendation?.eligibilityStatus;
    final look = status == null ? null : eligibilityLook(c, status);
    final reason = widget.reason;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final nextFill = Color.alphaBlend(c.lime.withValues(alpha: dark ? 0.16 : 0.28), c.card);
    final label = Theme.of(context).textTheme.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0);
    return Material(
      color: c.card,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    '첫 할 일',
                    style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w700, color: c.onChip),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 24),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: urgent ? c.urgentSoft : c.chip,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        keepAll(remaining),
                        textAlign: TextAlign.end,
                        style: TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w700, color: urgent ? c.urgent : c.onChip),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Semantics(
              button: true,
              child: InkWell(
                onTap: widget.onOpen,
                borderRadius: BorderRadius.circular(8),
                child: Text(
                  keepTitle(n.title),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 19, height: 1.35, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: c.ink),
                ),
              ),
            ),
            // 이유는 상세를 받은 뒤에 생기거나 프로필이 바뀌면 지워졌다 다시 생긴다: 줄이 펼쳐지고 글은 서로 흐려진다
            GwReveal(
              child: look != null || reason != null
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: GwSwap(
                        id: reason,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              if (look != null)
                                TextSpan(
                                  text: look.label,
                                  style: TextStyle(fontWeight: FontWeight.w600, color: look.fg),
                                ),
                              if (look != null && reason != null) const TextSpan(text: ' · '),
                              if (reason != null) TextSpan(text: keepAll(reason), style: TextStyle(color: c.accent)),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w500, color: c.muted),
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 12),
            // '다음:' 칸과 같은 연라임 칸: 저장하면 이 자리에서 무엇을 하는지(알림은 권한·상태에 따라 달라 약속하지 않음)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: nextFill, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  ExcludeSemantics(child: GwIcon(GwGlyph.saved, size: 18, color: c.ink)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      keepAll('저장하면 이 카드에 신청까지 할 일이 나옵니다'),
                      style: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                textStyle: label,
              ),
              child: GwSwap(id: _saving, alignment: Alignment.center, child: Text(_saving ? '저장 중' : '저장')),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextLink extends StatelessWidget {
  const _TextLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.sub)),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: c.sub),
            ],
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── 이번 주 맞춤 기회: 커버 카드 (§6) ─────────────────────────

/// 커버 카드 한 장의 높이(글자 배율 반영). 가로 목록 높이와 '더 보기' 카드가 같이 쓴다.
double coverCardHeight(TextScaler scaler) {
  final title = scaler.scale(15) * 1.4 * 2 + 2;
  return homeCoverHeight + 12 + title + 8 + scaler.scale(22) + 14;
}

/// 가로로 넘기는 커버 카드 목록. 카드 사이 12, 양옆 여백 16, 스크롤바 없음.
class CoverStrip extends StatelessWidget {
  const CoverStrip({
    super.key,
    required this.rows,
    required this.today,
    required this.categories,
    required this.personalized,
    required this.reasonOf,
    required this.posterOf,
    required this.sourceOf,
    required this.onNeedReason,
    required this.onOpen,
    required this.onSave,
    this.onMore,
    this.controller,
  });

  final List<HomeRow> rows;
  final DateTime today;
  final Map<String, String> categories;
  final bool personalized;

  /// 상세 조회로 얻은 구체 추천 이유. 아직 없거나 실패했으면 null(처음 문구를 그대로 둔다).
  final String? Function(HomeRow row) reasonOf;

  /// 상세 조회로 얻은 포스터 주소. 없으면 null(색 면 그대로).
  final String? Function(HomeRow row) posterOf;

  /// 상세 조회로 얻은 출처 sourceId. 없으면 null.
  final String? Function(HomeRow row) sourceOf;

  /// 카드가 화면에 만들어졌을 때(첫 프레임 뒤) 상세 조회를 부탁한다.
  final void Function(HomeRow row) onNeedReason;
  final void Function(HomeRow row) onOpen;
  /// 저장. 끝나면 성공 여부(실패면 책갈피를 선 모양으로 되돌린다)
  final Future<bool> Function(HomeRow row) onSave;

  /// 끝의 '공고 탭에서 더 보기' 카드. null이면 카드가 없다.
  final VoidCallback? onMore;

  /// 홈 대기 중 자동 넘김(D-097)이 쓰는 스크롤. 주 카드 줄(7일 안 목록)에만 넘긴다.
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final height = coverCardHeight(MediaQuery.textScalerOf(context));
    // 저장해 카드가 빠지면 그 카드가 폭을 접으며 흐려지고 뒤 카드가 미끄러져 온다
    return SizedBox(
      height: height,
      child: _LazyKeyedStrip(
        controller: controller,
        children: [
          for (final r in rows)
            CoverCard(
              key: ValueKey('cover-${r.id}'),
              row: r,
              today: today,
              categories: categories,
              personalized: personalized,
              reason: reasonOf(r),
              poster: posterOf(r),
              sourceId: sourceOf(r),
              onNeedReason: () => onNeedReason(r),
              onOpen: () => onOpen(r),
              onSave: () => onSave(r),
            ),
          if (onMore != null) _MoreCard(key: const ValueKey('cover-more'), onTap: onMore!),
        ],
      ),
    );
  }
}

class _StripEntry {
  _StripEntry(this.key, this.child, {this.appear = false});

  final Key key;
  Widget child;
  bool leaving = false;
  bool appear;
}

/// key 있는 카드의 가로 목록. [GwKeyedFlex]와 같은 규칙(빠지는 카드는 폭이 접히며 흐려지고, 새 카드는 펼쳐지며 나타남, 처음 그릴
/// 때·4장 이상 한꺼번에 바뀔 때·애니메이션 줄이기면 바로)이지만 ListView.builder라 화면 밖 카드는 그려지지 않는다.
/// 화면 밖 카드가 처음 그려질 때 상세 조회를 부탁하는 동작(새로 고침 도중 처음 물음 등)을 그대로 지키려고 따로 둔다.
class _LazyKeyedStrip extends StatefulWidget {
  const _LazyKeyedStrip({required this.children, this.controller});

  final List<Widget> children;
  final ScrollController? controller;

  @override
  State<_LazyKeyedStrip> createState() => _LazyKeyedStripState();
}

class _LazyKeyedStripState extends State<_LazyKeyedStrip> {
  static const _gap = homeCoverGap; // 대기 자동 넘김(homeCoverStride)과 같은 간격

  late List<_StripEntry> _entries = _fresh();
  Timer? _purge;

  List<_StripEntry> _fresh() => [for (final c in widget.children) _StripEntry(c.key!, c)];

  @override
  void dispose() {
    _purge?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(_LazyKeyedStrip old) {
    super.didUpdateWidget(old);
    final next = widget.children;
    final nextKeys = {for (final c in next) c.key!};
    final shown = {for (final e in _entries) if (!e.leaving) e.key};
    final changes = shown.where((k) => !nextKeys.contains(k)).length + nextKeys.where((k) => !shown.contains(k)).length;
    final byKey = {for (final e in _entries) e.key: e};
    final sameOrder = _entries.length == next.length && [for (var i = 0; i < next.length; i++) _entries[i].key == next[i].key].every((x) => x);
    if (changes == 0 && _entries.every((e) => !e.leaving) && sameOrder) {
      // 카드는 그대로: 내용만 새로
      for (final c in next) {
        byKey[c.key!]!.child = c;
      }
      return;
    }
    if (changes > GwKeyedFlex.maxAnimatedChanges || MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _entries = _fresh();
      return;
    }
    // 새 순서대로 늘어놓고, 빠지는 카드는 바로 앞 카드 뒤(원래 자리)에 남겨 접는다
    final out = [
      for (final c in next)
        (byKey[c.key!] ?? _StripEntry(c.key!, c, appear: true))
          ..child = c
          ..leaving = false,
    ];
    for (var i = 0; i < _entries.length; i++) {
      final e = _entries[i];
      if (nextKeys.contains(e.key)) continue;
      e.leaving = true;
      var at = 0;
      for (var j = i - 1; j >= 0; j--) {
        final k = out.indexOf(_entries[j]);
        if (k >= 0) {
          at = k + 1;
          break;
        }
      }
      out.insert(at, e);
    }
    _entries = out;
    // 접힘이 끝나면(화면 밖이라 그려지지 않은 것도) 빠진 카드를 지우고 새 카드 표시를 거둔다
    _purge?.cancel();
    _purge = Timer(GwMotion.reveal + const Duration(milliseconds: 30), () {
      if (!mounted) return;
      setState(() {
        _entries.removeWhere((e) => e.leaving);
        for (final e in _entries) {
          e.appear = false;
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final lastShown = entries.lastIndexWhere((e) => !e.leaving);
    final d = GwMotion.of(context, GwMotion.reveal);
    return ListView.builder(
      controller: widget.controller,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: entries.length,
      findChildIndexCallback: (key) {
        final i = entries.indexWhere((e) => e.key == key);
        return i < 0 ? null : i;
      },
      itemBuilder: (context, i) {
        final e = entries[i];
        return GwReveal(
          key: e.key,
          axis: Axis.horizontal,
          appear: e.appear,
          child: e.leaving
              ? null
              : AnimatedPadding(
                  duration: d,
                  curve: Curves.easeOutCubic,
                  padding: EdgeInsetsDirectional.only(end: i < lastShown ? _gap : 0),
                  child: e.child,
                ),
        );
      },
    );
  }
}

class _MoreCard extends StatelessWidget {
  const _MoreCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return SizedBox(
      width: homeCoverWidth,
      child: Material(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('공고 탭에서 더 보기', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.sub)),
                  Icon(Icons.chevron_right_rounded, size: 18, color: c.sub),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 자동 커버 카드: 위 분류색 면 + 큰 흰 아이콘, 아래 제목·조건 알약·추천 이유. 카드 전체가 리포트를 여는 버튼이다.
class CoverCard extends StatefulWidget {
  const CoverCard({
    super.key,
    required this.row,
    required this.today,
    required this.categories,
    required this.personalized,
    required this.reason,
    this.poster,
    this.sourceId,
    required this.onNeedReason,
    required this.onOpen,
    required this.onSave,
  });

  final HomeRow row;
  final DateTime today;
  final Map<String, String> categories;
  final bool personalized;
  final String? reason;

  /// 포스터 주소(공고 상세의 poster_url). 있으면 커버를 포스터 윗부분으로 채운다.
  final String? poster;

  /// 상세를 받은 뒤 알게 되는 출처(sourceId). 교외 공고 커버의 '{출처} · {분류}'에 쓴다.
  final String? sourceId;
  final VoidCallback onNeedReason;
  final VoidCallback onOpen;

  /// 저장. 끝나면 성공 여부(실패면 책갈피를 선 모양으로 되돌린다)
  final Future<bool> Function() onSave;

  @override
  State<CoverCard> createState() => _CoverCardState();
}

class _CoverCardState extends State<CoverCard> with SingleTickerProviderStateMixin {
  /// 책갈피를 눌러 저장 중이거나 저장함(서버 응답을 기다리지 않고 바로 채움, now-card-motion-1205-spec §2.4)
  bool _saved = false;

  /// 책갈피 크기: 0.92배(120ms) → 1 → 1.15 → 1배(300ms)
  late final AnimationController _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  static final _popScale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.92).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 120),
    TweenSequenceItem(tween: Tween(begin: 0.92, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 100),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.15).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 100),
    TweenSequenceItem(tween: Tween(begin: 1.15, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 100),
  ]);

  Future<void> _save() async {
    if (_saved) return;
    setState(() => _saved = true);
    if (MediaQuery.maybeDisableAnimationsOf(context) != true) _pop.forward(from: 0);
    final ok = await widget.onSave();
    // 실패하면 선 모양으로(움직임 없이). 오류 알림은 홈이 띄운다
    if (!ok && mounted) {
      _pop.value = 1;
      setState(() => _saved = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(CoverCard old) {
    super.didUpdateWidget(old);
    if (widget.reason == null || widget.poster == null) _request();
  }

  /// 첫 프레임을 그린 뒤에 부탁한다(홈 그리기를 기다리게 하지 않음)
  void _request() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (widget.reason == null || widget.poster == null)) widget.onNeedReason();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final row = widget.row;
    final n = row.notice;
    final scaler = MediaQuery.textScalerOf(context);
    final face = coverFaceOf(c, n);
    final category = _categoryLabel(widget.categories, n);
    final left = daysLeft(n, widget.today);
    final dday = left == null ? '마감일 없음' : (left == 0 ? '오늘 마감' : 'D-$left');
    final soon = left != null && left <= urgentDays;
    final status = widget.personalized ? row.recommendation?.eligibilityStatus : null;
    final base = homeReason(row.recommendation, personalized: widget.personalized);
    final reason = row.majorPick && base.isEmpty ? '졸업생 진로 추천' : (widget.reason ?? base);
    final look = status == null ? null : eligibilityLook(c, status);
    final spoken = [
      n.title,
      dday,
      ?look?.label,
      if (widget.personalized && reason.isNotEmpty) (row.majorPick && base.isEmpty ? reason : '$reason 관련'),
      category,
    ].join(', ');
    final titleHeight = scaler.scale(15) * 1.4 * 2 + 2;

    return SizedBox(
      width: homeCoverWidth,
      child: Material(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Semantics(
              button: true,
              label: spoken,
              excludeSemantics: true,
              onTap: widget.onOpen,
              child: InkWell(
                onTap: widget.onOpen,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 커버: 분류색 면, 오른쪽 아래로 잘리는 큰 흰 아이콘 22%
                    SizedBox(
                      height: homeCoverHeight,
                      child: ClipRect(
                        child: Stack(
                          children: [
                            Positioned.fill(child: ColoredBox(color: face)),
                            if (widget.poster case final url?) ...[
                              Positioned.fill(child: PosterFill(url: url, width: homeCoverWidth)),
                              // 포스터 위 글이 읽히게 위·아래를 어둡게(포스터 글씨와 겹쳐도 마감 알약·학교/출처 이름이 읽히도록,
                              // 11/30 에뮬레이터 확인 뒤 아래 띠를 길고 진하게)
                              Positioned(
                                left: 0,
                                right: 0,
                                top: 0,
                                height: 48,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [Colors.black.withValues(alpha: 0.45), Colors.black.withValues(alpha: 0)],
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                height: 64,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [Colors.black.withValues(alpha: 0), Colors.black.withValues(alpha: 0.75)],
                                    ),
                                  ),
                                ),
                              ),
                            ] else
                              Positioned(
                                right: -18,
                                bottom: -22,
                                  child: coverGlyph(
                                  n,
                                  size: 120,
                                  color: GwColors.onCover.withValues(alpha: 0.22),
                                  schoolOpacity: 0.3,
                                ),
                              ),
                            Positioned(
                              left: 12,
                              top: 12,
                              child: Container(
                                constraints: BoxConstraints(minHeight: scaler.scale(24)),
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(12)),
                                alignment: Alignment.center,
                                child: Text(
                                  dday,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.2,
                                    fontWeight: FontWeight.w700,
                                    color: soon ? c.urgent : c.ink,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 14,
                              bottom: 12,
                              right: 14,
                              child: Text(
                                _coverLabel(widget.categories, n, widget.sourceId),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.2,
                                  fontWeight: FontWeight.w600,
                                  color: GwColors.onCover,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: titleHeight,
                            child: Text(
                              keepTitle(n.title),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: c.ink),
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: scaler.scale(22),
                            child: widget.personalized
                                ? Row(
                                    children: [
                                      if (look != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8),
                                          decoration: BoxDecoration(
                                            color: look.bg,
                                            borderRadius: BorderRadius.circular(11),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            look.label,
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 11,
                                              height: 1.2,
                                              fontWeight: FontWeight.w700,
                                              color: look.fg,
                                            ),
                                          ),
                                        ),
                                      if (look != null && reason.isNotEmpty) const SizedBox(width: 6),
                                      if (reason.isNotEmpty)
                                        Expanded(
                                          child: Text(
                                            reason,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 12, color: c.muted),
                                          ),
                                        ),
                                    ],
                                  )
                                : Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(category, style: TextStyle(fontSize: 12, color: c.muted)),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // 저장: 누르는 영역 48. 저장하면 이 공고는 '지금 할 일'로 옮겨 간다.
            // 포스터 위에서는 반투명 검정 원을 깔아 흰 포스터에서도 보이게 한다(11/30 팀장)
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                tooltip: '저장',
                onPressed: _save,
                constraints: const BoxConstraints.tightFor(width: 48, height: 48),
                padding: EdgeInsets.zero,
                icon: ScaleTransition(
                  scale: _popScale.animate(_pop),
                  child: widget.poster == null
                      ? GwIcon(GwGlyph.saved, filled: _saved, size: 20, color: GwColors.onCover)
                      : Container(
                          key: const ValueKey('cover-save-backdrop'),
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
                          alignment: Alignment.center,
                          child: GwIcon(GwGlyph.saved, filled: _saved, size: 18, color: GwColors.onCover),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 색 썸네일 줄 (§7) ─────────────────────────

/// 흰 카드 안에 줄을 쌓는 묶음 (반지름 20, 안쪽 여백 가로 14·세로 6)
/// 줄에 key가 모두 있고 서로 다르면 저장·새로 고침으로 줄이 빠질 때 접히고 새 줄은 펼쳐진다(GwKeyedFlex).
class HomeThumbCard extends StatelessWidget {
  const HomeThumbCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final keys = [for (final c in children) c.key];
    final keyed = keys.every((k) => k != null) && keys.toSet().length == keys.length;
    return GwCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: keyed
          ? GwKeyedFlex(children: children)
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

/// 색 썸네일 줄. 누르면 리포트가 열린다.
/// 메타는 '남은 날 · 분류 이름', [caseMeta]면 '남은 날 · 다음 할 일'(그 외 챙기는 공고 펼침).
class HomeThumbRow extends StatefulWidget {
  const HomeThumbRow({
    super.key,
    required this.row,
    required this.categories,
    required this.today,
    required this.personalized,
    required this.onTap,
    this.caseMeta = false,
    this.fresh = false,
    this.poster,
    this.reason,
    this.onNeedDetail,
  });

  final HomeRow row;
  final Map<String, String> categories;
  final DateTime today;
  final bool personalized;
  final VoidCallback onTap;
  final bool caseMeta;

  /// 최근 3일 새 맞춤 공고. 꼬리를 분류 이름 대신 '새 공고'로(D-082, 구역을 합쳐서)
  final bool fresh;

  /// 포스터 주소. 있으면 썸네일을 포스터 윗부분으로 채운다(띠 없음).
  final String? poster;

  /// 실제로 맞은 프로필 정보('관심 분야 전자·하드웨어', [detailedReason]). 있으면 셋째 줄에 보인다(D-082).
  /// 없으면(받기 전·겹친 것 없음·최신 모드) 줄이 없다. '관심·직무' 같은 줄임말은 보이지 않는다(12/2 A.2)
  final String? reason;

  /// 줄이 화면에 만들어진 뒤 공고 상세(포스터)를 부탁한다.
  final void Function(HomeRow row)? onNeedDetail;

  @override
  State<HomeThumbRow> createState() => _HomeThumbRowState();
}

class _HomeThumbRowState extends State<HomeThumbRow> {
  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(HomeThumbRow old) {
    super.didUpdateWidget(old);
    if (widget.poster == null) _request();
  }

  void _request() {
    final ask = widget.onNeedDetail;
    if (ask == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.poster == null) ask(widget.row);
    });
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final categories = widget.categories;
    final today = widget.today;
    final personalized = widget.personalized;
    final onTap = widget.onTap;
    final caseMeta = widget.caseMeta;
    final c = context.gw;
    final n = row.notice;
    final category = _categoryLabel(categories, n);
    final left = daysLeft(n, today);
    final soon = left != null && left <= urgentDays;
    final String when;
    if (caseMeta && row.view != null) {
      when = row.view!.remaining;
    } else if (left == null) {
      when = '마감일 없음';
    } else if (left == 0) {
      when = '오늘 마감';
    } else if (left > 14) {
      final d = n.applicationDeadline!.day;
      when = '${d.month}월 ${d.day}일';
    } else {
      when = 'D-$left';
    }
    final reason = homeReason(row.recommendation, personalized: personalized);
    // 꼬리는 지원 건이면 다음 할 일, 아니면 늘 분류 이름(12/2, A.2: '관심·직무·전공' 줄임말은 뜻이 바로 안 읽히고
    // 구역 제목이 이미 '맞춤 공고'). 추천 이유는 화면 읽기에만 남긴다. 화면 읽기는 보이는 꼬리(분류·다음 할 일)도 읽는다
    final tail = caseMeta ? (row.view?.next?.text ?? '') : (widget.fresh ? '새 공고' : category);
    final status = personalized ? row.recommendation?.eligibilityStatus : null;
    final spoken = [
      n.title,
      when,
      if (tail.isNotEmpty) tail,
      if (!caseMeta && widget.reason != null)
        widget.reason!
      else if (!caseMeta && reason.isNotEmpty)
        '$reason 관련',
      if (status != null) eligibilityLook(c, status).label,
    ].join(', ');
    return Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              // 포스터가 없으면 분류색 면 대신 회색 자리(D-082, SEED content-placeholder): 정보 없는 색 면이
              // 위 커버 카드보다 먼저 눈을 끌지 않게. 포스터가 있는 줄만 그림이 보인다
              Container(
                width: 52,
                height: 52,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  // 포스터를 받는 동안·못 받았을 때도 회색(색 면이 잠깐 번쩍이지 않게)
                  color: c.chip,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: widget.poster != null
                    ? SizedBox.expand(child: PosterFill(url: widget.poster!, width: 52))
                    : coverGlyph(n, size: schoolOf(n) == null ? 24 : 28, color: c.faint, tint: c.faint),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 아래 구역 줄은 위 커버 카드(15/700)보다 한 단계 가볍게: 굵기가 구역 순서를 따른다(12/3)
                    Text(
                      keepTitle(n.title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, letterSpacing: -0.3, color: c.ink),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: keepAll(when),
                            style: TextStyle(fontWeight: soon ? FontWeight.w700 : FontWeight.w500, color: soon ? c.urgent : c.sub),
                          ),
                          if (tail.isNotEmpty)
                            TextSpan(
                              text: ' · ${keepAll(tail)}',
                              style: caseMeta || widget.fresh ? TextStyle(color: c.accent) : null,
                            ),
                        ],
                      ),
                      maxLines: caseMeta ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, height: 1.35, color: c.muted),
                    ),
                    // 추천 이유 줄: 상세를 받은 뒤에 생기고 프로필이 바뀌면 지워진다(줄이 펼쳐지고 접힘)
                    GwReveal(
                      child: !caseMeta && widget.reason != null
                          ? Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: GwSwap(
                                id: widget.reason,
                                child: Text(
                                  keepAll(widget.reason!),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13, height: 1.35, fontWeight: FontWeight.w500, color: c.accent),
                                ),
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
