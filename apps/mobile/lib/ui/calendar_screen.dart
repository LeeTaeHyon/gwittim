import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/application_case.dart';
import '../data/cached_repository.dart';
import '../data/models.dart';
import '../data/repository.dart';
import 'briefing_data.dart';
import 'case_view.dart';
import 'common.dart';
import 'components.dart';
import 'format.dart';
import 'icons.dart';
import 'intro_motion.dart';
import 'report_screen.dart';
import 'skeleton.dart';
import 'theme.dart';

/// 달력에 놓는 공고 하나. 맞춤 공고와 저장한 공고에 다 있으면 하나로 합친다.
class CalendarItem {
  const CalendarItem({
    required this.notice,
    this.recommendation,
    required this.saved,
    this.view,
    this.startAt,
    this.dim = false,
  });

  final NoticeSummary notice;

  /// 추천 목록에서 왔으면 그 판정 (리포트에 넘긴다)
  final Recommendation? recommendation;
  final bool saved;

  /// 지원 건 문구(D-052). 지원 건 기록을 쓰는 달력에서 저장한 공고만.
  final CaseView? view;

  /// 신청 시작일 줄이면 그 시작(지원 건만, 점은 더하지 않음). 마감 줄이면 null.
  final DateInfo? startAt;
  bool get start => startAt != null;

  /// 신청함: 흐리게 보인다.
  final bool dim;

  /// 강조하는 진행 중 지원 건의 마감 줄(저장·준비 중)
  bool get inProgress => saved && !start && !dim;
}

/// 달력에서 빼는 지원 건 상태 (D-052): 이번엔 안 함·마감 지남·모집 끝남·삭제됨.
const _hiddenStates = {CaseState.skipped, CaseState.missed, CaseState.closed, CaseState.removed};

/// 확정 마감일별 공고 (D-017). 맞춤 공고는 다가오는 마감과 같은 기준(D-016)으로 고르고,
/// 저장한 공고는 관련 여부와 상관없이 넣는다. 마감일이 없는 공고(선착순 등)와 삭제된 공고는 넣지 않는다.
/// 날짜 안에서는 시각이 확인된 것을 먼저, 그다음 제목 순.
///
/// [cases]가 있으면(지원 건 기록, D-052): 진행 중 지원 건(저장·준비 중)의 마감 줄을 그날 맨 위로, 신청 시작일에
/// '신청 시작' 줄을 넣고, 신청함은 흐리게, 이번엔 안 함·마감 지남·모집 끝남·삭제됨은 뺀다(추천 목록에 있어도).
Map<DateTime, List<CalendarItem>> calendarItems(
  RecommendationList list,
  List<SavedEntry> saved, {
  Map<String, ApplicationCase>? cases,
  DateTime? now,
}) {
  final byId = <String, CalendarItem>{};
  final starts = <CalendarItem>[];
  final hidden = <String>{};
  final useCases = cases != null && now != null;
  final caseItems = <String, CalendarItem>{};
  if (useCases) {
    for (final s in saved) {
      final n = s.notice;
      final kase = cases[n.noticeId];
      final state = effectiveState(
        kase ?? ApplicationCase(noticeId: n.noticeId, state: CaseState.saved, changedAt: s.saved.savedAt),
        n,
        now,
      );
      if (_hiddenStates.contains(state)) {
        hidden.add(n.noticeId);
        continue;
      }
      final view = caseView(n, kase, now: now);
      if (n.applicationDeadline != null) {
        caseItems[n.noticeId] = CalendarItem(notice: n, saved: true, view: view, dim: state == CaseState.applied);
      }
      final start = kase?.applicationStart;
      // 신청 시작 줄·마름모는 시작일이 오늘이거나 그 뒤일 때만(지난 시작일은 보이지 않음)
      final today = DateTime(now.year, now.month, now.day);
      if (start != null && state != CaseState.applied && !start.day.isBefore(today)) {
        starts.add(CalendarItem(notice: n, saved: true, view: view, startAt: start));
      }
    }
  }
  for (final e in deadlineCandidates(list)) {
    if (e.notice.applicationDeadline == null || hidden.contains(e.notice.noticeId)) continue;
    byId[e.notice.noticeId] = CalendarItem(notice: e.notice, recommendation: e.recommendation, saved: false);
  }
  if (useCases) {
    for (final item in caseItems.values) {
      final id = item.notice.noticeId;
      byId[id] = CalendarItem(
        notice: item.notice,
        recommendation: byId[id]?.recommendation,
        saved: true,
        view: item.view,
        dim: item.dim,
      );
    }
  } else {
    for (final s in saved) {
      final n = s.notice;
      if (n.applicationDeadline == null || n.lifecycleStatus == 'removed') continue;
      byId[n.noticeId] = CalendarItem(notice: n, recommendation: byId[n.noticeId]?.recommendation, saved: true);
    }
  }
  final out = <DateTime, List<CalendarItem>>{};
  for (final item in byId.values) {
    (out[item.notice.applicationDeadline!.day] ??= []).add(item);
  }
  for (final item in starts) {
    (out[item.startAt!.day] ??= []).add(item);
  }
  // 진행 중 지원 건 마감 → 신청 시작 → 맞춤 공고 → 신청함
  int rank(CalendarItem i) => i.inProgress && useCases ? 0 : (i.start ? 1 : (i.dim ? 3 : 2));
  DateInfo dateOf(CalendarItem i) => i.startAt ?? i.notice.applicationDeadline!;
  for (final items in out.values) {
    items.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      final ta = dateOf(a).time;
      final tb = dateOf(b).time;
      if ((ta == null) != (tb == null)) return ta == null ? 1 : -1;
      if (ta != null && tb != null && ta != tb) return ta.compareTo(tb);
      return a.notice.title.compareTo(b.notice.title);
    });
  }
  return out;
}

/// 고른 날 목록의 머리. 그날 줄이 신청 시작뿐이면 '… 신청 시작', 마감과 섞여 있으면 날짜만, 그 밖(마감만·빈 날)은 '… 마감'.
String dayTitle(DateTime day, List<CalendarItem> items) {
  final date = '${day.month}월 ${day.day}일(${weekdayName(day)})';
  final starts = items.where((i) => i.start).length;
  if (starts == 0) return '$date 마감';
  return starts == items.length ? '$date 신청 시작' : date;
}

/// 달력 탭 (D-017). 월 달력에서 날짜를 고르면 그날 마감되는 공고가 아래에 보인다.
/// 기기 캘린더 연동·개인 시간표는 하지 않는다 (SPEC P0 제외).
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, required this.repository, required this.openUrl, this.today, this.active = true});

  final NoticeRepository repository;
  final OpenUrl openUrl;

  /// 달력 탭이 지금 보이는가. 보이지 않을 때의 갱신(앱 복귀·프로필 저장 등)은 자료만 바꾸고
  /// 새 저장 판정·달 옮기기·형광펜은 하지 않는다. 그 공고는 달력 탭에 들어올 때 새 것으로 보인다.
  final bool active;

  /// 테스트용. 기본은 기기 날짜.
  final DateTime? today;

  @override
  State<CalendarScreen> createState() => CalendarScreenState();
}

const _weekdaysSunFirst = ['일', '월', '화', '수', '목', '금', '토'];

class CalendarScreenState extends State<CalendarScreen> {
  /// 탭 화면이 탭을 바꾸는 순간 바로 알려 준 값. 다시 그려지기 전에 끝난 갱신도 맞게 판정한다.
  bool? _active;

  /// 탭 화면이 탭을 바꿀 때 부른다(다시 그려지기 전에 갱신이 끝나도 보이는지 맞게 판정하도록).
  void setActive(bool value) => _active = value;

  @override
  void didUpdateWidget(CalendarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _active = widget.active;
  }

  RecommendationList? _list;
  List<SavedEntry> _saved = const [];

  /// 지원 건 기록이 바뀌면 다시 받지 않아도 바로 다시 그린다(D-052).
  Map<DateTime, List<CalendarItem>>? get _items {
    final list = _list;
    if (list == null) return null;
    return _buildItems(list, _saved);
  }

  Map<DateTime, List<CalendarItem>> _buildItems(RecommendationList list, List<SavedEntry> saved) {
    final store = ApplicationCaseScope.maybeOf(context);
    return calendarItems(
      list,
      saved,
      cases: store == null ? null : {for (final k in store.all) k.noticeId: k},
      now: store == null ? null : _today,
    );
  }

