// contracts/ 스키마와 같은 필드 이름(snake_case JSON)을 읽는 모델.
// 앱은 추천 점수를 계산하지 않는다 (SPEC §7). 서버·샘플이 준 값을 표시만 한다.

class DateInfo {
  const DateInfo({
    required this.date,
    required this.time,
    required this.timezone,
    required this.precision,
    required this.evidence,
  });

  /// YYYY-MM-DD
  final String date;

  /// HH:MM, 미상이면 null
  final String? time;

  /// IANA 이름, 미상이면 null
  final String? timezone;

  /// 'date' 또는 'minute'
  final String precision;
  final String evidence;

  bool get hasTime => precision == 'minute' && time != null;

  DateTime get day => DateTime.parse(date);

  static DateInfo? fromJson(Object? json) {
    if (json == null) return null;
    final m = json as Map<String, dynamic>;
    return DateInfo(
      date: m['date'] as String,
      time: m['time'] as String?,
      timezone: m['timezone'] as String?,
      precision: m['precision'] as String,
      evidence: m['evidence'] as String,
    );
  }
}

class NoticeSummary {
  const NoticeSummary({
    required this.noticeId,
    required this.noticeVersion,
    required this.title,
    required this.category,
    required this.sourceUrl,
    required this.published,
    required this.applicationDeadline,
    required this.deadlineNote,
    required this.lifecycleStatus,
  });

  final String noticeId;
  final int noticeVersion;
  final String title;
  final String category;
  /// 원문 링크. 웹 원문이 없는 카카오톡 알림톡은 null (D-019).
  final String? sourceUrl;

  /// 카카오톡 알림톡 공고. 웹 원문이 없는 출처는 알림톡뿐이다 (D-019).
  bool get isKakao => sourceUrl == null;
  final DateInfo? published;
  final DateInfo? applicationDeadline;
  final String? deadlineNote;

  /// open / closed / unknown / removed
  final String lifecycleStatus;

  factory NoticeSummary.fromJson(Map<String, dynamic> m) => NoticeSummary(
    noticeId: m['notice_id'] as String,
    noticeVersion: m['notice_version'] as int,
    title: m['title'] as String,
    category: m['category'] as String,
    sourceUrl: m['source_url'] as String?,
    published: DateInfo.fromJson(m['published']),
    applicationDeadline: DateInfo.fromJson(m['application_deadline']),
    deadlineNote: m['deadline_note'] as String?,
    lifecycleStatus: m['lifecycle_status'] as String,
  );
}

class EligibilityCondition {
  const EligibilityCondition({required this.field, required this.evidence});

  final String field;
  final String evidence;
}

/// 자동 비교하지 못한 조건 하나. note는 표시: '우대 사항', '항목 제한 없음', 그 밖은 null 등 (D-056).
class UnresolvedItem {
  const UnresolvedItem(this.evidence, [this.note]);

  final String evidence;
  final String? note;

  /// 지원 자격이 아니라 갖추면 유리한 조건 (D-015)
  bool get isPreferred => note == '우대 사항';

  /// '학년 무관'처럼 한 항목에만 제한이 없다는 문구. 확인할 조건이 아니다 (D-056)
  bool get isNoLimit => note == '항목 제한 없음';

  /// 직접 확인할 조건 (우대·항목 제한 없음이 아닌 것)
  bool get needsCheck => !isPreferred && !isNoLimit;
}

class Eligibility {
  const Eligibility({
    required this.conditions,
    required this.unresolved,
    required this.extractionComplete,
    required this.explicitlyUnrestricted,
    required this.unrestrictedEvidence,
    this.imageUnread = false,
  });

  final List<EligibilityCondition> conditions;

  /// 미해석 항목마다 표시를 보존한다. 같은 문구가 필수·우대에 각각 있어도 두 항목 모두 남는다 (D-056).
  final List<UnresolvedItem> unresolved;
  final bool extractionComplete;
  final bool explicitlyUnrestricted;
  final String? unrestrictedEvidence;

