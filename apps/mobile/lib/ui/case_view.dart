import '../data/application_case.dart';
import '../data/models.dart';

/// 지원 건의 상태 이름·다음 할 일·남은 날 (care-loop-impl-spec §3, D-052).
///
/// 홈·달력·저장함·리포트·상세 분석은 이 결과 문자열만 쓴다. 화면에서 남은 날·상태 문구를 따로 만들지 않는다.
class CaseView {
  const CaseView({required this.stateLabel, required this.next, required this.items, required this.remaining, required this.ended});

  /// '저장' '준비 중' '신청함' '이번엔 안 함' '마감 지남' '모집 끝남' '원문에서 삭제됨'. 지원 건이 아니면 null.
  final String? stateLabel;

  /// 다음 할 일 하나. 끝난 상태면 null.
  final CaseItem? next;

  /// 리포트 카드에 보일 전체 순서. 끝난 상태면 빈 목록.
  final List<CaseItem> items;

  /// 남은 날 문구.
  final String remaining;

  /// applied·skipped·missed·closed·removed.
  final bool ended;
}

class CaseItem {
  const CaseItem({required this.text, required this.kind, this.evidence, this.url});

  final String text;

  /// '확인' 또는 '행동'.
  final String kind;

  /// 근거 문구(원문 문구 또는 공고 날짜의 evidence). 앱 안내 항목은 null.
  final String? evidence;
  final String? url;

  @override
  bool operator ==(Object other) =>
      other is CaseItem && other.text == text && other.kind == kind && other.evidence == evidence && other.url == url;

  @override
  int get hashCode => Object.hash(text, kind, evidence, url);

  @override
  String toString() => 'CaseItem($text)';
}

/// '남은 할 일 N개' (report-reminder-spec §5.1). 진행 중 지원 건이고 상세 분석에서 받은 할 일이 남았을 때만, 아니면 null.
/// 저장함·달력·브리핑·리포트 '내 지원' 카드가 같은 문구를 쓴다.
String? todoLeftText(ApplicationCaseStore? store, String noticeId, CaseView? view) {
  if (store == null || view == null || view.ended || view.stateLabel == null) return null;
  final left = store.todoRemaining(noticeId);
  return left == null || left <= 0 ? null : '남은 할 일 $left개';
}

/// 리포트를 열어 지금 마감을 이미 본 마감 변경인가 (저장함·홈·브리핑 공통, D-052).
bool changeSeenFor(SavedEntry e, ApplicationCase? kase) =>
    kase != null && kase.seenDeadline == deadlineKey(e.notice.applicationDeadline);

/// 진행 중 지원 건(저장·준비 중)이고 신청 시작일이 오늘인가.
bool startsToday(SavedEntry e, ApplicationCase? kase, DateTime now) {
  final start = kase?.applicationStart;
  if (kase == null || start == null || isEnded(effectiveState(kase, e.notice, now))) return false;
  return start.day.year == now.year && start.day.month == now.month && start.day.day == now.day;
}

/// 지원 건 상태(기록이 아직 없으면 '저장'으로 본다).
CaseState stateOfSaved(SavedEntry e, ApplicationCase? kase, DateTime now) => effectiveState(
  kase ?? ApplicationCase(noticeId: e.notice.noticeId, state: CaseState.saved, changedAt: e.saved.savedAt),
  e.notice,
  now,
);

/// 지원 건 상태 이름(모든 화면 공통)
const stateLabels = {
  CaseState.saved: '저장',
  CaseState.preparing: '준비 중',
  CaseState.applied: '신청함',
  CaseState.skipped: '이번엔 안 함',
  CaseState.missed: '마감 지남',
  CaseState.closed: '모집 끝남',
  // 학교 공지·교외 공고 모두에 맞게 '원문'(ux-feedback-1201-spec §D, 모든 화면 같은 문구 D-052)
  CaseState.removed: '원문에서 삭제됨',
};

