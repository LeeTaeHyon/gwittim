// 캡처 글자 인식 결과 정리 (기기 안, 확인 화면에 넣기 전). 순수 함수라 ML Kit 없이 시험한다.
// 카톡 화면 캡처에는 상태 표시줄·상단 바·하단 메뉴가 같이 찍히고, 한 문장이 줄바꿈으로 쪼개지며,
// 이모지는 엉뚱한 글자로 읽히고, 가려진 보낸 이름이 글자로 읽힌다.
// 이미지 색을 읽을 수 있으면 줄 사이 바탕색이 바뀌는 곳으로 말풍선을 묶고 본문 말풍선 하나를 고른다
// (D-068, docs/kakao-capture-ocr-spec.md §1). 색을 못 읽으면 위·아래 비율 자르기와 문구 목록으로 거른다.
// 위·아래 제외 비율은 실제 캡처 1장(1440x3120, 갤럭시 카톡 공지)으로 맞춘 값이다. 다른 기기·앱 배율에서는 달라질 수 있다.

import 'dart:math' as math;

/// 줄 안의 한 단어(ML Kit element) 또는 글자(symbol)와 위치(픽셀), 신뢰도(없으면 null).
class OcrWord {
  const OcrWord(
    this.text, {
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.confidence,
    this.symbols = const [],
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final double? confidence;

  /// 글자 하나하나(ML Kit symbol, Android만). 없을 수 있다.
  final List<OcrWord> symbols;
}

/// 인식된 한 줄과 그 위치(픽셀).
class OcrLine {
  const OcrLine(
    this.text, {
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.words = const [],
  });

  /// 줄을 이루는 단어들(없을 수 있다)
  final List<OcrWord> words;

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get height => bottom - top;
  double get centerY => (top + bottom) / 2;

  OcrLine copyWith({String? text, List<OcrWord>? words}) => OcrLine(
    text ?? this.text,
    left: left,
    top: top,
    right: right,
    bottom: bottom,
    words: words ?? this.words,
  );
}

/// 카톡 화면 요소 문구(공고 본문이 아님)
const _chromePhrases = [
  '채널 추가',
  '알림톡 차단',
  '채널 홈',
  '바로가기',
  '메시지 메뉴',
  '차단하기',
  '신고하기',
  '메시지를 입력',
  '메시지 입력',
];

final _timeOnly = RegExp(r'^\d{1,2}\s*:\s*\d{2}$');

/// 말풍선 옆 보낸 시각('오전 9:00', '오후 1:35')과 잘린 조각('오전 8:4')
final _ampmTime = RegExp(r'^(오전|오후)\s*\d{1,2}\s*:\s*\d{0,2}$');

/// 시각이 엉뚱하게 읽힌 짧은 조각('212:5F'). 숫자 2개 이상, 한글 없음
final _timeJunk = RegExp(r'^[0-9A-Za-z]{1,4}\s*:\s*[0-9A-Za-z]{1,3}$');

/// 카톡 날짜 구분선('2026년 11월 25일 수요일 >')
final _dateDivider = RegExp(r'^\d{4}\s*년\s*\d{1,2}\s*월\s*\d{1,2}\s*일\s*[월화수목금토일]\s*요일\s*[>›〉)]?$');

/// 알림톡 말풍선 머리띠와 채널 배지
final _alimtalkHeader = RegExp(r'^알림톡\s*도착$');
final _kakaoBadge = RegExp(r'^kakao$', caseSensitive: false);

/// 단톡 초대 경고 띠('친구로 등록되지 않은 사용자로부터 초대되었습니다. 금전 요구 / 등으로 인한 피해를 입지 않도록 주의해 주세요.')
final _warningLine = RegExp(r'친구로\s*등록되지\s*않은|^등으로\s*인한\s*피해를\s*입지\s*않도록\s*주의해\s*주세요\.?$|^주의사항\s*보기$');
final _timeLead = RegExp(r'^\d{1,2}\s*:\s*\d{2}\b');
final _backBar = RegExp(r'^[←<‹〈]');

/// '<특강 안내>'처럼 꺾쇠로 닫히는 제목 줄. 뒤로 가기 화살표 줄이 아니다
final _angleTitle = RegExp(r'^[<‹〈].*[>›〉]$');

/// 상단 바의 뒤로 가기 화살표 줄('← 합성대학 공지사항'). 꺾쇠로 닫히는 제목 줄은 뺀다
bool _isBackBar(String t) => _backBar.hasMatch(t) && t.length <= 24 && !_angleTitle.hasMatch(t);

/// 카톡 화면에만 있는 띠·입력칸 문구 한 줄 전체('Ch+ 채널 추가', '채널 홈 바로가기', '메시지 입력')
final _kakaoOnlyLine = RegExp(
  r'^(Ch\s*\+\s*)?채널\s*추가$|^알림톡\s*차단$|^채널\s*홈(\s*바로가기)?$|^메시지\s*메뉴$|^메시지(를)?\s*입력',
);
final _hangul = RegExp(r'[가-힣]');
final _letterOrDigit = RegExp(r'[가-힣A-Za-z]');
final _bullet = RegExp(r'^\s*([-–·•○●▶▷■□◆◇※*]|\d{1,2}[.)]|[①-⑩]|\[|【|<)');

/// '교육기간:', '참가비:', '문의 :' 같은 항목명(한글 2~6자 + 콜론)으로 시작하는 줄
final _labelStart = RegExp(r'^\s*[가-힣]{2,6}\s*:');

bool _isChrome(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return true;
  if (_timeOnly.hasMatch(t)) return true;
  if (_ampmTime.hasMatch(t) || _dateDivider.hasMatch(t)) return true;
  if (_alimtalkHeader.hasMatch(t) || _kakaoBadge.hasMatch(t) || _warningLine.hasMatch(t)) return true;
  if (t.length <= 8 && !_hangul.hasMatch(t) && _timeJunk.hasMatch(t) && RegExp(r'\d').allMatches(t).length >= 2) {
    return true;
  }
  // '8:54 ALIR)' 같은 상태 표시줄 조각
  if (_timeLead.hasMatch(t) &&
      t.length <= 14 &&
      _hangul.allMatches(t).length < 3) {
    return true;
  }
  if (_isBackBar(t)) return true;
  for (final p in _chromePhrases) {
    if (t.contains(p) && t.length <= p.length + 8) return true;
  }
  // 기호·숫자만 있는 짧은 줄('.l 88')
  if (t.length <= 8 && !_hangul.hasMatch(t) && !_letterOrDigit.hasMatch(t)) {
    return true;
  }
  if (t.length <= 6 &&
      !_hangul.hasMatch(t) &&
      RegExp(r'^[\W\dlI|]+$').hasMatch(t)) {
    return true;
  }
  return false;
}

// ── 한글 자모 비교 (가려진 보낸 이름 줄 찾기) ──

const _cho = 'ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ';
const _jung = 'ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ';
const _jong = ' ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ';

/// 한글 음절을 자모로 푼다. 한글이 아닌 글자는 그대로 둔다.
List<String> _jamo(String s) {
  final out = <String>[];
  for (final r in s.runes) {
    if (r >= 0xAC00 && r <= 0xD7A3) {
      final i = r - 0xAC00;
      out.add(_cho[i ~/ 588]);
      out.add(_jung[(i % 588) ~/ 28]);
      final j = i % 28;
      if (j != 0) out.add(_jong[j]);
    } else {
      out.add(String.fromCharCode(r));
    }
  }
  return out;
}

/// 자모 단위 편집 거리로 잰 비슷한 정도(0~1)
double jamoSimilarity(String a, String b) {
  final x = _jamo(a), y = _jamo(b);
  if (x.isEmpty || y.isEmpty) return 0;
  var prev = List<int>.generate(y.length + 1, (i) => i);
  for (var i = 1; i <= x.length; i++) {
    final cur = List<int>.filled(y.length + 1, 0)..[0] = i;
    for (var j = 1; j <= y.length; j++) {
      final cost = x[i - 1] == y[j - 1] ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce(
        (m, v) => v < m ? v : m,
      );
    }
    prev = cur;
  }
  final longest = x.length > y.length ? x.length : y.length;
  return 1 - prev.last / longest;
}

/// 상단 채널 이름 줄('← 명지전문대학 공지사항')에서 이름 후보를 뽑는다(화살표·기호 뺀 단어들).
/// 기기마다 화살표가 따로 읽히거나 빠지므로, 화살표 줄이 없으면 '공지사항'·'채널'이 든 줄이나
/// 위쪽 제외 영역([topLimit] 위)의 한글 줄에서도 찾는다.
List<String> _channelNames(List<OcrLine> all, {double? topLimit}) {
  List<String> words(String t) => t
      .replaceFirst(_backBar, '')
      .split(RegExp(r'\s+'))
      .where((w) => w.length >= 3 && _hangul.hasMatch(w))
      .toList();
  for (final l in all) {
    final t = l.text.trim();
    if (!_isBackBar(t)) continue;
    final names = words(t);
    if (names.isNotEmpty) return names;
  }
  final names = <String>[];
  for (final l in all) {
    final t = l.text.trim();
    final top = topLimit != null && l.centerY < topLimit;
    if ((top || t.contains('공지사항')) && !_isChrome(t)) names.addAll(words(t));
  }
  return names;
}

/// 줄 글자들의 평균 신뢰도. 모르면 null
double? _lineConfidence(OcrLine l) {
  final cs = [
    for (final w in l.words)
      for (final s in w.symbols)
        if (s.confidence != null) s.confidence!,
  ];
  if (cs.isEmpty) return null;
  return cs.reduce((a, b) => a + b) / cs.length;
}

/// 채널 이름과 자모가 비슷한 공백 없는 짧은 한글 줄이면 가려진 보낸 이름 줄이다.
/// 반쯤 가려진 줄은 기기마다 다르게 읽힌다('명시선문내악', '멍시선분내악'). 채널 이름도 '명자전문대학'처럼
/// 틀릴 수 있어 기준을 0.5로 둔다. 이름을 못 찾았으면 글자 신뢰도가 낮은(0.5 미만) 줄만 뺀다.
bool _looksLikeSenderName(OcrLine line, List<String> names) {
  final t = line.text.trim();
  if (t.length < 3 || t.length > 14 || RegExp(r'[\s\d]').hasMatch(t)) {
    return false;
  }
  if (_hangul.allMatches(t).length != t.length) return false;
  for (final n in names) {
    if (jamoSimilarity(t, n) >= 0.5) return true;
  }
  final c = _lineConfidence(line);
  return names.isEmpty && c != null && c < 0.5;
}

// ── 이모지 자리 글자 ──

/// 주소 앞 이모지(👉 등)가 영문 한 글자로 읽힌 경우: 첫 단어가 영문 한 글자이고 바로 뒤가 주소일 때만 지운다.
/// '-'·'•'·'▶'·'※'·'①' 같은 글머리표와 한글·숫자는 남긴다.
final RegExp _junkBeforeUrl = RegExp(r'^[A-Za-z]\s+((?:https?://|www\.)\S*)(.*)$', dotAll: true);

/// 줄 맨 앞의 이모지를 잘못 읽은 1글자 조각을 지운다.
/// 첫 글자가 신뢰도 [lowConfidence] 미만이고, 한글·기호 1글자이며, 뒤 글자와 간격이 벌어져 있을 때만 지운다.
/// 숫자·영문은 지우지 않고, 간격이 붙어 있는 정상 단어의 첫 글자도 지우지 않는다.
OcrLine _stripLeadingJunk(OcrLine l, {double lowConfidence = 0.5}) {
  final url = _junkBeforeUrl.firstMatch(l.text.trimLeft());
  if (url != null) {
    final words = l.words.isNotEmpty && l.words.first.text.trim().runes.length == 1 ? l.words.sublist(1) : l.words;
    return l.copyWith(text: url.group(1)! + url.group(2)!, words: words);
  }
  if (l.words.isEmpty) return l;
  final first = l.words.first;
  if (first.symbols.isEmpty) return l;
  final s0 = first.symbols.first;
  final conf = s0.confidence;
  if (conf == null || conf >= lowConfidence) return l;
  if (s0.text.runes.length != 1 || RegExp(r'[0-9A-Za-z]').hasMatch(s0.text)) {
    return l;
  }
  OcrWord? next;
  if (first.symbols.length > 1) {
    next = first.symbols[1];
  } else if (l.words.length > 1 && l.words[1].symbols.isNotEmpty) {
    next = l.words[1].symbols.first;
  }
  if (next == null) return l;
  final glyph = s0.right - s0.left;
  final gap = next.left - s0.right;
  // 이모지 조각은 뒤 본문 글자와 한 글자 너비 가까이 떨어져 있다
  if (gap < (glyph * 0.25 < 8 ? 8 : glyph * 0.25)) return l;
  // 한글 완성형 글자는 이모지 자리처럼 뒤 글자보다 눈에 띄게 넓을 때만 지운다.
  // 인식기가 띄어쓰기를 잘못 넣어 '익 명설문으로'처럼 읽은 줄의 첫 글자를 지우지 않게 한다 (명세 §3)
  final nextWidth = next.right - next.left;
  if (_hangul.hasMatch(s0.text) && (nextWidth <= 0 || glyph < nextWidth * 1.3)) return l;
  final text = l.text.trimLeft();
  if (!text.startsWith(s0.text)) return l;
  final rest = text.substring(s0.text.length).trimLeft();
  if (rest.runes.length < 2) return l;
  final words = [...l.words];
  if (first.symbols.length > 1) {
    words[0] = OcrWord(
      first.text.substring(s0.text.length),
      left: next.left,
      top: first.top,
      right: first.right,
      bottom: first.bottom,
      confidence: first.confidence,
      symbols: first.symbols.sublist(1),
    );
  } else {
    words.removeAt(0);
  }
  return l.copyWith(text: rest, words: words);
}

/// [lines]를 위에서 아래로 정리해 본문 글로 만든다.
/// [imageHeight]를 알면 위·아래 가장자리 줄을 뺀다. 모르면(null) 위치로는 거르지 않는다.
/// [surface]가 있으면(이미지 색을 읽었으면) 말풍선 단위로 묶어 본문 말풍선 하나만 고른다(§1.1·§1.2).
/// 고를 묶음이 없거나 [surface]가 없으면 아래 비율 자르기로 거른다(§1.3).
/// 기본 비율은 1440x3120 카톡 캡처 기준: 상태 표시줄·상단 바(중심 높이 1~8%)와 '채널 추가' 바(13%) 위쪽까지를
/// 위 10%로 자르고, 아래 '채널 홈 바로가기' 바(중심 95.5%)와 본문 마지막 줄(91%) 사이인 93.5% 아래를 뺀다.
String cleanOcrLines(
  List<OcrLine> lines, {
  double? imageHeight,
  double topRatio = 0.10,
  double bottomRatio = 0.935,
  SurfaceProbe? surface,
}) {
  final sorted = [...lines]..sort((a, b) => a.top.compareTo(b.top));
  // 채널 이름은 위쪽 제외 영역의 줄에서도 비교용으로 쓴다
  final names = _channelNames(
    sorted,
    topLimit: imageHeight != null && imageHeight > 0 ? imageHeight * topRatio : null,
  );
  if (surface != null && imageHeight != null && imageHeight > 0) {
    final bubble = _pickBubble(
      sorted,
      surface,
      imageHeight: imageHeight,
      topRatio: topRatio,
      bottomRatio: bottomRatio,
    );
    if (bubble != null) {
      return _joinLines([for (final l in bubble) _stripLeadingJunk(l.copyWith(text: l.text.trim()))], names);
    }
  }
  final kept = <OcrLine>[];
  for (final l in sorted) {
    if (imageHeight != null && imageHeight > 0) {
      final r = l.centerY / imageHeight;
      if (r < topRatio || r > bottomRatio) continue;
    }
    if (_isChrome(l.text)) continue;
    kept.add(_stripLeadingJunk(l.copyWith(text: l.text.trim())));
  }
  return _joinLines(kept, names);
}

/// 줄 머리 '○' 글머리표가 '0'·'O'·'o'로 잘못 읽힌 자리. 그 한 글자 바로 뒤(공백이 있든 없든)가 한글일 때만 본다
final _misreadBullet = RegExp(r'^[0Oo](\s*)(?=[가-힣])');

/// 줄 맨 앞 '0'·'O'·'o' 바로 다음(공백이 있든 없든)이 한글이면 그 글자를 '○'로 바꾼다
/// ('O 신청 기간' → '○ 신청 기간', '0일시' → '○ 일시').
/// 알림톡 6개 채널 자동 내보내기(11/30) 메시지 695건·줄 11,124개에서 줄 머리 '0·O·o + 한글'은 한 번도 없고
/// '○ + 한글'은 192번 나왔다(11/30 측정. 665건은 10/29 내보내기로 만든 알림톡 수집 골든 건수로, 이 695건과 다르다).
/// '0 1'·'O2O'·'OK'처럼 숫자·영문이 이어지거나 줄 중간이면 그대로 둔다.
String fixMisreadBullet(String line) =>
    line.replaceFirstMapped(_misreadBullet, (m) => m.group(1)!.isEmpty ? '○ ' : '○${m.group(1)}');

/// 정리한 줄들을 이어 글로 만든다. 첫 줄이 가려진 보낸 이름이면 빼고, 줄바꿈으로 쪼개진 줄은 잇는다.
String _joinLines(List<OcrLine> kept, List<String> names) {
  // 정리 뒤 첫 줄이 가려진 보낸 이름이면 뺀다
  if (kept.isNotEmpty && _looksLikeSenderName(kept.first, names)) {
    kept.removeAt(0);
  }
  if (kept.isEmpty) return '';
  // 글머리표를 먼저 되돌려야 앞 줄에 이어 붙지 않는다(_bullet)
  final lines = [for (final l in kept) l.copyWith(text: fixMisreadBullet(l.text))];
  final maxRight = lines.map((l) => l.right).reduce((a, b) => a > b ? a : b);

  final out = <OcrLine>[];
  for (final l in lines) {
    if (out.isNotEmpty && _continues(out.last, l, maxRight)) {
      final p = out.removeLast();
      out.add(
        OcrLine(
          '${p.text} ${l.text}',
          left: p.left < l.left ? p.left : l.left,
          top: p.top,
          right: p.right > l.right ? p.right : l.right,
          bottom: l.bottom,
        ),
      );
    } else {
      out.add(l);
    }
  }
  return out.map((l) => l.text).join('\n');
}

/// [next]가 [prev]와 같은 문단에서 줄바꿈으로 쪼개진 줄인지
bool _continues(OcrLine prev, OcrLine next, double maxRight) {
  if (_bullet.hasMatch(next.text)) return false;
  if (_labelStart.hasMatch(next.text)) return false; // '운영기관:' 같은 항목은 새 줄
  final h = prev.height <= 0 ? 1.0 : prev.height;
  final gap = next.top - prev.bottom;
  if (gap > h * 0.9) return false; // 문단 사이 빈 줄
  // 이전 줄이 문장·항목을 끝냈으면 새 줄
  if (RegExp(r'[.!?:;]$|다\.$').hasMatch(prev.text)) return false;
  // 제목 다음 줄이 '안내'처럼 아주 짧으면 합침
  if (next.text.length <= 4 && gap <= h * 0.6) return true;
  // 이전 줄이 오른쪽 끝까지 찬 줄이면 자동 줄바꿈으로 본다
  final width = maxRight - prev.left;
  if (width > 0 && prev.right >= maxRight - width * 0.06 && gap <= h * 0.6) {
    return true;
  }
  return false;
}

// ── 말풍선 묶기·고르기 (§1.1·§1.2) ──

/// 이미지 (x, y) 픽셀의 색(0xRRGGBB). 이미지 밖이면 null.
typedef PixelReader = int? Function(int x, int y);

/// 줄 사이 바탕색으로 면(말풍선·머리띠·첨부 그림·경고 띠)의 경계를 찾는다.
/// 색의 절대값이 아니라 출발점 색과의 차이를 보므로 라이트·다크·대화방 배경 설정과 무관하다.
/// 픽셀 읽기만 바깥(text_ocr.dart)에서 주고 판정은 순수 함수라 합성 그림으로 시험한다.
class SurfaceProbe {
  SurfaceProbe(this.pixel, {this.tolerance = 24, this.step = 2});

  final PixelReader pixel;

  /// RGB 한 채널이라도 이만큼 넘게 다르면 다른 색
  final int tolerance;

  /// 세로로 몇 픽셀마다 읽을지
  final int step;

  bool _differs(int a, int b) {
    for (final shift in const [16, 8, 0]) {
      if ((((a >> shift) & 0xFF) - ((b >> shift) & 0xFF)).abs() > tolerance) return true;
    }
    return false;
  }

  /// x 세로줄에서 [y0] → [y1]로 가며 출발점 색과 다른 색이 연속 2점 이상 나오는지(압축 잡음 한 점은 무시)
  bool _changes(double x, double y0, double y1) {
    final xi = x.round();
    final dir = y1 >= y0 ? 1 : -1;
    final end = y1.round();
    int? ref;
    var run = 0;
    for (var y = y0.round(); dir > 0 ? y <= end : y >= end; y += dir * step) {
      final c = pixel(xi, y);
      if (c == null) {
        run = 0;
        continue;
      }
      if (ref == null) {
        ref = c;
        continue;
      }
      if (_differs(ref, c)) {
        if (++run >= 2) return true;
      } else {
        run = 0;
      }
    }
    return false;
  }

  /// [left]~[right] 사이 세로줄 다섯 개 중 과반에서 색이 바뀌는지. 이모지·밑줄이 한두 줄에 걸려도 흔들리지 않게 한다
  bool _boundary(double left, double right, double y0, double y1) {
    final List<double> xs;
    if (right - left < 10) {
      xs = [left];
    } else {
      final pad = (right - left) * 0.1;
      xs = [for (var i = 0; i < 5; i++) left + pad + (right - left - 2 * pad) * i / 4];
    }
    var hits = 0;
    for (final x in xs) {
      if (_changes(x, y0, y1)) hits++;
    }
    return hits * 2 > xs.length;
  }

  static double _margin(OcrLine a, [OcrLine? b]) {
    final h = b == null ? a.height : math.min(a.height, b.height);
    return math.max(2, h * 0.15);
  }

  /// 위아래로 이웃한 두 줄이 같은 면(같은 말풍선) 위에 있는지.
  /// 두 줄 사이 세로 구간에서 바탕색이 바뀌면 다른 면이다. 말풍선 안 문단 사이는 같은 색이다.
  bool sameSurface(OcrLine upper, OcrLine lower) {
    final m = _margin(upper, lower);
    final y0 = upper.bottom + m;
    final y1 = lower.top - m;
    if (y1 <= y0) return true; // 줄 사이가 붙어 있으면 같은 문단
    final left = math.max(upper.left, lower.left);
    final right = math.min(upper.right, lower.right);
    return !_boundary(left, math.max(left, right), y0, y1);
  }

  /// 같은 높이에 나란히 읽힌 두 조각([left] 왼쪽, [right] 오른쪽)이 같은 면 위에 있는지.
  /// 두 조각 사이 가로 구간을 줄 바로 위·아래 두 띠에서 보고, 두 띠 모두 색이 안 바뀌어야 같은 면이다
  /// (말풍선 밖 시각·kakao 배지는 사이에 말풍선 가장자리가 있다).
  bool sameRow(OcrLine left, OcrLine right) {
    final x0 = left.right;
    final x1 = right.left;
    if (x1 <= x0) return true;
    final m = _margin(left, right);
    for (final y in [math.min(left.top, right.top) - m, math.max(left.bottom, right.bottom) + m]) {
      if (_changesX(y.round(), x0, x1)) return false;
    }
    return true;
  }

  /// y 가로줄에서 [x0] → [x1]로 가며 출발점 색과 다른 색이 연속 2점 이상 나오는지. 이미지 밖이면 바뀐 것으로 본다
  bool _changesX(int y, double x0, double x1) {
    int? ref;
    var run = 0;
    for (var x = x0.round(); x <= x1.round(); x += step) {
      final c = pixel(x, y);
      if (c == null) return true;
      if (ref == null) {
        ref = c;
        continue;
      }
      if (_differs(ref, c)) {
        if (++run >= 2) return true;
      } else {
        run = 0;
      }
    }
    return false;
  }

  /// 줄 위([above])나 아래로 [reach] 안에 면의 가장자리가 보이는지. 안 보이면 면이 고정 영역 밑으로 이어져 잘린 것이다
  bool edgeNear(OcrLine line, double reach, {required bool above}) {
    final m = _margin(line);
    return above
        ? _boundary(line.left, line.right, line.top - m, line.top - reach)
        : _boundary(line.left, line.right, line.bottom + m, line.bottom + reach);
  }

  /// 줄이 화면 폭을 거의 다 쓰는 카드(채널 메뉴 시트·입력칸·하단 바) 위에 있는지.
  /// 줄 바로 위·아래 띠 둘 다에서 양옆으로 면의 경계를 찾아, 두 경계가 모두 이미지 양끝 6% 안이면 그렇다고 본다
  /// (한 띠만 보면 시트 바로 위에 붙은 말풍선 마지막 줄도 걸린다).
  /// 말풍선·첨부 그림은 왼쪽 프로필 자리와 오른쪽 시각 자리 때문에 그만큼 넓지 않다.
  /// 이미지 끝까지 색이 안 바뀌면(대화방 바탕 위 보낸 이름·시각) 카드가 아니다. 카톡 카드는 양옆에 바탕이 조금 보인다.
  bool onWideCard(OcrLine line) {
    final m = _margin(line);
    final pad = math.max(4.0, line.height * 0.2);
    for (final y in [line.top - m, line.bottom + m]) {
      final yi = y.round();
      final w = _width(yi);
      if (w == null) return false;
      final left = _edgeX(line.left - pad, yi, -1);
      final right = _edgeX(line.right + pad, yi, 1);
      if (left == null || right == null) return false;
      if (left > w * 0.06 || right < w * 0.94) return false;
    }
    return true;
  }

  /// [y] 가로줄의 이미지 폭(픽셀 읽기가 null이 되는 첫 x). 그 줄이 이미지 밖이면 null
  int? _width(int y) {
    if (pixel(0, y) == null) return null;
    var lo = 0, hi = 1;
    while (pixel(hi, y) != null) {
      lo = hi;
      hi *= 2;
      if (hi > 1 << 16) return null;
    }
    while (hi - lo > 1) {
      final mid = (lo + hi) ~/ 2;
      if (pixel(mid, y) != null) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return hi;
  }

  /// [x0]에서 [dir] 쪽으로 가며 출발점 색과 다른 색이 연속 2점 나오는 x. 이미지 끝까지 안 바뀌면 null
  int? _edgeX(double x0, int y, int dir) {
    int? ref;
    var run = 0;
    // 픽셀 읽기가 이미지 밖에서 null을 주지 않아도 끝나게 _width처럼 상한을 둔다
    final limit = (1 << 16) ~/ step + 1;
    for (var x = x0.round(), n = 0; n < limit; x += dir * step, n++) {
      final c = pixel(x, y);
      if (c == null) return null;
      if (ref == null) {
        ref = c;
        continue;
      }
      if (_differs(ref, c)) {
        if (++run >= 2) return x;
      } else {
        run = 0;
      }
    }
    return null;
  }
}

/// 화면에 붙어 있는 카톡 요소(상단 바, '채널 추가' 띠, 경고 띠, '채널 홈 바로가기', 입력칸). 이 줄 밖은 고정 영역이다.
/// 뒤로 가기 화살표 줄은 상단 바 높이([backBar])에서만 본다. 아래쪽 '맨 아래로' 버튼(∨)이 '<'로 읽혀 본문 바로 밑에 경계가 생기는 일이 있다.
/// '<특강 안내>'처럼 꺾쇠로 닫히는 제목 줄은 화살표 줄로 보지 않는다(_isBackBar)
/// '바로가기'만으로는 보지 않는다. 본문 '▶ 신청 바로가기'가 화면 위·아래 30% 안에 오면 본문이 잘린다('채널 홈'으로 하단 바를 찾는다)
bool _isFixedChrome(String raw, {required bool backBar}) {
  final t = raw.trim();
  if (_warningLine.hasMatch(t) || (backBar && _isBackBar(t))) return true;
  for (final p in _chromePhrases) {
    if (p == '바로가기') continue;
    if (t.contains(p) && t.length <= p.length + 8) return true;
  }
  return false;
}

/// 말풍선 단위로 묶어 본문 묶음 하나를 고른다. 고를 묶음이 없으면 null(차선 경로로 간다).
List<OcrLine>? _pickBubble(
  List<OcrLine> sorted,
  SurfaceProbe surface, {
  required double imageHeight,
  required double topRatio,
  required double bottomRatio,
}) {
  // 위·아래 고정 영역: 비율 경계와 카톡 화면 요소 줄 중 더 안쪽
  var topLimit = imageHeight * topRatio;
  var bottomLimit = imageHeight * bottomRatio;
  // 아래쪽 경계는 고정 요소 글자보다 한 줄쯤 위로 둔다. 입력칸은 반투명이라 칸 위쪽 여백에 비친 본문 줄이 흐리게 읽힌다
  for (final l in sorted) {
    // 뒤로 가기 화살표 줄은 진짜 상단 바 높이(위 비율 영역의 1.5배 안)에서만 본다. 화면 맨 위로 올려 찍은 본문 첫 줄을 화살표 줄로 보지 않게 한다
    final backBar = l.centerY < imageHeight * topRatio * 1.5;
    if (l.centerY < imageHeight * 0.3 && l.bottom > topLimit && _isFixedChrome(l.text, backBar: backBar)) topLimit = l.bottom;
    final edge = l.top - l.height * 0.8;
    if (edge >= bottomLimit || l.centerY <= imageHeight * 0.5) continue;
    // 화면 아래쪽 반에서 화면 폭을 다 쓰는 카드(채널 메뉴 시트·입력칸) 위 줄부터는 고정 영역이다.
    // 메뉴 이름은 채널마다 달라 문구가 아니라 면의 폭으로 가른다
    if ((l.centerY > imageHeight * 0.7 && _isFixedChrome(l.text, backBar: false)) || surface.onWideCard(l)) bottomLimit = edge;
  }
  final inside = [
    for (final l in sorted)
      if (l.text.trim().isNotEmpty && l.centerY >= topLimit && l.centerY <= bottomLimit) l,
  ];
  if (inside.isEmpty) return null;

  // 묶기: 위쪽에서 가로로 겹치는 가장 가까운 줄과 같은 면이면 한 묶음.
  // 말풍선 오른쪽 밖 시각·kakao 배지처럼 가로로 겹치는 줄이 없는 줄은 따로 남는다
  final parent = List<int>.generate(inside.length, (i) => i);
  int root(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  for (var j = 0; j < inside.length; j++) {
    final b = inside[j];
    int? above;
    for (var i = 0; i < j; i++) {
      final a = inside[i];
      if (a.top >= b.top - math.min(a.height, b.height) * 0.3) continue; // 나란한 줄은 위 줄이 아니다
      if (math.min(a.right, b.right) <= math.max(a.left, b.left)) continue;
      if (above == null || a.bottom > inside[above].bottom) above = i;
    }
    if (above != null && surface.sameSurface(inside[above], b)) parent[root(j)] = root(above);
    // 같은 높이 왼쪽 조각과 사이가 같은 면이면 한 묶음. 말풍선 첫 줄 조각은 위쪽 줄이 말풍선 밖이라 위로는 못 잇는다
    int? beside;
    for (var i = 0; i < inside.length; i++) {
      final a = inside[i];
      if (i == j || a.right > b.left) continue;
      final overlap = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
      if (overlap <= math.min(a.height, b.height) * 0.5) continue;
      if (beside == null || a.right > inside[beside].right) beside = i;
    }
    if (beside != null && surface.sameRow(inside[beside], b)) parent[root(j)] = root(beside);
  }
  final groups = <int, List<OcrLine>>{};
  for (var i = 0; i < inside.length; i++) {
    groups.putIfAbsent(root(i), () => []).add(inside[i]);
  }

  // 고르기: 글자 수가 가장 많은 묶음, 같으면 아래쪽. 고정 영역에 가려 잘린 묶음은 잘리지 않은 묶음이 없을 때만 고른다
  // (본문이 길어 메뉴 시트·하단 바 밑으로 이어지면 본문 말풍선도 잘려 보인다)
  _Pick? whole;
  _Pick? clipped;
  for (final g in groups.values) {
    if (g.any((l) => _warningLine.hasMatch(l.text.trim()))) continue; // 경고 띠
    // 묶음 안에서는 카톡 전용 표지만 뺀다. '<특강 안내>'·'14:00~16:00'·'오후 2:00'·'▶ 신청 바로가기'처럼
    // 본문에 나올 수 있는 줄은 남긴다(_isChrome은 차선 경로용이라 이런 줄도 지운다)
    final content = [for (final l in g) if (!_isKakaoMark(l, g)) l];
    if (content.isEmpty) continue;
    final score = content.fold(0, (n, l) => n + l.text.replaceAll(RegExp(r'\s'), '').runes.length);
    // 보낸 이름·프로필 그림 속 글자('명지전문대학' / '교육지원센')처럼 20자 안 되는 묶음은 본문이 아니다.
    // 20자 미만 정리 결과는 어차피 인식 원문으로 바뀐다(text_ocr.dart)
    if (score < 20) continue;
    final pick = _Pick(content, score);
    if (_clipped(content, surface, topLimit, bottomLimit)) {
      if (pick.beats(clipped)) clipped = pick;
    } else if (pick.beats(whole)) {
      whole = pick;
    }
  }
  final best = whole ?? clipped;
  return best == null ? null : _mergeRows(best.lines);
}

/// 말풍선 옆 읽음 수('1', '18')
final _readCount = RegExp(r'^\d{1,3}$');

/// 고른 말풍선 묶음 안에서도 빼는 카톡 전용 표지(§1.2). 일반 본문처럼 보이는 줄은 남긴다.
/// 시각·읽음 수 줄은 말풍선 오른쪽 밖(묶음의 다른 줄들 오른쪽 끝보다 오른쪽)에 있을 때만 뺀다
bool _isKakaoMark(OcrLine l, List<OcrLine> group) {
  final t = l.text.trim();
  if (t.isEmpty) return true;
  if (_alimtalkHeader.hasMatch(t) || _kakaoBadge.hasMatch(t) || _warningLine.hasMatch(t) || _dateDivider.hasMatch(t)) {
    return true;
  }
  if (_kakaoOnlyLine.hasMatch(t)) return true;
  // 글자·숫자가 하나도 없는 짧은 기호 줄('<', '.,')
  if (t.length <= 8 && !RegExp(r'[가-힣A-Za-z0-9]').hasMatch(t)) return true;
  final timeLike = _timeOnly.hasMatch(t) ||
      _ampmTime.hasMatch(t) ||
      _readCount.hasMatch(t) ||
      (t.length <= 8 && !_hangul.hasMatch(t) && _timeJunk.hasMatch(t));
  if (!timeLike) return false;
  final others = [for (final o in group) if (!identical(o, l)) o.right];
  if (others.isEmpty) return false;
  return l.left >= others.reduce(math.max) - l.height * 0.5;
}

/// 본문 후보 묶음과 글자 수
class _Pick {
  _Pick(this.lines, this.score);

  final List<OcrLine> lines;
  final int score;

  /// 글자 수가 많으면, 같으면 아래쪽이면 낫다
  bool beats(_Pick? other) =>
      other == null || score > other.score || (score == other.score && lines.first.top > other.lines.first.top);
}

/// 위·아래 고정 영역 가까이 있고 그쪽으로 면의 가장자리가 안 보이면 고정 영역에 가려 잘린 묶음이다
bool _clipped(List<OcrLine> g, SurfaceProbe surface, double topLimit, double bottomLimit) {
  final first = g.first;
  final last = g.reduce((a, b) => a.bottom >= b.bottom ? a : b);
  if (first.top - topLimit < first.height * 4 && !surface.edgeNear(first, first.height * 1.6, above: true)) {
    return true;
  }
  if (bottomLimit - last.bottom < last.height * 4 && !surface.edgeNear(last, last.height * 1.6, above: false)) {
    return true;
  }
  return false;
}

/// 같은 높이에 나란히 읽힌 조각('홍길동님에게', '<특강 안내>')을 왼쪽부터 한 줄로 잇는다
List<OcrLine> _mergeRows(List<OcrLine> lines) {
  final out = <OcrLine>[];
  for (final l in lines) {
    if (out.isNotEmpty) {
      final p = out.last;
      final overlap = math.min(p.bottom, l.bottom) - math.max(p.top, l.top);
      if (overlap > math.min(p.height, l.height) * 0.5) {
        final (a, b) = p.left <= l.left ? (p, l) : (l, p);
        out[out.length - 1] = OcrLine(
          '${a.text.trim()} ${b.text.trim()}',
          left: a.left,
          top: math.min(a.top, b.top),
          right: math.max(a.right, b.right),
          bottom: math.max(a.bottom, b.bottom),
          words: [...a.words, ...b.words],
        );
        continue;
      }
    }
    out.add(l);
  }
  return out;
}
