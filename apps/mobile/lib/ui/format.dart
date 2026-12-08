import 'package:flutter/widgets.dart' show StringCharacters;

import '../data/application_case.dart' show deadlinePassed;
import '../data/models.dart';
import 'briefing_data.dart' show urgentDays;

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// 날짜 정보 표시. 시각이 확인된 경우에만 시각을 보여준다 (SPEC §5: 날짜만 확인된 당일에 임의 마감시각 금지).
String formatDateInfo(DateInfo info) {
  final d = info.day;
  final base = '${d.year}년 ${d.month}월 ${d.day}일 (${_weekdays[d.weekday - 1]})';
  if (!info.hasTime) return base;
  final zone = info.timezone == null ? ' (시간대 미확인)' : '';
  return '$base ${info.time}$zone';
}

/// 마감 표시: 확정 날짜가 없으면 원문 설명(선착순 등), 둘 다 없으면 '마감일 미상'.
String deadlineLabel(NoticeSummary n) {
  final d = n.applicationDeadline;
  if (d != null) return '마감 ${formatDateInfo(d)}';
  if (n.deadlineNote != null) return n.deadlineNote!;
  return '마감일 미상';
}

/// 리포트 결론 카드의 마감 값 (home-report-clarity-spec B1).
/// '12월 3일 17:00 마감 · D-8', 시각이 확인되지 않았으면 '12월 3일 마감 · D-8'.
/// 오늘이면 '오늘 17:00 마감' 또는 '오늘 마감', 날짜가 지났으면 '10월 10일 마감 · 마감 지남'.
/// 날짜가 없으면 원문 설명(예산 소진 시까지 등), 설명도 없으면 '마감일 미상'.
/// 모집 상태(open·unknown)와 상관없이 확인된 날짜로만 계산한다. 마감·삭제 공고는 부르는 쪽에서 [lifecycleLabel]을 쓴다.
String verdictDeadlineText(NoticeSummary n, DateTime today) {
  final d = n.applicationDeadline;
  if (d == null) return n.deadlineNote ?? '마감일 미상';
  final days = d.day.difference(DateTime(today.year, today.month, today.day)).inDays;
  final time = d.hasTime ? ' ${d.time}' : '';
  if (days == 0) return '오늘$time 마감';
  final base = '${d.day.month}월 ${d.day.day}일$time 마감';
  return days > 0 ? '$base · D-$days' : '$base · 마감 지남';
}

/// 공고 상세 머리 상태 줄 (D-083). 상세 첫 화면에서 마감 날짜·남은 날은 이 줄에만 보인다.
/// '모집 중 · 12월 10일 마감(D-8)', 시각이 확인됐으면 '12월 10일 17:00 마감(D-8)', 오늘이면 '(오늘)'.
/// 날짜(서울 시간대로 확인된 시각이면 그 시각, 다른 시간대 시각은 그날 끝)가 지났으면 '11월 20일 마감(지남)', 날짜가 없으면 넘긴 공고의 행사일 → 원문 설명 → '마감일 미상'
/// (null은 미상이므로 '마감일 없음'으로 단정하지 않음). 모집이 끝났거나 삭제된 공고는 상태 이름만.
/// 모집 상태가 확인되지 않은 공고(`unknown`, 대개 마감일이 없는 학교 공지)는 '모집 중'으로 단정하지 않고
/// '상태 미확인 · 마감일 미상'·'상태 미확인 · 12월 10일 마감(D-8)'처럼 미확인임을 그대로 보인다.
/// [hideMissing](넘긴 안내 글, D-068)이면 미확인 상태·미상 마감 말은 빼고, 보일 글이 없으면 빈 글(줄을 그리지 않음).
/// [left]는 괄호 안 남은 날('D-8'·'오늘'), [urgent]는 7일 안(남은 날 부분만 강조).
({String text, String? left, bool urgent}) reportStatusLine(
  NoticeSummary n,
  DateTime today, {
  DateInfo? eventDay,
  bool pastEvent = false,
  bool hideMissing = false,
}) {
  if (n.lifecycleStatus == 'closed' || n.lifecycleStatus == 'removed') {
    return (text: pastEvent ? '지난 행사' : lifecycleLabel(n.lifecycleStatus), left: null, urgent: false);
  }
  final state = n.lifecycleStatus == 'open' ? '모집 중' : (hideMissing ? null : lifecycleLabel(n.lifecycleStatus));
  String join(String? rest) => [?state, ?rest].join(' · ');
  final d = n.applicationDeadline;
  if (d == null) {
    final rest = eventDay != null ? eventDayText(eventDay) : n.deadlineNote ?? (hideMissing ? null : '마감일 미상');
    return (text: join(rest), left: null, urgent: false);
  }
  // 날짜 차이는 달력 날짜끼리(UTC 자정) 센다. 기기 시간대의 서머타임으로 자정 사이가 23시간이어도 하루로 센다
  final days = DateTime.utc(d.day.year, d.day.month, d.day.day)
      .difference(DateTime.utc(today.year, today.month, today.day))
      .inDays;
  final base = '${d.day.month}월 ${d.day.day}일${d.hasTime ? ' ${d.time}' : ''} 마감';
  // 지남은 '내 지원' 카드의 '마감 지남'과 같은 기준: 서울 시간대로 시각이 확인된 마감은 그 순간(기기 시간대와 무관),
  // 날짜만 확인됐거나 다른 시간대 시각이면 그날이 끝날 때(deadlineInstant가 Asia/Seoul만 다룸). 기기 달력으로는 하루 지났어도 마감 순간 전이면 '(오늘)'
  if (deadlinePassed(d, today)) return (text: '$base(지남)', left: null, urgent: false);
  final left = days <= 0 ? '오늘' : 'D-$days';
  return (text: join('$base($left)'), left: left, urgent: days <= urgentDays);
}