/// 신청 시작·신청 사이트는 목록 요약에 없어 지원 건에 복사해 둔 값([ApplicationCase.applicationStart]·
/// [ApplicationCase.applyUrl])만 읽는다. 아직 못 받았으면 신청 시작 항목이 없고 신청 경로는 원문으로 간다.
CaseView caseView(NoticeSummary n, ApplicationCase? c, {required DateTime now}) {
  final applicationStart = c?.applicationStart;
  final applyUrl = c?.applyUrl;
  final state = c == null ? null : effectiveState(c, n, now);
  final ended = state != null && isEnded(state);
  final remaining = remainingText(n, now);
  if (ended) {
    return CaseView(stateLabel: stateLabels[state], next: null, items: const [], remaining: remaining, ended: true);
  }

  final needsCheck = c?.eligibilityStatus == 'needs_check';
  const check = CaseItem(text: '지원 조건 직접 확인', kind: '확인', evidence: '서버 판정');
  final items = <CaseItem>[
    if (applicationStart != null && _startsLater(applicationStart, now))
      CaseItem(text: '${_monthDay(applicationStart)} 신청 시작', kind: '확인', evidence: applicationStart.evidence),
    if (needsCheck && state == CaseState.saved) check,
    _route(n, applyUrl),
    if (needsCheck && state == CaseState.preparing) check,
  ];
  final next = items.first;
  final deadline = n.applicationDeadline;
  if (deadline != null) {
    items.add(CaseItem(text: '${_monthDay(deadline)} 마감', kind: '확인', evidence: deadline.evidence));
  }
  return CaseView(
    stateLabel: state == null ? null : stateLabels[state],
    next: next,
    items: List.unmodifiable(items),
    remaining: remaining,
    ended: false,
  );
}

CaseItem _route(NoticeSummary n, String? applyUrl) {
  if (applyUrl != null) return CaseItem(text: '신청 사이트에서 신청', kind: '행동', url: applyUrl);
  if (n.sourceUrl != null) return CaseItem(text: '원문에서 신청 방법 확인', kind: '행동', url: n.sourceUrl);
  return const CaseItem(text: '받은 알림톡에서 신청 방법 확인', kind: '행동');
}

/// 신청 시작이 지금보다 뒤인가. 시각·시간대가 있으면 그 시각, 아니면 날짜로(그 날 0시부터 시작으로 본다).
bool _startsLater(DateInfo start, DateTime now) {
  final at = deadlineInstant(start);
  if (at != null) return now.toUtc().isBefore(at);
  return _today(now).isBefore(DateTime(start.day.year, start.day.month, start.day.day));
}

DateTime _today(DateTime now) => DateTime(now.year, now.month, now.day);

/// 'M월 D일' + 시각이 있으면 ' HH:MM'.
String _monthDay(DateInfo d) => '${d.day.month}월 ${d.day.day}일${d.hasTime ? ' ${d.time}' : ''}';

/// 남은 날 문구 (care-loop-impl-spec §3.3).
String remainingText(NoticeSummary n, DateTime now) {
  if (n.lifecycleStatus == 'removed') return stateLabels[CaseState.removed]!;
  if (n.lifecycleStatus == 'closed') return '모집 끝남';
  final d = n.applicationDeadline;
  if (d == null) return '마감일 미상';
  if (deadlinePassed(d, now)) return '마감 지남';
  final days = DateTime(d.day.year, d.day.month, d.day.day).difference(_today(now)).inDays;
  // 시각을 모르면 '오늘 마감'만(11/30 팀장: '시각 미상'은 빈칸 처리가 드러남). 시각 확인은 지금 할 일 카드의 '다음:'이 안내
  if (days == 0) return d.hasTime ? '오늘 ${d.time} 마감' : '오늘 마감';
  if (days == 1 && deadlineInstant(d) != null && d.time!.compareTo('12:00') < 0) return '내일 ${d.time} 마감';
  return 'D-$days · ${_monthDay(d)} 마감';
}