  /// 본문 이미지 중 읽지 못한 것이 있음. 판정과 별개의 표시이며 필드가 없으면 false (D-065)
  final bool imageUnread;

  List<UnresolvedItem> get checkItems => [for (final u in unresolved) if (u.needsCheck) u];
  List<UnresolvedItem> get preferredItems => [for (final u in unresolved) if (u.isPreferred) u];
  List<UnresolvedItem> get noLimitItems => [for (final u in unresolved) if (u.isNoLimit) u];

  factory Eligibility.fromJson(Map<String, dynamic> m) => Eligibility(
    conditions: [
      for (final c in m['conditions'] as List)
        EligibilityCondition(field: c['field'] as String, evidence: c['evidence'] as String),
    ],
    unresolved: [
      for (final u in m['unresolved_conditions'] as List) UnresolvedItem(u['evidence'] as String, u['note'] as String?),
    ],
    extractionComplete: m['extraction_complete'] as bool,
    explicitlyUnrestricted: m['explicitly_unrestricted'] as bool,
    unrestrictedEvidence: m['unrestricted_evidence'] as String?,
    imageUnread: m['image_unread'] as bool? ?? false,
  );
}

class ActivityPeriod {
  const ActivityPeriod({required this.start, required this.end, required this.evidence});

  final DateInfo? start;
  final DateInfo? end;
  final String evidence;

  static ActivityPeriod? fromJson(Object? json) {
    if (json == null) return null;
    final m = json as Map<String, dynamic>;
    return ActivityPeriod(
      start: DateInfo.fromJson(m['start']),
      end: DateInfo.fromJson(m['end']),
      evidence: m['evidence'] as String,
    );
  }
}

class Notice {
  const Notice({
    required this.summary,
    required this.description,
    required this.applicationStart,
    required this.activityPeriod,
    required this.eligibility,
    required this.lastVerifiedAt,
    this.sourceId,
    this.applyUrl,
    this.relatedNotices = const [],
    this.bodyPreview = false,
    this.posterUrl,
    this.interestTags = const [],
    this.relatedRoles = const [],
    this.relatedMajors = const [],
  });

  final NoticeSummary summary;

  /// 수집한 게시판 (예: mjc_www_notice). 모르면 null.
  final String? sourceId;

  /// 검증된 요약. 없으면 null.
  final String? description;
  final DateInfo? applicationStart;
  final ActivityPeriod? activityPeriod;
  final Eligibility eligibility;
  final DateTime? lastVerifiedAt;

  /// 알림톡 본문에 적힌 학교 사이트(신청·안내). 게시판 공고는 null (D-025).
  final String? applyUrl;

  /// 알림톡과 같은 행사를 안내하는 게시판 공고 (D-025).
  final List<({String noticeId, String title})> relatedNotices;

  /// 폰 알림으로만 받은 알림톡이라 본문 뒷부분이 빠졌을 수 있음 (D-040).
  final bool bodyPreview;
  final String? posterUrl;

  /// 공고에 붙은 관심 분야·직무·전공 코드 (notice.schema.json). 홈 커버 카드의 추천 이유에 쓴다. 없으면 빈 목록.
  final List<String> interestTags;
  final List<String> relatedRoles;
  final List<String> relatedMajors;

  factory Notice.fromJson(Map<String, dynamic> m) => Notice(
    summary: NoticeSummary.fromJson(m),
    description: m['summary'] as String?,
    applicationStart: DateInfo.fromJson(m['application_start']),
    activityPeriod: ActivityPeriod.fromJson(m['activity_period']),
    eligibility: Eligibility.fromJson(m['eligibility'] as Map<String, dynamic>),
    lastVerifiedAt: m['last_verified_at'] == null ? null : DateTime.parse(m['last_verified_at'] as String),
    sourceId: m['source_id'] as String?,
    applyUrl: m['apply_url'] as String?,
    relatedNotices: [
      for (final r in (m['related_notices'] as List?) ?? const [])
        (noticeId: r['notice_id'] as String, title: r['title'] as String),
    ],
    posterUrl: m['poster_url'] as String?,
    bodyPreview: m['body_preview'] as bool? ?? false,
    interestTags: _codes(m['interest_tags']),
    relatedRoles: _codes(m['related_roles']),
    relatedMajors: _codes(m['related_majors']),
  );