  Map<String, String> _categories = const {};
  int _undated = 0;
  Object? _error;

  late DateTime _month = DateTime(_today.year, _today.month);
  late DateTime _selected = _day(_today);

  /// [_month]·[_selected]를 정할 때의 오늘
  late DateTime _shownToday = _day(_today);

  // ── 새로 저장한 공고의 형광펜 (motion-polish-spec §6) ──

  /// 앱을 켠 뒤 이미 본 저장 공고 id. 첫 갱신은 채우기만 하고 움직임 없음. 저장 취소한 공고는 빠진다.
  Set<String>? _shownSavedIds;

  /// 지금 형광펜이 있는 새 저장 공고 id. 다음 갱신·달 옮기기·다른 탭에 다녀오면 비워진다.
  Set<String> _fresh = const {};

  /// 오늘~마감 형광펜 띠와 말풍선의 대상 공고 하나(없으면 null)
  _Band? _band;

  /// 말풍선을 보이기 시작했는지(띠가 다 그어진 뒤)
  bool _bubbleOn = false;
  Timer? _bubbleTimer;

  /// 말풍선이 사라진 뒤 띠가 걷히는 중인지, 다 걷혔는지(마감 표시는 늘 남는다)
  bool _retract = false;
  bool _bandDone = false;
  Timer? _retractTimer;

  /// 대상이 새로 정해질 때마다 올려서 말풍선 State를 새로 만든다
  int _bandSerial = 0;


  /// 띠·저장 점·목록 형광펜 긋기를 시작했는지(탭 전환이 끝나고 100ms 뒤)
  bool _freshOn = false;
  bool _wantMarkers = false;
  bool _transitioning = false;
  Timer? _transitionTimer;
  Timer? _startTimer;

  /// 갱신이 겹쳤을 때 마지막에 시작한 것만 적용하려는 순번
  int _seq = 0;

  /// 아직 적용되지 않은 '이 공고의 날을 고르기'·'새 것의 날로 옮기기'. 적용되는 갱신이 가져간다.
  String? _pendingFocus;
  bool _pendingMove = false;

  @visibleForTesting
  Set<String>? get shownSavedIds => _shownSavedIds;

  @visibleForTesting
  Set<String> get freshIds => _fresh;

  /// 지금 띠·말풍선이 가리키는 공고 id
  @visibleForTesting
  String? get bandNoticeId => _band?.id;

  /// 말풍선이 사라진 뒤 띠가 걷히는 중인지
  @visibleForTesting
  bool get bandRetracting => _retract && !_bandDone;

  /// 오늘~마감 띠가 지금 보이는지(걷히기 전)
  @visibleForTesting
  bool get bandVisible => _band != null && !_bandDone;

  /// 보이는 달에서 마감 알약이 있는 날짜
  @visibleForTesting
  Set<int> get dueDays => _dueDays(_items ?? const {}, _month);

  @visibleForTesting
  DateTime get selectedDay => _selected;

  @visibleForTesting
  DateTime get shownMonth => _month;

