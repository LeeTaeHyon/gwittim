import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../data/application_case.dart';
import '../data/cached_repository.dart' show forgetCachedNotice;
import '../data/models.dart';
import '../data/reminders.dart';
import '../data/repository.dart';
import '../share/share_services.dart';
import 'agent_data.dart';
import 'agent_flow.dart';
import 'briefing_data.dart';
import 'case_view.dart';
import 'common.dart';
import 'components.dart';
import 'credits_screen.dart';
import 'first_tips.dart';
import 'format.dart';
import 'guest_scope.dart';
import 'home_sections.dart' show homeReason;
import 'icons.dart';
import 'notice_poster.dart';
import 'share_flow.dart' show ShareConfirmScreen;
import 'shell_nav.dart';
import 'skeleton.dart';
import 'theme.dart';

/// 학교 밖 찾기에서 저장한 공고(ShareInput.webSearch)의 출처 이름(D-095)
const webSearchSourceName = '웹에서 찾은 공고';

/// 수집 게시판 이름 (D-013). 서버 출처 설정(backend/sources.py)과 맞춘다.
const sourceNames = {
  'mjc_www_notice': '명지전문대 공지사항',
  'mjc_www_scholarship': '명지전문대 장학공지',
  'mjc_www_job': '명지전문대 채용공지',
  'mjc_www_work': '명지전문대 근로게시판',
  'mjc_kakao': '명지전문대 카카오톡 알림톡', // D-019: 웹 원문 링크 없음
  'user_share': '카카오톡에서 넘긴 공고', // D-058: 사용자가 직접 넘긴 글. 원문 링크 없음
  'sewu_www_notice': '숭의여대 공지사항',
  'wevity_contest': '위비티', // D-038 교외 공모전
  'contestkorea_contest': '콘테스트코리아',
  'wevity_activity': '위비티', // D-059 교외 대외활동
  'linkareer_contest': '링커리어',
  'linkareer_activity': '링커리어',
  'thinkgood_contest': '씽굿',
  'allcon_contest': '올콘',
};

/// 학교 게시판·알림톡에서 온 공고인가. 교외 공모전(위비티 등)이나 모르는 출처면 false.
/// 출처가 비어 있는 옛 공고는 지금까지처럼 학교 공지로 본다.
bool isSchoolSource(String? sourceId) =>
    sourceId == null || sourceId.startsWith('mjc_') || sourceId.startsWith('sewu_');

/// 원문을 가리키는 말. 학교 출처면 '학교 공지', 아니면 '공고 원문'. [object]면 목적격 조사까지.
String originName(String? sourceId, {bool object = false}) => isSchoolSource(sourceId)
    ? (object ? '학교 공지를' : '학교 공지')
    : (object ? '공고 원문을' : '공고 원문');

/// 체크리스트 한 줄의 상태
enum CheckState { met, notMet, check, info }

class CheckRow {
  const CheckRow(this.state, this.label, {this.field, this.evidence, this.note, this.moreEvidence = const []});

  final CheckState state;
  final String label;

  /// 조건 항목 이름표 ('학교', '학년' 등). 없으면 이름표 없이 label만.
  final String? field;

  /// 공고 원문 근거 (형광펜으로 표시)
  final String? evidence;

  /// 같은 종류로 묶인 나머지 근거 (groupCheckRows)
  final List<String> moreEvidence;

  /// 그 줄 아래 안내 말풍선
  final String? note;

  List<String> get evidences => [?evidence, ...moreEvidence];

  /// 이 줄이 나타내는 조건 수 (묶인 줄은 근거 수)
  int get count => evidences.length > 1 ? evidences.length : 1;
}

/// 이름표 없는 같은 종류 줄(상태·문구·안내가 같음)이 2개 이상이면 첫 자리에 한 줄로 묶는다.
/// 예: '직접 확인' 4개 → '직접 확인 4개' 한 줄에 근거 4개, 안내 말풍선 하나.
List<CheckRow> groupCheckRows(List<CheckRow> rows) {
  final groups = <(CheckState, String, String?), List<CheckRow>>{};
  for (final r in rows) {
    if (r.field == null && r.evidence != null) groups.putIfAbsent((r.state, r.label, r.note), () => []).add(r);
  }
  final out = <CheckRow>[];
  for (final r in rows) {
    final group = r.field == null && r.evidence != null ? groups[(r.state, r.label, r.note)]! : null;
    if (group == null || group.length < 2) {
      out.add(r);
    } else if (identical(group.first, r)) {
      out.add(
        CheckRow(
          r.state,
          '${r.label} ${group.length}개',
          evidence: r.evidence,
          moreEvidence: [for (final g in group.skip(1)) g.evidence!],
          note: r.note,
        ),
      );
    }
  }
  return out;
}

/// 학적이 미확인(value_unconfirmed)일 때 안내 (D-057).
/// 휴학: '대학생'만 적혀 휴학생 포함 여부를 공고가 말하지 않음(팀장 지정 문구).
/// 졸업·재학: 학생이 아닌 대상(교원·일반인·성인 등)이나 '등'이 함께 나열돼, 그 대상에 해당하면 지원할 수 있음.
/// 공고가 대상을 명시했으므로 '명시되지 않았다'고 하지 않는다.
String unconfirmedNote(String? status) => switch (status) {
  '휴학' => '휴학생 포함 여부가 공고에 명시되지 않았습니다.',
  null => '공고의 지원 대상에 해당하는지 원문에서 확인해 주세요.',
  _ => '$status생은 함께 나열된 다른 대상에 해당하는지 원문에서 확인해 주세요.',
};

const notFoundLabel = '공고에서 지원 조건을 찾지 못했습니다';
const notFoundOtherLabel = '그 밖의 지원 조건은 공고에서 찾지 못했습니다';

/// 귀띔이 받지 않는 정보의 종류. 직접 확인 안내 문구에 걸린 종류만 이 순서로 적는다.
final _gradeCondition = RegExp(r'평점|학점|성적');
final _incomeCondition = RegExp(r'소득');
// '세' 바로 뒤가 한글 낱말로 이어지면('21세기'·'3세대') 나이가 아니다. 이상·이하·미만은 붙어 있어도 나이다.
const _ageEnd = r'(?:이상|이하|미만|(?![가-힣]))';
final _ageCondition = RegExp(
  r'연령|나이|만\s*\d+\s*세' + _ageEnd + r'|\d+\s*세\s*(?:[~\-–]|이상|이하|미만)|[~\-–]\s*\d+\s*세' + _ageEnd + r'|출생',
);

/// 직접 확인 줄에 붙는 안내. 성적·소득·나이 중 걸린 것을 이 순서로 잇고, 하나도 없으면 일반 안내.
String directCheckNote(String evidence, String origin) {
  final kinds = [
    if (_gradeCondition.hasMatch(evidence)) '성적',
    if (_incomeCondition.hasMatch(evidence)) '소득',
    if (_ageCondition.hasMatch(evidence)) '나이',
  ];
  if (kinds.isEmpty) return '자동으로 비교하지 못했습니다. $origin에서 확인해 주세요.';
  final josa = kinds.last == '나이' ? '를' : '을';
  return '귀띔은 ${kinds.join('·')}$josa 받지 않습니다. 이 조건은 $origin에서 직접 확인해 주세요.';
}

/// 지원 전 체크리스트 (D-009). 판정은 서버의 condition_results를 그대로 쓰고, 앱은 다시 판정하지 않는다.
/// [recommendation]이 null이면(판정을 못 받았을 때) 판정 없이 공고 조건과 근거만 보인다. 리포트는 어느 경로로 열어도 판정을 받아 쓴다(D-073).
List<CheckRow> checklistRows(
  Notice notice,
  Recommendation? recommendation,
  String? Function(String field) profileValue,
) {
  final elig = notice.eligibility;
  final origin = originName(notice.sourceId);
  final rows = <CheckRow>[];
  final results = recommendation?.conditionResults ?? const <ConditionResult>[];
  if (results.isNotEmpty) {
    for (final c in results) {
      final field = conditionFieldLabel(c.field);
      final value = profileValue(c.field);
      rows.add(switch (c.status) {
        'met' => CheckRow(CheckState.met, value ?? '충족', field: field, evidence: c.evidence),
        'not_met' => CheckRow(CheckState.notMet, '미충족', field: field, evidence: c.evidence),
        _ when c.unknownReason == 'profile_missing' => CheckRow(
          CheckState.check,
          '프로필 미입력',
          field: field,
          evidence: c.evidence,
          note: '프로필을 입력하면 자동으로 비교됩니다.',
        ),
        // 원문으로 이 학적이 대상인지 확인되지 않음 (D-057). 프로필 재입력 안내는 하지 않는다
        _ when c.unknownReason == 'value_unconfirmed' => CheckRow(
          CheckState.check,
          '직접 확인',
          field: field,
          evidence: c.evidence,
          note: unconfirmedNote(value),
        ),
        _ => CheckRow(CheckState.check, '직접 확인', field: field, evidence: c.evidence),
      });
    }
  } else {
    for (final c in elig.conditions) {
      rows.add(CheckRow(CheckState.info, conditionFieldLabel(c.field), evidence: c.evidence));
    }
  }
  final checks = elig.checkItems;
  for (final u in checks) {
    rows.add(
      CheckRow(
        CheckState.check,
        '직접 확인',
        evidence: u.evidence,
        note: directCheckNote(u.evidence, origin),
      ),
    );
  }
  // 항목 제한 없음은 확인할 조건이 아니라 확인된 정보다 (D-056)
  for (final u in elig.noLimitItems) {
    rows.add(CheckRow(CheckState.info, '제한 없음', evidence: u.evidence));
  }
  // 우대 사항은 지원 자격 뒤에, 확인 필요보다 약한 안내로 보인다 (D-015)
  for (final u in elig.preferredItems) {
    rows.add(CheckRow(CheckState.info, '우대 사항', evidence: u.evidence, note: '갖추면 유리한 조건입니다.'));
  }
  // 충족 판정인데 포스터 이미지 속 내용은 읽지 못했다 (D-065). 확인 필요·미충족 화면에는 보이지 않는다
  if (recommendation?.eligibilityStatus == 'met' && elig.imageUnread) {
    rows.add(CheckRow(CheckState.info, '이미지 미확인', note: '포스터 이미지 속 내용은 읽지 못했습니다. 원문에서 한 번 확인해 주세요.'));
  }
  if (elig.conditions.isEmpty && checks.isEmpty) {
    if (elig.explicitlyUnrestricted) {
      rows.add(CheckRow(CheckState.met, '누구나 지원 가능', evidence: elig.unrestrictedEvidence));
    } else {
      rows.add(
        CheckRow(
          CheckState.info,
          elig.noLimitItems.isEmpty ? notFoundLabel : notFoundOtherLabel,
          note: '조건이 없다는 뜻은 아닙니다. ${originName(notice.sourceId, object: true)} 확인해 주세요.',
        ),
      );
    }
  }
  return sortCheckRows(groupCheckRows(rows));
}

/// 체크리스트 줄 순서 (home-report-clarity-spec B2): 미충족 → 확인 필요 → 충족 → 안내(우대 사항 포함).
/// 같은 상태 안에서는 원래 순서를 지킨다.
List<CheckRow> sortCheckRows(List<CheckRow> rows) => [
  for (final state in const [CheckState.notMet, CheckState.check, CheckState.met, CheckState.info])
    ...rows.where((r) => r.state == state),
];

/// 원문 근거 한 줄: 공백을 하나로 모으고 앞 글머리표를 뗀다. 남는 글자가 없으면 null.
String? cleanEvidence(String? evidence) {
  final e = (evidence ?? '').replaceAll(RegExp(r'\s+'), ' ').replaceFirst(RegExp(r'^[\s\-–·•※*○●▶▷□■◇◆>]+'), '').trim();
  return e.isEmpty ? null : e;
}

/// 결론 카드의 조건 값 (B1). 판정은 서버 값 그대로 쓰고, 개수는 체크리스트 줄에서 센다.
/// 무엇을 확인할지는 바로 아래 이유 한 줄([verdictReasonLine])이 보인다(D-083, 1차 사용성 A의 원문 앞 14자를 대신함).
/// 반환: (값, 판정). 판정은 'met'·'needs_check'·'not_met'.
(String, String) verdictCondition(String status, List<CheckRow> rows) {
  switch (status) {
    case 'met':
      return ('조건 충족', 'met');
    case 'not_met':
      return ('조건 미충족', 'not_met');
    default:
      final count = rows.where((r) => r.state == CheckState.check).fold(0, (n, r) => n + r.count);
      if (count == 0) return ('지원 조건 확인 필요', 'needs_check');
      return ('확인 필요 $count개', 'needs_check');
  }
}

