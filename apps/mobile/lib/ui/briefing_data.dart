import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';
import 'format.dart';
import 'home_sections.dart';

/// 오늘의 귀띔 내용 (D-009, D-018, D-051). 브리핑은 '어제와 달라진 것'만 전한다.
/// 소식 네 가지(오늘 마감·신청 시작·마감 변경·새 공고)는 홈 한 줄과 같은 목록([TodayNews])을 그대로 쓰고,
/// 졸업생 진로 추천 하나를 더한다. 문장은 템플릿이다 (SPEC: LLM 실시간 브리핑 제외). 점수는 쓰지 않는다.
class Briefing {
  const Briefing({
    this.dueToday = const [],
    this.startToday = const [],
    this.changed = const [],
    this.fresh = const [],
    this.majorPick,
  });

  /// 오늘 마감 ([TodayNews.dueToday]): 저장한 공고 먼저 → 추천 순서
  final List<HomeRow> dueToday;

  /// 신청 시작 ([TodayNews.startToday]): 저장한 공고(지원 건) 중 오늘 신청이 시작되는 것 (D-052)
  final List<SavedEntry> startToday;

  /// 마감 변경 ([TodayNews.changed]): 저장한 뒤 마감이 바뀌었고 리포트에서 아직 보지 않은 모집 중 공고
  final List<SavedEntry> changed;

  /// 새 공고 ([TodayNews.fresh]): 최근 3일 안에 게시된 맞춤 공고 (서버 추천 순서)
  final List<RecommendationEntry> fresh;

  /// 졸업생 진로 추천 (D-021): 답하지 않은 것 중 7일 안 마감이 가장 가까운 1건. 오늘 마감에 나온 공고는 뺀다.
  /// 숫자 줄과 홈 한 줄에는 넣지 않는다.
  final RecommendationEntry? majorPick;

  /// 전할 소식이 없으면 브리핑을 띄우지 않는다.
  bool get isEmpty => dueToday.isEmpty && startToday.isEmpty && changed.isEmpty && fresh.isEmpty && majorPick == null;
}

/// 겹치지 않는 공고 수(도착 장면의 '확인할 공고 N건'): 다섯 소식의 공고 ID 합집합.
int distinctNoticeCount(Briefing b) => {
  for (final r in b.dueToday) r.id,
  for (final s in b.startToday) s.notice.noticeId,
  for (final s in b.changed) s.notice.noticeId,
  for (final e in b.fresh) e.notice.noticeId,
  if (b.majorPick case final m?) m.notice.noticeId,
}.length;

/// 브리핑 머리의 숫자 칸 종류. 선언 순서가 보이는 순서다 (ux-feedback-1201-spec §C.3).
enum BriefingStatKind { dueToday, startToday, changed, fresh }

/// 숫자 칸: 0건이 아닌 것만 순서대로. 홈 한 줄과 같은 목록의 길이라 '오늘 마감'은 홈의 오늘 마감과,
/// 나머지 셋의 합은 홈의 '새 소식'과 같다. 졸업생 진로 추천은 칸에 넣지 않는다.
List<({BriefingStatKind kind, int count})> briefingStats(Briefing b) => [
  for (final s in [
    (kind: BriefingStatKind.dueToday, count: b.dueToday.length),
    (kind: BriefingStatKind.startToday, count: b.startToday.length),
    (kind: BriefingStatKind.changed, count: b.changed.length),
    (kind: BriefingStatKind.fresh, count: b.fresh.length),
  ])
    if (s.count > 0) s,
];

/// 홈·달력·공고 카드의 '마감 임박' 범위(일)
const urgentDays = 7;

/// 브리핑 소식 카드에 줄로 보이는 공고 수. 넘으면 '외 N건' 안내
const briefingCardRows = 3;

/// '새 공고'로 보는 게시일 범위: 오늘을 포함해 최근 3일
const freshDays = 3;

/// 학생이 고른 관심 분야·희망 직무·전공과 관련된 이유. 학과 통계(major_prior_match)는 학생이 고른 것이 아니라 뺀다 (D-021).
const chosenReasons = {'interest_match', 'role_match', 'major_match'};

/// 관심 분야·희망 직무·전공 중 하나라도 관련된 공고
bool isRelated(RecommendationEntry e) => e.recommendation.reasonCodes.any(chosenReasons.contains);