  DateTime get _today => widget.today ?? DateTime.now();

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _transitionTimer?.cancel();
    _startTimer?.cancel();
    _bubbleTimer?.cancel();
    _retractTimer?.cancel();
    super.dispose();
  }

  /// 당겨서 새로 고침: 탭끼리 나눠 쓰는 응답도 버리고 서버에서 다시 받는다. 보던 달·날은 옮기지 않는다.
  Future<void> refresh() {
    forgetCached(widget.repository);
    return reload(moveToNew: false);
  }

  /// 탭을 다시 열거나 당겨서 새로고침할 때. 받는 동안 보이는 달력은 그대로 둔다.
  ///
  /// 갱신이 겹치면 마지막에 시작한 것 하나만 적용하고, 먼저 시작한 것은 응답이 나중에 와도 버린다(아무 상태도 바꾸지 않음).
  /// [focusNoticeId]는 적용되는 갱신이 고를 날을 그 공고의 마감일로 정하게 한다(없는 공고면 무시).
  /// [moveToNew]이면(탭에 들어올 때) 띠 대상이 있을 때 오늘이 있는 달을 보이고 마감이 이번 달이면 그 날을 고른다. 다른 달로는 옮기지 않는다.
  /// [keepFresh]이면 새로 저장한 공고가 없을 때 지금의 형광펜을 지우지 않는다(상세를 닫은 뒤 갱신이 방금 그은 형광펜을 지우지 않게).
  /// [transition]은 탭 전환이 끝나기까지 남은 시간으로, 형광펜은 전환이 끝나고 100ms 뒤에 긋는다.
  Future<void> reload({
    String? focusNoticeId,
    bool moveToNew = true,
    bool keepFresh = false,
    Duration transition = Duration.zero,
  }) async {
    final seq = ++_seq;
    if (focusNoticeId != null) _pendingFocus = focusNoticeId;
    if (moveToNew) _pendingMove = true;
    if (transition > Duration.zero && MediaQuery.maybeDisableAnimationsOf(context) != true) {
      _transitioning = true;
      _transitionTimer?.cancel();
      _transitionTimer = Timer(transition, () {
        _transitioning = false;
        _maybeStartMarkers();
      });
    }
    try {
      final list = await widget.repository.listRecommendations();
      List<SavedEntry> saved = const [];
      try {
        saved = await widget.repository.listSaved();
      } catch (_) {
        // 저장 목록을 못 읽어도 맞춤 공고는 보여준다.
      }
      var categories = _categories;
      try {
        categories = await widget.repository.categoryNames();
      } catch (_) {
        // 분류 이름만 코드로 보인다.
      }
      if (!mounted || seq != _seq) return; // 더 늦게 시작한 갱신이 있으면 이 응답은 버린다
      _apply(list, saved, categories, keepFresh: keepFresh);
    } catch (e) {
      if (!mounted || seq != _seq) return;
      if (_list != null) {
        showRefreshFailed(context, e); // 보이던 달력은 그대로 둔다
      } else {
        setState(() => _error = e);
      }
    }
  }

  /// 마지막 갱신의 결과를 반영한다. 새 저장 공고 판정과 고를 날이 여기서 한 번만 정해진다.
  void _apply(RecommendationList list, List<SavedEntry> saved, Map<String, String> categories, {bool keepFresh = false}) {
    final savedIds = {for (final s in saved) s.notice.noticeId};
    final today = _day(_today);
    final items = _buildItems(list, saved);
    final previous = _shownSavedIds;
    // 새 것: 지금 저장 id − 이미 본 id 중 달력에 마감일로 들어간 것
    final inCalendar = <String, DateTime>{
      for (final e in items.entries)
        for (final i in e.value)
          if (i.saved && !i.start) i.notice.noticeId: e.key,
    };
    final active = _active ?? widget.active;
    final fresh = previous == null || !active
        ? <String>{}
        : {
            for (final id in savedIds.difference(previous))
              if (inCalendar.containsKey(id)) id,
          };
    // 띠·말풍선의 대상 공고 하나: 공고 지정('달력에서 보기')이 있으면 그 공고(새 것이 아니어도, 마감이 지났어도),
    // 없으면 새 것 중 마감이 오늘 이후이면서 가장 가까운 것(같은 날이면 저장 목록 앞쪽). 안 보일 때의 갱신은 정하지 않고,
    // 남은 공고 지정은 들어올 때의 갱신에 넘긴다.
    String? targetId;
    if (active) {
      if (_pendingFocus case final focus?) {
        if (inCalendar.containsKey(focus)) targetId = focus;
      } else {
        DateTime? best;
        for (final e in saved) {
          final id = e.notice.noticeId;
          final d = inCalendar[id];
          if (!fresh.contains(id) || d == null || d.isBefore(today)) continue;
          if (best == null || d.isBefore(best)) {
            best = d;
            targetId = id;
          }
        }
      }
    }
    _Band? band;
    if (targetId != null) {
      final deadline = inCalendar[targetId]!;
      final notice = items[deadline]!.firstWhere((i) => i.notice.noticeId == targetId && !i.start).notice;
      band = _Band(
        id: targetId,
        title: notice.title,
        label: daysLeftLabel(notice, today),
        deadline: deadline,
        hasBand: !deadline.isBefore(today),
      );
    }
    // 탭에 들어올 때(옮기기 요청이 있을 때)만 오늘이 있는 달을 보이고, 마감이 이번 달이면 그 날을 고른다. 달은 더 옮기지 않는다.
    final moveHere = active && _pendingMove && band != null;
    if (active) {
      _pendingFocus = null;
      _pendingMove = false;
    }
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final hasNew = fresh.isNotEmpty || band != null;
    final keep = keepFresh && !hasNew && (_fresh.isNotEmpty || _band != null);
    if (!keep) {
      _startTimer?.cancel();
      _bubbleTimer?.cancel();
    }
    setState(() {
      // 켜 둔 채 날짜가 바뀌었으면 이번 달·선택한 날을 새 오늘로 옮긴다.
      if (today != _shownToday) {
        _shownToday = today;
        _month = DateTime(today.year, today.month);
        _selected = today;
      }
      if (moveHere) {
        _month = DateTime(today.year, today.month);
        final d = band!.deadline;
        _selected = d.year == today.year && d.month == today.month ? d : today;
      }
      _list = list;
      _saved = saved;
      // 안 보일 때는 저장 취소한 것만 빼고 그대로 둔다(들어올 때 새 것으로 판정되게)
      _shownSavedIds = active || previous == null ? savedIds : previous.intersection(savedIds);
      if (!keep) {
        _resetRetract();
        if (band != null) _bandSerial++;
        _fresh = fresh;
        _band = band;
        _freshOn = hasNew && still; // 애니메이션 줄이기: 처음부터 다 그려진 모습
        _bubbleOn = band != null && still;
        _wantMarkers = hasNew && !still;
      }
      _undated = deadlineCandidates(
        list,
      ).where((e) => e.notice.applicationDeadline == null && !savedIds.contains(e.notice.noticeId)).length;
      _categories = categories;
      _error = null;
    });
    _maybeStartMarkers();
  }

  void _resetRetract() {
    _retractTimer?.cancel();
    _retract = false;
    _bandDone = false;
  }

  /// 말풍선이 사라지면 띠가 오늘 쪽에서 마감일 쪽으로 걷힌다(1,000ms, easeInOutCubic). 마감일 칸의 표시만 남는다.
  /// 애니메이션 줄이기면 띠가 바로 사라진다.
  void _onBubbleGone() {
    if (!mounted || _band == null || _retract) return;
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    setState(() {
      _retract = true;
      if (still) _bandDone = true;
    });
    if (!still) {
      _retractTimer?.cancel();
      _retractTimer = Timer(_retractTime, () {
        if (mounted) setState(() => _bandDone = true);
      });
    }
  }

  /// 탭 전환이 끝났으면 100ms 뒤 형광펜을 긋기 시작한다.
  void _maybeStartMarkers() {
    if (!_wantMarkers || _transitioning) return;
    _startTimer?.cancel();
    _startTimer = Timer(const Duration(milliseconds: 100), () {
      if (!mounted) return;
      setState(() {
        _freshOn = true;
        _wantMarkers = false;
      });
      // 띠가 다 그어지면 말풍선(띠가 없으면 바로)
      final band = _band;
      if (band == null) return;
      _bubbleTimer?.cancel();
      _bubbleTimer = Timer(band.hasBand ? _bandDuration(_bandCells(band)) : Duration.zero, () {
        if (mounted) setState(() => _bubbleOn = true);
      });
    });
  }

  /// 보이는 달에서 띠가 덮는 칸 수
  int _bandCells(_Band band) {
    final today = _day(_today);
    final first = DateTime(_month.year, _month.month);
    final last = DateTime(_month.year, _month.month + 1, 0);
    final from = today.isAfter(first) ? today : first;
    final to = band.deadline.isBefore(last) ? band.deadline : last;
    return to.difference(from).inDays + 1;
  }

  /// 형광펜을 없앤다(다른 탭으로 가거나 달을 옮길 때)
  void clearFresh() {
    _startTimer?.cancel();
    _bubbleTimer?.cancel();
    _wantMarkers = false;
    if (_fresh.isEmpty && _band == null && !_freshOn) return;
    setState(() {
      _resetRetract();
      _fresh = const {};
      _band = null;
      _freshOn = false;
      _bubbleOn = false;
    });
  }

  /// 달을 옮기면 이번 달은 오늘, 다른 달은 그 달 첫 마감일(없으면 1일)을 고른다.
  void _moveMonth(int delta) {
    final month = DateTime(_month.year, _month.month + delta);
    final today = _day(_today);
    final days =
        (_items?.keys ?? const <DateTime>[]).where((d) => d.year == month.year && d.month == month.month).toList()
          ..sort();
    _startTimer?.cancel();
    _bubbleTimer?.cancel();
    _wantMarkers = false;
    setState(() {
      _month = month;
      _selected = month.year == today.year && month.month == today.month ? today : (days.firstOrNull ?? month);
      _resetRetract();
      _fresh = const {}; // 달을 옮기면 형광펜은 사라진다
      _band = null;
      _freshOn = false;
      _bubbleOn = false;
    });
  }

  Future<void> _open(CalendarItem item) async {
    await Navigator.of(context).push(
      gwRoute(
        context,
        (_) => ReportScreen(
          repository: widget.repository,
          noticeId: item.notice.noticeId,
          openUrl: widget.openUrl,
          today: widget.today,
          recommendation: item.recommendation,
        ),
      ),
    );
    reload(moveToNew: false, keepFresh: true); // 상세에서 저장했어도 보던 날은 옮기지 않는다
  }

  /// 띠가 다 걷혔고 그 마감일이 보이는 달에 있으면 그 날짜(알약이 한 번 커졌다 돌아옴). 애니메이션 줄이기면 없음.
  int? get _pulseDay {
    final b = _band;
    if (b == null || !_bandDone || MediaQuery.maybeDisableAnimationsOf(context) == true) return null;
    final d = b.deadline;
    return d.year == _month.year && d.month == _month.month ? d.day : null;
  }

  /// 보이는 달에 그릴 띠와 말풍선. 대상이 없거나 이 달에 걸치지 않으면 null.
  _BandView? _bandView() {
    final b = _band;
    if (b == null) return null;
    final today = _day(_today);
    final first = DateTime(_month.year, _month.month);
    final last = DateTime(_month.year, _month.month + 1, 0);
    final start = today.isAfter(first) ? today : first;
    final end = b.deadline.isBefore(last) ? b.deadline : last;
    final continues = b.deadline.isAfter(last);
    final hasBand = b.hasBand && !_bandDone && !start.isAfter(last) && !end.isBefore(first) && !start.isAfter(end);
    final inMonth = b.deadline.year == _month.year && b.deadline.month == _month.month;
    final bubbleDay = inMonth ? b.deadline.day : (continues && hasBand ? last.day : null);
    if (!hasBand && bubbleDay == null) return null;
    final suffix = [?b.label, if (!inMonth) '· ${b.deadline.month}월 ${b.deadline.day}일'].join(' ');
    return _BandView(
      from: hasBand ? start.day : null,
      to: hasBand ? end.day : null,
      continues: continues,
      on: _freshOn,
      bubbleDay: bubbleDay,
      bubbleTitle: b.title,
      bubbleSuffix: suffix.isEmpty ? '' : ' $suffix',
      bubbleSemantics: b.label == null ? b.title : '${b.title}, 마감 ${b.label}',
      bubbleOn: _bubbleOn,
      retract: _retract,
      serial: _bandSerial,
      onBubbleGone: _onBubbleGone,
      onBubbleTap: () => _onBubbleTap(b.deadline),
    );
  }

  /// 말풍선을 누르면 그 마감일을 고른다. 마감이 다음 달 이후면 사용자가 누른 때만 그 달로 옮긴다.
  void _onBubbleTap(DateTime deadline) {
    final sameMonth = deadline.year == _month.year && deadline.month == _month.month;
    if (sameMonth) {
      setState(() => _selected = deadline);
      return;
    }
    _startTimer?.cancel();
    _bubbleTimer?.cancel();
    _wantMarkers = false;
    setState(() {
      _month = DateTime(deadline.year, deadline.month);
      _selected = deadline;
      _resetRetract();
      _fresh = const {};
      _band = null;
      _freshOn = false;
      _bubbleOn = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) {
      // 오류 ↔ '다시 시도'로 불러오는 중이 바뀔 때 새 내용만 흐려지며 나타난다
      return GwFade(
        id: _error != null,
        child: _error != null
            ? MessageView.error(
                _error!,
                onRetry: () {
                  setState(() => _error = null);
                  reload();
                },
              )
            : const ListSkeleton(header: true),
      );
    }
    final c = context.gw;
    final inMonth = items.entries
        .where((e) => e.key.year == _month.year && e.key.month == _month.month)
        .fold(0, (n, e) => n + e.value.where((i) => !i.start).length);
    final day = items[_selected] ?? const <CalendarItem>[];
    // 형광펜이 있는 날(마감일 순)과 순번. 칸마다 80ms 간격으로 긋는다.
    final freshDays = [
      for (final e in items.entries)
        if (e.value.any((i) => !i.start && _fresh.contains(i.notice.noticeId))) e.key,
    ]..sort();
    final fresh = _fresh.isEmpty
        ? null
        : _Fresh(ids: _fresh, on: _freshOn, order: {for (final (i, d) in freshDays.indexed) d: i});
    final band = _bandView();
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          // 달·건수가 바뀌면 오른쪽 글만 바뀐다(ScreenHeader 안의 GwSwap). 제목 '달력'은 그대로
          ScreenHeader('달력', trailing: '${_month.month}월 마감 $inMonth건'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GwCard(
              // 아래 여백(14)은 격자 안에 둔다: 마지막 줄 마감 칸의 말풍선이 범례 쪽으로 내려와도 눌릴 수 있게
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _MonthBar(
                    month: _month,
                    isThisMonth: _month.year == _today.year && _month.month == _today.month,
                    onPrev: () => _moveMonth(-1),
                    onNext: () => _moveMonth(1),
                    onToday: () => _moveMonth((_today.year - _month.year) * 12 + _today.month - _month.month),
                  ),
                  const SizedBox(height: 4),
                  // 옆으로 밀어 달을 넘긴다.
                  GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragEnd: (d) {
                      final v = d.primaryVelocity ?? 0;
                      if (v.abs() > 300) _moveMonth(v < 0 ? 1 : -1);
                    },
                    child: _MonthSlide(
                      month: _month,
                      child: _MonthGrid(
                        month: _month,
                        today: _day(_today),
                        selected: _selected,
                        items: items,
                        fresh: fresh,
                        band: band,
                        pulseDay: _pulseDay,
                        onSelect: (d) => setState(() => _selected = d),
                        footer: const [SizedBox(height: 10), _Legend(), SizedBox(height: 14)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            // 날짜·건수가 바뀌면 제목 줄이 같은 자리에서 바뀐다
            child: GwSwap(
              id: '${dayTitle(_selected, day)}|${day.length}',
              child: SectionTitle(
                dayTitle(_selected, day),
                trailing: Text(day.isEmpty ? '' : '${day.length}건', style: captionStyle(context)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GwCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              // 날짜를 바꾸면 새 줄들만 흐려지며 나타나고 높이는 220ms에 따라 바뀐다(아래 '마감일 미정'이 튀지 않게).
              // 같은 날 안에서 줄이 빠지면 그 줄이 접힌다.
              child: GwSize(
                child: GwFade(
                  id: _selected,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GwReveal(
                        child: day.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                child: Text(keepAll('이 날 마감되는 공고가 없습니다.'), style: TextStyle(fontSize: 15, color: c.sub)),
                              )
                            : null,
                      ),
                      GwKeyedFlex(
                        children: [
                          for (final item in day)
                            _DayRow(
                              key: ValueKey('${item.notice.noticeId}-${item.start ? 'start' : 'due'}'),
                              item: item,
                              category: _categories[item.notice.category] ?? item.notice.category,
                              today: _today,
                              freshDelayMs: fresh != null && fresh.ids.contains(item.notice.noticeId) && !item.start
                                  ? 200 + (fresh.order[_selected] ?? 0) * _freshGap
                                  : null,
                              freshOn: _freshOn,
                              onTap: () => _open(item),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_undated > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Text(
                keepAll('마감일이 정해지지 않은 공고 $_undated건(선착순 등)은 달력에 넣지 않았습니다.'),
                style: TextStyle(fontSize: 13, height: 1.5, color: c.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _MonthBar extends StatelessWidget {
  const _MonthBar({
    required this.month,
    required this.isThisMonth,
    required this.onPrev,
    required this.onNext,
    required this.onToday,
  });

  final DateTime month;
  final bool isThisMonth;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    // 달 이름은 카드 가운데에 두고, '오늘' 버튼은 오른쪽 끝에 겹쳐 둔다(나타나도 달 이름이 움직이지 않음).
    return Stack(
      alignment: Alignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: '이전 달',
              onPressed: onPrev,
              icon: Icon(Icons.chevron_left_rounded, color: c.ink),
            ),
            SizedBox(
              width: 128,
              child: Semantics(
                liveRegion: true,
                child: GwSwap(
                  id: month,
                  alignment: Alignment.center,
                  child: Text(
                    '${month.year}년 ${month.month}월',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '다음 달',
              onPressed: onNext,
              icon: Icon(Icons.chevron_right_rounded, color: c.ink),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerRight,
          // 자리는 그대로 두고 220ms에 나타나고 사라진다(숨어 있는 동안은 누를 수도 읽힐 수도 없음)
          child: ExcludeFocus(
            excluding: isThisMonth,
            child: ExcludeSemantics(
              excluding: isThisMonth,
              child: IgnorePointer(
                ignoring: isThisMonth,
                child: AnimatedOpacity(
                  opacity: isThisMonth ? 0 : 1,
                  duration: GwMotion.of(context, GwMotion.reveal),
                  curve: Curves.easeOutCubic,
                  child: TextButton(onPressed: onToday, child: const Text('오늘')),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 달이 바뀌면 새 격자만 옮겨 간 방향 쪽 48에서 밀려 들어오며 나타나고(320ms, 탭 화면 전환과 같은 시간),
/// 나가는 격자는 바로 감춘다. 주 수(4~6줄)가 달라 높이가 변하면 220ms에 따라 바뀐다. 애니메이션 줄이기면 바로 바뀐다.
class _MonthSlide extends StatefulWidget {
  const _MonthSlide({required this.month, required this.child});

  final DateTime month;
  final Widget child;

  @override
  State<_MonthSlide> createState() => _MonthSlideState();
}

class _MonthSlideState extends State<_MonthSlide> {
  /// 1이면 오른쪽에서(다음 달로), -1이면 왼쪽에서(이전 달로) 들어온다
  int _dir = 1;

  @override
  void didUpdateWidget(_MonthSlide old) {
    super.didUpdateWidget(old);
    if (widget.month != old.month) _dir = widget.month.isAfter(old.month) ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) {
    final keyed = KeyedSubtree(key: ValueKey(widget.month), child: widget.child);
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return keyed;
    return AnimatedSize(
      duration: GwMotion.reveal,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.none, // 말풍선이 격자 밖으로 나올 수 있다
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: Curves.easeOutCubic,
        layoutBuilder: (current, previous) => current ?? const SizedBox.shrink(),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: AnimatedBuilder(
            animation: animation,
            builder: (_, c) => Transform.translate(offset: Offset(_dir * 48.0 * (1 - animation.value), 0), child: c),
            child: child,
          ),
        ),
        child: keyed,
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.today,
    required this.selected,
    required this.items,
    required this.onSelect,
    this.fresh,
    this.band,
    this.pulseDay,
    this.footer = const [],
  });

  final DateTime month;
  final DateTime today;
  final DateTime selected;
  final Map<DateTime, List<CalendarItem>> items;
  final ValueChanged<DateTime> onSelect;
  final _Fresh? fresh;
  final _BandView? band;

  /// 띠가 다 걷힌 순간 알약이 커졌다 돌아올 날짜(이번 달 마감일, 없으면 null)
  final int? pulseDay;

  /// 주 아래에 이어 붙는 위젯(범례 등). 말풍선이 이 자리까지 내려올 수 있도록 같은 Stack 안에 둔다.
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final lead = DateTime(month.year, month.month).weekday % 7; // 일요일 시작
    final days = DateTime(month.year, month.month + 1, 0).day;
    final weeks = ((lead + days) / 7).ceil();
    return Column(
      children: [
        Row(
          children: [
            for (final w in _weekdaysSunFirst)
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    w,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.muted),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        // 주(줄)들. 띠는 이 위에 한 장의 CustomPaint로 그리고(칸마다 위젯을 만들지 않음), 말풍선은 마감 칸 위에 얹는다.
        LayoutBuilder(
          builder: (context, cons) {
            final width = cons.maxWidth;
            final colW = width / 7;
            final areaH = weeks * _cellHeight;
            final bubbleDay = band?.bubbleDay;
            final bubbleIndex = bubbleDay == null ? null : lead + bubbleDay - 1;
            return Stack(
                clipBehavior: Clip.none,
                children: [
                  // 오늘~마감 띠는 한 장의 CustomPaint로 그린다
                  if (band?.from != null)
                    Positioned.fill(
                      child: ExcludeSemantics(
                        child: IgnorePointer(
                          child: _BandPaint(
                            lead: lead,
                            from: band?.from,
                            to: band?.to,
                            continues: band?.continues ?? false,
                            on: band?.on ?? false,
                            retract: band?.retract ?? false,
                            cells: band?.cells ?? 0,
                          ),
                        ),
                      ),
                    ),
                  Column(
                    children: [
                      for (var w = 0; w < weeks; w++)
                        Row(
                          children: [
                            for (var i = 0; i < 7; i++)
                              Expanded(
                                child: switch (w * 7 + i - lead + 1) {
                                  final d when d >= 1 && d <= days => _DayCell(
                                    day: DateTime(month.year, month.month, d),
                                    today: today,
                                    selected: selected,
                                    items: items[DateTime(month.year, month.month, d)] ?? const [],
                                    onSelect: onSelect,
                                    fresh: fresh,
                                    pulse: pulseDay == d,
                                  ),
                                  _ => const SizedBox(height: _cellHeight),
                                },
                              ),
                          ],
                        ),
                      ...footer,
                    ],
                  ),
                  if (band != null && bubbleIndex != null)
                    KeyedSubtree(
                      key: ValueKey('bubble-${band!.serial}'),
                      child: _BandBubble(
                      key: const ValueKey('calendar-bubble'),
                      title: band!.bubbleTitle,
                      suffix: band!.bubbleSuffix,
                      semantics: band!.bubbleSemantics,
                      cx: (bubbleIndex % 7 + 0.5) * colW,
                      row: bubbleIndex ~/ 7,
                      todayIndex: today.year == month.year && today.month == month.month ? lead + today.day - 1 : null,
                      areaHeight: areaH,
                      maxWidth: width,
                      on: band!.bubbleOn,
                      onTap: band!.onBubbleTap,
                      onGone: band!.onBubbleGone,
                      ),
                    ),
                ],
            );
          },
        ),
      ],
    );
  }
}

/// 날짜 칸 높이. 위 여백 4 + 날짜 동그라미 32 + 간격 2 + 마감 알약(높이 16, 큰 글자 1.3배에서 약 17.5) 아래 여유.
const _cellHeight = 56.0;

/// 날짜 동그라미 가운데의 칸 안 y (띠의 세로 가운데)
const _dotCenterY = 20.0;

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.today,
    required this.selected,
    required this.items,
    required this.onSelect,
    this.fresh,
    this.pulse = false,
  });

  final DateTime day;
  final DateTime today;
  final DateTime selected;
  final List<CalendarItem> items;
  final ValueChanged<DateTime> onSelect;
  final _Fresh? fresh;

  /// 띠가 다 걷혀 이 칸의 알약이 한 번 커졌다 돌아올 차례인지
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final isSelected = day == selected;
    final isToday = day == today;
    final past = day.isBefore(today);
    // 마감 알약: 저장한 진행 중 공고(저장·준비 중, 신청 시작 표시·신청함 제외)의 마감 줄 수
    final dueCount = items.where((i) => i.saved && !i.start && !i.dim).length;
    final hasOther = items.any((i) => !i.saved);
    final deadlines = items.where((i) => !i.start).length;
    final starts = items.where((i) => i.start).length;
    // 새로 저장한 공고(형광펜이 있는 동안만)
    final freshIds = fresh?.ids ?? const <String>{};
    final freshCount = items.where((i) => !i.start && freshIds.contains(i.notice.noticeId)).length;
    final delayMs = (fresh?.order[day] ?? 0) * _freshGap;
    final freshOn = fresh?.on ?? false;
    // 알약은 이 칸의 저장 공고가 모두 새 것일 때만 커진다(이미 있던 알약이 줄었다 커지지 않게)
    final growDot =
        freshCount > 0 &&
        items.where((i) => i.saved && !i.start && !i.dim).every((i) => freshIds.contains(i.notice.noticeId));
    return Semantics(
      button: true,
      selected: isSelected,
      label:
          '${day.month}월 ${day.day}일 ${weekdayName(day)}요일${isToday ? ', 오늘' : ''}'
          '${deadlines == 0 ? '' : ', 마감 $deadlines건'}'
          '${starts == 0 ? '' : ', 신청 시작 $starts건'}'
          '${isSelected && freshCount > 0 ? ', 새로 저장한 공고 $freshCount건' : ''}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('day-${day.month}-${day.day}'),
        onTap: () => onSelect(day),
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: _cellHeight,
          child: Column(
            children: [
              const SizedBox(height: 4),
              // 고른 날은 point 면, 오늘은 테두리만
              // 색은 220ms에 따라 바뀐다(날짜를 누르면 동그라미가 툭 옮겨 가지 않음)
              AnimatedContainer(
                duration: GwMotion.of(context, GwMotion.color),
                curve: Curves.easeOutCubic,
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isSelected ? c.point : c.point.withValues(alpha: 0),
                  border: Border.all(
                    color: isToday && !isSelected ? c.accent : c.accent.withValues(alpha: 0),
                    width: isToday ? 1.5 : 0,
                  ),
                ),
                child: AnimatedDefaultTextStyle(
                  duration: GwMotion.of(context, GwMotion.color),
                  curve: Curves.easeOutCubic,
                  // 바탕 글꼴(테마)을 이어받는다: AnimatedDefaultTextStyle은 스타일을 합치지 않고 통째로 바꿔 놓는다
                  style: DefaultTextStyle.of(context).style.merge(
                    TextStyle(
                      fontSize: 15,
                      fontWeight: isSelected || isToday ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? c.onPoint : (isToday ? c.accent : (past ? c.muted : c.body)),
                    ),
                  ),
                  child: Text('${day.day}'),
                ),
              ),
              const SizedBox(height: 2),
              // 날짜 아래: 마감 알약(다음 마감은 채움, 나머지는 테두리), 오른쪽에 맞춤 공고 점·신청 시작 표시. 좁으면 줄여 맞춘다.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 3,
                    children: [
                      if (dueCount > 0)
                        // 띠가 다 걷히는 순간 한 번 살짝 커졌다 돌아온다(띠가 알약으로 들어가는 것처럼)
                        _Pulse(
                          on: pulse,
                          child: growDot
                              ? _Grow(
                                  on: freshOn,
                                  delayMs: delayMs,
                                  child: _DuePill(key: const ValueKey('due-pill'), count: dueCount),
                                )
                              : _DuePill(key: const ValueKey('due-pill'), count: dueCount),
                        ),
                      if (hasOther) const _Dot(),
                      if (starts > 0) const _StartMark(),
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

/// 띠·말풍선의 대상 공고 (motion-polish-spec §6.2). [label]은 앱의 D-day 표기('D-3', '오늘 마감'), 지났으면 null.
class _Band {
  const _Band({required this.id, required this.title, required this.label, required this.deadline, required this.hasBand});

  final String id;
  final String title;
  final String? label;
  final DateTime deadline;

  /// 마감이 오늘 이후라 오늘~마감 띠를 긋는지(지났으면 말풍선만)
  final bool hasBand;
}

/// 보이는 달에 그릴 띠(날짜 숫자 기준 [from]~[to])와 말풍선
class _BandView {
  const _BandView({
    required this.from,
    required this.to,
    required this.continues,
    required this.on,
    required this.bubbleDay,
    required this.bubbleTitle,
    required this.bubbleSuffix,
    required this.bubbleSemantics,
    required this.bubbleOn,
    required this.retract,
    required this.serial,
    required this.onBubbleGone,
    required this.onBubbleTap,
  });

  final int? from;
  final int? to;

  /// 마감이 다음 달 이후라 이번 달 끝에서 이어지는지
  final bool continues;
  final bool on;
  final int? bubbleDay;

  /// 말풍선 글: 제목(넘치면 말줄임)과 뒤 글('D-3', 'D-3 · 12월 5일')은 따로 둔다. 뒤 글은 항상 끝까지 보인다.
  final String bubbleTitle;
  final String bubbleSuffix;
  final String bubbleSemantics;
  final bool bubbleOn;

  /// 말풍선이 사라진 뒤 띠가 걷히는 중인지
  final bool retract;
  final int serial;
  final VoidCallback onBubbleGone;
  final VoidCallback onBubbleTap;

  int get cells => from == null ? 0 : to! - from! + 1;
}

/// 오늘~마감 띠 색. 라이트는 형광펜 색 그대로, 다크는 `marker`(라임 28%)가 흐린 올리브로 보여서 라임 42%로 진하게 한다.
/// 다크 카드 바탕 위에서 날짜 숫자(`body`)와 대비 3:1 이상이 남는 한도다(test/motion_polish_test.dart가 검사).
Color calendarBandColor(GwColors c, Brightness brightness) =>
    brightness == Brightness.dark ? c.lime.withValues(alpha: 0.42) : c.marker;

/// 전체 시간 = 칸 수 × 70ms (최소 500ms, 최대 1,400ms)
Duration _bandDuration(int cells) => Duration(milliseconds: (cells * 70).clamp(500, 1400));

/// 마감 알약이 있는 날짜: 저장한 진행 중 공고의 마감 줄이 있는 날(저장·준비 중, 신청 시작 표시·신청함 제외).
Set<int> _dueDays(Map<DateTime, List<CalendarItem>> items, DateTime month) => {
  for (final e in items.entries)
    if (e.key.year == month.year && e.key.month == month.month && e.value.any((i) => i.saved && !i.start && !i.dim))
      e.key.day,
};

/// 오늘~마감 띠. 진행값으로 다시 그린다. 애니메이션 줄이기면 [on]일 때 처음부터 다 그려진다.
/// [retract]이면 띠가 오늘 쪽에서 마감일 날짜 동그라미 쪽으로 걷힌다(1,000ms, easeInOutCubic). 마감 알약은 늘 남는다.
class _BandPaint extends StatelessWidget {
  const _BandPaint({
    required this.lead,
    required this.from,
    required this.to,
    required this.continues,
    required this.on,
    required this.retract,
    required this.cells,
  });

  final int lead;
  final int? from;
  final int? to;
  final bool continues;
  final bool on;
  final bool retract;
  final int cells;

  @override
  Widget build(BuildContext context) {
    final color = calendarBandColor(context.gw, Theme.of(context).brightness);
    Widget paint(double t, double r) => CustomPaint(
      key: const ValueKey('calendar-marks'),
      painter: _BandPainter(
        color: color,
        progress: t,
        retract: r,
        lead: lead,
        from: from,
        to: to,
        continues: continues,
      ),
    );
    if (from == null || MediaQuery.maybeDisableAnimationsOf(context) == true) {
      return paint(from != null && on ? 1 : 0, retract ? 1 : 0);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: on ? 1 : 0),
      duration: _bandDuration(cells),
      curve: Curves.easeOutCubic,
      builder: (_, t, _) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: retract ? 1 : 0),
        duration: _retractTime,
        curve: _retractCurve,
        builder: (_, r, _) => paint(t, r),
      ),
    );
  }
}

const _bandHeight = 28.0;

/// 띠가 줄마다 차지하는 사각형(폭 [width]인 격자 기준). 가로는 날짜 동그라미(지름 32)에 맞춘다: 시작 줄은 시작 날짜 동그라미의
/// 왼쪽 끝, 끝 줄은 끝 날짜 동그라미의 오른쪽 끝, 주가 바뀌어 이어지는 줄은 그 줄 첫·마지막 날짜 동그라미 끝까지.
/// 세로는 날짜 숫자 가운데(동그라미 가운데)에 맞춘다.
@visibleForTesting
List<Rect> calendarBandRects(double width, int lead, int from, int to) {
  final colW = width / 7;
  final a = lead + from - 1;
  final b = lead + to - 1;
  return [
    for (var row = a ~/ 7; row <= b ~/ 7; row++)
      Rect.fromLTRB(
        ((row == a ~/ 7 ? a % 7 : 0) + 0.5) * colW - 16,
        row * _cellHeight + _dotCenterY - _bandHeight / 2,
        ((row == b ~/ 7 ? b % 7 : 6) + 0.5) * colW + 16,
        row * _cellHeight + _dotCenterY + _bandHeight / 2,
      ),
  ];
}

class _BandPainter extends CustomPainter {
  _BandPainter({
    required this.color,
    required this.progress,
    required this.retract,
    required this.lead,
    required this.from,
    required this.to,
    required this.continues,
  });

  final Color color;
  final double progress;
  final double retract;
  final int lead;
  final int? from;
  final int? to;
  final bool continues;

  static const _height = _bandHeight;
  static const _radius = Radius.circular(14);

  @override
  void paint(Canvas canvas, Size size) {
    // 같은 색이 겹쳐도 진해지지 않게 한 Path로 모아 한 번 칠한다(nonZero 채움은 겹침을 합친다)
    final path = Path();
    final fade = <(RRect, Rect)>[];
    final from = this.from;
    final to = this.to;
    if (from != null && to != null && progress > 0 && retract < 1) {
      final a = lead + from - 1;
      final b = lead + to - 1;
      final firstRow = a ~/ 7;
      final lastRow = b ~/ 7;
      final total = b - a + 1;
      final revealed = progress * total;
      final hidden = retract * total; // 걷힌 칸 수(오늘 쪽부터)
      final full0 = calendarBandRects(size.width, lead, from, to);
      var offset = 0;
      var firstDrawn = false;
      for (var row = firstRow; row <= lastRow; row++) {
        final c0 = row == firstRow ? a % 7 : 0;
        final c1 = row == lastRow ? b % 7 : 6;
        final len = c1 - c0 + 1;
        final visStart = (math.max(hidden, offset.toDouble()) - offset).clamp(0.0, len.toDouble());
        final visEnd = (math.min(revealed, (offset + len).toDouble()) - offset).clamp(0.0, len.toDouble());
        offset += len;
        if (visEnd <= visStart) continue;
        final startsHere = row == firstRow;
        final endsHere = row == lastRow;
        final full = full0[row - firstRow];
        final width = full.right - full.left;
        final rect = Rect.fromLTRB(
          full.left + width * visStart / len,
          full.top,
          full.left + width * visEnd / len,
          full.top + _height,
        );
        // 걷히는 앞쪽 끝도 둥글게 한다
        final roundStart = (startsHere && retract <= 0) || (retract > 0 && !firstDrawn);
        firstDrawn = true;
        final roundEnd = endsHere && !continues;
        final rrect = RRect.fromRectAndCorners(
          rect,
          topLeft: roundStart ? _radius : Radius.zero,
          bottomLeft: roundStart ? _radius : Radius.zero,
          topRight: roundEnd ? _radius : Radius.zero,
          bottomRight: roundEnd ? _radius : Radius.zero,
        );
        if (endsHere && continues) {
          fade.add((rrect, Rect.fromLTRB(full.right - 8, full.top, full.right, full.top + _height)));
        } else {
          path.addRRect(rrect);
        }
      }
    }
    canvas.drawPath(path, Paint()..color = color);
    for (final (rrect, shaderRect) in fade) {
      // 이어진다는 표시: 끝 8만큼 점점 흐려진다
      canvas.drawRRect(
        rrect,
        Paint()..shader = LinearGradient(colors: [color, color.withValues(alpha: 0)]).createShader(shaderRect),
      );
    }
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      old.progress != progress ||
      old.retract != retract ||
      old.color != color ||
      old.lead != lead ||
      old.from != from ||
      old.to != to ||
      old.continues != continues;
}

/// 말풍선이 사라진 뒤 띠가 걷히는 시간과 곡선
const _retractTime = Duration(milliseconds: 1000);
const _retractCurve = Curves.easeInOutCubic;

/// 띠가 다 걷히는 순간 마감 알약이 1 → 1.15 → 1로 한 번 커졌다 돌아온다(300ms, 커질 때 easeOutCubic·돌아올 때 easeInCubic).
/// [on]이 꺼져 있다가 켜질 때 한 번만 재생한다.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));

  @override
  void didUpdateWidget(_Pulse old) {
    super.didUpdateWidget(old);
    if (!old.on && widget.on) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) {
        final t = _c.value;
        final scale = t < 0.5
            ? 1 + 0.15 * Curves.easeOutCubic.transform(t / 0.5)
            : 1.15 - 0.15 * Curves.easeInCubic.transform((t - 0.5) / 0.5);
        return Transform.scale(scale: scale, child: child);
      },
    );
  }
}

/// 마감 칸 위 라임 말풍선 '{제목} D-{n}'. '…' 0.6초 → 꼬리 쪽에서 톡 0.45초 → 4초 보임 → 0.45초 흐려지며 사라짐.
/// 누르면 [onTap]. 애니메이션 줄이기면 '…' 없이 바로 보이고 4초 뒤 바로 사라진다.
class _BandBubble extends StatefulWidget {
  const _BandBubble({
    super.key,
    required this.title,
    required this.suffix,
    required this.semantics,
    required this.cx,
    required this.row,
    required this.todayIndex,
    required this.areaHeight,
    required this.maxWidth,
    required this.on,
    required this.onTap,
    required this.onGone,
  });

  final String title;
  final String suffix;
  final String semantics;

  /// 마감 칸 가운데 x
  final double cx;
  final int row;

  /// 보이는 달에서 오늘 칸의 순번(첫 칸 0). 오늘이 이 달이 아니면 null.
  final int? todayIndex;

  /// 주(줄)들의 전체 높이. 말풍선을 달력 아래에 둘 때의 위치.
  final double areaHeight;

  final double maxWidth;
  final bool on;
  final VoidCallback onTap;

  /// 말풍선이 사라졌을 때(시간이 다 되었거나 눌렀을 때)
  final VoidCallback onGone;

  @override
  State<_BandBubble> createState() => _BandBubbleState();
}

const _typingMs = 600.0;
const _popMs = 450.0;
const _holdMs = 4000.0;
const _fadeMs = 450.0;
const _bubbleTotal = _typingMs + _popMs + _holdMs + _fadeMs;

class _BandBubbleState extends State<_BandBubble> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 5500));
  Timer? _stillTimer;
  bool _started = false;
  bool _gone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeStart();
  }

  @override
  void didUpdateWidget(_BandBubble old) {
    super.didUpdateWidget(old);
    _maybeStart();
  }

  void _maybeStart() {
    if (!widget.on || _started) return;
    _started = true;
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      // 움직임 없이 바로 보이고, 4초 뒤 바로 사라진다
      _stillTimer = Timer(const Duration(milliseconds: 4000), () {
        if (!mounted) return;
        setState(() => _gone = true);
        widget.onGone();
      });
    } else {
      _c.forward(from: 0).whenComplete(() {
        if (!mounted || _gone) return;
        setState(() => _gone = true);
        widget.onGone();
      });
    }
  }

  @override
  void dispose() {
    _stillTimer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.on || _gone) return const SizedBox.shrink();
    final c = context.gw;
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final style = TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.limeInk);
    TextPainter measure(String text) => TextPainter(
      // 화면의 Text와 같은 높이가 되도록 기본 글자 스타일(줄 높이 포함)에 얹어 잰다
      text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final titleP = measure(widget.title);
    final suffixW = widget.suffix.isEmpty ? 0.0 : measure(widget.suffix).width;
    final bw = math.min(widget.maxWidth, titleP.width + suffixW + 28).toDouble();
    final dx = (widget.cx - bw / 2).clamp(0.0, widget.maxWidth - bw).toDouble();
    final tailX = (widget.cx - dx).clamp(14.0, math.max(14.0, bw - 14)).toDouble();
    // 기본은 마감 칸 위(꼬리 아래로). 맨 위 줄이거나 위에 두면 오늘이 든 주(줄 전체)를 가리면 칸 아래(꼬리 위로),
    // 아래도 그 주를 가리면 달력 아래(주들 밖). 꼬리 끝은 칸 경계에 닿아 마감 칸을 덮지 않는다.
    // 제목 길이(말풍선 폭)와 상관없이 같은 자리가 되도록 가로 위치는 보지 않고 줄만 본다.
    final bubbleH = titleP.height + 16 + 7;
    final rowTop = widget.row * _cellHeight;
    final todayIndex = widget.todayIndex;
    bool coversToday(double top) {
      if (todayIndex == null) return false;
      final weekTop = todayIndex ~/ 7 * _cellHeight;
      return top < weekTop + _cellHeight && top + bubbleH > weekTop;
    }

    final aboveTop = rowTop - bubbleH;
    final belowTop = rowTop + _cellHeight;
    final below = widget.row == 0 || coversToday(aboveTop);
    final top = !below ? aboveTop : (coversToday(belowTop) ? widget.areaHeight : belowTop);
    final alignment = Alignment(bw <= 0 ? 0 : tailX / bw * 2 - 1, below ? -1 : 1);
    final tail = CustomPaint(
      size: Size(bw, 7),
      painter: _TailPainter(color: c.lime, x: tailX, up: below),
    );
    // 제목만 말줄임하고 D-day·날짜는 끝까지 보인다
    final body = Container(
      width: bw,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(color: c.lime, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Flexible(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
          if (widget.suffix.isNotEmpty) Text(widget.suffix, maxLines: 1, style: style),
        ],
      ),
    );
    final bubble = Column(mainAxisSize: MainAxisSize.min, children: below ? [tail, body] : [body, tail]);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final ms = still ? _bubbleTotal : _c.value * 5500;
        final typing = still ? 0.0 : gwTypingOpacity(ms);
        final pop = still ? 1.0 : gwSpan(ms, _typingMs, _popMs);
        final fade = still ? 0.0 : Curves.easeOut.transform(gwSpan(ms, _typingMs + _popMs + _holdMs, _fadeMs));
        return Positioned(
          left: dx,
          top: top,
          child: Opacity(
            opacity: 1 - fade,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                widget.onTap();
                if (!_gone) {
                  setState(() => _gone = true);
                  widget.onGone();
                }
              },
              child: Stack(
                alignment: alignment,
                children: [
                  Semantics(
                    liveRegion: true,
                    label: widget.semantics,
                    excludeSemantics: true,
                    child: gwPopIn(pop, bubble, alignment: alignment),
                  ),
                  if (typing > 0)
                    Opacity(
                      opacity: typing,
                      child: GwTypingBubble(t: ms, color: c.lime),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 말풍선 꼬리(작은 삼각형). [up]이면 위쪽을 가리킨다.
class _TailPainter extends CustomPainter {
  _TailPainter({required this.color, required this.x, required this.up});

  final Color color;
  final double x;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final path = up
        ? (Path()
            ..moveTo(x - 6, size.height)
            ..lineTo(x, 0)
            ..lineTo(x + 6, size.height)
            ..close())
        : (Path()
            ..moveTo(x - 6, 0)
            ..lineTo(x, size.height)
            ..lineTo(x + 6, 0)
            ..close());
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TailPainter old) => old.color != color || old.x != x || old.up != up;
}

/// 새로 저장한 공고의 형광펜 정보. 칸 순서대로 80ms 간격으로 긋는다.
class _Fresh {
  const _Fresh({required this.ids, required this.on, required this.order});

  final Set<String> ids;

  /// 긋기를 시작했는지
  final bool on;

  /// 형광펜이 있는 날 → 순번
  final Map<DateTime, int> order;
}

const _freshGap = 80;

/// 형광펜: [shape] 사각형을 왼쪽에서 오른쪽으로 칠한다(700ms, easeOutCubic, 지연 [delayMs]).
/// [on]이 되기 전에는 그리지 않고, 애니메이션 줄이기면 [on]일 때 처음부터 다 그려진다.
/// 색은 테마의 형광펜 색(다크는 투명한 라임). [active]가 아니면 그리지 않고 [child]만 보인다.
class _Sweep extends StatelessWidget {
  const _Sweep({
    required this.active,
    required this.on,
    required this.delayMs,
    required this.shape,
    required this.child,
    this.markKey,
  });

  final bool active;
  final bool on;
  final int delayMs;
  final Rect Function(Size size) shape;
  final Widget child;
  final Key? markKey;

  @override
  Widget build(BuildContext context) {
    if (!active) return child;
    final color = context.gw.marker;
    Widget paint(double t, Widget? c) => CustomPaint(
      key: markKey,
      painter: _SweepPainter(color, t, shape),
      child: c,
    );
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return paint(on ? 1 : 0, child);
    final total = 700 + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: on ? 1 : 0),
      duration: Duration(milliseconds: total),
      curve: Interval(delayMs / total, 1, curve: Curves.easeOutCubic),
      builder: (_, t, c) => paint(t, c),
      child: child,
    );
  }
}

class _SweepPainter extends CustomPainter {
  _SweepPainter(this.color, this.progress, this.shape);

  final Color color;
  final double progress;
  final Rect Function(Size size) shape;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final r = shape(size);
    canvas.drawRect(Rect.fromLTWH(r.left, r.top, r.width * progress, r.height), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SweepPainter old) => old.progress != progress || old.color != color;
}

/// 저장 점이 0 → 1배로 커진다(220ms). [on]이 되기 전에는 보이지 않는다.
class _Grow extends StatelessWidget {
  const _Grow({required this.on, required this.delayMs, required this.child});

  final bool on;
  final int delayMs;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return on ? child : const SizedBox(width: 6, height: 6);
    final total = 220 + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: on ? 1 : 0),
      duration: Duration(milliseconds: total),
      curve: Interval(delayMs / total, 1, curve: Curves.easeOutCubic),
      builder: (_, t, c) => Transform.scale(scale: t, child: c),
      child: child,
    );
  }
}

/// 맞춤 공고는 테두리 점(accent). 저장한 공고의 마감은 점이 아니라 [_DuePill]로 보인다.
class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Container(
      key: const ValueKey('dot-related'),
      width: 6,
      height: 6,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.accent, width: 1.5)),
    );
  }
}

/// 마감 알약: 저장한 진행 중 공고의 마감일 칸 날짜 아래. 그날 공고가 1개면 '마감', 2개 이상이면 '마감 N'.
/// 모두 같은 모양: 라임 채움, 글자 limeInk. 높이 16 이상, 좌우 5, 반지름 8, 11/700.
class _DuePill extends StatelessWidget {
  const _DuePill({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Container(
      constraints: const BoxConstraints(minHeight: 16),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.lime, borderRadius: BorderRadius.circular(8)),
      child: Text(
        count > 1 ? '마감 $count' : '마감',
        maxLines: 1,
        style: TextStyle(
          fontSize: 11,
          height: 1.0, // 큰 글자 1.3배에서도 칸(56) 안에 들어가도록 줄 간격을 붙인다
          fontWeight: FontWeight.w700,
          color: c.limeInk,
        ),
      ),
    );
  }
}

/// 지원 건의 신청 시작일 표시(D-052). 마감 점(동그라미)과 모양이 다른 마름모.
class _StartMark extends StatelessWidget {
  const _StartMark();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('mark-start'),
      width: 6,
      height: 6,
      child: Center(
        child: Transform.rotate(
          angle: 0.785398, // 45도
          child: Container(width: 4.2, height: 4.2, color: context.gw.accent),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 12, color: context.gw.muted);
    Widget entry(Widget mark, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [mark, const SizedBox(width: 6), Text(label, style: style)],
    );
    // 큰 글자에서 한 줄에 다 안 들어가면 다음 줄로 넘긴다
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 4,
      children: [
        entry(const _DuePill(count: 1), '저장한 공고 마감일'),
        entry(const _Dot(), '맞춤 공고'),
        entry(const _StartMark(), '신청 시작'),
      ],
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    super.key,
    required this.item,
    required this.category,
    required this.today,
    required this.onTap,
    this.freshDelayMs,
    this.freshOn = false,
  });

  final CalendarItem item;
  final String category;
  final DateTime today;
  final VoidCallback onTap;

  /// 새로 저장한 공고면 마감 글자 형광펜의 지연(ms). 아니면 null
  final int? freshDelayMs;
  final bool freshOn;

  /// 지원 건 줄의 메타: 신청 시작 줄은 '신청 시작 · 시각', 마감 줄은 남은 날(모든 화면 같은 문구)
  List<String> _lead(DateInfo? deadline) {
    final view = item.view;
    if (item.startAt case final s?) return ['신청 시작', if (s.hasTime) s.time!];
    if (view != null) return [view.remaining];
    final left = daysLeftLabel(item.notice, today) ?? '마감'; // 지났거나 모집이 끝난 공고
    // 오늘 마감에 시각이 있으면 '오늘 10:00 마감' 한 덩어리(11/30 팀장: '마감'이 한 줄에 두 번 겹침)
    if (left == '오늘 마감' && deadline != null && deadline.hasTime) return ['오늘 ${deadline.time} 마감'];
    return [left, if (deadline != null && deadline.hasTime) '${deadline.time} 마감'];
  }

  @override
  Widget build(BuildContext context) {
    final n = item.notice;
    final deadline = n.applicationDeadline;
    final c = context.gw;
    final urgent = !item.dim && !item.start && (daysLeft(n, today) ?? 99) <= urgentDays;
    final status = item.view == null ? item.recommendation?.eligibilityStatus : null;
    final stateLabel = item.start ? '신청 시작' : item.view?.stateLabel;
    final todoLeft = item.start ? null : todoLeftText(ApplicationCaseScope.maybeOf(context), n.noticeId, item.view);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: _RowMark(item: item)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedDefaultTextStyle(
                    duration: GwMotion.of(context, GwMotion.color),
                    curve: Curves.easeOutCubic,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DefaultTextStyle.of(context).style.merge(
                      TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: item.dim ? c.muted : c.body,
                        height: 1.4,
                      ),
                    ),
                    child: Text(keepTitle(n.title)),
                  ),
                  const SizedBox(height: 2),
                  // 남은 날과 시각을 앞에 굵게, 분류와 상태는 뒤에 흐리게 (ui-style §7 메타 줄)
                  Text.rich(
                    TextSpan(
                      children: [
                        if (freshDelayMs case final delay?)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.baseline,
                            baseline: TextBaseline.alphabetic,
                            child: _Sweep(
                              markKey: ValueKey('fresh-row-${n.noticeId}'),
                              active: true,
                              on: freshOn,
                              delayMs: delay,
                              shape: (s) => Rect.fromLTWH(0, s.height * 0.42, s.width, s.height * 0.58),
                              child: Text(
                                _lead(deadline).join(' · '),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: urgent ? c.urgent : c.sub,
                                ),
                              ),
                            ),
                          )
                        else
                          TextSpan(
                            text: _lead(deadline).join(' · '),
                            style: TextStyle(fontWeight: FontWeight.w600, color: urgent ? c.urgent : c.sub),
                          ),
                        TextSpan(text: ' · ${keepTogether(category)}'),
                        if (status != null && status != 'met') TextSpan(text: ' · ${eligibilityShort(status)}'),
                      ],
                    ),
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                  GwReveal(
                    child: todoLeft == null
                        ? null
                        : GwSwap(
                            id: todoLeft,
                            child: Text(
                              todoLeft,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.accent),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            // 상태 알약이 바뀌면(상세에서 저장·신청하고 돌아옴) 같은 자리에서 서로 흐려진다.
            // 저장 여부는 왼쪽 표시([_RowMark])가 보여 주므로 여기에는 상태 알약만 둔다
            GwSwap(
              id: stateLabel,
              child: stateLabel != null
                  ? Padding(
                      padding: const EdgeInsets.only(left: 10, top: 2),
                      child: Pill(stateLabel, tone: item.start ? PillTone.chip : caseStateTone(stateLabel)),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

/// 고른 날 목록 줄 왼쪽 표시(26 칸). 달력 칸의 표시와 같은 약속으로 저장한 공고가 한눈에 보이게 한다(12/11 팀장).
/// - 저장한 공고(진행 중·신청 시작 줄): 라임 면 + `limeInk` 채운 책갈피. 달력 칸의 '마감' 알약과 같은 색
/// - 신청함(흐린 줄): `neutral` 면 + `muted` 책갈피(저장은 했지만 끝난 건)
/// - 맞춤 공고: 범례·달력 칸과 같은 `accent` 테두리 점
class _RowMark extends StatelessWidget {
  const _RowMark({required this.item});

  final CalendarItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    if (!item.saved) {
      return SizedBox.square(
        key: const ValueKey('row-mark-related'),
        dimension: 26,
        child: Center(
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.accent, width: 1.5)),
          ),
        ),
      );
    }
    final (face, ink) = item.dim ? (c.neutral, c.muted) : (c.lime, c.limeInk);
    // 신청함이 되면 같은 자리에서 색만 바뀐다
    return AnimatedContainer(
      key: const ValueKey('row-mark-saved'),
      duration: GwMotion.of(context, GwMotion.color),
      curve: Curves.easeOutCubic,
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: face, borderRadius: BorderRadius.circular(8)),
      child: GwIcon(GwGlyph.saved, filled: true, size: 16, color: ink, semanticLabel: '저장한 공고'),
    );
  }
}