/// 결론 카드 조건 줄 바로 아래 이유 한 줄 (D-083). 확인 필요면 첫 확인 줄, 미충족이면 첫 미충족 줄의
/// 이름(항목 이름표, 없으면 줄 이름)과 원문 근거. 예: '직접 확인 · 국가기술자격증 취득을 희망하는 분'.
/// 같은 상태 줄이 더 있으면 꼬리 ' 외 N개'. 충족·판정 없음·해당 줄 없음이면 null. 우대 사항(안내) 줄은 쓰지 않는다.
/// 반환: (본문, 꼬리). 본문은 화면에서 두 줄을 넘으면 '…'로 줄이고 꼬리는 늘 보인다.
(String, String)? verdictReasonLine(String status, List<CheckRow> rows) {
  final state = switch (status) {
    'not_met' => CheckState.notMet,
    'needs_check' => CheckState.check,
    _ => null,
  };
  if (state == null) return null;
  final same = rows.where((r) => r.state == state).toList();
  if (same.isEmpty) return null;
  final first = same.first;
  // 묶인 줄('직접 확인 4개')은 개수를 떼고 꼬리로 센다
  final name = first.field ?? first.label.replaceFirst(RegExp(r' \d+개$'), '');
  final detail = cleanEvidence(first.evidence) ?? (first.field != null ? first.label : null);
  if (detail == null) return null;
  final others = same.fold(0, (n, r) => n + r.count) - 1;
  return ('$name · $detail', others > 0 ? ' 외 $others개' : '');
}

/// 추천 이유 문장 조각: (형광펜 낱말들, 2주 안 마감 여부)
(List<String>, bool) reasonParts(Recommendation? r) {
  final codes = r?.reasonCodes ?? const <String>[];
  return (
    [
      for (final e in personalReasons.entries)
        if (codes.contains(e.key)) e.value,
    ],
    codes.contains('deadline_timing'),
  );
}

/// 개인 추천 이유(관심·직무·전공·졸업생 진로)가 있는가. 마감 임박(deadline_timing)이나 판정 이유(eligibility_*)만으로는
/// '추천 이유' 구역을 그리지 않는다
bool _hasPersonalReason(Recommendation r) => reasonParts(r).$1.isNotEmpty;

/// 공고 리포트 (D-009). 기존 상세 화면을 대신한다.
class ReportScreen extends StatefulWidget {
  const ReportScreen({
    super.key,
    required this.repository,
    required this.noticeId,
    required this.openUrl,
    this.recommendation,
    this.today,
    this.agentStore,
    this.shared,
    this.share,
  });

  final NoticeRepository repository;
  final String noticeId;
  final OpenUrl openUrl;

  /// 추천 목록에서 들어오면 조건 판정과 추천 이유를 함께 보인다.
  /// 판정은 공고 본문과 notice_version이 같을 때만 쓰고, 없거나 어긋나면 서버에서 1건 판정을 받는다 (D-073).
  final Recommendation? recommendation;
  final DateTime? today;

  /// 상세 분석 질문의 '다음에도 이대로' 저장소. 없으면 기기 저장소를 쓴다.
  final AgentChipStore? agentStore;

  /// 카카오톡에서 넘긴 공고(D-058). 있으면 서버에서 다시 받지 않고 이 값을 보이며, 저장·상세 분석·추천 이유·원문 링크는 없다.
  final SharedNoticeItem? shared;

  /// 넘기기 기기 기능(글자 인식·동의 등). 넘긴 공고에서 이 값이 있으면 '본문 고치기'로 확인 화면을 다시 연다(D-091)
  final ShareServices? share;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

/// 공고 응답이 온 뒤 판정을 기다리는 첫 그림 대기 한도 (eligibility-anywhere-spec §4.4).
/// 넘으면 본문을 먼저 그리고 조건 줄·체크리스트는 자리표시로 둔다.
const eligibilityFirstPaintWait = Duration(milliseconds: 1500);

/// 판정 요청이 시작된 때부터 판정 전체(버전이 어긋나 다시 받는 일 포함)를 기다리는 한도 (eligibility-anywhere-spec §4.4).
/// ApiNoticeRepository.eligibilityTimeout과 같은 8초다. 넘으면 판정 없이 두고 그 뒤에 끝나는 일은 무시한다.
const eligibilityRequestDeadline = Duration(seconds: 8);

typedef _Settled = ({Notice notice, Recommendation? rec});

class _ReportScreenState extends State<ReportScreen> {
  late Future<Notice?> _future = _load();

  /// 화면에 쓰는 판정. 공고 본문과 notice_version이 같은 것만 들어온다(없으면 판정 없는 화면). D-073
  Recommendation? _rec;

  /// 판정을 아직 기다리는 중(조건 줄·체크리스트는 자리표시)
  bool _eligPending = false;

  /// 늦게 온 판정과 함께 버전이 바뀐 공고를 다시 받았을 때의 새 본문
  Notice? _refetched;
  Timer? _waitTimer;
  Timer? _deadlineTimer;

  /// 불러오기 세대. 다시 불러오면 이전 일은 결과를 버린다
  int _gen = 0;
  SavedEntry? _savedEntry;
  bool? _saved;

  /// 이 리포트를 연 때 지원 건에 적혀 있던 '본 마감'. 마감 변경 배너는 이 값과 지금 마감이 다를 때만 보인다.
  /// 카드를 처음 그릴 때 한 번만 읽고, 그 뒤 지금 마감으로 기록한다(다음부터 저장함·홈 변경 표시가 사라짐).
  String? _seenAtOpen;
  bool _seenRecorded = false;

  /// 오류 화면에서 '다시 시도'를 눌러 다시 불러오는 중(스켈레톤을 흐려지며 보임)
  bool _retried = false;
  UserProfile? _profile;
  Map<String, Map<String, String>> _names = const {};
  Map<String, String> _categories = const {};

  // AI 상세 분석 (명세 §11): 크레딧 잔액과 받은 분석에 따라 버튼 모양이 달라진다.
  Credits? _credits;
  AnalysisResponse? _analysis;
  bool _agentLoaded = false;
  bool _agentBusy = false;

  /// '한 줄로 말하면' 말풍선 등장을 이 화면에서 이미 보였는지
  bool _summaryPlayed = false;

  /// 상세 분석 카드 등장을 이 화면에서 이미 보였는지
  bool _actionPlayed = false;
  late final AgentChipStore _agentStore = widget.agentStore ?? PrefsAgentChipStore();

  @override
  void initState() {
    super.initState();
    _loadExtras();
    _refreshAgent();
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    _deadlineTimer?.cancel();
    super.dispose();
  }

  /// 공고를 받고, 화면에 쓸 판정을 고른다 (eligibility-anywhere-spec §4.2~4.4).
  /// 공고 응답 오류는 그대로 던진다(오류 화면). 판정 쪽 오류는 모두 '판정 없음'으로 처리한다.
  Future<Notice?> _load() async {
    final gen = ++_gen;
    _waitTimer?.cancel();
    _deadlineTimer?.cancel();
    _rec = null;
    _eligPending = false;
    _refetched = null;
    // await 뒤에는 widget을 읽지 않는다(화면이 닫힌 뒤에도 끝나는 일이 있음)
    final repo = widget.repository;
    final id = widget.noticeId;
    final given = widget.recommendation;
    final shared = widget.shared;
    bool live() => mounted && gen == _gen;
    if (shared != null) {
      _rec = shared.asRecommendation; // 같은 응답에서 온 판정이라 다시 묻지 않는다
      return shared.notice;
    }
    final noticeFuture = repo.getNotice(id);
    // 판정 요청이 시작되는 순간부터 8초 한도를 센다
    Completer<void>? deadline;
    // 판정은 시작하는 순간 한도와 겨루게 묶는다. 나중에(공고가 온 뒤) 묶으면 어느 쪽이 먼저 끝났는지 알 수 없다
    Future<Object?>? early;
    if (given == null) {
      deadline = _startDeadline();
      early = _bounded(_fetchEligibility(repo, id), deadline); // 공고와 함께 시작
    }
    final notice = await noticeFuture;
    if (!live() || notice == null || given?.noticeVersion == notice.summary.noticeVersion) {
      _deadlineTimer?.cancel();
      if (live() && notice != null) {
        _rec = given;
      }
      return notice;
    }
    deadline ??= _startDeadline();
    final settled = _settle(repo, id, notice, early ?? _bounded(_fetchEligibility(repo, id), deadline), deadline, live);
    final quick = Completer<_Settled?>();
    _waitTimer = Timer(eligibilityFirstPaintWait, () {
      if (!quick.isCompleted) quick.complete(null);
    });
    settled.then(
      (s) {
        _waitTimer?.cancel();
        _deadlineTimer?.cancel();
        if (!quick.isCompleted) quick.complete(s);
      },
      onError: (Object _) {
        if (!quick.isCompleted) quick.complete(null);
      },
    );
    final first = await quick.future;
    if (!live()) return notice;
    if (first != null) {
      _rec = first.rec;
      return first.notice;
    }
    _eligPending = true;
    settled.then(
      (s) {
        if (!live()) return;
        setState(() {
          _eligPending = false;
          _rec = s.rec;
          if (!identical(s.notice, notice)) _refetched = s.notice;
        });
      },
      onError: (Object _) {
        if (!live()) return;
        setState(() => _eligPending = false); // 판정 없는 화면
      },
    );
    return notice;
  }

  /// 판정 요청 시작 시각부터 [eligibilityRequestDeadline]이 지나면 끝나는 한도
  Completer<void> _startDeadline() {
    final c = Completer<void>();
    _deadlineTimer?.cancel();
    _deadlineTimer = Timer(eligibilityRequestDeadline, () {
      if (!c.isCompleted) c.complete();
    });
    return c;
  }

  /// 한도가 먼저 지났다는 표시 ([_bounded])
  static final Object _expired = Object();

  /// [work]와 [deadline] 중 **실제로 먼저 끝난 쪽**의 값. 한도가 먼저면 [_expired].
  /// 일을 시작하는 순간에 불러야 한다(둘 다 끝난 뒤에 부르면 끝난 순서를 알 수 없다).
  /// 한도 전에 끝난 판정은 공고가 늦어도 쓰고, 한도 뒤에 끝난 판정은 공고보다 먼저 와 있어도 버린다.
  Future<Object?> _bounded(Future<Object?> work, Completer<void> deadline) {
    final out = Completer<Object?>();
    work.then(
      (v) {
        if (!out.isCompleted) out.complete(v);
      },
      onError: (Object e, StackTrace s) {
        if (!out.isCompleted) out.completeError(e, s);
      },
    );
    deadline.future.then((_) {
      if (!out.isCompleted) out.complete(_expired);
    });
    return out.future;
  }

  Future<Recommendation?> _fetchEligibility(NoticeRepository repo, String id) async {
    try {
      return await repo.getEligibility(id);
    } catch (_) {
      return null; // 오류 문구 없이 판정 없는 화면
    }
  }