  static List<String> _codes(Object? v) => [for (final c in (v as List?) ?? const []) '$c'];
}

/// 조건별 비교 결과 (recommendation_item.condition_result). 서버가 판정한 값을 표시만 한다.
class ConditionResult {
  const ConditionResult({required this.field, required this.status, required this.evidence, this.unknownReason});

  final String field;

  /// met / not_met / unknown
  final String status;
  final String evidence;

  /// profile_missing / condition_unresolved / extraction_incomplete / value_unconfirmed(D-057), 판정됐으면 null
  final String? unknownReason;

  factory ConditionResult.fromJson(Map<String, dynamic> m) => ConditionResult(
    field: m['field'] as String,
    status: m['status'] as String,
    evidence: m['evidence'] as String,
    unknownReason: m['unknown_reason'] as String?,
  );
}

class Recommendation {
  const Recommendation({
    required this.noticeId,
    required this.score,
    required this.eligibilityStatus,
    required this.reasonCodes,
    this.conditionResults = const [],
    this.noticeVersion,
  });

  final String noticeId;

  /// 판정에 쓴 공고 문서의 버전. 리포트는 공고 본문과 같을 때만 판정을 보인다 (D-073). 응답에 없으면 null
  final int? noticeVersion;

  /// 내부 순위용. 표시하지 않는다.
  final double? score;

  /// met / not_met / needs_check
  final String eligibilityStatus;
  final List<String> reasonCodes;
  final List<ConditionResult> conditionResults;

  factory Recommendation.fromJson(Map<String, dynamic> m) => Recommendation(
    noticeId: m['notice_id'] as String,
    noticeVersion: m['notice_version'] as int?,
    score: (m['score'] as num?)?.toDouble(),
    eligibilityStatus: m['eligibility_status'] as String,
    // 공고 1건 판정 응답(get_notice_eligibility)에는 reason_codes가 있을 수도 없을 수도 있다(옛 서버는 없음)
    reasonCodes: [for (final r in (m['reason_codes'] as List?) ?? const []) r as String],
    conditionResults: [
      for (final c in (m['condition_results'] as List?) ?? const [])
        ConditionResult.fromJson(c as Map<String, dynamic>),
    ],
  );
}

class RecommendationEntry {
  const RecommendationEntry({required this.recommendation, required this.notice});

  final Recommendation recommendation;
  final NoticeSummary notice;
}

class RecommendationList {
  const RecommendationList({required this.mode, required this.items, required this.generatedAt});

  /// personalized / latest
  final String mode;
  final List<RecommendationEntry> items;
  final DateTime generatedAt;

  bool get personalized => mode == 'personalized';

  factory RecommendationList.fromJson(Map<String, dynamic> m) => RecommendationList(
    mode: m['mode'] as String,
    items: [
      for (final i in m['items'] as List)
        RecommendationEntry(
          recommendation: Recommendation.fromJson(i['recommendation'] as Map<String, dynamic>),
          notice: NoticeSummary.fromJson(i['notice'] as Map<String, dynamic>),
        ),
    ],
    generatedAt: DateTime.parse(m['generated_at'] as String),
  );
}

/// UserProfile (contracts/user_profile.schema.json). 미입력은 null 또는 빈 목록.
class UserProfile {
  const UserProfile({
    this.universityId,
    this.majorId,
    this.grade,
    this.enrollmentStatus,
    this.interestIds = const [],
    this.targetRoleIds = const [],
    this.agentConsent,
  });

  final String? universityId;
  final String? majorId;
  final int? grade;

