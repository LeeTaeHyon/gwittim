import '../data/application_case.dart';
import '../data/models.dart';
import 'briefing_data.dart';
import 'case_view.dart';
import 'format.dart';

// 홈 구성 (D-067): 지금 할 일 → 이번 주 맞춤 기회(커버 카드) → 새 맞춤 공고 → 그 밖의 맞춤 공고.
// 같은 공고는 홈에 한 번만 나온다(위 구역이 먼저 가져간다). 화면과 떼어 둔 계산이다.
// 점수는 쓰지 않고 서버가 준 추천 순서만 쓴다.

// ── 조정할 수 있는 값 (home-v2-spec §9) ──

/// 가로 목록(이번 주 맞춤 기회) 최대 장 수
const homeWeekMax = 10;

/// 새 맞춤 공고 줄 수
const homeFreshRows = 3;

/// 그 밖의 맞춤 공고 줄 수
const homeLaterRows = 3;

/// '그 외 챙기는 공고' 펼침 최대 줄 수
const homeCaseMoreMax = 5;

/// 커버 카드의 커버 높이·카드 폭
const homeCoverHeight = 118.0;
const homeCoverWidth = 236.0; // 11/30: 1.5장 보이게(214 → 236)

/// 가로 목록의 커버 카드 사이
const homeCoverGap = 12.0;

/// 7일 안 마감이 없을 때 '다음 마감'을 찾는 범위(일)
const homeNextDays = 14;

/// 홈 한 줄
class HomeRow {
  const HomeRow({
    required this.notice,
    this.recommendation,
    this.saved,
    this.majorPick = false,
    this.fresh = false,
    this.view,
    this.changeSeen = false,
  });

  final NoticeSummary notice;

  /// 추천 정보. 저장만 한 공고(추천 목록에 없음)면 null
  final Recommendation? recommendation;

  /// 저장 정보. 저장한 공고면 있다.
  final SavedEntry? saved;

  /// 졸업생 진로 추천 (D-021)
  final bool majorPick;

  /// 최근 3일 안에 게시된 관련 공고 (맞춤 추천일 때만)
  final bool fresh;

  /// 지원 건 문구(상태 이름·다음 할 일·남은 날, D-052). 지원 건 기록을 쓰는 홈에서 저장한 공고만.
  final CaseView? view;

  /// 리포트를 열어 이미 본 마감 변경
  final bool changeSeen;

  String get id => notice.noticeId;

  /// 저장한 뒤 마감이 바뀐 공고(리포트에서 이미 본 변경은 뺀다)
  bool get deadlineChanged => (saved?.deadlineChanged ?? false) && !changeSeen;
}

/// 홈 브리핑 한 줄의 숫자 (§4.1). [TodayNews]의 목록 길이에서만 만든다(브리핑 머리 숫자와 같음, D-051).
class HomeNudge {
  const HomeNudge({this.dueToday = 0, this.startToday = 0, this.changed = 0, this.fresh = 0});

  /// 오늘 마감(전체 현황): [TodayNews.dueToday] 길이. 앱을 다시 열어도 줄지 않는다.
  final int dueToday;

  /// 신청 시작: 저장한 공고(지원 건) 중 저장·준비 중이고 신청 시작일이 오늘인 것 (팀장 결정 2026-11-23)
  final int startToday;

  /// 저장한 뒤 마감이 바뀐 모집 중 공고 (브리핑 '마감 변경'과 같은 규칙, 리포트에서 본 것은 뺌)
  final int changed;

  /// 최근 3일 안에 게시된 관련 공고 전체 (브리핑 '새 공고'와 같은 규칙)
  final int fresh;

  /// 새 소식(새로 안내할 것): 마감 변경 + 신청 시작 + 새 맞춤 공고
  int get news => changed + startToday + fresh;
}

/// 홈 한 줄과 브리핑이 함께 쓰는 '오늘의 소식' 네 목록 (D-051, ux-feedback-1201-spec §C.3).
/// [buildHomeSections]가 한 번만 만들고, 홈 한 줄은 길이만, 브리핑은 이 목록을 그대로 쓴다.
/// 정의는 D-067 홈 기준이다. 하루 1번 강조 빼기는 하지 않는다(앱을 다시 열어도 수가 줄지 않음).
class TodayNews {
  const TodayNews({
    this.dueToday = const [],
    this.startToday = const [],
    this.changed = const [],
    this.fresh = const [],
  });

  /// 오늘 마감: '지금 할 일'(진행 중 지원 건)과 '이번 주 맞춤 기회'(관련 공고, 최신 모드는 목록 전체, 졸업생 진로 추천 포함)
  /// 중 오늘 마감인 것. 저장한 공고 먼저 → 추천 순서, 같은 공고는 한 번. 끝난 지원 건(신청함·안 함·마감 지남 등)과
  /// 마감일 없는 공고는 없다. 날짜 기준이다(저장한 공고는 마감 시각이 지나면 '마감 지남'으로 빠짐).
  final List<HomeRow> dueToday;