  /// 받은 판정이 공고와 같은 버전이면 그대로, 어긋나면 그 공고의 받아 둔 응답을 버리고 공고와 판정을 한 번만 다시 받는다.
  /// 그래도 어긋나면 판정 없이 둔다(무한 반복 없음). 다시 받는 일까지 합쳐 [deadline] 안에 끝나야 하고,
  /// 한도가 지나면 판정 없이 끝내며 그 뒤에 끝나는 일은 무시한다. 화면이 닫혔거나 새로 불러왔으면([live]가 false) 더 하지 않는다.
  /// [eligibility]는 판정 요청을 시작할 때 [_bounded]로 묶은 것이다. 한도 전에 끝난 판정은 공고가 늦어도 쓰고,
  /// 한도 뒤에 끝난 판정은 공고보다 먼저 와 있어도 버린다.
  Future<_Settled> _settle(
    NoticeRepository repo,
    String id,
    Notice notice,
    Future<Object?> eligibility,
    Completer<void> deadline,
    bool Function() live,
  ) async {
    final _Settled none = (notice: notice, rec: null);
    try {
      final got = await eligibility;
      if (identical(got, _expired) || !live()) return none;
      final rec = got as Recommendation?;
      if (rec == null || rec.noticeVersion == notice.summary.noticeVersion) return (notice: notice, rec: rec);
      if (deadline.isCompleted) return none; // 한도가 지났으면 다시 받지 않는다
      forgetCachedNotice(repo, id);
      final fresh = await _bounded(repo.getNotice(id), deadline);
      if (identical(fresh, _expired) || !live() || fresh == null) return none;
      final again = await _bounded(_fetchEligibility(repo, id), deadline);
      if (identical(again, _expired) || !live()) return none;
      final freshNotice = fresh as Notice;
      final againRec = again as Recommendation?;
      return (notice: freshNotice, rec: againRec?.noticeVersion == freshNotice.summary.noticeVersion ? againRec : null);
    } catch (_) {
      return none;
    }
  }

  /// 크레딧과 받은 분석을 다시 읽는다. 읽지 못하면 이전 값을 두고, 버튼은 서버가 확인하게 둔다.
  Future<void> _refreshAgent() async {
    if (widget.shared != null) return; // 넘긴 공고는 상세 분석 대상이 아니다
    final repo = widget.repository;
    var credits = _credits;
    var analysis = _analysis;
    await Future.wait([
      () async {
        try {
          credits = await repo.getCredits();
        } catch (_) {}
      }(),
      () async {
        try {
          analysis = await repo.getAnalysis(widget.noticeId);
        } catch (_) {}
      }(),
    ]);
    if (!mounted) return;
    setState(() {
      _credits = credits;
      _analysis = analysis;
      _agentLoaded = true;
    });
    _recordTodoLines();
  }

  /// 받은 분석의 할 일 줄을 지원 건 옆에 적어 둔다('남은 할 일 N개'를 저장함·달력·브리핑이 센다). 지원 건이 아니면 하지 않는다.
  void _recordTodoLines() {
    final a = _analysis;
    if (a == null) return;
    ApplicationCaseScope.read(context)?.recordTodoLines(widget.noticeId, reportLines(a.report.todo));
  }

  Future<void> _startAnalysis(Notice notice) async {
    if (_agentBusy) return;
    _agentBusy = true;
    try {
      final done = await runAnalysisFlow(
        context,
        repository: widget.repository,
        store: _agentStore,
        noticeId: widget.noticeId,
        title: notice.summary.title,
        // 기다리는 화면 '공고 읽는 중' 단계에 보일 조건 이름(체크리스트 이름표, 중복 제외)
        readingHints: [
          for (final f in {
            for (final row in checklistRows(notice, _rec, _profileValue))
              ?row.field,
          })
            f,
        ],
      );
      await _refreshAgent();
      if (done == null || !mounted) return;
      await _openAnalysis(
        notice,
        done.response,
        skippedExperience: done.chips.experience.isEmpty,
        experienceNames: await _experienceNames(done.chips),
        justReceived: true,
      );
    } finally {
      _agentBusy = false;
    }
  }

  /// 이번 요청에서 학생이 고른 '해 본 것'의 칩 이름(형광펜 대상). 사전을 못 읽으면 칠하지 않는다.
  Future<List<String>> _experienceNames(AnalysisChips chips) async {
    if (chips.experience.isEmpty) return const [];
    try {
      final items = await widget.repository.dictionary('experience_chips');
      return [
        for (final id in chips.experience)
          ?items.where((i) => i.id == id).firstOrNull?.name,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// [justReceived]이고 새로 받은 응답(fromCache == false)이면 리포트 칸이 차례로 떠오른다. 받은 분석 보기는 바로 다 보인다.
  Future<void> _openAnalysis(
    Notice notice,
    AnalysisResponse response, {
    bool skippedExperience = false,
    List<String> experienceNames = const [],
    bool justReceived = false,
  }) =>
      Navigator.of(context).push(
        gwRoute(
          context,
          (_) => AnalysisReportScreen(
            response: response,
            title: notice.summary.title,
            repository: widget.repository,
            experienceNames: experienceNames,
            caseLineOf: () => _caseLine(notice.summary),
            receivedAt: _credits?.analysisReceivedAt(widget.noticeId),
            skippedExperience: skippedExperience,
            // 화면에 보이는 판정(공고와 같은 버전)과 같은 값. 없으면 리포트는 기본 순서
            eligibilityStatus: _rec?.eligibilityStatus,
            reveal: justReceived && !response.fromCache,
            // 리포트 아래 원문 버튼과 같은 곳을 연다(알림톡·넘긴 공고처럼 원문 링크가 없으면 버튼 없음)
            source: switch (notice.summary.sourceUrl) {
              final url? => (
                label: '${isSchoolSource(notice.sourceId) ? '학교 공지' : '원문'}에서 확인하기',
                onTap: () => _open(url),
              ),
              null => null,
            },
          ),
        ),
      );

  /// 본문 고치기(D-091): 확인 화면을 고치기 모드로 열고, 새 항목으로 다시 분석됐으면 이 화면을 새 항목으로 바꾼다.
  /// 같은 글이라 그대로 닫혔거나(null) 거절·오류로 돌아오지 않으면 이 화면은 그대로다.
  Future<void> _editShared(SharedNoticeItem old, ShareServices share) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final fresh = await navigator.push<SharedNoticeItem>(
      gwRoute(
        context,
        (_) => ShareConfirmScreen(
          repository: widget.repository,
          openUrl: widget.openUrl,
          share: share,
          input: old.input,
          initialText: old.text ?? '',
          today: widget.today,
          editing: old,
        ),
      ),
    );
    if (fresh == null || !mounted) return;
    unawaited(
      navigator.pushReplacement(
        gwRoute(
          context,
          (_) => ReportScreen(
            repository: widget.repository,
            noticeId: fresh.notice.summary.noticeId,
            openUrl: widget.openUrl,
            today: widget.today,
            shared: fresh,
            share: share,
          ),
        ),
      ),
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(keepAll('고친 글로 다시 분석했습니다.'))));
  }

  Future<void> _openCredits() async {
    await Navigator.of(context).push(gwRoute(context, (_) => CreditsScreen(repository: widget.repository)));
    if (mounted) _refreshAgent();
  }

  Future<void> _loadExtras() async {
    final repo = widget.repository;
    if (widget.shared == null) {
    try {
      final saved = await repo.listSaved();
      final mine = saved.where((e) => e.notice.noticeId == widget.noticeId);
      if (mounted) {
        setState(() {
          _saved = mine.isNotEmpty;
          _savedEntry = mine.firstOrNull;
        });
      }
    } catch (_) {
      // 저장 상태를 못 읽어도 리포트는 보여준다.
    }
    }
    try {
      final profile = await repo.getProfile();
      final names = {
        for (final d in const ['majors', 'universities']) d: {for (final i in await repo.dictionary(d)) i.id: i.name},
      };
      final categories = await repo.categoryNames();
      if (mounted) {
        setState(() {
          _profile = profile;
          _names = names;
          _categories = categories;
        });
      }
    } catch (_) {
      // 체크리스트에 내 정보 이름만 빠진다.
    }
  }

  String? _profileValue(String field) {
    final p = _profile;
    if (p == null) return null;
    return switch (field) {
      'university_id' => p.universityId == null ? null : _names['universities']?[p.universityId] ?? p.universityId,
      'major_id' => p.majorId == null ? null : _names['majors']?[p.majorId] ?? p.majorId,
      'grade' => p.grade == null ? null : '${p.grade}학년',
      'enrollment_status' => switch (p.enrollmentStatus) {
        'enrolled' => '재학',
        'on_leave' => '휴학',
        'graduated' => '졸업',
        _ => null,
      },
      _ => null,
    };
  }

  Future<void> _toggleSave(Notice notice) async {
    final messenger = ScaffoldMessenger.of(context);
    final shellNav = ShellNavScope.maybeOf(context);
    final wasSaved = _saved == true;
    try {
      if (wasSaved) {
        await widget.repository.deleteSaved(widget.noticeId);
      } else {
        await widget.repository.saveNotice(widget.noticeId);
      }
      if (!mounted) return;
      setState(() => _saved = !wasSaved);
      if (!wasSaved) _recordTodoLines(); // 분석을 받은 공고를 저장하면 남은 할 일도 센다
      // 마감일이 있는 공고를 저장했고 탭 화면이 첫 화면이면 '달력에서 보기'로 쌓인 화면을 닫고 그 마감일로 간다(§7)
      if (!wasSaved && notice.summary.applicationDeadline != null && shellNav != null && shellNav.attached) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text('공고가 저장되었습니다.'),
              persist: false,
              action: SnackBarAction(
                label: '달력에서 보기',
                onPressed: () {
                  messenger.hideCurrentSnackBar();
                  shellNav.showCalendarFor(widget.noticeId);
                },
              ),
            ),
          );
      } else {
        messenger.showSnackBar(SnackBar(content: Text(wasSaved ? '저장이 취소되었습니다.' : '공고가 저장되었습니다.')));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
    }
  }

  Future<void> _openRelated(String noticeId) => Navigator.of(context).push(
    gwRoute(
      context,
      (_) => ReportScreen(
        repository: widget.repository,
        noticeId: noticeId,
        openUrl: widget.openUrl,
        today: widget.today,
      ),
    ),
  );