/// 카카오톡에서 넘긴 공고(user_share)의 행사일. 신청 마감이 없을 때 마감 자리에 보인다. 공용 공고는 null.
DateInfo? sharedEventDay(Notice n) {
  if (n.sourceId != 'user_share') return null;
  return n.activityPeriod?.start ?? n.activityPeriod?.end;
}

/// '행사일 12월 14일'
String eventDayText(DateInfo d) => '행사일 ${d.day.month}월 ${d.day.day}일';

/// 넘긴 공고가 신청 마감 없이 행사일만 있고 그 날이 지나 끝난 경우 ('지난 행사')
bool isPastSharedEvent(Notice n) =>
    sharedEventDay(n) != null && n.summary.applicationDeadline == null && n.summary.lifecycleStatus == 'closed';

/// 남은 날짜 표시. 날짜 단위로만 계산한다.
String? daysLeftLabel(NoticeSummary n, DateTime today) {
  final d = n.applicationDeadline;
  if (d == null || n.lifecycleStatus != 'open') return null;
  final days = d.day.difference(DateTime(today.year, today.month, today.day)).inDays;
  if (days < 0) return null;
  return days == 0 ? '오늘 마감' : 'D-$days';
}

String lifecycleLabel(String status) => switch (status) {
  'open' => '모집 중',
  'closed' => '마감',
  'removed' => '삭제된 공고',
  _ => '상태 미확인',
};

String eligibilityLabel(String status) => switch (status) {
  'met' => '지원 조건 충족',
  'not_met' => '지원 조건 미충족',
  _ => '조건 확인 필요',
};

/// reason_codes 공통 템플릿 (SPEC §5·§6). '관심 분야 관련'과 '지원 조건 충족'을 구분한다.
String reasonText(String code) => switch (code) {
  'interest_match' => '관심 분야 연관 공고',
  'role_match' => '희망 직무 연관 공고',
  'major_match' => '전공 연관 공고',
  'major_prior_match' => '학과 졸업생이 많이 가는 분야의 공고',
  'deadline_timing' => '2주 안에 신청 마감',
  'eligibility_met' => '확인된 지원 조건 모두 충족',
  'eligibility_needs_check' => '지원 조건 원문 확인 필요',
  _ => '',
};

String conditionFieldLabel(String field) => switch (field) {
  'university_id' => '학교',
  'major_id' => '학과',
  'grade' => '학년',
  'enrollment_status' => '재학 상태',
  _ => field,
};

/// D-006: 원문 마지막 확인이 24시간을 넘으면 안내한다. 정상이면 null.
String? staleNotice(DateTime? lastVerifiedAt, DateTime now) {
  if (lastVerifiedAt == null) return '원문 확인 시각을 알 수 없습니다. 지원 전에 원문을 확인해 주세요.';
  final hours = now.difference(lastVerifiedAt).inHours;
  if (hours < 24) return null;
  final ago = hours < 48 ? '$hours시간' : '${hours ~/ 24}일';
  return '$ago 전에 마지막으로 확인했습니다. 이후 내용이 바뀌었을 수 있습니다.';
}

/// 짧은 날짜: "10월 30일(금)", 시각이 확인된 경우에만 " 17:00"을 붙인다.
String shortDate(DateInfo info) {
  final base = shortDay(info.day);
  return info.hasTime ? '$base ${info.time}' : base;
}

String shortDay(DateTime d) => '${d.month}월 ${d.day}일(${_weekdays[d.weekday - 1]})';

String weekdayName(DateTime d) => _weekdays[d.weekday - 1];

/// 모집 중이고 확정 마감이 오늘 이후면 남은 날 수. 아니면 null.
int? daysLeft(NoticeSummary n, DateTime today) {
  final d = n.applicationDeadline;
  if (d == null || n.lifecycleStatus != 'open') return null;
  final days = d.day.difference(DateTime(today.year, today.month, today.day)).inDays;
  return days < 0 ? null : days;
}