  /// enrolled / on_leave / graduated
  final String? enrollmentStatus;
  final List<String> interestIds;
  final List<String> targetRoleIds;

  /// AI 상세 분석 첫 사용 동의 기록. 없으면 동의하지 않은 것이다.
  final AgentConsent? agentConsent;

  /// 관심사·직무·전공 중 하나라도 있으면 맞춤 추천 대상 (서버 규칙과 같음)
  bool get hasPersonalInput => majorId != null || interestIds.isNotEmpty || targetRoleIds.isNotEmpty;

  factory UserProfile.fromJson(Map<String, dynamic> m) => UserProfile(
    universityId: m['university_id'] as String?,
    majorId: m['major_id'] as String?,
    grade: m['grade'] as int?,
    enrollmentStatus: m['enrollment_status'] as String?,
    interestIds: [for (final i in m['interest_ids'] as List) i as String],
    targetRoleIds: [for (final r in m['target_role_ids'] as List) r as String],
    agentConsent: m['agent_consent'] == null
        ? null
        : AgentConsent.fromJson(m['agent_consent'] as Map<String, dynamic>),
  );

  /// 동의 기록만 바꾼 사본. [consent]가 null이면 철회다.
  UserProfile withAgentConsent(AgentConsent? consent) => UserProfile(
    universityId: universityId,
    majorId: majorId,
    grade: grade,
    enrollmentStatus: enrollmentStatus,
    interestIds: interestIds,
    targetRoleIds: targetRoleIds,
    agentConsent: consent,
  );

  /// PUT /v1/profile 본문. updated_at은 서버가 정한다.
  /// agent_consent는 있을 때만 보낸다. 빠지면 서버는 철회로 본다.
  Map<String, dynamic> toJson() => {
    'university_id': universityId,
    'major_id': majorId,
    'grade': grade,
    'enrollment_status': enrollmentStatus,
    'interest_ids': interestIds,
    'target_role_ids': targetRoleIds,
    'agent_consent': ?agentConsent?.toJson(),
  };
}

/// 외부 AI 전송 동의 기록 (user_profile.schema.json agent_consent).
/// 문구가 바뀌어 [agentConsentVersion]이 오르면 이전 기록은 동의로 보지 않는다.
class AgentConsent {
  const AgentConsent({required this.version, required this.agreedAt});

  final String version;
  final DateTime agreedAt;

  factory AgentConsent.fromJson(Map<String, dynamic> m) =>
      AgentConsent(version: m['version'] as String, agreedAt: DateTime.parse(m['agreed_at'] as String));

  /// agreed_at은 UTC 'Z' 형식. 서버가 서버 시각으로 덮어쓴다.
  Map<String, dynamic> toJson() => {'version': version, 'agreed_at': agreedAt.toUtc().toIso8601String()};
}

/// 지금 동의 문구의 버전 (docs/agent-privacy-spec.md §5.1)
const agentConsentVersion = '2026-11-22'; // D-044 받는 곳 DeepSeek로 변경, 다시 동의

extension UserProfileConsent on UserProfile? {
  /// 지금 문구에 동의한 기록이 있는지
  bool get hasAgentConsent => this?.agentConsent?.version == agentConsentVersion;
}

/// 상세 분석을 요청할 때만 묻는 선택 값 (analysis_request.schema.json chips). 모두 선택이다.
class AnalysisChips {
  const AnalysisChips({this.experience = const [], this.period, this.regions = const []});

  /// 해 본 것 (여러 개). none_yet은 단독
  final List<String> experience;

  /// 가능한 시기 (하나)
  final String? period;

  /// 갈 수 있는 지역 (여러 개). any는 단독
  final List<String> regions;

  bool get isEmpty => experience.isEmpty && period == null && regions.isEmpty;

  /// 비어 있는 질문은 키를 보내지 않는다. 모두 비면 빈 객체('건너뛰고 분석').
  Map<String, dynamic> toJson() => {
    if (experience.isNotEmpty) 'experience': experience,
    'period': ?period,
    if (regions.isNotEmpty) 'regions': regions,
  };