  Future<void> _open(String url) async {
    final ok = await widget.openUrl(Uri.parse(url));
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('원문을 열지 못했습니다.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    // 스크롤하면 위 막대에 공고 제목이 나타난다.
    return FutureBuilder(
      future: _future,
      builder: (context, snapshot) => Scaffold(
        backgroundColor: context.gw.card,
        appBar: GwTopBar(title: snapshot.hasError ? null : snapshot.data?.summary.title),
        body: Builder(
          builder: (context) {
            if (snapshot.connectionState != ConnectionState.done) {
              // 오류 화면에서 '다시 시도'를 누른 뒤에는 스켈레톤이 흐려지며 나타난다(처음 열 때는 그대로)
              if (_retried) {
                return TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: GwMotion.of(context, GwMotion.swap),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, child) => Opacity(opacity: v, child: child),
                  child: const ReportSkeleton(),
                );
              }
              return const ReportSkeleton();
            }
            _retried = false;
            if (snapshot.hasError) {
              return MessageView.error(
                snapshot.error!,
                onRetry: () => setState(() {
                  _retried = true;
                  _future = _load();
                }),
              );
            }
            final notice = _refetched ?? snapshot.data;
            if (notice == null) {
              return const MessageView(title: '공고를 찾을 수 없습니다', detail: '학교 공지에서 삭제되었거나 아직 정리 중일 수 있습니다.');
            }
            return _body(notice);
          },
        ),
      ),
    );
  }

  /// 상세 분석 머리에 보일 한 줄. 저장한 공고(지원 건)만.
  String? _caseLine(NoticeSummary n) {
    final kase = ApplicationCaseScope.read(context)?[widget.noticeId];
    if (kase == null) return null;
    final v = caseView(n, kase, now: widget.today ?? DateTime.now());
    return ['내 지원', v.stateLabel!, if (v.next != null) v.next!.text, v.remaining].join(' · ');
  }

  void _recordSeen(ApplicationCaseStore cases, ApplicationCase kase, NoticeSummary n) {
    if (_seenRecorded) return;
    _seenRecorded = true;
    _seenAtOpen = kase.seenDeadline;
    WidgetsBinding.instance.addPostFrameCallback((_) => cases.markDeadlineSeen(n.noticeId, n.applicationDeadline));
  }

  Future<void> _caseAction(Future<bool> Function(String) action, {String? done}) async {
    final cases = ApplicationCaseScope.read(context);
    if (cases == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await action(widget.noticeId);
    if (!ok || done == null) return;
    // 되돌리기 버튼이 있어도 저절로 닫히게(persist: false), 앞 알림은 바로 닫고 새 알림을 띄운다
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(done),
          persist: false,
          action: SnackBarAction(label: '되돌리기', onPressed: () => cases.undo(widget.noticeId)),
        ),
      );
  }

  Widget _body(Notice notice) {
    final n = notice.summary;
    final today = widget.today ?? DateTime.now();
    final rec = _rec;
    final cases = ApplicationCaseScope.maybeOf(context);
    final kase = cases?[widget.noticeId];
    if (cases != null && kase != null) _recordSeen(cases, kase, n);
    // 화면을 열 때 읽은 '본 마감'은 저장을 취소해 지원 건이 사라져도 그대로 쓴다(숨겼던 변경 배너가 다시 나와 내용이 밀리지 않게)
    final seenChange = _seenRecorded && _seenAtOpen == deadlineKey(n.applicationDeadline);
    final changed = _savedEntry != null && _savedEntry!.deadlineChanged && !seenChange ? _savedEntry : null;
    final c = context.gw;
    final checks = checklistRows(notice, rec, _profileValue);
    // 넘긴 공고 중 신청·접수·모집 말도 마감도 없는 안내 글(D-068): 지원 전 체크리스트·조건 줄·마감 미상 문구를 숨긴다
    final info = widget.shared?.isInfo ?? false;
    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverList.list(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            Pill(_categories[n.category] ?? n.category, tone: PillTone.neutral),
                            if (info) const Pill('안내 글', tone: PillTone.neutral),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          keepTitle(n.title),
                          style: TextStyle(fontSize: 24, height: 1.42, fontWeight: FontWeight.w700, color: c.ink),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              widget.shared?.fromWebSearch == true ? webSearchSourceName : sourceNames[notice.sourceId] ?? '학교 공지',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.sub),
                            ),
                            if (n.published != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.calendar_today_rounded, size: 14, color: c.muted),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${shortDate(n.published!)} ${widget.shared != null ? (widget.shared!.fromWebSearch ? '저장' : '넘김') : n.sourceUrl == null ? '발송' : '게시'}',
                                    style: TextStyle(fontSize: 14, color: c.muted),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        // 마감 날짜·남은 날은 첫 화면에서 이 줄 하나에만 (D-083)
                        _StatusLine(
                          line: reportStatusLine(
                            n,
                            today,
                            eventDay: sharedEventDay(notice),
                            pastEvent: isPastSharedEvent(notice),
                            // 안내 글은 마감이 없는 게 당연하므로 '상태 미확인'·'마감일 미상'을 두지 않는다 (D-068)
                            hideMissing: info,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (changed != null)
                    _ChangeBanner(
                      entry: changed,
                      headShowsNow:
                          n.applicationDeadline != null && n.lifecycleStatus != 'closed' && n.lifecycleStatus != 'removed',
                    ),
                  _Verdict(
                    notice: n,
                    recommendation: rec,
                    rows: checks,
                    info: info,
                    benefits: widget.shared?.benefits ?? const [],
                    conditionPending: _eligPending,
                  ),
                  // 결론 카드를 가리키는 첫 1회 말풍선(D-085). 조건 줄이 있을 때만
                  FirstTip(
                    id: FirstTipId.reportVerdict,
                    enabled: !info && n.lifecycleStatus != 'closed' && n.lifecycleStatus != 'removed',
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  ),
                  // 넘긴 글 본문(D-091): 결론 카드 바로 아래, 시연 첫 화면에 보이도록. 본문 없는 예전 응답이면 칸 없음
                  if (widget.shared case final SharedNoticeItem item? when item.text != null && !item.fromWebSearch)
                    SharedBodySection(
                      text: item.text!,
                      fromCapture: item.input == ShareInput.imageOcr,
                      onEdit: switch (widget.share) {
                        final share? => () => _editShared(item, share),
                        null => null,
                      },
                    ),
                ],
              ),
              // 저장·저장 취소로 카드가 생기거나 사라져도 보던 줄이 밀리지 않게, 카드 자리는 늘 두고
              // 보이는 영역 위에서 높이가 바뀌면 같은 프레임에 스크롤 위치를 그만큼 옮긴다
              _ScrollAnchoredBox(
                child: GwReveal(
                  child: cases != null && kase != null
                    ? _CaseCard(
                        view: caseView(n, kase, now: today),
                        todoLeft: todoLeftText(cases, widget.noticeId, caseView(n, kase, now: today)),
                        kase: kase,
                        onStart: () => _caseAction(cases.startPreparing),
                        onApplied: () => _caseAction(cases.markApplied, done: '신청 완료로 표시했습니다.'),
                        onSkip: () => _caseAction(cases.markSkipped, done: '이번엔 안 함으로 표시했습니다.'),
                        onUndo: () => _caseAction(cases.undo),
                        onOpen: _open,
                      )
                    : null,
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 24),
                sliver: SliverList.list(
                  // 순서(D-083, D-055 순서를 바꿈): 요약 → 추천 이유 → 지원 조건 → 상세 분석 → 일정 → 포스터·원문 확인 안내·관련 공지
                  children: [
                    if (notice.description != null)
                      _SummaryBubble(
                        text: notice.description!,
                        sourceId: notice.sourceId,
                        wasPlayed: () => _summaryPlayed,
                        onPlayed: () => _summaryPlayed = true,
                      ),
                    // 목록에서 왔든 1건 판정에서 왔든 이유 코드가 있으면 같은 문장(옛 서버 판정 응답은 코드가 없어 구역 없음)
                    if (rec != null && widget.shared == null && _hasPersonalReason(rec)) _Reasons(recommendation: rec),
                    if (!info)
                      GwFade(
                        id: _eligPending,
                        child: _eligPending
                            ? const _ChecklistPlaceholder()
                            : _Checklist(
                                rows: checks,
                                status: rec?.eligibilityStatus,
                                notice: notice,
                              ),
                      ),
                    if (widget.shared == null)
                    AnalysisAction(
                      loaded: _agentLoaded,
                      credits: _credits,
                      analysis: _analysis,
                      receivedAt: _credits?.analysisReceivedAt(widget.noticeId),
                      onStart: () => _startAnalysis(notice),
                      onOpenResult: () => _openAnalysis(notice, _analysis!),
                      onOpenCredits: _openCredits,
                      wasPlayed: () => _actionPlayed,
                      onPlayed: () => _actionPlayed = true,
                    ),
                    // 상세 분석 카드를 가리키는 첫 1회 말풍선(D-085). 결론 카드 말풍선을 닫은 뒤, 아직 받지 않은 공고에서만
                    if (widget.shared == null)
                      FirstTip(
                        id: FirstTipId.reportAnalysis,
                        after: const [FirstTipId.reportVerdict],
                        enabled: _agentLoaded && _analysis == null,
                        arrowStart: 40,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      ),
                    _Schedule(notice: notice, today: today, info: info, shared: widget.shared),
                    if (notice.posterUrl case final url?) NoticePoster(key: ValueKey(url), url: url),
                    // D-006: 원문 확인이 24시간을 넘으면 알린다. 원문은 아래 '학교 공지에서 보기'(교외 공고는 '원문에서 보기')로 연다.
                    // 알림톡은 보낸 뒤 바뀌지 않으므로 원문 재확인 안내를 하지 않는다 (D-019)
                    if (n.sourceUrl != null)
                      if (staleNotice(notice.lastVerifiedAt, DateTime.now().toUtc()) case final stale?) _StaleBox(text: stale),
                    if (notice.relatedNotices.isNotEmpty) _Related(notices: notice.relatedNotices, onOpen: _openRelated),
                  ],
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // D-040: 폰 알림으로만 받은 알림톡은 알림 본문 한도로 뒷부분이 빠졌을 수 있다
                if (notice.bodyPreview) ...[
                  Text(
                    keepAll('카카오톡 알림 미리보기로 받은 내용이라 본문 일부만 보일 수 있습니다. 전체 내용은 학교 카카오톡 채널에서 확인해 주십시오.'),
                    textAlign: TextAlign.center,
                    style: captionStyle(context),
                  ),
                  const SizedBox(height: 10),
                ],
              Row(
                children: [
                  if (_saved != null) ...[
                    SizedBox(
                      width: 56,
                      height: 56,
                      child: IconButton(
                        tooltip: _saved! ? '저장 취소' : '저장',
                        style: IconButton.styleFrom(backgroundColor: c.chip, foregroundColor: c.onChip),
                        icon: GwIconSwap(id: _saved, child: GwIcon(GwGlyph.saved, filled: _saved!, color: c.onChip)),
                        onPressed: () => _toggleSave(notice),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: switch (notice.summary.sourceUrl) {
                      final url? => FilledButton.icon(
                        onPressed: () => _open(url),
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: GwSwap(
                          id: rec?.eligibilityStatus == 'needs_check',
                          child: Text('${isSchoolSource(notice.sourceId) ? '학교 공지' : '원문'}에서 ${rec?.eligibilityStatus == 'needs_check' ? '확인하기' : '보기'}'),
                        ),
                      ),
                      // D-025: 알림톡 본문에 적힌 학교 사이트(스마트케어 등). 사이트는 수집하지 않고 열기만 한다
                      // 캡처 글자 인식으로 읽은 주소는 l·I·1이 섞여 믿을 수 없어 누르는 링크로 쓰지 않는다 (D-068)
                      // 웹에서 찾은 공고(D-095): 주소는 공고 원문이라 학교 사이트여도 '신청 사이트'로 부르지 않는다
                      null when widget.shared?.fromWebSearch == true =>
                        notice.applyUrl == null
                            ? Text('원문 주소가 없습니다.', textAlign: TextAlign.center, style: captionStyle(context))
                            : FilledButton.icon(
                                onPressed: () => _open(notice.applyUrl!),
                                iconAlignment: IconAlignment.end,
                                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                                label: GwSwap(
                                  id: rec?.eligibilityStatus == 'needs_check',
                                  child: Text('원문에서 ${rec?.eligibilityStatus == 'needs_check' ? '확인하기' : '보기'}'),
                                ),
                              ),
                      null when notice.applyUrl != null && widget.shared?.input != ShareInput.imageOcr => FilledButton.icon(
                        onPressed: () => _open(notice.applyUrl!),
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        // 학교 사이트(D-025)는 신청 사이트, 넘긴 글에 적힌 다른 주소(학교 밖 찾기 원문·신청 폼 등)는 링크
                        label: Text(isSchoolSite(notice.applyUrl!) ? '신청 사이트 열기' : '링크 열기'),
                      ),
                      null when widget.shared != null => Text(
                        keepAll('카카오톡에서 넘긴 공고라 원문 링크가 없습니다. 넘긴 글은 내 계정에만 저장됩니다.'),
                        textAlign: TextAlign.center,
                        style: captionStyle(context),
                      ),
                      // D-019: 알림톡은 열 수 있는 웹 원문이 없다. 받은 카톡 메시지가 원문이다
                      null => Text(
                        keepAll('카카오톡 알림톡으로 받은 공지라 원문 링크가 없습니다.'),
                        textAlign: TextAlign.center,
                        style: captionStyle(context),
                      ),
                    },
                  ),
                ],
              ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 머리 상태 줄을 찾는 키 (테스트용)
const reportStatusLineKey = ValueKey('report-status-line');

/// 머리 상태 줄 (D-083): '모집 중 · 12월 10일 마감(D-8)'. 7일 안이면 남은 날 부분만 `urgent` 700.
/// 화면 읽기는 이 줄에서 마감을 한 번 읽는다.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.line});

  final ({String text, String? left, bool urgent}) line;

  @override
  Widget build(BuildContext context) {
    // 모집 상태 미확인인 안내 글처럼 보일 글이 없으면 줄도 간격도 없다
    if (line.text.isEmpty) return const SizedBox.shrink();
    final c = context.gw;
    final style = TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w500, color: c.body);
    final left = line.left;
    final split = left == null ? -1 : line.text.lastIndexOf('($left)');
    final spoken = line.text.replaceAll(' · ', ', ').replaceAll('(', ', ').replaceAll(')', '');
    return Semantics(
      key: reportStatusLineKey,
      container: true,
      label: spoken,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text.rich(
          TextSpan(
            style: style,
            children: split < 0
                ? [TextSpan(text: line.text)]
                : [
                    TextSpan(text: line.text.substring(0, split + 1)),
                    TextSpan(
                      text: left,
                      style: line.urgent ? TextStyle(fontWeight: FontWeight.w700, color: c.urgent) : null,
                    ),
                    const TextSpan(text: ')'),
                  ],
          ),
        ),
      ),
    );
  }
}

/// 결론 카드를 찾는 키 (테스트용)
const reportVerdictKey = ValueKey('report-verdict');

/// 결론 카드 머리 'OO님 기준' 글을 찾는 키 (테스트용)
const reportVerdictNameKey = ValueKey('report-verdict-name');

/// 결론 카드 조건 줄 아래 이유 한 줄을 찾는 키 (테스트용)
const reportVerdictReasonKey = ValueKey('report-verdict-reason');

/// 결론 카드 (home-report-clarity-spec B1, D-083): 머리 상태 줄 아래에 조건(+ 이유 한 줄) → (혜택) → 추천.
/// 조건 판정은 서버 값 그대로이고, 개수는 체크리스트와 같은 줄에서 센다. 마감은 머리 상태 줄이 맡아 여기에는 없다.
/// 모집이 끝났거나(closed) 삭제된(removed) 공고는 카드가 없다(상태는 머리 상태 줄).
class _Verdict extends StatelessWidget {
  const _Verdict({
    required this.notice,
    required this.recommendation,
    required this.rows,
    this.info = false,
    this.benefits = const [],
    this.conditionPending = false,
  });

  final NoticeSummary notice;

  /// 판정이 아직 오지 않아 '조건' 줄 자리를 자리표시로 둔다 (eligibility-anywhere-spec §4.4)
  final bool conditionPending;

  /// 넘긴 공고의 혜택(D-068). 있으면 '혜택' 줄에 한 줄씩. 공용 공고는 늘 빈 목록
  final List<String> benefits;

  /// 넘긴 안내 글(D-068): 조건 줄을 보이지 않는다
  final bool info;
  final Recommendation? recommendation;
  final List<CheckRow> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final n = notice;
    final rec = recommendation;
    final lines = <({IconData icon, String name, String value, Color color, String spoken, List<String> items})>[];
    (String, String)? reasonLine;
    if (n.lifecycleStatus != 'closed' && n.lifecycleStatus != 'removed') {
      if (conditionPending && !info) {
        lines.add((
          icon: Icons.checklist_rounded,
          name: '조건',
          value: '',
          color: c.sub,
          spoken: '조건 불러오는 중',
          items: const [],
        ));
      } else if (rec != null && !info) {
        final (value, kind) = verdictCondition(rec.eligibilityStatus, rows);
        final color = switch (kind) {
          'met' => c.accent,
          'not_met' => c.urgent,
          _ => c.check,
        };
        reasonLine = verdictReasonLine(rec.eligibilityStatus, rows);
        final spoken = value.startsWith('조건') || value.startsWith('지원 조건') ? value : '조건 $value';
        lines.add((
          icon: Icons.checklist_rounded,
          name: '조건',
          value: value,
          color: color,
          spoken: [
            spoken,
            if (reasonLine != null) '${reasonLine.$1}${reasonLine.$2}',
          ].join(', ').replaceAll(' · ', ' '),
          items: const [],
        ));
      }
      // 혜택 줄. 혜택마다 한 줄, 글자가 커지면 줄바꿈(말줄임 없음)
      if (benefits.isNotEmpty) {
        lines.add((
          icon: Icons.card_giftcard_rounded,
          name: '혜택',
          value: benefits.first,
          color: c.ink,
          spoken: '혜택 ${benefits.join(', ')}',
          items: benefits,
        ));
      }
      final reason = homeReason(rec, personalized: true);
      if (reason.isNotEmpty) {
        lines.add((
          icon: Icons.star_outline_rounded,
          name: '추천',
          value: '$reason 관련',
          color: c.accent,
          spoken: '$reason 관련',
          items: const [],
        ));
      }
    }
    if (lines.isEmpty) return const SizedBox.shrink();
    // 값 첫 줄 높이(15 × 줄 간격 1.4, 글자 배율 반영). 아이콘·이름표를 이 높이 안에서 가운데 맞춘다.
    final scaler = MediaQuery.textScalerOf(context);
    final firstLine = scaler.scale(15) * 1.4;
    // 'OO님 기준': 내 정보로 낸 결론이라는 표시. 로그인 표시 이름이 있고 내 정보로 정한 결과가 있을 때만(게스트는 없음).
    // 이름은 화면에서만 쓰고 서버·AI로 보내지 않는다(report-reminder-spec §4.2).
    final name = rec != null ? GuestScope.nameOf(context) : null;
    return Semantics(
      key: reportVerdictKey,
      container: true,
      label: [if (name != null) '$name님 기준', for (final l in lines) l.spoken].join(', '),
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (name != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '$name님 기준',
                  key: reportVerdictNameKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.muted),
                ),
              ),
            for (final (i, l) in lines.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: firstLine,
                    child: Center(child: Icon(l.icon, size: scaler.scale(18), color: c.muted)),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: scaler.scale(44),
                    height: firstLine,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        l.name,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.sub),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GwFade(
                      id: conditionPending && l.name == '조건' && l.value.isEmpty,
                      child: conditionPending && l.name == '조건' && l.value.isEmpty
                        // 조건 값 + 이유 한 줄 자리(판정이 와서 이유 줄이 생겨도 아래가 덜 밀리게)
                        ? GwSkeleton(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  height: firstLine,
                                  child: const Align(
                                    alignment: Alignment.centerLeft,
                                    child: SkeletonBox(width: 120, height: 16),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                SizedBox(
                                  height: scaler.scale(14) * 1.45,
                                  child: const Align(
                                    alignment: Alignment.centerLeft,
                                    child: SkeletonBox(width: 200, height: 14),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : l.items.isEmpty
                        ? Text(
                            keepAll(l.value),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: l.color),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (j, item) in l.items.indexed) ...[
                                if (j > 0) const SizedBox(height: 4),
                                Text(
                                  keepAll(item),
                                  style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: l.color),
                                ),
                              ],
                            ],
                          ),
                    ),
                  ),
                ],
              ),
              // 이유 한 줄은 카드 전체 폭(360 폭에서도 '취득을 희망하는 분'처럼 판단에 필요한 끝말이 남게)
              if (l.name == '조건' && reasonLine != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _TwoLineText(
                    key: reportVerdictReasonKey,
                    text: reasonLine.$1,
                    tail: reasonLine.$2,
                    style: TextStyle(fontSize: 14, height: 1.45, fontWeight: FontWeight.w500, color: c.body),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 이유 한 줄에서 먼저 접는 괄호: '등'으로 끝나는 예시 나열(예: '(기사, 산업기사, 기능사, 기술사 등)')만.
/// 대상을 좁히는 괄호('(전자공학과, 전기공학과 재학생만)', '(졸업예정자는 제외)')는 '등'으로 끝나지 않아 접지 않는다
final foldableParen = RegExp(r'\(([^()]*[,·/、][^()]*\s등)\)');

/// 최대 두 줄 글. 넘치면 먼저 긴 괄호 안(예시 나열)을 '(…)'로 접고, 그래도 넘치면 [text] 끝을 '…'로 줄인다.
/// [tail](' 외 2개')은 늘 끝에 보인다. 예: '국가기술자격증(기사, 산업기사, …) 취득을 희망하는 분' → '국가기술자격증(…) 취득을 희망하는 분'.
class _TwoLineText extends StatelessWidget {
  const _TwoLineText({super.key, required this.text, required this.tail, required this.style});

  final String text;
  final String tail;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        bool fits(String s) {
          final p = TextPainter(
            text: TextSpan(text: s, style: DefaultTextStyle.of(context).style.merge(style)),
            textDirection: direction,
            textScaler: scaler,
            maxLines: 2,
          )..layout(maxWidth: box.maxWidth);
          final ok = !p.didExceedMaxLines;
          p.dispose();
          return ok;
        }

        var shown = keepAll('$text$tail');
        if (!box.maxWidth.isFinite || fits(shown)) return Text(shown, maxLines: 2, overflow: TextOverflow.clip, style: style);
        // 쉼표 등으로 나열한 예시 괄호('기사, 산업기사, …')는 원문 끝말(대상·조건)보다 덜 중요해 먼저 접는다.
        // 제외·한정처럼 지원 여부를 바꾸는 말이 든 괄호('휴학생 및 졸업예정자는 제외')는 접지 않는다
        final folded = text.replaceAllMapped(foldableParen, (_) => '(…)');
        shown = keepAll('$folded$tail');
        if (fits(shown)) return Text(shown, maxLines: 2, overflow: TextOverflow.clip, style: style);
        // 그래도 넘치면 낱말 묶음(keepAll) 없이 글자 단위로 줄을 바꿔 끝말을 남긴다(좁은 폭·큰 글자에서 긴 낱말이 한 줄을 다 먹지 않게)
        shown = '$folded$tail';
        if (!fits(shown)) {
          // 두 줄에 들어가는 가장 긴 앞부분을 찾는다
          final chars = folded.characters.toList();
          var lo = 0;
          var hi = chars.length;
          while (lo < hi) {
            final mid = (lo + hi + 1) ~/ 2;
            if (fits('${chars.take(mid).join().trimRight()}…$tail')) {
              lo = mid;
            } else {
              hi = mid - 1;
            }
          }
          shown = '${chars.take(lo).join().trimRight()}…$tail';
        }
        return Text(shown, maxLines: 2, overflow: TextOverflow.clip, style: style);
      },
    );
  }
}