/// 목록 칩용 짧은 조건 상태
String eligibilityShort(String status) => switch (status) {
  'met' => '조건 충족',
  'not_met' => '조건 미충족',
  _ => '조건 확인 필요',
};

/// 개인화 추천 이유 코드 → 화면 낱말 (형광펜으로 강조)
const personalReasons = {
  'interest_match': '관심 분야',
  'role_match': '희망 직무',
  'major_match': '전공',
  'major_prior_match': '학과 졸업생 진로', // D-020
};

const _wordJoiner = '\u2060'; // 보이지 않고, 이 자리에서는 줄을 바꾸지 않는다
const _noBreakSpace = nbsp;

/// 줄바꿈 없는 공백. 안내 글에서 떨어지면 어색한 두 어절('지원${nbsp}조건을')을 묶을 때 쓴다
const nbsp = '\u00A0';
final _sentenceEnd = RegExp(r'[.!?]$');

/// 문장을 어절 단위로만 줄바꿈한다(CSS `word-break: keep-all`).
/// Flutter는 한글 음절 사이에서도 줄을 바꿔 '주세\n요.'처럼 어절이 갈라진다.
/// - 어절 안 글자 사이에 단어 연결자를 넣어 띄어쓰기에서만 줄이 바뀌게 한다.
/// - 끝 문장이 짧으면(14자 이하) 통째로, 아니면 끝 두 어절을 묶어 다음 줄에 한 어절만 남지 않게 한다.
/// 공고 제목에는 [keepTitle]을 쓴다.
String keepAll(String text) => text.split('\n').map((l) => _keepAllLine(l)).join('\n');

/// 안내 글을 문장마다 한 줄로 나눈다([GuideText]). 문장 끝(. ! ?) 뒤 띄어쓰기에서만 나누고, 이미 있는 줄바꿈은 그대로 둔다.
List<String> guideSentences(String text) => [
  for (final line in text.split('\n')) ...line.split(_sentenceGap),
];

final _sentenceGap = RegExp(r'(?<=[.!?]) +');

/// 공고 제목용 [keepAll]. 끝 묶음이 [_maxTitleBindChars]자를 넘으면 묶지 않는다.
/// 제목은 끝 어절이 길어(영문 약칭·괄호 등) 묶음이 줄 폭보다 길어지면 글자 엔진이 어절 중간에서 자르기 때문이다.
/// 안내 문장은 끝 어절이 짧고 마지막 줄 한 어절이 더 거슬려 [keepAll]을 그대로 쓴다.
String keepTitle(String title) =>
    title.split('\n').map((l) => _keepAllLine(l, maxBind: _maxTitleBindChars)).join('\n');

/// 짧은 라벨('조건 확인 필요', '여러 개 선택')을 한 덩어리로 둔다. 줄이 모자라면 라벨 앞에서 통째로 줄을 바꾼다.
String keepTogether(String label) => keepAll(label).replaceAll(' ', _noBreakSpace);

/// [keepTitle]이 끝 어절들을 묶는 상한(공백 포함 화면 글자 수). 공고 제목 611줄 중 91%가 이 안에 든다(2026-11-24).
const _maxTitleBindChars = 12;

/// [maxBind]: 끝 묶음 글자 수 상한. 넘으면 묶지 않는다(null이면 상한 없음).
String _keepAllLine(String line, {int? maxBind}) {
  final words = line.split(' ');
  int length(Iterable<String> w) => w.join(' ').characters.length;
  bool fits(Iterable<String> w) => maxBind == null || length(w) <= maxBind;
  var bind = 2;
  final end = words.lastIndexWhere(_sentenceEnd.hasMatch, words.length - 2);
  if (end >= 0 && words.length - end - 1 > bind && length(words.skip(end + 1)) <= 14 && fits(words.skip(end + 1))) {
    bind = words.length - end - 1;
  }
  if (words.length >= bind && !fits(words.skip(words.length - bind))) bind = 1; // 묶지 않음
  final joined = words.map(_joinWord).toList();
  final split = (words.length - bind).clamp(0, words.length);
  return [...joined.take(split), joined.skip(split).join(_noBreakSpace)].join(' ');
}

/// 글자 사이에 단어 연결자를 넣는다. 글자는 화면 글자 단위(자모 조합·이모지가 갈라지지 않게)로 나눈다.
/// 영문·숫자·기호끼리는 원래 규칙대로 둔다(URL은 '/', '?'에서 줄이 바뀌도록).
String _joinWord(String word) {
  final out = StringBuffer();
  String? prev;
  for (final c in word.characters) {
    if (prev != null && !(_isAscii(prev) && _isAscii(c))) out.write(_wordJoiner);
    out.write(c);
    prev = c;
  }
  return out.toString();
}

bool _isAscii(String c) => c.codeUnits.every((u) => u < 0x80);