/// 고른 것과는 관련 없고 학과 통계로만 추천된 공고 (D-021)
bool isMajorPick(RecommendationEntry e) =>
    !isRelated(e) && e.recommendation.reasonCodes.contains('major_prior_match');

/// 학과 통계 추천 중 화면에 보일 것: 학생이 그만 보기로 하지 않았고, '관심 없음'라고 한 공고가 아닌 것
List<RecommendationEntry> majorPicks(RecommendationList list, MajorPickState picks, String? majorId, DateTime today) =>
    list.personalized && picks.allows(majorId, today)
    ? [
        for (final e in list.items)
          if (isMajorPick(e) && picks.decided[e.notice.noticeId] != false) e,
      ]
    : const [];

/// 이번 주·다가오는 마감에 넣을 공고. 맞춤 추천이면 관련 공고만 넣는다.
/// 마감이 가깝다는 것만으로 관련 없는 공고를 앞에 세우지 않는다 (SPEC §5 추천).
List<RecommendationEntry> deadlineCandidates(RecommendationList list) => list.personalized
    ? [
        for (final e in list.items)
          if (isRelated(e)) e,
      ]
    : list.items;

/// 브리핑 (D-051). [home]은 같은 추천·저장 목록·지원 건으로 만든 [buildHomeSections] 결과다.
/// 네 소식은 [HomeSections.news]를 그대로 쓰므로 홈 한 줄의 수와 브리핑 머리·본문이 늘 같다.
/// [picks]·[majorId]: 졸업생 진로 추천을 보일지 정하는 기기 기록과 프로필 학과 (D-021).
Briefing buildBriefing(
  HomeSections home,
  RecommendationList list,
  DateTime today, {
  MajorPickState picks = const MajorPickState(),
  String? majorId,
}) {
  final news = home.news;
  final dueIds = {for (final r in news.dueToday) r.id};

  // 아직 답하지 않은 학과 통계 추천 중 7일 안 마감이 가장 가까운 것. 오늘 마감에 나온 공고와 끝난 지원 건은 뺀다.
  RecommendationEntry? majorPick;
  int? pickNearest;
  for (final e in majorPicks(list, picks, majorId, today)) {
    final id = e.notice.noticeId;
    if (dueIds.contains(id) || home.endedIds.contains(id) || picks.decided.containsKey(id)) continue;
    final left = daysLeft(e.notice, today);
    if (left != null && left <= urgentDays && (pickNearest == null || left < pickNearest)) {
      majorPick = e;
      pickNearest = left;
    }
  }

  return Briefing(
    dueToday: news.dueToday,
    startToday: news.startToday,
    changed: news.changed,
    fresh: news.fresh,
    majorPick: majorPick,
  );
}

/// '새 공고'로 보는 게시일: 오늘을 포함해 최근 [freshDays]일. 게시일을 모르면 새 공고로 보지 않는다.
bool isFresh(NoticeSummary n, DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  final published = n.published?.day;
  if (published == null || published.isAfter(day)) return false;
  return day.difference(published).inDays < freshDays;
}

/// 최근 [freshDays]일 안에 게시된 관련 공고 (맞춤 추천일 때만, 서버 추천 순서). 브리핑 '새 공고'와 홈이 함께 쓴다.
List<RecommendationEntry> freshRelated(RecommendationList list, DateTime today) => list.personalized
    ? [
        for (final e in list.items)
          if (isRelated(e) && isFresh(e.notice, today)) e,
      ]
    : const [];

/// 저장한 뒤 마감이 바뀐 모집 중 공고 (브리핑 '마감 변경'과 홈이 함께 쓴다)
List<SavedEntry> changedSaved(List<SavedEntry> saved) => [
  for (final s in saved)
    if (s.deadlineChanged && s.notice.lifecycleStatus == 'open') s,
];

/// 저장 이후 마감 변경 문장. 기준은 최신 마감이다 (SPEC §5).
String deadlineChangeText(SavedEntry e) {
  final before = e.saved.savedDeadlineSnapshot;
  final now = e.notice.applicationDeadline;
  if (before == null) return '마감일 추가';
  if (now == null) return '마감일 삭제';
  final days = now.day.difference(before.day).inDays;
  if (days > 0) return '마감 $days일 연장';
  if (days < 0) return '마감 ${-days}일 단축';
  return '마감 시각 변경';
}