/// 한 칸짜리 슬리버. 칸의 위쪽이 보이는 영역보다 위에 있을 때 높이가 바뀌면(생김·사라짐 포함) 같은 프레임에
/// 스크롤 위치를 바뀐 만큼 옮겨, 화면에 보이던 아래 내용이 움직이지 않게 한다. 칸이 화면 안에서 시작하면(맨 위 근처)
/// 그 자리에서 늘고 줄어든다. 움직임 효과가 없어 애니메이션 줄이기 설정과 무관하다.
class _ScrollAnchoredBox extends SingleChildRenderObjectWidget {
  const _ScrollAnchoredBox({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScrollAnchoredBox();
}

class _RenderScrollAnchoredBox extends RenderSliverToBoxAdapter {
  double? _extent;

  @override
  void performLayout() {
    final box = child;
    var extent = 0.0;
    if (box != null) {
      box.layout(constraints.asBoxConstraints(), parentUsesSize: true);
      extent = box.size.height;
    }
    final before = _extent;
    _extent = extent;
    if (before != null && constraints.scrollOffset > 0) {
      // 스크롤 0보다 위로는 옮기지 않는다
      final correction = math.max(extent - before, -(constraints.precedingScrollExtent + constraints.scrollOffset));
      if (correction.abs() > 0.01) {
        geometry = SliverGeometry(scrollOffsetCorrection: correction);
        return;
      }
    }
    super.performLayout();
  }
}

/// '내 지원' 카드 (care-loop-impl-spec §4). 저장한 공고에만 보인다.
/// 리포트 '내 지원' 카드. 신청 완료로 바뀌면 셋째 막대가 찬 모습을 700ms 보인 뒤(버튼은 눌리지 않음)
/// 한 줄짜리 낮은 카드로 220ms 서로 흐려지며 바뀐다(now-card-motion-1205-spec §3). 되돌리면 바로 지금 상태.
class _CaseCard extends StatefulWidget {
  const _CaseCard({
    required this.view,
    required this.todoLeft,
    required this.kase,
    required this.onStart,
    required this.onApplied,
    required this.onSkip,
    required this.onUndo,
    required this.onOpen,
  });

  final CaseView view;
  final String? todoLeft;
  final ApplicationCase kase;
  final VoidCallback onStart;
  final VoidCallback onApplied;
  final VoidCallback onSkip;
  final VoidCallback onUndo;
  final void Function(String url) onOpen;

  @override
  State<_CaseCard> createState() => _CaseCardState();
}

class _CaseCardState extends State<_CaseCard> {
  /// 신청 완료 직전의 모습(상태·보기). 머무는 동안만 있다
  CaseState? _heldState;
  CaseView? _heldView;
  Timer? _hold;

  @override
  void didUpdateWidget(_CaseCard old) {
    super.didUpdateWidget(old);
    final from = old.kase.state;
    if (widget.kase.state == CaseState.applied &&
        (from == CaseState.saved || from == CaseState.preparing) &&
        !old.view.ended &&
        MediaQuery.maybeDisableAnimationsOf(context) != true) {
      _heldState = from;
      _heldView = old.view;
      _hold?.cancel();
      _hold = Timer(CaseMotion.hold, () {
        if (mounted) setState(() => _heldState = _heldView = null);
      });
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final held = _heldState != null && w.kase.state == CaseState.applied;
    final view = held ? _heldView! : w.view;
    final full = held || !(view.ended || !caseSteps.contains(w.kase.state));
    final card = _CaseCardView(
      key: ValueKey(full),
      view: view,
      todoLeft: held ? null : w.todoLeft,
      kase: w.kase,
      heldState: held ? _heldState : null,
      onStart: w.onStart,
      onApplied: w.onApplied,
      onSkip: w.onSkip,
      onUndo: w.onUndo,
      onOpen: w.onOpen,
    );
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return card;
    return AnimatedSize(
      duration: CaseMotion.swap,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: CaseMotion.swap,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeOutCubic,
        layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
        child: card,
      ),
    );
  }
}

class _CaseCardView extends StatelessWidget {
  const _CaseCardView({
    super.key,
    required this.heldState,
    required this.view,
    required this.todoLeft,
    required this.kase,
    required this.onStart,
    required this.onApplied,
    required this.onSkip,
    required this.onUndo,
    required this.onOpen,
  });

  final CaseView view;

  /// 신청 완료 직후 머무는 동안 버튼을 그릴 직전 상태(저장·준비 중). 그동안 막대는 신청함까지 차고 버튼은 눌리지 않는다
  final CaseState? heldState;

  /// '남은 할 일 N개'(상세 분석에서 받은 할 일이 남았을 때). 없으면 null
  final String? todoLeft;
  final ApplicationCase kase;
  final VoidCallback onStart;
  final VoidCallback onApplied;
  final VoidCallback onSkip;
  final VoidCallback onUndo;
  final void Function(String url) onOpen;

  /// 버튼 줄이 바뀔 때 서로 흐려지게(260ms) 하고 높이 바뀜은 220ms에 맡긴다(애니메이션 줄이기면 바로)
  Widget _fadeButtons(BuildContext context, Widget row) {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return row;
    return AnimatedSize(
      duration: CaseMotion.swap,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: AnimatedSwitcher(
        duration: CaseMotion.buttons,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeOutCubic,
        layoutBuilder: (current, previous) =>
            Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
        child: row,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final next = view.next;
    final held = heldState != null;
    final state = held ? heldState : (view.ended ? null : kase.state);
    final openUrl = state == CaseState.preparing ? next?.url : null;
    // 카드 안 버튼은 모두 높이 44·글자 15(ui-style 보조 버튼 크기). 중요도는 모양으로만: 채움 → 연한 바탕 → 글자
    final label = Theme.of(context).textTheme.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0);
    const size = Size(0, 44);
    const pad = EdgeInsets.symmetric(horizontal: 18);
    Widget primary(String text, VoidCallback onPressed) => FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(minimumSize: size, padding: pad, textStyle: label),
      child: Text(text),
    );
    Widget plain(String text, VoidCallback onPressed) => TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(minimumSize: size, padding: const EdgeInsets.symmetric(horizontal: 12), textStyle: label),
      child: Text(text),
    );
    // 버튼 줄이 바뀌면 서로 흐려지며(260ms) 높이는 220ms에 바뀐다
    final buttonsKey = '${held ? heldState!.name : kase.state.name}/${state?.name}/${openUrl != null}';
    final buttons = <Widget>[
      if (state == CaseState.saved) ...[
        primary('준비 시작', onStart),
        plain('이번엔 안 함', onSkip),
      ],
      if (state == CaseState.preparing) ...[
        if (openUrl != null) primary(openUrl == kase.applyUrl ? '신청 사이트 열기' : '원문 열기', () => onOpen(openUrl)),
        if (openUrl != null) SoftButton(label: '신청 완료 표시', onPressed: onApplied, icon: null) else primary('신청 완료 표시', onApplied),
        plain('이번엔 안 함', onSkip),
      ],
      if (!held && (kase.state == CaseState.applied || kase.state == CaseState.skipped)) plain('되돌리기', onUndo),
    ];
    // 요약 카드(연두)와 구분되게 흰 바탕 + 얇은 테두리
    final decoration = BoxDecoration(
      color: c.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: c.line),
    );
    final head = Text('내 지원', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.sub));
    // 마감 날짜·남은 날은 머리 상태 줄 하나에만 둔다(D-083). 카드는 상태와 다음 행동만