  /// 신청 시작: 저장한 공고(지원 건) 중 저장·준비 중이고 신청 시작일이 오늘인 것 (D-052)
  final List<SavedEntry> startToday;

  /// 마감 변경: 저장한 뒤 마감이 바뀐 모집 중 공고 중 리포트에서 아직 보지 않은 것 (D-052)
  final List<SavedEntry> changed;

  /// 새 공고: 최근 [freshDays]일 안에 게시된 관련 공고 전체 (맞춤 추천일 때만, 서버 추천 순서)
  final List<RecommendationEntry> fresh;

  HomeNudge get nudge =>
      HomeNudge(dueToday: dueToday.length, startToday: startToday.length, changed: changed.length, fresh: fresh.length);
}

class HomeSections {
  const HomeSections({
    required this.personalized,
    this.now = const [],
    this.week = const [],
    this.next,
    this.fresh = const [],
    this.later = const [],
    this.news = const TodayNews(),
    this.endedIds = const {},
    this.weekTop,
  });

  /// 맞춤 추천인지. 아니면 최신 모드다.
  final bool personalized;

  /// 지금 할 일 후보 전체(저장·준비 중인 지원 건, §5.1 순서). 첫 번째가 카드에 오르고 나머지는 '그 외'.
  final List<HomeRow> now;

  /// 이번 주 맞춤 기회 후보 전체(7일 안, 마감 가까운 순). 보이는 것은 [weekShown].
  final List<HomeRow> week;

  /// 7일 안이 없을 때 8~14일 안 가장 가까운 1건
  final HomeRow? next;

  /// 새 맞춤 공고 구역 줄
  final List<HomeRow> fresh;

  /// 그 밖의 맞춤 공고 구역 줄
  final List<HomeRow> later;

  /// 오늘의 소식 네 목록 (홈 한 줄·브리핑 공용)
  final TodayNews news;

  /// 끝난 지원 건(신청함·이번엔 안 함·마감 지남·모집 끝남·삭제됨)의 공고 ID. 홈과 브리핑 어디에도 내지 않는다.
  final Set<String> endedIds;

  /// 브리핑 한 줄의 숫자
  HomeNudge get nudge => news.nudge;

  /// 가로 목록에 보이는 커버 카드
  List<HomeRow> get weekShown => week.take(homeWeekMax).toList();

  /// 가로 목록 끝의 '공고 탭에서 더 보기' 카드가 있는지
  bool get weekHasMore => week.length > homeWeekMax;

  /// 가로 목록에 보이는 것 중 추천 순서가 가장 앞선 1건. 저장한 공고가 없을 때 첫 할 일 카드에 오른다
  /// (D-082, 12/11 마감 순 → 추천 순)
  final HomeRow? weekTop;

  /// 지금 할 일 카드에 오르는 1건
  HomeRow? get nowFirst => now.firstOrNull;

  /// 홈에 나온 공고 ID (지금 할 일 전체, 가로 목록, 다음 마감, 새 맞춤 공고, 그 밖의 맞춤 공고)
  List<String> get rowIds => [
    for (final r in [...now, ...weekShown, ?next, ...fresh, ...later]) r.id,
  ];

  /// 이번 주·다음 마감이 모두 비어 문구 카드를 보이는지
  bool get weekEmpty => week.isEmpty && next == null;
}

