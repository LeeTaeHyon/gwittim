import '../classifier/kakao_filter.dart';

/// 서버 요청 글자 수 한도 (shared_notice_request.text). 계약과 같다.
const shareTextMin = 20;
const shareTextMax = 5000;

/// 카톡에서 넘긴 글을 보내기 전에 기기에서 손보는 결과 (D-058, docs/kakao-manual-share-spec.md §3).
/// 서버도 같은 규칙으로 한 번 더 가린다.
class SharePrep {
  const SharePrep({
    required this.cleaned,
    required this.kind,
    required this.masked,
  });

  /// 자동응답 문구·빈 템플릿 칸을 뺀 글 (cleanBody)
  final String cleaned;

  /// 알림톡 종류 (kakaoKind)
  final String kind;

  /// 학번·휴대폰·교수·받는 사람 이름을 가린 글 (maskPersonal). 서버로 가는 글이다.
  final String masked;

  /// 개인 알림·잡음이라 분석·저장하지 않는 글. 참여 학생 대상 안내(participant)는 본인이 받은 글이라 분석한다.
  bool get isPersonal =>
      kind == KakaoKind.personalCourse ||
      kind == KakaoKind.personalAccount ||
      kind == KakaoKind.noise;

  /// 가린 부분 개수
  int get maskedCount => maskTokens.allMatches(masked).length;

  /// 확인 화면 안내 문구 (원문에 원래 있던 표지는 세지 않는다)
  String get maskedSummaryText => maskedSummary(masked, original: cleaned);

  bool get tooShort => masked.trim().runes.length < shareTextMin;
  bool get tooLong => masked.runes.length > shareTextMax;

  /// 보낼 수 있는 글인지 (개인 알림 아님, 길이 범위 안)
  bool get sendable => !isPersonal && !tooShort && !tooLong;
}

/// 가린 자리 표시 (<학번>, <휴대폰>, <계좌>, <교수>, <이름>)
final RegExp maskTokens = RegExp('<(학번|휴대폰|계좌|교수|이름)>');

const _maskLabels = {
  '학번': '학번',
  '휴대폰': '휴대폰 번호',
  '계좌': '계좌번호',
  '이름': '이름',
  '교수': '교수 이름',
};

/// 가린 종류별 개수. [original]에 원래 있던 표지는 세지 않는다. 키는 표지 이름(학번·휴대폰·계좌·이름·교수).
Map<String, int> maskedCountsByKind(String masked, {String original = ''}) {
  Map<String, int> count(String t) {
    final m = <String, int>{};
    for (final x in maskTokens.allMatches(t)) {
      m.update(x.group(1)!, (v) => v + 1, ifAbsent: () => 1);
    }
    return m;
  }

  final before = count(original);
  final out = <String, int>{};
  count(masked).forEach((k, v) {
    final n = v - (before[k] ?? 0);
    if (n > 0) out[k] = n;
  });
  return out;
}

/// 확인 화면 안내 문구. 실제로 가린 종류만 적는다. 없으면 '가려진 개인정보가 없습니다.'
String maskedSummary(String masked, {String original = ''}) {
  final counts = maskedCountsByKind(masked, original: original);
  if (counts.isEmpty) return '가려진 개인정보가 없습니다.';
  final parts = [
    for (final k in _maskLabels.keys)
      if (counts[k] != null) '${_maskLabels[k]} ${counts[k]}곳',
  ];
  return '${parts.join('·')}을 가렸습니다.';
}

/// 확인 화면용: 글 한 편에서 받는 사람 이름을 찾고 개인정보를 가린다.
/// 넘기기는 글이 1건이라 '○○○님'이 한 번만 나와도 이름으로 가리고(D-068), 로그인 계정 표시 이름
/// [accountName]이 있으면 그 이름도 가린다. 계정 이름은 기기 안에서 가리는 데만 쓰고 서버로 보내지 않는다.
/// 종류 판정(개인 알림인지)은 예전처럼 두 번 이상 나온 이름만 본다(가림을 넓혀도 보낼 수 있는 글은 그대로).
SharePrep prepareShare(String raw, {String? accountName}) {
  final cleaned = cleanBody(raw);
  final repeated = detectNames([cleaned]);
  final kind = kakaoKind(cleaned, repeated);
  final account = accountName?.trim() ?? '';
  final names = {
    ...repeated,
    ...detectNamesInOne(cleaned),
    if (account.runes.length >= 2) account,
  };
  return SharePrep(
    cleaned: cleaned,
    kind: kind,
    masked: maskPersonal(cleaned, names),
  );
}