    // 끝난 건(신청함·안 함·마감 지남·모집 끝남·삭제됨): 한 줄로 낮게. 되돌릴 수 있으면 오른쪽에 되돌리기
    final step = held ? caseSteps.indexOf(CaseState.applied) : caseSteps.indexOf(kase.state);
    if (!held && (view.ended || step < 0)) {
      return Container(
        margin: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        constraints: const BoxConstraints(minHeight: 60),
        decoration: decoration,
        child: Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [head, Pill(view.stateLabel!, tone: PillTone.neutral)],
              ),
            ),
            _fadeButtons(context, Row(key: ValueKey(buttonsKey), mainAxisSize: MainAxisSize.min, children: buttons)),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head,
          const SizedBox(height: 12),
          CaseSteps(current: step),
          if (next != null) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Icon(Icons.arrow_forward_rounded, size: 18, color: c.accent),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GwSwap(
                    id: next.text,
                    child: Text(
                      keepAll(next.text),
                      style: TextStyle(fontSize: 16, height: 1.45, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                  ),
                ),
              ],
            ),
          ],
          GwReveal(
            child: todoLeft == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 6, left: 26),
                    child: GwSwap(
                      id: todoLeft,
                      child: Text(todoLeft!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.accent)),
                    ),
                  ),
          ),
          if (buttons.isNotEmpty) ...[
            const SizedBox(height: 12),
            IgnorePointer(
              ignoring: held,
              child: _fadeButtons(context, Wrap(key: ValueKey(buttonsKey), spacing: 8, runSpacing: 8, children: buttons)),
            ),
          ],
        ],
      ),
    );
  }
}

/// '한 줄로 말하면' 말풍선. 공고 상세를 열 때 한 번, 화면 이동(320ms)이 끝난 뒤 꼬리(왼쪽 아래) 기준으로
/// 0.96배 → 1배 + 투명도 0 → 1(420ms, 튀지 않음). 저장·새로고침으로 다시 그려져도 반복하지 않는다.
class _SummaryBubble extends StatefulWidget {
  const _SummaryBubble({required this.text, required this.sourceId, this.wasPlayed, this.onPlayed});

  final String text;
  final String? sourceId;

  /// 이 화면에서 이미 재생했는지(목록에서 멀리 스크롤해 위젯이 다시 만들어져도 반복하지 않는다)
  final bool Function()? wasPlayed;
  final VoidCallback? onPlayed;

  @override
  State<_SummaryBubble> createState() => _SummaryBubbleState();
}

class _SummaryBubbleState extends State<_SummaryBubble> {
  static const _delay = 320;
  static const _time = 420;

  /// 한 번 재생이 끝났으면 true. 그 뒤로는 움직임 없이 그린다.
  late bool _played = widget.wasPlayed?.call() ?? false;

  @override
  Widget build(BuildContext context) {
    final bubble = _bubble(context);
    if (_played || MediaQuery.maybeDisableAnimationsOf(context) == true) return bubble;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: _delay + _time),
      curve: const Interval(_delay / (_delay + _time), 1, curve: Curves.easeOutCubic),
      onEnd: () {
        _played = true;
        widget.onPlayed?.call();
      },
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.96 + 0.04 * t, alignment: Alignment.bottomLeft, child: child),
      ),
      child: bubble,
    );
  }

  Widget _bubble(BuildContext context) {
    final c = context.gw;
    final text = widget.text;
    final sourceId = widget.sourceId;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 22, 20, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.summary,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(22),
          topRight: Radius.circular(22),
          bottomRight: Radius.circular(22),
          bottomLeft: Radius.circular(6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const GwBadge(small: true),
              const SizedBox(width: 8),
              Text(
                '한 줄로 말하면',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.sub),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            keepAll(text),
            style: TextStyle(fontSize: 16, height: 1.65, fontWeight: FontWeight.w500, color: c.body),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: c.card.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(10)),
              child: Text('${originName(sourceId, object: true)} 바탕으로 정리', style: TextStyle(fontSize: 12, color: c.muted)),
            ),
          ),
        ],
      ),
    );
  }
}

/// 오래된 정보 안내 (D-006). 오류처럼 보이지 않게 빨간 글자 대신 옅은 상자로 둔다.
/// 넘긴 공고 결과 화면의 '넘긴 글' 칸(D-091). 서버에 저장된 가린 본문을 앞 [sharedBodyPreviewLines]줄만 보이고
/// 넘치면 '전체 보기'로 펼친다. 캡처 글자 인식 글이면 오탈자 안내를 붙인다. [onEdit]이 있으면 '본문 고치기' 버튼.
class SharedBodySection extends StatefulWidget {
  const SharedBodySection({super.key, required this.text, required this.fromCapture, this.onEdit});

  final String text;
  final bool fromCapture;
  final VoidCallback? onEdit;

  @override
  State<SharedBodySection> createState() => _SharedBodySectionState();
}

/// 넘긴 글 칸이 접혀 있을 때 보이는 줄 수
const sharedBodyPreviewLines = 6;

class _SharedBodySectionState extends State<SharedBodySection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final style = TextStyle(fontSize: 15, height: 1.6, color: c.body);
    final text = widget.text.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: SectionTitle('넘긴 글')),
              ),
              if (widget.onEdit != null)
                TextButton(
                  onPressed: widget.onEdit,
                  style: TextButton.styleFrom(
                    foregroundColor: c.sub,
                    minimumSize: const Size(48, 44),
                    textStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  child: const Text('본문 고치기'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          GwCard(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
            child: LayoutBuilder(
              builder: (context, box) {
                // 실제 Text처럼 테마 기본 글 스타일(글꼴·자간)을 합쳐 잰다. 빠지면 측정 6줄·화면 7줄로 끝이 잘린다
                final inherited = DefaultTextStyle.of(context);
                final painter = TextPainter(
                  text: TextSpan(text: text, style: inherited.style.merge(style)),
                  textHeightBehavior: inherited.textHeightBehavior,
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                  maxLines: sharedBodyPreviewLines,
                )..layout(maxWidth: box.maxWidth - 8);
                final overflows = painter.didExceedMaxLines;
                painter.dispose();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: AnimatedSize(
                        // 애니메이션 줄이기면 바로 펼친다
                        duration: MediaQuery.maybeDisableAnimationsOf(context) == true
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: Text(
                          text,
                          style: style,
                          maxLines: _expanded ? null : sharedBodyPreviewLines,
                          overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (overflows)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => setState(() => _expanded = !_expanded),
                          style: TextButton.styleFrom(
                            foregroundColor: c.sub,
                            minimumSize: const Size(48, 44),
                            padding: const EdgeInsets.only(left: 8, right: 4),
                            textStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GwSwap(id: _expanded, child: Text(_expanded ? '접기' : '전체 보기')),
                              GwChevron(open: _expanded, size: 18),
                            ],
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 12),
                  ],
                );
              },
            ),
          ),
          if (widget.fromCapture) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(keepAll('캡처에서 읽은 글자라 틀린 곳이 있을 수 있습니다.'), style: captionStyle(context)),
            ),
          ],
        ],
      ),
    );
  }
}

class _StaleBox extends StatelessWidget {
  const _StaleBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: c.cardSoft, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.schedule_rounded, size: 18, color: c.sub),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(keepAll(text), style: TextStyle(fontSize: 14, height: 1.5, color: c.body)),
          ),
        ],
      ),
    );
  }
}

class _ChangeBanner extends StatelessWidget {
  const _ChangeBanner({required this.entry, required this.headShowsNow});

  /// 머리 상태 줄이 지금 마감 일시를 보이는가. 그러면 배너는 이전 마감만, 아니면(모집 끝남·삭제·마감일 미상) 예전처럼 '이전 → 지금'
  final bool headShowsNow;

  final SavedEntry entry;