  factory AnalysisChips.fromJson(Map<String, dynamic> m) => AnalysisChips(
    experience: [for (final e in (m['experience'] as List?) ?? const []) e as String],
    period: m['period'] as String?,
    regions: [for (final e in (m['regions'] as List?) ?? const []) e as String],
  );
}

/// 상세 분석 리포트 네 칸. 서버가 준 글을 그대로 보인다 (analysis_response.schema.json).
class AnalysisReport {
  const AnalysisReport({required this.fit, required this.eligibility, required this.todo, required this.skills});

  /// 나와 이 공고 (맞는 점·안 맞는 점·확인할 점)
  final String fit;

  /// 지원 자격
  final String eligibility;

  /// 지원 전 할 일
  final String todo;

  /// 필요한 역량
  final String skills;

  factory AnalysisReport.fromJson(Map<String, dynamic> m) => AnalysisReport(
    fit: m['fit'] as String,
    eligibility: m['eligibility'] as String,
    todo: m['todo'] as String,
    skills: m['skills'] as String,
  );
}

class AnalysisResponse {
  const AnalysisResponse({
    required this.noticeId,
    required this.report,
    required this.expiresAt,
    required this.fromCache,
  });

  final String noticeId;
  final AnalysisReport report;

  /// 저장본 삭제 기준 시각
  final DateTime expiresAt;

  /// true면 저장본이며 AI를 새로 부르지 않은 응답
  final bool fromCache;

  factory AnalysisResponse.fromJson(Map<String, dynamic> m) => AnalysisResponse(
    noticeId: m['notice_id'] as String,
    report: AnalysisReport.fromJson(m['report'] as Map<String, dynamic>),
    expiresAt: DateTime.parse(m['expires_at'] as String),
    fromCache: m['from_cache'] as bool,
  );
}

/// 외부 공고 찾기 직접 적기 최대 글자 수 (external_search_request.schema.json query)
const externalQueryMax = 50;

/// 외부 공고 찾기 결과 한 건 (external_search_response.schema.json items)
class ExternalSearchItem {
  const ExternalSearchItem({
    required this.title,
    required this.url,
    required this.sourceName,
    required this.deadline,
    required this.reason,
    required this.verified,
    this.verdict,
    this.target,
    this.organizer,
    this.read = false,
  });

  final String title;
  final String url;

  /// 출처 사이트 이름 (주최가 아님)
  final String sourceName;

  /// 출처 문장에서 확인된 날짜 'YYYY-MM-DD'. 모르면 null (verified가 false면 항상 null)
  final String? deadline;
  final String reason;

  /// 검색 출처로 확인했는지. false면 화면에 '출처 확인 안 됨'
  final bool verified;

  /// 원문 조건으로 귀띔 규칙이 낸 판정 'met' / 'needs_check'. 원문을 못 읽었으면 null (미충족은 서버가 뺌)
  final String? verdict;

  /// 원문의 응모 대상 문장, 주최·주관 (원문을 읽었을 때만)
  final String? target;
  final String? organizer;

  /// DeepSeek가 원문 페이지를 실제로 열었는지
  final bool read;

  factory ExternalSearchItem.fromJson(Map<String, dynamic> m) => ExternalSearchItem(
    title: m['title'] as String,
    url: m['url'] as String,
    sourceName: m['source_name'] as String,
    deadline: m['deadline'] as String?,
    reason: m['reason'] as String,
    verified: m['verified'] as bool,
    verdict: m['verdict'] as String?,
    target: m['target'] as String?,
    organizer: m['organizer'] as String?,
    read: m['read'] as bool? ?? false,
  );
}

/// 외부 공고 찾기 응답. 서버에 저장하지 않는다. 결과가 없으면 [charged]가 false(크레딧 환불).
class ExternalSearchResult {
  const ExternalSearchResult({
    required this.items,
    required this.charged,
    required this.searchedAt,
    this.excludedNotMet = 0,
  });

