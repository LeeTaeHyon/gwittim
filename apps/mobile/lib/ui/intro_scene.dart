import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/application_case.dart';
import '../data/models.dart';
import 'briefing_data.dart' show urgentDays;
import 'briefing_stats.dart' show LimeFace;
import 'case_view.dart';
import 'home_sections.dart';
import 'home_widgets.dart';
import 'icons.dart';
import 'logo.dart';
import 'notices_screen.dart';
import 'theme.dart';

/// 시작 장면 시간표(ms, 인트로 시작부터). docs/intro-scene-1205-spec.md §2.1, 목업 v7과 같은 값.
abstract final class SceneTime {
  static const logoUp = 1250;
  static const winOpen = 1750, winGap = 120, winLen = 260;
  static const fly = 3000, flyGap = 60, flyLen = 520;
  static const drop = 4500;
  static const morph = 5150, morphGap = 100, morphLen = 600;
  static const save = 6600, now = 7000, nowLen = 600;
  static const noti = 7800, notiOut = 8800;
  static const prep = 9100, done = 9850;
  static const end = 11000, total = 11500;

  /// 로고 구간. 이 전에는 눌러도 건너뛰지 않는다
  static const skippableFrom = 1250;
}

/// 장면은 412×892 기준 좌표로 그리고 화면에 맞춰 같은 비율로 줄이거나 키운다(§3 화면 크기).
const _stageW = 412.0, _stageH = 892.0;

/// 접히며 판이 내려오는 거리, 판 위치
const _shift = 120.0, _panelTop = 216.0;

/// 지금 할 일 카드가 나올 때 문구·카드를 올리는 만큼(아래로 치우치지 않게)
const _lift = 64.0;

/// 공고 줄(NoticeCard, 셋째 줄 없음)의 높이와 제목 위치. 글자 배율은 장면 안에서 1로 고정한다
const _rowH = 14 + 12 * 1.43 + 4 + 16 * 1.4 + 14, _titleTop = 14 + 12 * 1.43 + 4, _titleLeft = 16.0;

double _span(double t, num a, num len) => ((t - a) / len).clamp(0.0, 1.0);
double _lerp(num a, num b, double p) => a + (b - a) * p;
const _introPop = Cubic(0.34, 1.36, 0.64, 1);
double _eo(double x) => Curves.easeOutCubic.transform(x);
double _eio(double x) => Curves.easeInOutCubic.transform(x);
double _out(double x) => Curves.easeOut.transform(x);

class _Row {
  const _Row(this.category, this.categoryName, this.title, {this.card});

  final String category;
  final String categoryName;
  final String title;
  final _Card? card;
}

class _Card {
  const _Card({required this.days, required this.status, required this.reason});

  final int days;
  final String status;
  final String reason;
}

/// 예시 공고(§2.1 표). 창 순서(위 → 아래)와 목록 순서를 맞춰 날아가는 길이 엇갈리지 않게 한다
const _rows = [
  _Row('academic', '학사 안내', '수강신청 정정 기간 안내'),
  _Row('admin_notice', '행정·교직원 안내', '도서관 휴관 안내'),
  _Row('admin_notice', '행정·교직원 안내', '기숙사 시설 점검 안내'),
  _Row(
    'scholarship',
    '장학',
    '장학생 선발 공고',
    card: _Card(days: 2, status: 'met', reason: '컴퓨터공학과 전공'),
  ),
  _Row(
    'contest',
    '공모전·경진대회',
    'AI 해커톤 참가자 모집',
    card: _Card(days: 12, status: 'met', reason: '관심 분야 AI·데이터'),
  ),
  _Row('contest', '공모전·경진대회', '교내 디자인 공모전'),
  _Row(
    'startup',
    '창업',
    '창업 아이디어 경진대회',
    card: _Card(days: 9, status: 'needs_check', reason: ''),
  ),
];

const _categoryNames = {
  'academic': '학사 안내',
  'admin_notice': '행정·교직원 안내',
  'scholarship': '장학',
  'contest': '공모전·경진대회',
  'startup': '창업',
};

/// 첫 실행 시작 장면(§2). 로고 인트로부터 끝 전환까지 [progress](0~1, 11.5초) 한 줄로 그린다.
/// 장면 안의 저장·준비·신청은 기기에 쓰지 않는 예시 저장소에만 남는다.
class IntroScene extends StatefulWidget {
  const IntroScene({super.key, required this.progress, required this.toLogin, required this.onSkip, this.skipAnytime = false});

  final Animation<double> progress;