  @override
  Widget build(BuildContext context) {
    final before = entry.saved.savedDeadlineSnapshot;
    final now = entry.notice.applicationDeadline;
    final c = context.gw;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: c.chip, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          Icon(Icons.alarm_rounded, color: c.urgent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '저장한 뒤 ${deadlineChangeText(entry)}',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.body),
                ),
                // 지금 마감을 바로 위 머리 상태 줄이 보이면 여기서는 이전 마감만 (D-083: 마감은 한 번)
                Text(
                  headShowsNow
                      ? '이전 마감 ${before == null ? '미상' : shortDate(before)}'
                      : '${before == null ? '미상' : shortDate(before)} → ${now == null ? '미상' : shortDate(now)}',
                  style: TextStyle(fontSize: 13, color: c.sub),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 판정이 오기 전 '지원 전 체크리스트' 자리 (eligibility-anywhere-spec §4.4). 판정 없는 체크리스트를 먼저 그렸다가 바꾸지 않는다.
class _ChecklistPlaceholder extends StatelessWidget {
  const _ChecklistPlaceholder();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 36, 24, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('지원 전 체크리스트'),
        const SizedBox(height: 8),
        GwSkeleton(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                const SkeletonBox(height: 24),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _Checklist extends StatefulWidget {
  const _Checklist({required this.rows, required this.status, required this.notice});

  final List<CheckRow> rows;
  final String? status;
  final Notice notice;

  @override
  State<_Checklist> createState() => _ChecklistState();
}

class _ChecklistState extends State<_Checklist> {
  /// 접어 둔 충족 줄을 펼쳤는지
  bool _metOpen = false;

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final status = widget.status;
    final notice = widget.notice;
    final badge = switch (status) {
      // 세 상태 모두 연한 바탕 + 진한 글자로 같은 톤 (2026-11-01 팀장 요청, 목록 카드와 같음)
      'met' => const Pill('조건 충족'),
      'needs_check' => const Pill('확인 필요', tone: PillTone.check),
      'not_met' => const Pill('조건 미충족', tone: PillTone.urgent),
      _ => null,
    };
    int countOf(CheckState s) => rows.where((r) => r.state == s).fold(0, (n, r) => n + r.count);
    final checks = countOf(CheckState.check);
    final mets = countOf(CheckState.met);
    final compared = mets + checks + countOf(CheckState.notMet) > 0;
    final intro = status == null
        ? '공고에서 찾은 조건입니다.'
        : checks > 0
        ? (mets > 0 ? '조건 $mets개 충족. $checks개는 직접 확인해 주세요.' : '$checks개 조건은 직접 확인해 주세요.')
        : !compared
        ? '자동으로 비교한 조건이 없습니다.'
        // 서버는 확인 필요인데 셀 수 있는 확인 줄이 없을 때(예: '누구나 지원 가능'만 찾고 첨부 미확인): 원문 확인을 안내
        : status == 'needs_check' && mets > 0
        ? '조건 $mets개 충족. 원문에서 한 번 더 확인해 주세요.'
        : '공고에서 찾은 조건을 내 프로필과 비교했습니다.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('지원 전 체크리스트', trailing: badge),
          const SizedBox(height: 8),
          Text(keepAll(intro), style: TextStyle(fontSize: 14, height: 1.55, color: context.gw.sub)),
          const SizedBox(height: 8),
          ..._lines(rows, mets),
          // 원인(첨부·제목·이미지)을 알 수 없어 단정하지 않는다. '찾지 못했습니다' 줄이 있으면 그 줄이 이미 안내한다
          if (!notice.eligibility.extractionComplete && !rows.any((r) => r.label == notFoundLabel || r.label == notFoundOtherLabel))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: GuideText('지원 자격을 모두 확인하지 못했습니다. 자세한 자격은 원문에서 확인해 주세요.', style: captionStyle(context)),
            ),
        ],
      ),
    );
  }

  /// 확인할 줄(미충족·확인 필요)이 있고 충족 줄이 2개 이상이면 충족 줄들을 '충족 N개' 한 줄로 접는다 (B2).
  /// 묶음 제목(D-083): 확인할 조건(미충족·확인 필요) → 충족한 조건 → 우대 사항·안내. 묶음이 둘 이상일 때만 단다.
  List<Widget> _lines(List<CheckRow> rows, int mets) {
    final lines = _rowLines(rows, mets);
    final groups = {for (final r in rows) checkGroupOf(r.state)};
    if (groups.length < 2) return [for (final (_, w) in lines) w];
    final infoRows = rows.where((r) => r.state == CheckState.info);
    // 같은 종류 줄은 '우대 사항 2개'로 묶여 있다(groupCheckRows)
    bool preferred(CheckRow r) => r.label == '우대 사항' || r.label.startsWith('우대 사항 ');
    final infoTitle = infoRows.every(preferred)
        ? '우대 사항'
        : infoRows.any(preferred)
        ? '우대 사항·안내'
        : '참고';
    final out = <Widget>[];
    int? current;
    for (final (state, w) in lines) {
      final g = checkGroupOf(state);
      if (g != current) {
        current = g;
        out.add(
          _GroupTitle(switch (g) {
            0 => '확인할 조건',
            1 => '충족한 조건',
            _ => infoTitle,
          }, first: out.isEmpty),
        );
      }
      out.add(w);
    }
    return out;
  }

  /// (줄 상태, 줄). 확인할 줄(미충족·확인 필요)이 있고 충족 줄이 2개 이상이면 충족 줄들을 '충족 N개' 한 줄로 접는다 (B2).
  List<(CheckState, Widget)> _rowLines(List<CheckRow> rows, int mets) {
    final metRows = rows.where((r) => r.state == CheckState.met).toList();
    final fold = metRows.length >= 2 && rows.any((r) => r.state == CheckState.notMet || r.state == CheckState.check);
    if (!fold) return [for (final r in rows) (r.state, _CheckLine(row: r))];
    final c = context.gw;
    final toggle = Semantics(
      button: true,
      expanded: _metOpen,
      child: InkWell(
        onTap: () => setState(() => _metOpen = !_metOpen),
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(color: c.point, borderRadius: BorderRadius.circular(7)),
                  child: Icon(Icons.check_rounded, size: 16, color: c.pointTick),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: GwSwap(
                  id: _metOpen ? '접기' : '충족 $mets개',
                  child: Text(
                    _metOpen ? '접기' : '충족 $mets개',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.sub),
                  ),
                ),
              ),
              GwChevron(open: _metOpen, size: 18, color: c.sub),
            ],
          ),
        ),
      ),
    );
    final out = <(CheckState, Widget)>[];
    var placed = false;
    for (final r in rows) {
      if (r.state != CheckState.met) {
        out.add((r.state, _CheckLine(row: r)));
        continue;
      }
      if (placed) continue;
      placed = true;
      // 충족 줄 묶음은 늘 이 자리에 두고 펼치고 접는다
      out.add((
        CheckState.met,
        GwReveal(
          child: _metOpen
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (final m in metRows) _CheckLine(row: m)],
                )
              : null,
        ),
      ));
      out.add((CheckState.met, toggle));
    }
    return out;
  }
}

/// 체크리스트 묶음 번호: 0 확인할 조건(미충족·확인 필요), 1 충족한 조건, 2 우대 사항·안내
int checkGroupOf(CheckState s) => switch (s) {
  CheckState.notMet || CheckState.check => 0,
  CheckState.met => 1,
  CheckState.info => 2,
};

/// 체크리스트 묶음 제목 (14/600 `sub`, 화면 읽기 제목)
class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text, {this.first = false});

  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: first ? 8 : 20, bottom: 0),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: context.gw.sub),
      ),
    ),
  );
}

/// 묶인 줄에서 접기 전에 보이는 근거 수. 이보다 많으면 '○개 더 보기'로 펼친다.
const checkPreviewCount = 3;

class _CheckLine extends StatefulWidget {
  const _CheckLine({required this.row});

  final CheckRow row;

  @override
  State<_CheckLine> createState() => _CheckLineState();
}

class _CheckLineState extends State<_CheckLine> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final check = row.state == CheckState.check;
    final c = context.gw;
    final box = switch (row.state) {
      CheckState.met => _box(c.point, Icon(Icons.check_rounded, size: 16, color: c.pointTick, semanticLabel: '충족')),
      CheckState.notMet => _box(
        c.urgentFill,
        Icon(Icons.close_rounded, size: 16, color: c.onUrgentFill, semanticLabel: '미충족'),
      ),
      CheckState.check => Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: c.checkBox,
          border: Border.all(color: c.checkLine, width: 2),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Icon(Icons.question_mark_rounded, size: 14, color: c.check, semanticLabel: '확인 필요'),
      ),
      CheckState.info => _box(c.neutral, Icon(Icons.remove_rounded, size: 16, color: c.sub, semanticLabel: '안내')),
    };
    final evidenceStyle = TextStyle(fontSize: 13, height: 1.5, color: c.sub);
    Widget dot(String e) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8, right: 8),
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(color: c.muted, shape: BoxShape.circle),
            ),
          ),
          Expanded(child: Text(e, style: evidenceStyle)),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              box,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // '학교' 같은 작은 이름표 + 본문
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (row.field case final field?)
                          Container(
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(color: c.neutral, borderRadius: BorderRadius.circular(11)),
                            child: Center(
                              widthFactor: 1,
                              child: Text(
                                field,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.sub),
                              ),
                            ),
                          ),
                        Text(
                          row.label,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: check ? c.check : c.body),
                        ),
                      ],
                    ),
                    if (row.evidence case final single? when row.moreEvidence.isEmpty)
                      // 공고 원문 인용: 왼쪽 세로줄 상자. 짧은 근거는 형광펜, 길면 형광펜 없이 줄바꿈한다.
                      _Quote(
                        children: [
                          single.length <= 24
                              ? Text.rich(
                                  TextSpan(
                                    style: evidenceStyle,
                                    children: [markSpan(single, evidenceStyle, color: check ? c.checkMark : null)],
                                  ),
                                )
                              : Text(single, style: evidenceStyle),
                        ],
                      )
                    else if (row.evidences.isNotEmpty)
                      // 묶인 근거: 형광펜 없이 점 목록. checkPreviewCount개를 넘으면 접어 둔다 (D-015)
                      _Quote(
                        children: [
                          for (final (i, e) in row.evidences.indexed)
                            // 넷째 줄부터는 펼치고 접을 때 높이가 움직인다
                            if (i < checkPreviewCount)
                              dot(e)
                            else
                              GwReveal(child: _expanded ? dot(e) : null),
                          if (row.evidences.length > checkPreviewCount)
                            TextButton(
                              onPressed: () => setState(() => _expanded = !_expanded),
                              style: TextButton.styleFrom(
                                foregroundColor: c.sub,
                                minimumSize: const Size(48, 44),
                                padding: const EdgeInsets.only(right: 4),
                                textStyle: const TextStyle(
                                  fontFamily: 'Pretendard',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GwSwap(
                                    id: _expanded,
                                    child: Text(_expanded ? '접기' : '${row.evidences.length - checkPreviewCount}개 더 보기'),
                                  ),
                                  GwChevron(open: _expanded, size: 18),
                                ],
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (row.note != null)
            Container(
              margin: const EdgeInsets.only(left: 36, top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: c.summary,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                  bottomLeft: Radius.circular(5),
                ),
              ),
              child: GuideText(row.note!, style: TextStyle(fontSize: 14, height: 1.55, color: c.body)),
            ),
        ],
      ),
    );
  }

  Widget _box(Color color, Widget icon) => Container(
    width: 24,
    height: 24,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7)),
    child: icon,
  );
}

/// '공고에 적힌 말' 인용 상자 (왼쪽 세로줄)
class _Quote extends StatelessWidget {
  const _Quote({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: c.line, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('공고에 적힌 말', style: TextStyle(fontSize: 12, color: c.muted)),
          const SizedBox(height: 2),
          ...children,
        ],
      ),
    );
  }
}

class _Reasons extends StatelessWidget {
  const _Reasons({required this.recommendation});

  final Recommendation recommendation;