/// 학과 통계 추천에 대한 학생의 답 (D-021). 기기에만 저장하고 서버에 보내지 않는다.
/// 학습이 아니라 정해진 규칙이다: '관심 없음'가 [majorPickStopAfter]번 이어지면 [majorPickPauseDays]일 동안 보이지 않는다.
/// 학과를 바꾸면 처음부터 다시 본다.
class MajorPickState {
  const MajorPickState({this.majorId, this.decided = const {}, this.declineStreak = 0, this.stoppedOn});

  /// 답할 때의 프로필 학과
  final String? majorId;

  /// 공고 ID → 관심 있음(true) / 관심 없음(false)
  final Map<String, bool> decided;

  /// 이어진 '관심 없음' 수
  final int declineStreak;

  /// 그만 보이기 시작한 날
  final DateTime? stoppedOn;

  bool allows(String? profileMajor, DateTime today) {
    final stopped = stoppedOn;
    if (stopped == null || profileMajor != majorId) return true;
    return DateTime(today.year, today.month, today.day).difference(stopped).inDays >= majorPickPauseDays;
  }

  /// 답을 더한 다음 상태. 학과가 바뀌었으면 이전 답은 버린다.
  MajorPickState answer(String noticeId, bool interested, String? profileMajor, DateTime today) {
    final base = profileMajor == majorId ? this : MajorPickState(majorId: profileMajor);
    final streak = interested ? 0 : base.declineStreak + 1;
    final stop = streak >= majorPickStopAfter;
    return MajorPickState(
      majorId: profileMajor,
      decided: {...base.decided, noticeId: interested},
      declineStreak: stop ? 0 : streak,
      stoppedOn: stop ? DateTime(today.year, today.month, today.day) : base.stoppedOn,
    );
  }

  Map<String, Object?> toJson() => {
    'major_id': majorId,
    'decided': decided,
    'decline_streak': declineStreak,
    'stopped_on': stoppedOn?.toIso8601String().substring(0, 10),
  };

  factory MajorPickState.fromJson(Map<String, dynamic> m) => MajorPickState(
    majorId: m['major_id'] as String?,
    decided: {for (final e in (m['decided'] as Map).entries) e.key as String: e.value as bool},
    declineStreak: m['decline_streak'] as int? ?? 0,
    stoppedOn: m['stopped_on'] == null ? null : DateTime.parse(m['stopped_on'] as String),
  );
}

/// '관심 없음'가 이만큼 이어지면 학과 통계 추천을 쉰다.
const majorPickStopAfter = 3;

/// 쉬는 기간(일). 지나면 다시 보인다.
const majorPickPauseDays = 30;

/// 하루 첫 실행 기록과 학과 통계 추천 답. 기기에만 저장하고 서버에 보내지 않는다 (D-009, D-021).
abstract class BriefingStore {
  Future<bool> shownOn(DateTime day);
  Future<void> markShown(DateTime day);
  Future<MajorPickState> majorPicks();
  Future<void> saveMajorPicks(MajorPickState state);
}

String _key(DateTime d) => '${d.year}-${d.month}-${d.day}';

class PrefsBriefingStore implements BriefingStore {
  static const _name = 'briefing_shown_on';

  @override
  Future<bool> shownOn(DateTime day) async => (await SharedPreferences.getInstance()).getString(_name) == _key(day);

  @override
  Future<void> markShown(DateTime day) async => (await SharedPreferences.getInstance()).setString(_name, _key(day));

  static const _picks = 'major_picks';

  @override
  Future<MajorPickState> majorPicks() async {
    final raw = (await SharedPreferences.getInstance()).getString(_picks);
    return raw == null ? const MajorPickState() : MajorPickState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  @override
  Future<void> saveMajorPicks(MajorPickState state) async =>
      (await SharedPreferences.getInstance()).setString(_picks, jsonEncode(state.toJson()));
}

class MemoryBriefingStore implements BriefingStore {
  MemoryBriefingStore({this.alwaysShown = false});

  /// 테스트에서 브리핑이 자동으로 뜨지 않게 한다.
  final bool alwaysShown;
  String? _shown;

  @override
  Future<bool> shownOn(DateTime day) async => alwaysShown || _shown == _key(day);

  @override
  Future<void> markShown(DateTime day) async => _shown = _key(day);

  MajorPickState picks = const MajorPickState();

  @override
  Future<MajorPickState> majorPicks() async => picks;

  @override
  Future<void> saveMajorPicks(MajorPickState state) async => picks = state;
}