/// [picks]·[majorId]: 졸업생 진로 추천을 보일지 정하는 기기 기록과 프로필 학과 (D-021).
/// [cases]: 지원 건 기록(D-052). 저장한 공고 중 진행 중인 것(기록이 없으면 '저장')이 '지금 할 일'이 되고, 끝난 것은 홈에서 뺀다.
HomeSections buildHomeSections(
  RecommendationList list,
  List<SavedEntry> saved,
  DateTime today, {
  MajorPickState picks = const MajorPickState(),
  String? majorId,
  Map<String, ApplicationCase>? cases,
}) {
  final cs = cases ?? const <String, ApplicationCase>{};
  final ended = <String>{};
  final views = <String, CaseView>{};
  for (final s in saved) {
    final id = s.notice.noticeId;
    if (isEnded(stateOfSaved(s, cs[id], today))) ended.add(id);
    views[id] = caseView(s.notice, cs[id], now: today);
  }
  final personalized = list.personalized;
  final rank = <String, int>{};
  for (final (i, e) in list.items.indexed) {
    rank.putIfAbsent(e.notice.noticeId, () => i);
  }
  final recs = {for (final e in list.items.reversed) e.notice.noticeId: e}; // 같은 ID면 앞의 것
  final savedById = {for (final s in saved) s.notice.noticeId: s};
  final candidates = deadlineCandidates(list);
  final pickEntries = majorPicks(list, picks, majorId, today);
  final pickIds = {for (final e in pickEntries) e.notice.noticeId};
  final freshIds = {for (final e in freshRelated(list, today)) e.notice.noticeId};

  HomeRow row(NoticeSummary notice) {
    final id = notice.noticeId;
    final s = savedById[id];
    return HomeRow(
      notice: notice,
      recommendation: recs[id]?.recommendation,
      saved: s,
      majorPick: pickIds.contains(id),
      fresh: freshIds.contains(id),
      view: views[id],
      changeSeen: s != null && changeSeenFor(s, cs[id]),
    );
  }

  // 1. 지금 할 일: 저장한 공고 중 지원 건 상태가 저장·준비 중인 것 (§5.1 순서)
  final nowRows = <HomeRow>[];
  {
    final entries = [
      for (final (i, s) in saved.indexed)
        if (!ended.contains(s.notice.noticeId)) (i: i, s: s),
    ];
    int preparingFirst(SavedEntry s) =>
        stateOfSaved(s, cs[s.notice.noticeId], today) == CaseState.preparing ? 0 : 1;
    entries.sort((a, b) {
      final da = _deadlineDays(a.s.notice, today);
      final db = _deadlineDays(b.s.notice, today);
      if (da != db) {
        if (da == null) return 1; // 마감일 없는 것은 맨 뒤
        if (db == null) return -1;
        return da.compareTo(db);
      }
      final byTime = _timeKey(a.s.notice).compareTo(_timeKey(b.s.notice));
      if (byTime != 0) return byTime;
      final byState = preparingFirst(a.s).compareTo(preparingFirst(b.s));
      if (byState != 0) return byState;
      final bySaved = a.s.saved.savedAt.compareTo(b.s.saved.savedAt);
      return bySaved != 0 ? bySaved : a.i.compareTo(b.i);
    });
    nowRows.addAll([for (final e in entries) row(e.s.notice)]);
  }
  final taken = {for (final r in nowRows) r.id};

  // 2. 마감 후보: 관련 공고(최신 모드는 목록 전체), 졸업생 진로 추천 중 [from]~[to]일 안 마감.
  // 마감 가까운 순 → 추천 순서. 1에 나온 공고와 끝난 지원 건은 뺀다.
  List<HomeRow> within(int from, int to) {
    final found = <String, NoticeSummary>{};
    for (final n in [for (final e in candidates) e.notice, for (final e in pickEntries) e.notice]) {
      if (ended.contains(n.noticeId) || taken.contains(n.noticeId)) continue;
      final left = daysLeft(n, today);
      if (left != null && left >= from && left <= to) found.putIfAbsent(n.noticeId, () => n);
    }
    final order = {for (final (i, id) in found.keys.indexed) id: i};
    final noRank = list.items.length;
    return [for (final n in found.values) row(n)]..sort((a, b) {
      final byDay = daysLeft(a.notice, today)!.compareTo(daysLeft(b.notice, today)!);
      if (byDay != 0) return byDay;
      final byRank = (rank[a.id] ?? noRank).compareTo(rank[b.id] ?? noRank);
      return byRank != 0 ? byRank : order[a.id]!.compareTo(order[b.id]!);
    });
  }

  final week = within(0, urgentDays);
  final next = week.isEmpty ? within(urgentDays + 1, homeNextDays).firstOrNull : null;
  final shown = {...taken, for (final r in week.take(homeWeekMax)) r.id, if (next != null) next.id};
  // 첫 할 일 후보: 보이는 가로 목록 안에서 추천 순서 1위. 순위가 없으면(졸업생 진로 추천) 뒤, 같으면 마감 순
  HomeRow? weekTop;
  int? topRank;
  for (final r in week.take(homeWeekMax)) {
    final at = rank[r.id] ?? list.items.length;
    if (topRank == null || at < topRank) (weekTop, topRank) = (r, at);
  }

  List<HomeRow> pick(bool Function(RecommendationEntry e) test, int count) {
    final out = <HomeRow>[];
    for (final e in list.items) {
      if (out.length >= count) break;
      if (shown.contains(e.notice.noticeId) || ended.contains(e.notice.noticeId) || !test(e)) continue;
      shown.add(e.notice.noticeId);
      out.add(row(e.notice));
    }
    return out;
  }

  final weekIds = {for (final r in week) r.id};
  final fresh = personalized ? pick((e) => freshIds.contains(e.notice.noticeId), homeFreshRows) : const <HomeRow>[];
  final later = personalized
      ? pick((e) => isRelated(e) && !weekIds.contains(e.notice.noticeId), homeLaterRows)
      : const <HomeRow>[];

  // 오늘의 소식 네 목록 (홈 한 줄·브리핑 공용, D-051). 지금 할 일(저장한 공고)이 먼저라 '저장 먼저 → 추천 순서'가 되고,
  // 이번 주 구역은 지금 할 일에 나온 공고와 끝난 지원 건을 이미 뺐으므로 같은 공고가 두 번 들어가지 않는다.
  final news = TodayNews(
    dueToday: [
      for (final r in [...nowRows, ...week])
        if (daysLeft(r.notice, today) == 0) r,
    ],
    startToday: [
      for (final s in saved)
        if (startsToday(s, cs[s.notice.noticeId], today)) s,
    ],
    changed: [
      for (final s in changedSaved(saved))
        if (!changeSeenFor(s, cs[s.notice.noticeId])) s,
    ],
    fresh: freshRelated(list, today),
  );

  return HomeSections(
    personalized: personalized,
    now: nowRows,
    week: week,
    next: next,
    fresh: fresh,
    later: later,
    news: news,
    endedIds: ended,
    weekTop: weekTop,
  );
}