  @override
  Widget build(BuildContext context) {
    final (words, soon) = reasonParts(recommendation);
    // 개인 이유가 있을 때만 그린다. 마감 임박만으로는 구역을 열지 않고, 개인 이유 문장 뒤에 붙인다(D.3)
    if (words.isEmpty) return const SizedBox.shrink();
    final style = TextStyle(fontSize: 16, height: 1.75, color: context.gw.body);
    final spans = <InlineSpan>[];
    for (var i = 0; i < words.length; i++) {
      if (i > 0) spans.add(const TextSpan(text: ', '));
      spans.add(markSpan(words[i], style));
    }
    // 받침 있는 '전공'은 '과', 나머지는 '와'
    spans.add(TextSpan(text: words.last == '전공' ? '과 관련 있' : '와 관련 있'));
    spans.add(TextSpan(text: soon ? '고 ' : '습니다.'));
    if (soon) spans.addAll([markSpan('2주 안에', style), const TextSpan(text: ' 마감됩니다.')]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('추천 이유'),
          const SizedBox(height: 12),
          Text.rich(TextSpan(style: style, children: spans)),
          const SizedBox(height: 8),
          Text(
            keepAll([
              '관심사·희망 직무·전공·마감 시기로 정한 순서입니다. 합격 가능성과는 관계없습니다.',
              if (recommendation.reasonCodes.contains('major_prior_match'))
                '학과 졸업생 진로는 커리어넷 학과정보 통계(2020 조사)로 계산했습니다.',
            ].join('\n')),
            style: TextStyle(fontSize: 13, height: 1.6, color: context.gw.muted),
          ),
        ],
      ),
    );
  }
}

/// 알림톡과 같은 행사의 학교 공지 (D-025). 누르면 그 공고 리포트로 간다.
class _Related extends StatelessWidget {
  const _Related({required this.notices, required this.onOpen});

  final List<({String noticeId, String title})> notices;
  final void Function(String noticeId) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: SectionTitle('관련 학교 공지')),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('같은 행사를 학교 홈페이지에도 올렸습니다.', style: captionStyle(context)),
          ),
          const SizedBox(height: 12),
          for (final r in notices) ...[
            GwCard(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
              onTap: () => onOpen(r.noticeId),
              child: Row(
                children: [
                  Expanded(
                    child: Text(keepTitle(r.title), style: TextStyle(fontSize: 15, height: 1.45, color: c.body)),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.muted),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class _Schedule extends StatelessWidget {
  const _Schedule({required this.notice, required this.today, this.info = false, this.shared});

  final Notice notice;
  final DateTime today;

  /// 넘긴 공고면 마감 알림 줄·날짜 안내를 둔다(shared-reminder-line-1206-spec §4)
  final SharedNoticeItem? shared;

  /// 넘긴 안내 글(D-068): '마감일이 공고에 나와 있지 않습니다' 안내를 두지 않는다
  final bool info;

  @override
  Widget build(BuildContext context) {
    final n = notice.summary;
    final day = DateTime(today.year, today.month, today.day);
    final deadline = n.applicationDeadline;
    final left = daysLeft(n, today);
    final c = context.gw;
    final shared = notice.sourceId == 'user_share';
    final events = <(DateTime, _Event)>[
      if (n.published != null) (n.published!.day, _event(shortDate(n.published!), sub: notice.sourceId == 'user_share' ? (this.shared?.fromWebSearch == true ? '저장' : '넘김') : '게시', dot: _Dot.past)),
      if (notice.applicationStart != null)
        (notice.applicationStart!.day, _event(shortDate(notice.applicationStart!), sub: '신청 시작', dot: _Dot.past)),
      (day, _event('${shortDay(day)} · 오늘', dot: _Dot.today, color: c.accent)),
      if (deadline != null)
        (
          deadline.day,
          _event(
            '${shortDate(deadline)} · 신청 마감',
            dot: (left ?? 99) <= urgentDays ? _Dot.urgent : _Dot.main,
            bold: true,
            // 남은 날은 머리 상태 줄에만 둔다(D-083). 시각 미상 안내는 여기
            lines: [if (!deadline.hasTime) '공고에 마감 시각 없음', if (n.deadlineNote != null) n.deadlineNote!],
          ),
        ),
      // 넘긴 공고는 알림톡 글의 행사 날짜이므로 '행사'로 보인다. 공용 공고는 '활동 시작·끝' 그대로
      if (notice.activityPeriod?.start case final s?)
        (s.day, _event(shortDate(s), sub: shared ? (notice.activityPeriod?.end == null ? '행사' : '행사 시작') : '활동 시작', dot: _Dot.past)),
      if (notice.activityPeriod?.end case final e?) (e.day, _event(shortDate(e), sub: shared ? '행사 끝' : '활동 끝', dot: _Dot.past)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final stale = staleNotice(notice.lastVerifiedAt, DateTime.now().toUtc());
    final verified = notice.lastVerifiedAt?.toLocal();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('일정'),
          const SizedBox(height: 16),
          for (var i = 0; i < events.length; i++) _TimelineItem(last: i == events.length - 1, child: events[i].$2),
          if (deadline == null && !(info && n.deadlineNote == null))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                keepAll(n.deadlineNote ?? '마감일이 공고에 나와 있지 않습니다. ${originName(notice.sourceId, object: true)} 확인해 주세요.'),
                style: TextStyle(fontSize: 14, color: c.sub),
              ),
            ),
          if (this.shared case final item?) ...[
            SharedReminderLine(item: item),
            // 날짜는 대부분 캡처 오탈자로 틀린다. 본문 고치기가 있는 항목에만 안내(§4.3)
            if (item.text != null &&
                !item.fromWebSearch &&
                (notice.applicationStart != null || deadline != null || notice.activityPeriod?.start != null || notice.activityPeriod?.end != null))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  keepAll("날짜가 틀리면 위 '본문 고치기'로 글을 고친 뒤 다시 분석하십시오."),
                  style: captionStyle(context),
                ),
              ),
          ],
          const SizedBox(height: 20),
          // 오래된 정보 안내는 요약 아래 상자로 올렸다.
          if (stale == null && verified != null)
            Text(
              '${verified.month}월 ${verified.day}일 ${verified.hour.toString().padLeft(2, '0')}:${verified.minute.toString().padLeft(2, '0')} 기준',
              style: captionStyle(context),
            ),
        ],
      ),
    );
  }

  _Event _event(
    String title, {
    String? sub,
    required _Dot dot,
    Color? color,
    bool bold = false,
    List<String> lines = const [],
  }) => _Event(title: title, sub: sub, dot: dot, color: color, bold: bold, lines: lines);
}

/// 넘긴 공고 결과 화면 일정 칸의 마감 알림 한 줄과 '이 공고 알림 끄기'(shared-reminder-line-1206-spec §4.2).
/// 알림 예약기(ReminderScope)가 없으면(샘플·시험) 아무것도 두지 않는다.
class SharedReminderLine extends StatefulWidget {
  const SharedReminderLine({super.key, required this.item});

  final SharedNoticeItem item;

  @override
  State<SharedReminderLine> createState() => _SharedReminderLineState();
}

class _SharedReminderLineState extends State<SharedReminderLine> {
  ReminderService? _service;
  ReminderLine? _line;
  int _ask = 0;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 예약기가 바뀌면(끄기·켜기·내 정보 설정·목록 새로 받음) 다시 계산한다
    _service = ReminderScope.maybeOf(context);
    _reload();
  }

  @override
  void didUpdateWidget(SharedReminderLine old) {
    super.didUpdateWidget(old);
    if (old.item.id != widget.item.id) _reload();
  }

  Future<void> _reload() async {
    final service = _service;
    if (service == null) return;
    final ask = ++_ask;
    try {
      final line = await service.lineFor(widget.item);
      if (mounted && ask == _ask) setState(() => _line = line);
    } catch (_) {
      // 계산하지 못하면 줄을 두지 않는다
      if (mounted && ask == _ask) setState(() => _line = null);
    }
  }

  Future<void> _toggle(bool mute) async {
    final service = _service;
    if (service == null || _busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await service.setSharedMuted(widget.item.notice.summary.noticeId, mute);
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll(errorMessage(e)))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final line = _line;
    if (_service == null || line == null || !line.known || widget.item.isInfo || line.overlapsSaved) {
      return const SizedBox.shrink();
    }
    // 예약할 시각이 없는 공고(날짜 없음 등)는 내 정보 끔·권한 안내보다 먼저 줄을 숨긴다(명세 §4.2 첫 줄)
    if (!line.muted && line.times.isEmpty) return const SizedBox.shrink();
    final (String text, String? action, String? spoken, bool? mute) = switch (line) {
      ReminderLine(enabled: false) => ('마감 알림 꺼짐 · 내 정보에서 켤 수 있습니다.', null, null, null),
      ReminderLine(permissionDenied: true) => ('기기 알림 권한이 없어 알림이 오지 않습니다.', null, null, null),
      ReminderLine(muted: true) => ('이 공고 알림 꺼짐', '다시 켜기', '이 공고 마감 알림 다시 켜기', false),
      ReminderLine(:final times) when times.isNotEmpty => (
        '마감 알림 ${times.length}개 · 첫 알림 ${reminderTimeText(times.first)}',
        '이 공고 알림 끄기',
        '이 공고 마감 알림 끄기',
        true,
      ),
      _ => ('', null, null, null),
    };
    if (text.isEmpty) return const SizedBox.shrink();
    final c = context.gw;
    // 공고 상세의 안내 상자(_StaleBox)와 같은 모양: 폭 전체 옅은 상자, 위쪽에 맞춘 아이콘, 버튼은 글 아래
    return Container(
      key: const ValueKey('shared-reminder-line'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: EdgeInsets.fromLTRB(16, 14, 16, action == null ? 14 : 4),
      decoration: BoxDecoration(color: c.cardSoft, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.notifications_none_rounded, size: 18, color: c.sub),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  container: true,
                  child: GwSwap(
                    id: text,
                    child: Text(keepAll(text), style: TextStyle(fontSize: 14, height: 1.5, color: c.body)),
                  ),
                ),
                if (action != null)
                  Semantics(
                    button: true,
                    label: spoken,
                    excludeSemantics: true,
                    child: TextButton(
                      onPressed: _busy ? null : () => _toggle(mute!),
                      style: TextButton.styleFrom(
                        foregroundColor: c.sub,
                        minimumSize: const Size(48, 48),
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft,
                        textStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      child: GwSwap(id: action, child: Text(action)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _Dot { past, today, main, urgent }

class _Event extends StatelessWidget {
  const _Event({
    required this.title,
    this.sub,
    required this.dot,
    this.color,
    this.bold = false,
    this.lines = const [],
  });

  final String title;
  final String? sub;
  final _Dot dot;
  final Color? color;
  final bool bold;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
            color: color ?? (bold ? c.ink : c.body),
          ),
        ),
        if (sub != null) Text(sub!, style: TextStyle(fontSize: 13, color: c.muted)),
        for (final l in lines)
          Text(
            l,
            style: TextStyle(
              fontSize: 13,
              color: dot == _Dot.urgent && l.startsWith('D-') ? c.urgent : c.muted,
              fontWeight: dot == _Dot.urgent && l.startsWith('D-') ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
      ],
    );
  }
}

class _TimelineItem extends StatelessWidget {
  const _TimelineItem({required this.child, required this.last});

  final _Event child;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final dot = switch (child.dot) {
      _Dot.past => Container(
        width: 10,
        height: 10,
        margin: const EdgeInsets.only(top: 6),
        decoration: BoxDecoration(color: c.faint, shape: BoxShape.circle),
      ),
      _Dot.today => Container(
        width: 12,
        height: 12,
        margin: const EdgeInsets.only(top: 5),
        decoration: BoxDecoration(
          color: c.card,
          shape: BoxShape.circle,
          border: Border.all(color: c.point, width: 3),
        ),
      ),
      _Dot.main => Container(
        width: 12,
        height: 12,
        margin: const EdgeInsets.only(top: 5),
        decoration: BoxDecoration(color: c.point, shape: BoxShape.circle),
      ),
      _Dot.urgent => Container(
        width: 12,
        height: 12,
        margin: const EdgeInsets.only(top: 5),
        decoration: BoxDecoration(color: c.urgentFill, shape: BoxShape.circle),
      ),
    };
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 12,
            child: Column(
              children: [
                dot,
                if (!last)
                  Expanded(
                    child: Container(width: 2, margin: const EdgeInsets.only(top: 4), color: c.line),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 18),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// 학교 사이트 주소(*.mjc.ac.kr)인지. 알림톡·넘긴 글의 학교 사이트는 '신청 사이트'로 부른다(D-025)
bool isSchoolSite(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return host == 'mjc.ac.kr' || host.endsWith('.mjc.ac.kr');
}