  final List<ExternalSearchItem> items;
  final bool charged;
  final DateTime searchedAt;

  /// 원문 조건으로 미충족이라 뺀 결과 수
  final int excludedNotMet;

  factory ExternalSearchResult.fromJson(Map<String, dynamic> m) => ExternalSearchResult(
    items: [for (final i in m['items'] as List) ExternalSearchItem.fromJson(i as Map<String, dynamic>)],
    charged: m['charged'] as bool,
    searchedAt: DateTime.parse(m['searched_at'] as String),
    excludedNotMet: m['excluded_not_met'] as int? ?? 0,
  );
}

/// 크레딧 사용 내역 한 줄 (credits.schema.json)
class CreditEntry {
  const CreditEntry({required this.kind, required this.amount, required this.at, required this.ref});

  /// signup / daily / detail_analysis / external_search / demo(시연용 채우기)
  final String kind;

  /// 충전은 +, 사용은 −
  final int amount;
  final DateTime at;

  /// 사용 내역이 가리키는 id (상세 분석은 공고 id). 충전은 null
  final String? ref;

  factory CreditEntry.fromJson(Map<String, dynamic> m) => CreditEntry(
    kind: m['kind'] as String,
    amount: m['amount'] as int,
    at: DateTime.parse(m['at'] as String),
    ref: m['ref'] as String?,
  );
}

class Credits {
  const Credits({required this.balance, required this.nextRefillAt, required this.entries});

  /// 지금 쓸 수 있는 개수 (0~5)
  final int balance;

  /// 다음 충전 시각. 최대 보유면 null
  final DateTime? nextRefillAt;

  /// 최근 90일, 최신순
  final List<CreditEntry> entries;

  static const max = 5;

  /// 이 공고의 상세 분석을 마지막으로 받은 시각. 내역에 없으면 null (90일이 지났거나 저장본만 있는 경우)
  DateTime? analysisReceivedAt(String noticeId) {
    DateTime? latest;
    for (final e in entries) {
      if (e.kind == 'detail_analysis' && e.ref == noticeId && (latest == null || e.at.isAfter(latest))) {
        latest = e.at;
      }
    }
    return latest;
  }

  factory Credits.fromJson(Map<String, dynamic> m) => Credits(
    balance: m['balance'] as int,
    nextRefillAt: m['next_refill_at'] == null ? null : DateTime.parse(m['next_refill_at'] as String),
    entries: [for (final e in m['entries'] as List) CreditEntry.fromJson(e as Map<String, dynamic>)],
  );
}

class SavedNotice {
  const SavedNotice({
    required this.noticeId,
    required this.savedAt,
    required this.savedNoticeVersion,
    required this.savedDeadlineSnapshot,
  });

  final String noticeId;
  final DateTime savedAt;
  final int savedNoticeVersion;

  /// 저장 당시 마감. 변경 안내용이며 최신 마감을 덮어쓰지 않는다 (SPEC §5).
  final DateInfo? savedDeadlineSnapshot;

  factory SavedNotice.fromJson(Map<String, dynamic> m) => SavedNotice(
    noticeId: m['notice_id'] as String,
    savedAt: DateTime.parse(m['saved_at'] as String),
    savedNoticeVersion: m['saved_notice_version'] as int,
    savedDeadlineSnapshot: DateInfo.fromJson(m['saved_deadline_snapshot']),
  );
}

class SavedEntry {
  const SavedEntry({required this.saved, required this.notice});

  final SavedNotice saved;
  final NoticeSummary notice;

  /// 저장 이후 마감 날짜·시각이 바뀌었는지
  bool get deadlineChanged {
    final before = saved.savedDeadlineSnapshot;
    final now = notice.applicationDeadline;
    if (before == null && now == null) return false;
    return before?.date != now?.date || before?.time != now?.time;
  }
}