/// 마감일까지 남은 날(모집 상태와 상관없이 날짜만). 마감일이 없으면 null.
int? _deadlineDays(NoticeSummary n, DateTime today) {
  final d = n.applicationDeadline;
  if (d == null) return null;
  return d.day.difference(DateTime(today.year, today.month, today.day)).inDays;
}

/// 같은 날 안의 순서: 마감 시각이 이른 것 먼저, 시각 없는 것은 그날 맨 뒤.
String _timeKey(NoticeSummary n) => n.applicationDeadline?.time ?? '99:99';

/// 줄 메타의 추천 이유 (§5.6): 관련 이유가 하나면 '관심 분야'·'희망 직무'·'전공', 둘 이상이면 '관심·직무'처럼 줄여 잇는다.
/// 관련 이유가 없으면(졸업생 진로 추천만, 저장만 한 공고, 최신 모드) 빈 문자열.
String homeReason(Recommendation? r, {required bool personalized}) {
  if (r == null || !personalized) return '';
  final codes = [
    for (final code in _reasonOrder)
      if (r.reasonCodes.contains(code)) code,
  ];
  if (codes.length == 1) return personalReasons[codes.single]!;
  return codes.map((c) => _reasonShort[c]!).join('·');
}

/// 커버 카드 추천 이유 (§6.2): 서버가 준 reason_codes 중 관심 → 직무 → 전공 순 첫 번째로, 공고의 태그와 프로필이
/// 실제로 겹친 것 한 조각만. 겹친 것이 없거나 사전에 이름이 없으면 건너뛰고, 모두 없으면 null(처음 문구를 그대로 둔다).
/// [names]: 'interests'·'roles'·'majors' 사전(id → 이름).
String? detailedReason(
  Recommendation? r,
  Notice notice,
  UserProfile? profile,
  Map<String, Map<String, String>> names,
) => detailedReasonParts(r, notice, profile, names)?.spoken;

/// [detailedReason]과 같은 이유를 한 번 찾아 두 꼴로 돌려준다(12/2, A.1).
/// name: 머리말 없이 이름만('AI·데이터', 공고 탭 카드 첫 줄), spoken: '관심 분야 AI·데이터'(커버 카드·화면 읽기).
/// 전공은 둘 다 '전자공학과 전공'.
({String name, String spoken})? detailedReasonParts(
  Recommendation? r,
  Notice notice,
  UserProfile? profile,
  Map<String, Map<String, String>> names,
) {
  if (r == null || profile == null) return null;
  for (final code in _reasonOrder) {
    if (!r.reasonCodes.contains(code)) continue;
    switch (code) {
      case 'interest_match':
        final hit = notice.interestTags.where(profile.interestIds.contains).firstOrNull;
        final name = hit == null ? null : names['interests']?[hit];
        if (name != null) return (name: name, spoken: '관심 분야 $name');
      case 'role_match':
        final hit = notice.relatedRoles.where(profile.targetRoleIds.contains).firstOrNull;
        final name = hit == null ? null : names['roles']?[hit];
        if (name != null) return (name: name, spoken: '희망 직무 $name');
      case 'major_match':
        final id = profile.majorId;
        if (id != null && notice.relatedMajors.contains(id)) {
          final name = names['majors']?[id];
          if (name != null) return (name: '$name 전공', spoken: '$name 전공');
        }
    }
  }
  return null;
}

const _reasonOrder = ['interest_match', 'role_match', 'major_match'];
const _reasonShort = {'interest_match': '관심', 'role_match': '직무', 'major_match': '전공'};