  /// 뒤 화면이 로그인 화면이면 끝에서 로고가 로그인 화면 로고 자리로 옮겨 간다
  final bool toLogin;

  /// 로고 구간 뒤 화면을 누름
  final VoidCallback onSkip;

  /// 언제 눌러도 [onSkip]을 부른다(시연 설정의 반복, booth-kiosk-build-1218-spec §6)
  final bool skipAnytime;

  @override
  State<IntroScene> createState() => _IntroSceneState();
}

class _IntroSceneState extends State<IntroScene> {
  final _stageKey = GlobalKey();
  final _nowKey = GlobalKey();
  final _srcKeys = List.generate(_rows.length, (_) => GlobalKey());
  late final DateTime _today = () {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day, 12);
  }();
  late final List<HomeRow> _cards = [
    for (final (i, r) in _rows.indexed)
      if (r.card != null) _homeRow(i, r),
  ];
  late final _store = ApplicationCaseStore(
    storage: MemoryCaseStorage({
      _cards.first.id: ApplicationCase(noticeId: _cards.first.id, state: CaseState.saved, changedAt: _today),
    }),
    now: () => _today,
  );
  late final _overlay = OverlayEntry(builder: (_) => _scene());

  /// 창 속 공지 제목 자리(장면 좌표)와 글자 크기
  List<(Offset, double)>? _src;
  double _nowH = 233;
  var _prepared = false, _applied = false;

  HomeRow _homeRow(int i, _Row r) {
    final c = r.card!;
    final day = _today.add(Duration(days: c.days));
    final date = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    final notice = NoticeSummary(
      noticeId: 'intro-scene-$i',
      noticeVersion: 1,
      title: r.title,
      category: r.category,
      // 학교 주소가 아니어야 분류색 커버로 그린다(§2.2). 열리지 않는 예시 주소
      sourceUrl: 'https://example.org/notice/$i',
      published: null,
      applicationDeadline: DateInfo(date: date, time: null, timezone: null, precision: 'date', evidence: ''),
      deadlineNote: null,
      lifecycleStatus: 'open',
    );
    return HomeRow(
      notice: notice,
      recommendation: Recommendation(
        noticeId: notice.noticeId,
        score: 1,
        eligibilityStatus: c.status,
        reasonCodes: const [],
      ),
      saved: SavedEntry(
        saved: SavedNotice(
          noticeId: notice.noticeId,
          savedAt: _today,
          savedNoticeVersion: 1,
          savedDeadlineSnapshot: notice.applicationDeadline,
        ),
        notice: notice,
      ),
      view: CaseView(
        stateLabel: '저장',
        next: CaseItem(text: '원문에서 신청 방법 확인', kind: '확인', url: notice.sourceUrl),
        items: const [],
        remaining: remainingText(notice, _today),
        ended: false,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _store.load();
    widget.progress.addListener(_tick);
  }

  @override
  void dispose() {
    widget.progress.removeListener(_tick);
    _store.dispose();
    super.dispose();
  }

  double get _t => widget.progress.value * SceneTime.total;

  void _tick() {
    final t = _t;
    // 버튼을 누른 것처럼 예시 저장소의 상태를 바꾼다(막대·버튼 움직임은 NowCard·CaseSteps가 맡음)
    if (!_prepared && t >= SceneTime.prep + 120 && t < SceneTime.end) {
      _prepared = true;
      _store.startPreparing(_cards.first.id);
    }
    if (!_applied && t >= SceneTime.done + 120 && t < SceneTime.end) {
      _applied = true;
      _store.markApplied(_cards.first.id);
    }
    if (_src == null && t >= SceneTime.winOpen + 3 * SceneTime.winGap + SceneTime.winLen) _measureLater();
  }

  var _measuring = false;
  void _measureLater() {
    if (_measuring) return;
    _measuring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measuring = false;
      if (!mounted) return;
      final stage = _stageKey.currentContext?.findRenderObject() as RenderBox?;
      if (stage == null) return;
      final found = <(Offset, double)>[];
      for (final (i, k) in _srcKeys.indexed) {
        final box = k.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.attached) return;
        found.add((box.localToGlobal(Offset.zero, ancestor: stage), i == 6 ? 13 : 12));
      }
      _src = found;
      final now = _nowKey.currentContext?.findRenderObject() as RenderBox?;
      if (now != null && now.hasSize) _nowH = now.size.height;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 앱 테마 밖(MaterialApp 바깥)이라 테마·방향·Overlay(커버 카드 저장 버튼의 툴팁)를 직접 둔다.
    // 글자 배율은 장면 안에서 1로 고정한다: 좌표로 짠 장면이라 키우면 판·카드가 겹친다(§3 글자 크기)
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: Theme(
        data: gwittimTheme(),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Material(
            type: MaterialType.transparency,
            child: ApplicationCaseScope(
              notifier: _store,
              child: Overlay(initialEntries: [_overlay]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _scene() {
    return AnimatedBuilder(
      animation: widget.progress,
      builder: (context, _) {
        final t = _t;
        final c = GwColors.light;
        final media = MediaQuery.of(context);
        final size = media.size;
        final scale = math.min(size.width / _stageW, size.height / _stageH);
        final ox = (size.width - _stageW * scale) / 2, oy = (size.height - _stageH * scale) / 2;
        // 상태 표시줄·내비 막대 여백(장면 좌표)
        final padTop = media.padding.top / scale, padBottom = media.padding.bottom / scale;
        final bg = widget.toLogin
            ? 1 - _out(_span(t, SceneTime.end + 320, 180))
            : 1 - _out(_span(t, SceneTime.end, 450));
        return Semantics(
          container: true,
          label: '귀띔 소개. 여기저기 흩어진 학교 공지를 한곳에 모아 내 조건에 맞는 공고만 보여 주고, 저장하면 마감 전에 알립니다. 누르면 건너뜁니다.',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (widget.skipAnytime || (t >= SceneTime.skippableFrom && t < SceneTime.end)) widget.onSkip();
            },
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: c.loginBg.withValues(alpha: bg)),
                    Positioned.fill(
                      child: FittedBox(
                        child: SizedBox(
                          key: _stageKey,
                          width: _stageW,
                          height: _stageH,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Opacity(
                                opacity: 1 - _out(_span(t, SceneTime.end, 250)),
                                child: Stack(clipBehavior: Clip.none, children: _content(t, c, padTop, padBottom)),
                              ),
                              ..._logo(t, media, scale, ox, oy),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ───────── 로고 ─────────

  List<Widget> _logo(double t, MediaQueryData media, double scale, double ox, double oy) {
    final pop = _introPop.transform(_span(t, 75, 325));
    final popOpacity = _span(t, 75, 175);
    final reveal = _span(t, 325, 550);
    final mv = _eio(_span(t, SceneTime.logoUp, 500));
    var cx = 206.0, cy = 446 - 337.5 * mv, s = 1 - 0.5 * mv;
    // 알림이 내려와 있는 동안 로고는 흐려짐
    final n = _eo(_span(t, SceneTime.noti, 450)) * (1 - _eio(_span(t, SceneTime.notiOut, 250)));
    var opacity = 1 - n;
    if (widget.toLogin) {
      // 로그인 화면 로고 자리(왼쪽 24, 위 상태 표시줄 + 60, 높이 56)를 장면 좌표로
      final home = _eio(_span(t, SceneTime.end, 350));
      final tx = (24 + 56 * 400 / 250 / 2 - ox) / scale, ty = (media.padding.top + 60 + 28 - oy) / scale;
      cx = _lerp(cx, tx, home);
      cy = _lerp(cy, ty, home);
      s = _lerp(s, 56 / scale / 93.75, home);
      opacity = math.max(opacity, _out(_span(t, SceneTime.end + 100, 200)));
    } else {
      opacity *= 1 - _out(_span(t, SceneTime.end, 250));
    }
    return [
      Positioned(
        left: cx - 75,
        top: cy - 46.875,
        width: 150,
        height: 93.75,
        child: Transform.scale(
          scale: s,
          child: Opacity(
            opacity: opacity.clamp(0, 1),
            child: Transform.scale(
              scale: 0.4 + 0.6 * pop,
              alignment: Alignment.bottomLeft,
              child: Opacity(
                opacity: popOpacity,
                child: GwLogo(height: 93.75, reveal: AlwaysStoppedAnimation(reveal)),
              ),
            ),
          ),
        ),
      ),
    ];
  }

  // ───────── 장면 요소 ─────────

  List<Widget> _content(double t, GwColors c, double padTop, double padBottom) {
    // 7.0초부터 아래 판(문구·카드)을 위로 올려 화면 가운데에 둔다
    final lift = _lift * _eio(_span(t, SceneTime.now, SceneTime.nowLen));
    Widget lifted(List<Widget> children) => Positioned.fill(
      child: Transform.translate(
        offset: Offset(0, -lift),
        child: Stack(clipBehavior: Clip.none, children: children),
      ),
    );
    return [
      lifted(_captions(t)),
      for (final (i, w) in _windows.indexed) _window(t, i, w),
      ..._list(t, c),
      lifted(_cardsLayer(t, c)),
      _notification(t, padTop),
      Positioned(
        left: 0,
        right: 0,
        bottom: padBottom + 16,
        child: Opacity(
          opacity: _out(_span(t, 1800, 400)),
          child: Text(
            '예시 화면 · 누르면 건너뛰기',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: c.loginSub),
          ),
        ),
      ),
    ];
  }

  List<Widget> _captions(double t) {
    const style = TextStyle(
      fontSize: 24,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.6,
      color: Colors.white,
    );
    Widget cap(int a, int b, double top, Widget child) {
      final o = _out(_span(t, a, 300)) * (1 - _out(_span(t, b, 200)));
      if (o <= 0) return const Positioned(left: 0, top: 0, child: SizedBox.shrink()); // 판 크기를 0으로 만들지 않게 Positioned로
      return Positioned(
        left: 0,
        right: 0,
        top: top,
        child: Opacity(
          opacity: o,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - _eo(_span(t, a, 300)))),
            child: Center(child: child),
          ),
        ),
      );
    }

    return [
      cap(1700, 2800, 166, const Text('여기저기 흩어진 공지', style: style)),
      cap(3000, 4350, 158, LimeFace('한곳에', style: style.copyWith(fontSize: 30), animate: true, started: t >= 3200)),
      cap(4900, 6050, 284, const Text('내 조건에 맞는 공고만', style: style)),
      cap(6250, 8700, 284, const Text('저장하면 마감 전 알림', style: style)),
      cap(
        8900,
        1 << 30,
        284,
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LimeFace('신청 완료', style: style, animate: true, started: t >= SceneTime.done + 250),
            const Text('까지 챙기기', style: style),
          ],
        ),
      ),
    ];
  }

  // ───────── 흩어진 창 ─────────

  Widget _window(double t, int i, _Win w) {
    final open = _eo(_span(t, SceneTime.winOpen + i * SceneTime.winGap, SceneTime.winLen));
    final lastOut = SceneTime.fly + w.sources.reduce(math.max) * SceneTime.flyGap;
    final gone = _out(_span(t, lastOut - 100, 260));
    final o = _out(_span(t, SceneTime.winOpen + i * SceneTime.winGap, SceneTime.winLen)) * (1 - gone);
    Widget src(int k, String text, TextStyle style) => Opacity(
      opacity: t >= SceneTime.fly + k * SceneTime.flyGap ? 0 : 1,
      child: Text(text, key: _srcKeys[k], style: style, maxLines: 1, softWrap: false, overflow: TextOverflow.clip),
    );
    return Positioned(
      left: w.left,
      top: w.top,
      width: w.width,
      child: Opacity(
        opacity: o,
        child: Transform.rotate(
          angle: w.rot * math.pi / 180,
          child: Transform.scale(
            scale: (0.94 + 0.06 * open) * (1 - 0.04 * gone),
            child: _WindowFrame(title: w.title, dots: w.dots, child: w.body(src)),
          ),
        ),
      ),
    );
  }

  // ───────── 목록 판·공고 줄 ─────────

  /// 줄마다 (판 안 위치, 보이는 높이, 구분선 몫)
  List<(double, double, double)> _layout(double t) {
    final collapse = _eio(_span(t, SceneTime.drop + 50, 600));
    final out = <(double, double, double)>[];
    var y = 0.0, above = 0.0;
    for (final (i, r) in _rows.indexed) {
      final arrive = _span(t, SceneTime.fly + i * SceneTime.flyGap, SceneTime.flyLen);
      final keep = r.card != null;
      var h = _rowH * _eo(arrive);
      var dv = math.min(_eo(arrive), above);
      if (!keep) {
        h *= 1 - collapse;
        dv *= 1 - collapse;
      }
      out.add((y, h, dv));
      y += h + dv;
      above = math.max(above, keep ? _eo(arrive) : _eo(arrive) * (1 - collapse));
    }
    return out;
  }

  List<Widget> _list(double t, GwColors c) {
    if (t >= SceneTime.morph || t < SceneTime.fly) return const [];
    final collapse = _eio(_span(t, SceneTime.drop + 50, 600));
    final fadeDrop = _span(t, SceneTime.drop, 650);
    final top = _panelTop + _shift * collapse;
    final rows = _layout(t);
    final total = rows.last.$1 + rows.last.$2 + rows.last.$3;
    final src = _src;
    final widgets = <Widget>[
      // 판 바탕만 흐렸다 진해짐(판 전체 투명도를 쓰면 안에서 날아오는 줄까지 사라짐)
      Positioned(
        left: 16,
        top: top,
        width: 380,
        height: total,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.card.withValues(alpha: _out(_span(t, SceneTime.fly, 250))),
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      ),
    ];
    for (final (i, r) in _rows.indexed) {
      final start = SceneTime.fly + i * SceneTime.flyGap;
      if (t < start) continue;
      final (y, h, dv) = rows[i];
      final arrive = _span(t, start, SceneTime.flyLen);
      final fly = _eio(arrive);
      final keep = r.card != null;
      final o = keep ? 1.0 : 1 - fadeDrop;
      // 창 속 제목 자리에서 목록 줄 제목 자리로(제목 왼쪽 위를 맞춤)
      var m = Matrix4.translationValues(0, dv, 0);
      if (src != null && fly < 1) {
        final (p, fs) = src[i];
        final s = _lerp(fs / 16, 1, fly);
        final tx = 16 + _titleLeft, ty = _panelTop + y + dv + _titleTop;
        final dx = (p.dx - tx) * (1 - fly), dy = (p.dy - ty) * (1 - fly);
        m = Matrix4.translationValues(dx + _titleLeft, dy + dv + _titleTop, 0)
          ..multiply(Matrix4.diagonal3Values(s, s, 1))
          ..multiply(Matrix4.translationValues(-_titleLeft, -_titleTop, 0));
      }
      final Widget row;
      if (arrive < 1) {
        // 날아오는 동안: 제목은 바로 보이고 분류 이름은 길의 60%부터 나타남
        row = SizedBox(
          width: 380,
          height: _rowH,
          child: Stack(
            children: [
              Positioned(
                left: 16,
                top: 14,
                child: Opacity(
                  opacity: _span(t, start + SceneTime.flyLen * 0.6, 240),
                  child: Text(
                    r.categoryName,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.muted),
                  ),
                ),
              ),
              Positioned(
                left: _titleLeft,
                top: _titleTop,
                child: Text(
                  r.title,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: c.ink,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        );
      } else {
        row = SizedBox(
          width: 380,
          height: _rowH,
          child: NoticeCard(
            entry: _entry(i, r),
            category: r.categoryName,
            today: _today,
            onTap: () {},
            showMeta: false,
          ),
        );
      }
      final body = Transform(
        transform: m,
        child: Opacity(opacity: o, child: row),
      );
      widgets.add(
        Positioned(
          left: 16,
          top: top + y,
          width: 380,
          height: h + dv,
          // 날아오는 동안은 판 밖으로 그려지고, 다 온 뒤에는 줄 높이로 자른다(접힐 때)
          child: arrive >= 1
              ? ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minHeight: 0,
                    maxHeight: double.infinity,
                    child: body,
                  ),
                )
              : OverflowBox(alignment: Alignment.topLeft, minHeight: 0, maxHeight: double.infinity, child: body),
        ),
      );
      if (i > 0) {
        final lineIn = math.max(0.0, (arrive - 0.5) * 2);
        widgets.add(
          Positioned(
            left: 32,
            top: top + y,
            width: 348,
            height: 1,
            child: Opacity(
              opacity: ((keep ? dv : dv * (1 - fadeDrop)) * lineIn).clamp(0, 1),
              child: ColoredBox(color: c.line),
            ),
          ),
        );
      }
    }
    return widgets;
  }

  RecommendationEntry _entry(int i, _Row r) {
    final notice = NoticeSummary(
      noticeId: 'intro-scene-$i',
      noticeVersion: 1,
      title: r.title,
      category: r.category,
      sourceUrl: 'https://example.org/notice/$i',
      published: null,
      applicationDeadline: null,
      deadlineNote: null,
      lifecycleStatus: 'open',
    );
    return RecommendationEntry(
      notice: notice,
      recommendation: Recommendation(
        noticeId: notice.noticeId,
        score: 1,
        eligibilityStatus: 'needs_check',
        reasonCodes: const [],
      ),
    );
  }

  // ───────── 커버 카드 → 지금 할 일 ─────────

  List<Widget> _cardsLayer(double t, GwColors c) {
    // NowCard는 높이를 재려고 처음부터 그려 둔다(보이지 않음)
    final np = _eio(_span(t, SceneTime.now, SceneTime.nowLen));
    final nowW = _lerp(236, 380, np), nowH = _lerp(218, _nowH, np);
    final nowCard = Positioned(
      left: 16,
      top: _panelTop + _shift,
      width: 380,
      child: Opacity(
        opacity: t < SceneTime.now ? 0 : _span(np, 0.2, 0.4),
        child: ClipRRect(
          clipper: _InsetClip(nowW, nowH),
          child: KeyedSubtree(
            key: _nowKey,
            child: NowCard(
              row: _cards.first,
              others: const [],
              today: _today,
              categories: _categoryNames,
              personalized: true,
              onOpen: (_) {},
              onOpenLink: (_) {},
            ),
          ),
        ),
      ),
    );
    if (t < SceneTime.morph) return [nowCard];
    final base = _layout(SceneTime.morph.toDouble());
    final kept = [
      for (final (i, r) in _rows.indexed)
        if (r.card != null) (i, r),
    ];
    final down = _eio(_span(t, SceneTime.now, SceneTime.nowLen));
    final drift = -64 * _span(t, SceneTime.now + 200, SceneTime.end - SceneTime.now - 200);
    final out = <Widget>[];
    // 오른쪽으로 가는 카드부터 떠나고 첫 카드가 맨 위에 그려진다
    for (var k = kept.length - 1; k >= 0; k--) {
      final (i, r) = kept[k];
      final (y, h, dv) = base[i];
      final m = _eio(_span(t, SceneTime.morph + (kept.length - 1 - k) * SceneTime.morphGap, SceneTime.morphLen));
      var left = _lerp(16, 16 + 248 * k, m), top = _lerp(_panelTop + _shift + y, _panelTop + _shift, m);
      if (k > 0) {
        // 지금 할 일 카드 아래로 내려가 가로 띠가 되고, 끝까지 천천히 왼쪽으로 흐름
        left += -248 * down + drift;
        top += (_nowH + 24) * down;
      }
      if (k == 0 && t >= SceneTime.now) {
        out.add(
          Positioned(
            left: 16,
            top: _panelTop + _shift,
            width: nowW,
            height: nowH,
            child: _coverToNow(c, _cards[0], r, np),
          ),
        );
        continue;
      }
      out.add(
        Positioned(
          left: left,
          top: top,
          width: _lerp(380, 236, m),
          height: _lerp(h + dv, 218, m),
          child: m >= 1
              ? _realCover(t, c, k)
              : _rowToCover(c, _cards[k], r, m, dv, first: k == 0, last: k == kept.length - 1),
        ),
      );
    }
    return [...out, nowCard];
  }

  /// 홈의 맞춤 기회 카드 그대로(CoverCard). 첫 카드는 6.6초에 책갈피를 누름
  Widget _realCover(double t, GwColors c, int k) {
    final row = _cards[k];
    final card = CoverCard(
      row: row,
      today: _today,
      categories: _categoryNames,
      personalized: true,
      reason: _rows.where((r) => r.card != null).elementAt(k).card!.reason,
      onNeedReason: () {},
      onOpen: () {},
      onSave: () async => true,
    );
    if (k != 0 || t < SceneTime.save) return card;
    // 누름 0.92배(120ms) → 채운 모양 → 1.15배로 한 번 커졌다 돌아옴(300ms)
    final filled = t >= SceneTime.save + 120;
    final sc = !filled
        ? 1 - 0.08 * _span(t, SceneTime.save, 120)
        : _lerp(0.92, 1, _eo(_span(t, SceneTime.save + 120, 150))) +
              0.15 * math.sin(math.pi * _span(t, SceneTime.save + 120, 300));
    final face = coverFaceOf(c, row.notice);
    return Stack(
      children: [
        card,
        Positioned(
          top: 0,
          right: 0,
          width: 48,
          height: 48,
          child: Center(
            // 카드의 선 모양 책갈피를 커버색으로 덮고 그 위에 움직이는 책갈피를 그림
            child: Container(
              width: 26,
              height: 26,
              color: face,
              alignment: Alignment.center,
              child: Transform.scale(
                scale: sc,
                child: GwIcon(GwGlyph.saved, size: 20, filled: filled, color: GwColors.onCover),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 줄 → 커버 카드 변신 중간(§2.1 5.15초). 끝 모습은 CoverCard와 같은 자리·크기
  Widget _rowToCover(GwColors c, HomeRow row, _Row r, double m, double dv, {required bool first, required bool last}) {
    final q = math.min(1.0, m * 4), late = _span(m, 0.55, 0.45);
    final top = first ? 20.0 : 20 * q, bottom = last ? 20.0 : 20 * q;
    final card = r.card!;
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(top), bottom: Radius.circular(bottom)),
      child: ColoredBox(
        color: c.card,
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: homeCoverHeight * m,
              child: ClipRect(
                child: ColoredBox(
                  color: coverFaceOf(c, row.notice),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        right: -18,
                        bottom: -22,
                        child: Opacity(
                          opacity: late,
                          child: coverGlyph(row.notice, size: 120, color: GwColors.onCover.withValues(alpha: 0.22)),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        top: 12,
                        child: Opacity(opacity: late, child: _ddPill(c, card.days)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: _lerp(16, 14, m),
              top: _lerp(14 + (12 * 1.43 - 12 * 1.2) / 2 + dv, homeCoverHeight - 12 - 12 * 1.2, m),
              child: Text(
                r.categoryName,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: m > 0.5 ? FontWeight.w600 : FontWeight.w500,
                  color: Color.lerp(c.muted, GwColors.onCover, _span(m, 0.15, 0.45)),
                ),
              ),
            ),
            Positioned(
              left: _lerp(16, 14, m),
              top: _lerp(_titleTop + dv, homeCoverHeight + 12, m),
              child: Transform.scale(
                scale: _lerp(16 / 15, 1, m),
                alignment: Alignment.topLeft,
                child: Text(
                  r.title,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: c.ink,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              top: 182,
              right: 14,
              child: Opacity(opacity: late, child: _statusRow(c, card)),
            ),
            Positioned(
              top: 0,
              right: 0,
              width: 48,
              height: 48,
              child: Opacity(
                opacity: late,
                child: const Center(child: GwIcon(GwGlyph.saved, size: 20, color: GwColors.onCover)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 저장한 커버 카드 → 지금 할 일 카드(§2.1 7.0초): 커버가 위로 접히고 폭이 넓어지며, 위에 NowCard가 나타남
  Widget _coverToNow(GwColors c, HomeRow row, _Row r, double np) {
    final out = 1 - _span(np, 0, 0.35);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: c.card,
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: homeCoverHeight * (1 - np),
              child: ClipRect(
                child: ColoredBox(
                  color: coverFaceOf(c, row.notice),
                  child: Opacity(
                    opacity: out,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          right: -18,
                          bottom: -22,
                          child: coverGlyph(row.notice, size: 120, color: GwColors.onCover.withValues(alpha: 0.22)),
                        ),
                        Positioned(left: 12, top: 12, child: _ddPill(c, r.card!.days)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              top: homeCoverHeight * (1 - np) + 12,
              child: Opacity(
                opacity: out,
                child: Text(
                  r.title,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: c.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ddPill(GwColors c, int days) => Container(
    height: 24,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(12)),
    alignment: Alignment.center,
    child: Text(
      'D-$days',
      style: TextStyle(
        fontSize: 12,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: days <= urgentDays ? c.urgent : c.ink,
      ),
    ),
  );

  Widget _statusRow(GwColors c, _Card card) {
    final look = eligibilityLook(c, card.status);
    return SizedBox(
      height: 22,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(color: look.bg, borderRadius: BorderRadius.circular(11)),
            alignment: Alignment.center,
            child: Text(
              look.label,
              style: TextStyle(fontSize: 11, height: 1.2, fontWeight: FontWeight.w700, color: look.fg),
            ),
          ),
          if (card.reason.isNotEmpty) ...[
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                card.reason,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ───────── 기기 알림 모양 ─────────

  Widget _notification(double t, double padTop) {
    final nIn = _eo(_span(t, SceneTime.noti, 450)), nOut = _eio(_span(t, SceneTime.notiOut, 250));
    final o = _out(_span(t, SceneTime.noti, 200)) * (1 - nOut);
    if (o <= 0) return const Positioned(left: 0, top: 0, child: SizedBox.shrink()); // 판 크기를 0으로 만들지 않게 Positioned로
    final title = _cards.first.notice.title;
    return Positioned(
      left: 10,
      right: 10,
      top: padTop + 8,
      child: Opacity(
        opacity: o,
        child: Transform.translate(
          offset: Offset(0, -110 * (1 - nIn) - 150 * nOut),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              // OS 알림 모양이라 그림자 예외(§2.2)
              boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 6))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(color: GwColors.light.loginBg, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: GwBubbleMark(height: 13 * 250 / 400, color: GwColors.light.lime),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      '귀띔 · 오전 9:00',
                      style: TextStyle(fontSize: 12, height: 1.2, letterSpacing: 0, color: Color(0xFF444444)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                    color: Color(0xFF1F1F1F),
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  '마감 2일 전',
                  style: TextStyle(fontSize: 14, height: 1.2, letterSpacing: 0, color: Color(0xFF444444)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InsetClip extends CustomClipper<RRect> {
  _InsetClip(this.width, this.height);

  final double width;
  final double height;

  @override
  RRect getClip(Size size) => RRect.fromLTRBR(0, 0, width, height, const Radius.circular(20));

  @override
  bool shouldReclip(_InsetClip old) => old.width != width || old.height != height;
}

// ───────── 흩어진 창 모양(앱 밖 화면이라 일부러 작고 밋밋하게, §2.2) ─────────

typedef _Src = Widget Function(int index, String text, TextStyle style);

class _Win {
  const _Win({
    required this.left,
    required this.top,
    required this.width,
    required this.rot,
    required this.title,
    required this.sources,
    required this.body,
    this.dots = true,
  });

  final double left, top, width, rot;
  final String title;
  final bool dots;
  final List<int> sources;
  final Widget Function(_Src src) body;
}

const _boardText = TextStyle(fontSize: 12, height: 1.35, letterSpacing: 0, color: Color(0xFF343A50));
const _tagText = TextStyle(fontSize: 12, height: 1.35, letterSpacing: 0, color: Color(0xFF8C93AE));

Widget _board(_Src src, List<(String, int, String, String)> rows) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    for (final (j, (tag, k, text, date)) in rows.indexed)
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          border: j == rows.length - 1 ? null : const Border(bottom: BorderSide(color: Color(0xFFEEF0F4))),
        ),
        child: Row(
          children: [
            Text(tag, style: _tagText),
            const SizedBox(width: 6),
            Flexible(child: src(k, text, _boardText)),
            const Spacer(),
            Text(date, style: const TextStyle(fontSize: 11, height: 1.35, letterSpacing: 0, color: Color(0xFFA0A6B8))),
          ],
        ),
      ),
  ],
);

Widget _bubble(Widget child) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
  decoration: const BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(4),
      topRight: Radius.circular(12),
      bottomLeft: Radius.circular(12),
      bottomRight: Radius.circular(12),
    ),
  ),
  child: child,
);

final _windows = [
  _Win(
    left: 18,
    top: 234,
    width: 262,
    rot: -2,
    title: '학교 홈페이지 · 공지사항',
    sources: const [0, 1, 2],
    body: (src) => _board(src, const [
      ('[학사]', 0, '수강신청 정정 기간 안내', '12.04'),
      ('[행정]', 1, '도서관 휴관 안내', '12.03'),
      ('[행정]', 2, '기숙사 시설 점검 안내', '12.02'),
    ]),
  ),
  _Win(
    left: 172,
    top: 374,
    width: 222,
    rot: 2.5,
    title: '학교 홈페이지 · 장학공지',
    sources: const [3],
    body: (src) => _board(src, const [('[장학]', 3, '장학생 선발 공고', '12.03')]),
  ),
  _Win(
    left: 22,
    top: 446,
    width: 200,
    rot: -1.5,
    title: '알림톡 · 학교 채널',
    dots: false,
    sources: const [4, 5],
    body: (src) => Container(
      color: const Color(0xFFEEF0F4),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _bubble(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                src(4, '[모집] AI 해커톤 참가자 모집', _boardText),
                const Text('신청은 아래 링크에서 받습니다. 자세한 일정은…', style: _tagText),
              ],
            ),
          ),
          const SizedBox(height: 6),
          _bubble(src(5, '[행사] 교내 디자인 공모전', _boardText)),
          const SizedBox(height: 4),
          const Text(
            '오후 2:14',
            style: TextStyle(fontSize: 10, height: 1.35, letterSpacing: 0, color: Color(0xFF8C93AE)),
          ),
        ],
      ),
    ),
  ),
  _Win(
    left: 214,
    top: 600,
    width: 176,
    rot: -3,
    title: '공모전 사이트',
    sources: const [6],
    body: (src) => Container(
      margin: const EdgeInsets.all(10),
      height: 92,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFC2367A), borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          src(
            6,
            '창업 아이디어 경진대회',
            const TextStyle(
              fontSize: 13,
              height: 1.35,
              letterSpacing: 0,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            '접수 중 · D-9',
            style: TextStyle(fontSize: 11, height: 1.35, letterSpacing: 0, color: Color(0xD9FFFFFF)),
          ),
        ],
      ),
    ),
  ),
];

class _WindowFrame extends StatelessWidget {
  const _WindowFrame({required this.title, required this.dots, required this.child});

  final String title;
  final bool dots;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        // 앱 밖 '창'을 나타내는 그림자(§2.2 예외)
        boxShadow: const [BoxShadow(color: Color(0x47000000), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 26,
            color: const Color(0xFFE9EBF0),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                if (dots)
                  for (var i = 0; i < 3; i++) ...[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(color: Color(0xFFC5C9D3), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 5),
                  ],
                if (dots) const SizedBox(width: 6),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.35,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF646B80),
                  ),
                ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}