class DictionaryItem {
  const DictionaryItem(this.id, this.name, {this.universityId});

  final String id;
  final String name;

  /// 학과 사전에서 학과가 속한 학교 코드. 다른 사전은 null.
  final String? universityId;
}

// ───────────────────────── 카카오톡에서 넘긴 공고 (D-058) ─────────────────────────

/// 카카오톡 공고 넘기기 동의 문구 버전. 서버(backend/shared_notices/service.py)와 같아야 한다.
const shareConsentVersion = '2026-11-26';

/// 넘기는 방법 (shared_notice_request.input)
enum ShareInput {
  text('share_text'),
  imageOcr('share_image_ocr'),
  paste('paste'),

  /// 학교 밖 찾기에서 저장한 결과(D-095). 카톡 넘기기 동의 없이 저장한다
  webSearch('web_search');

  const ShareInput(this.code);

  final String code;

  static ShareInput fromCode(String code) => values.firstWhere((v) => v.code == code, orElse: () => paste);
}

/// 내가 넘긴 공고 한 건 (shared_notice_response). 서버가 분석한 Notice와 내 프로필 기준 판정을 표시만 한다.
class SharedNoticeItem {
  const SharedNoticeItem({
    required this.id,
    required this.createdAt,
    required this.input,
    required this.notice,
    required this.eligibilityStatus,
    required this.conditionResults,
    this.noticeKind,
    this.benefits = const [],
    this.text,
  });

  final String id;
  final DateTime createdAt;
  final ShareInput input;
  final Notice notice;

  /// met / not_met / needs_check
  final String eligibilityStatus;
  final List<ConditionResult> conditionResults;

  /// 서버 판정 글 종류(D-068): application(신청 글) / info(신청·접수·모집 말도 마감도 없는 안내 글).
  /// 예전 서버는 값을 주지 않는다(null → 지금 화면 그대로).
  final String? noticeKind;

  /// 안내 글이면 리포트에서 지원 전 체크리스트·조건 줄·마감 미상 문구를 숨긴다
  bool get isInfo => noticeKind == 'info';

  /// 서버가 가린 본문에서 뽑은 혜택(D-068, 최대 3개). 예전 서버는 값을 주지 않는다(빈 목록 → 혜택 줄 없음).
  final List<String> benefits;

  /// 서버에 저장된 가린 본문(D-091). 예전 서버·본문 없는 예전 문서는 null → 결과 화면 본문 칸을 숨긴다.
  final String? text;

  factory SharedNoticeItem.fromJson(Map<String, dynamic> m) {
    final e = m['eligibility'] as Map<String, dynamic>;
    return SharedNoticeItem(
      id: m['id'] as String,
      createdAt: DateTime.parse(m['created_at'] as String),
      input: ShareInput.fromCode(m['input'] as String),
      notice: Notice.fromJson(m['notice'] as Map<String, dynamic>),
      eligibilityStatus: e['eligibility_status'] as String,
      conditionResults: [
        for (final c in e['condition_results'] as List) ConditionResult.fromJson(c as Map<String, dynamic>),
      ],
      noticeKind: m['notice_kind'] as String?,
      benefits: [
        for (final b in (m['benefits'] as List?) ?? const [])
          if (b is String && b.trim().isNotEmpty) b.trim(),
      ],
      text: switch (m['text']) {
        final String t when t.trim().isNotEmpty => t,
        _ => null,
      },
    );
  }

  /// 학교 밖 찾기에서 저장한 결과인지(D-095)
  bool get fromWebSearch => input == ShareInput.webSearch;

  /// 리포트의 체크리스트·결론 카드가 쓰는 판정 모양. 추천 이유·점수는 없다.
  Recommendation get asRecommendation => Recommendation(
    noticeId: notice.summary.noticeId,
    score: null,
    eligibilityStatus: eligibilityStatus,
    reasonCodes: const [],
    conditionResults: conditionResults,
    noticeVersion: notice.summary.noticeVersion,
  );
}
