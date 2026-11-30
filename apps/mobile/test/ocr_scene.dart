// 카톡 캡처 배치를 본뜬 합성 장면 (docs/kakao-capture-ocr-spec.md §5). 실제 캡처 원문·이름은 쓰지 않는다.
// 좌표는 1440x3120 갤럭시 캡처 4장(알림톡 1건, 단톡+경고 띠+아래 그림, 단톡+위 말풍선+아래 그림, 알림톡 2건)의
// 말풍선·구분선·고정 띠 자리를 재어 맞췄다. 글자는 그리지 않고 면(말풍선·머리띠·그림·띠)의 색만 칠한다.
import 'package:gwittim/share/ocr_cleanup.dart';

const sceneHeight = 3120.0;
const _chatBg = 0xABC1D1;
const _white = 0xFFFFFF;
const _yellow = 0xFEE500;
const _pill = 0x9DB3C4;
const _button = 0xF0F0F0;
const _input = 0xF5F5F5;
const _badge = 0x3A3A3A;
const _pitch = 55.0; // 말풍선 글 줄 간격
const _lineH = 44.0;

class _Rect {
  const _Rect(this.l, this.t, this.r, this.b, this.color);

  final double l, t, r, b;
  final int color;

  bool has(double x, double y) => x >= l && x < r && y >= t && y < b;
}

/// 고정 띠(chrome)는 그대로 두고 대화 내용만 [dy]만큼 옮긴 장면. 고정 띠가 덮은 줄은 인식되지 않은 것으로 친다.
class OcrScene {
  OcrScene({this.dy = 0});

  final double dy;

  /// 골라야 할 본문 말풍선의 글(빈 줄 포함)
  List<String> body = const [];
  final _content = <_Rect>[];
  final _chrome = <_Rect>[];
  final _contentLines = <OcrLine>[];
  final _chromeLines = <OcrLine>[];

  void rect(double l, double t, double r, double b, int color, {bool chrome = false}) {
    if (chrome) {
      _chrome.add(_Rect(l, t, r, b, color));
    } else {
      _content.add(_Rect(l, t + dy, r, b + dy, color));
    }
  }

  void line(String text, double l, double t, {double? r, double h = _lineH, bool chrome = false}) {
    final right = r ?? l + text.runes.length * 26;
    if (chrome) {
      _chromeLines.add(OcrLine(text, left: l, top: t, right: right, bottom: t + h));
    } else {
      _contentLines.add(OcrLine(text, left: l, top: t + dy, right: right, bottom: t + dy + h));
    }
  }

  /// 화면 밖이거나 고정 띠에 덮인 줄은 빼고 인식된 줄
  List<OcrLine> get lines => [
    ..._chromeLines,
    for (final l in _contentLines)
      if (l.centerY >= 0 && l.centerY < sceneHeight && !_chrome.any((c) => c.has((l.left + l.right) / 2, l.centerY))) l,
  ];

  int? pixel(int x, int y) {
    if (x < 0 || y < 0 || x >= 1440 || y >= sceneHeight) return null;
    final px = x.toDouble(), py = y.toDouble();
    for (final c in _chrome.reversed) {
      if (c.has(px, py)) return c.color;
    }
    for (final c in _content.reversed) {
      if (c.has(px, py)) return c.color;
    }
    return _chatBg;
  }

  SurfaceProbe get probe => SurfaceProbe(pixel);

  String clean({bool withSurface = true}) =>
      cleanOcrLines(lines, imageHeight: sceneHeight, surface: withSurface ? probe : null);

  // ── 고정 띠 ──

  void statusBar() {
    line('4:44', 54, 42, r: 160, chrome: true);
    line('82', 1310, 44, r: 1380, chrome: true);
  }

  /// 채널 대화방: 상단 바 + '채널 추가 / 알림톡 차단' 띠(바닥 476)
  void channelTop(String title) {
    statusBar();
    line(title, 197, 170, chrome: true);
    line('채팅 종료', 232, 236, chrome: true);
    rect(36, 324, 1404, 476, _white, chrome: true);
    line('Ch+ 채널 추가', 252, 378, r: 505, chrome: true);
    line('알림톡 차단', 1005, 378, r: 1195, chrome: true);
  }

  /// 단톡: 상단 바 + 친구 아닌 사람 초대 경고 띠(바닥 692)
  void groupTop(String title) {
    statusBar();
    line(title, 197, 200, chrome: true);
    rect(36, 324, 1404, 692, _white, chrome: true);
    rect(77, 518, 705, 650, _button, chrome: true);
    rect(733, 518, 1361, 650, _button, chrome: true);
    line('친구로 등록되지 않은 사용자로부터 초대되었습니다. 금전 요구', 162, 372, r: 1150, chrome: true);
    line('등으로 인한 피해를 입지 않도록 주의해 주세요.', 162, 424, r: 905, chrome: true);
    line('주의사항 보기', 280, 560, r: 500, chrome: true);
    line('신고하기', 975, 560, r: 1115, chrome: true);
  }

  void inputBar() {
    rect(36, 2862, 1404, 3028, _input, chrome: true);
    line('메시지 입력', 203, 2925, r: 400, chrome: true);
  }

  /// 채널 메뉴 시트(위 2442). 메뉴 이름은 채널마다 다르다
  void menuSheet([List<String> items = const ['학습에세이 공모전 신청', '교수학습센터 홈페이지 바로가기']]) {
    rect(36, 2442, 1404, 2830, _white, chrome: true);
    for (final (i, t) in items.indexed) {
      line(t, 92, 2565 + i * 155.0, chrome: true);
    }
  }

  /// 시트와 입력칸 사이·반투명 입력칸 위쪽에 흐리게 비친 본문 조각
  void fadedBelowSheet() {
    line('일부 합성 프로그램은 인원이 많을 경우 초기', 278, 2830, r: 1009, chrome: true);
    line('마감될 수 있습니다', 183, 2873, r: 555, h: 51, chrome: true);
  }

  /// 프로필 그림(말풍선 왼쪽). 그림 속 학교 이름이 작은 글자 두 줄로 읽힌다
  void avatar(double top, List<String> texts) {
    rect(30, top, 150, top + 120, _white);
    for (final (i, t) in texts.indexed) {
      line(t, 35 + i * 30.0, top + 74 + i * 29, r: 146 - i * 16.0, h: 23 - i * 10.0);
    }
  }

  /// 오른쪽 아래 '맨 아래로' 둥근 버튼. 화살표(∨)가 '<'로 읽힌다
  void scrollDownButton(double top) {
    rect(1272, top - 60, 1404, top + 72, _white, chrome: true);
    line('<', 1310, top, r: 1368, h: 31, chrome: true);
  }

  void channelHomeBar() {
    rect(36, 2898, 1404, 3062, _white, chrome: true);
    line('채널 홈 바로가기', 535, 2961, r: 920, chrome: true);
  }

  // ── 대화 내용 (dy만큼 옮겨짐) ──

  void datePill(double top, String text) {
    rect(488, top, 950, top + 84, _pill);
    line(text, 522, top + 20, r: 905);
  }

  void time(double top, String text) => line(text, 1176, top, r: 1176 + text.runes.length * 28.0, h: 32);

  /// 말풍선. [texts]의 빈 글은 빈 줄. [indent]의 줄은 앞 이모지가 인식되지 않아 글이 오른쪽에서 시작한다.
  /// 알림톡([alimtalk])이면 노란 머리띠('알림톡 도착')와 kakao 배지가 붙는다. 말풍선 바닥 y(옮기기 전)를 돌려준다.
  double bubble(
    double top,
    List<String> texts, {
    bool alimtalk = false,
    double right = 1160,
    double textLeft = 221,
    Set<int> indent = const {},
  }) {
    final rows = texts.length;
    final header = alimtalk ? 133.0 : 0.0;
    final bodyTop = top + header + 38;
    final bottom = bodyTop + (rows - 1) * _pitch + _lineH + 40;
    rect(182, top, right, bottom, _white);
    if (alimtalk) {
      rect(182, top, right, top + header, _yellow);
      line('알림톡 도착', 218, top + 46, r: 397);
      rect(1107, top - 46, 1208, top + 54, _badge);
      line('kakao', 1119, top - 14, r: 1198, h: 33);
    }
    for (final (i, t) in texts.indexed) {
      if (t.isEmpty) continue;
      line(t, indent.contains(i) ? textLeft + 61 : textLeft, bodyTop + i * _pitch);
    }
    return bottom;
  }

  /// 첨부 그림(말풍선 아래). 그림 속 글자 줄은 [texts]의 (글, 왼쪽, 위)
  void picture(double top, double bottom, int color, List<(String, double, double)> texts) {
    rect(182, top, 1160, bottom, color);
    for (final (t, l, y) in texts) {
      line(t, l, y, r: l + t.runes.length * 22.0, h: 28);
    }
  }
}

// ── 기준 캡처 4장 배치 (합성 글) ──

const alimtalkBody = [
  '<합성 챌린지 : 기초 글쓰기(심화)> 안내사항',
  '',
  '안녕하세요',
  '합성대학 교수학습센터입니다.',
  '',
  '홍길동님에게 <합성 챌린지 : 기초 글쓰기(심화)>',
  '관련 안내사항 전달해 드립니다.',
  '',
  '내일 <합성 챌린지 : 기초 글쓰기(심화)> 특강이',
  '진행됩니다.',
  '',
  '특강 일시 : 2026.11.26.(목) 12:00~14:00',
  '특강 장소 : 본관 510호',
  '',
  '간식 준비 및 원활한 운영을 위해 참여가 어려운',
  '경우 오늘 오후 3시까지 합성 시스템에서 취소',
  'or 카카오톡 메시지로 회신 부탁드립니다.',
  '미회신 시 참석으로 간주되어 간식이 준비될 수',
  '있으니, 불참 예정인 경우 꼭 사전에 알려주시기',
  '바랍니다.',
  '',
  '-합성대학 교수학습센터',
  '',
  '문의',
  '02-000-0000',
];

const alimtalkShort = [
  '<합성 챌린지 : 기초 글쓰기(심화)> 안내사항',
  '',
  '안녕하세요',
  '합성대학 교수학습센터입니다.',
  '',
  '내일 <합성 챌린지 : 기초 글쓰기(심화)> 특강이',
  '진행됩니다.',
  '특강 장소 : 본관 510호',
  '문의',
  '02-000-0000',
];

/// 1. 알림톡 1건: 위에 잘린 이전 말풍선, 시각, 날짜 구분선, 보낸 이름, 아래 메뉴 시트
OcrScene alimtalkOne({double dy = 0, bool compact = false}) {
  final s = OcrScene(dy: dy)
    ..channelTop('합성대학 교수학습지원')
    ..menuSheet()
    ..inputBar();
  final shift = compact ? 300.0 : 0.0;
  s
    ..rect(182, 300 + shift, 1160, 548 + shift, _white)
    ..line('L3시인H대의 교구의급인미', 221, 470 + shift, r: 715)
    ..time(515 + shift, '212:5F')
    ..datePill(592 + shift, '2026년 11월 25일 수요일 >')
    ..line('합성대학 교수학습지원', 182, 722 + shift, r: 560, h: 35);
  s.body = compact ? alimtalkShort : alimtalkBody;
  final bottom = s.bubble(776 + shift, s.body, alimtalk: true);
  s.time(bottom - 40, '오전 9:30');
  return s;
}

const electionBody = [
  '[2027학년도 합성학생회장 선거 결과 안내]',
  '',
  '2027학년도 학생자치기구 대표 선출을 위한 학생회장',
  '및 부학생회장 선거가 총 50명의 재학생 참여 속에',
  '진행되었습니다.',
  '투표에 참여해 주신 모든 학우 여러분께 감사드립니다.',
  '',
  '1. 학생회장 찬반 투표 결과',
  '',
  '* 찬성: 86% (43표)',
  '* 반대: 14% (7표)',
  '',
  '투표 결과, 학생회장 선출안이 승인되었으며, 이에 따라',
  '2027학년도 학생회장은 합성표 학생으로 최종',
  '확정되었습니다.',
  '',
  '2. 부학생회장 선거 결과',
  '',
  '* 기호 1번 가나다: 52% (26표)',
  '* 기호 2번 라마바: 48% (24표)',
  '',
  '투표 결과, 기호 1번 가나다 후보가 당선되었습니다.',
  '',
  '투표에 참여해 주신 모든 학우 여러분께 다시 한번',
  '감사드리며, 앞으로도 학과 운영과 행사에 많은 관심과',
  '참여 부탁드립니다.',
  '',
  '감사합니다.',
  '',
  '제51대 합성공학과 학생회',
];

const electionShort = [
  '[2027학년도 합성학생회장 선거 결과 안내]',
  '',
  '2027학년도 학생자치기구 대표 선출을 위한 학생회장',
  '및 부학생회장 선거가 총 50명의 재학생 참여 속에',
  '진행되었습니다.',
  '',
  '감사합니다.',
  '',
  '제51대 합성공학과 학생회',
];

/// 2. 단톡 선거 결과: 위 경고 띠, 보낸 사람 이름, 아래 첨부 그림(흰 바탕 차트, 글자 7줄)
OcrScene groupElection({double dy = 0, bool compact = false}) {
  final s = OcrScene(dy: dy)
    ..groupTop('2026 합성학과 2학년 공지방 93')
    ..inputBar();
  final top = compact ? 1210.0 : 828.0;
  s.line('김합성', 182, top - 56, r: 270, h: 33);
  s.body = compact ? electionShort : electionBody;
  final bottom = s.bubble(top, s.body, right: 1194, textLeft: 217);
  s
    ..line('18', 1210, bottom - 32, r: 1236, h: 24)
    ..picture(bottom + 24, bottom + 470, _white, [
      ('생회장 찬반 투표', 185, bottom + 42),
      ('차트 복사', 600, bottom + 40),
      ('답 50개', 180, bottom + 88),
      ('찬성', 520, bottom + 142),
      ('반대', 520, bottom + 168),
      ('14%', 420, bottom + 212),
      ('학생회장 투표', 670, bottom + 42),
    ]);
  return s;
}

const adBody = [
  '[합성대학 총학생회 X 합성닥]',
  '우리 학교 공식 의료복지 제휴 안내',
  '',
  '단순 학교 인증만 하는 앱이랑은 달라요!',
  '우리 학교와 공식 협약을 맺은 의료복지 제휴로, 학생',
  '전용 최저가를 제공해요!',
  '• 학생 전용 최저가',
  '• 24만 원 추가 할인 쿠폰팩 제공',
  '• 전국 500개 이상 제휴병원 이용',
  '',
  '대학생 인기시술 라인업',
  '안과 #라식 #라섹 #시력교정술',
  '치과 #임플란트 #치아교정 #미백',
  '피부과 #피부관리 #보톡스 #리프팅',
  '성형외과 #눈 #코 #바디 #교정시술',
  '',
  '이 외 다양한 진료과목 & 단독 혜택까지!',
  '',
  '합성닥 이용 방법',
  '① 전용 링크 접속 및 카카오 로그인',
  '② 24만원 추가할인 쿠폰팩 받기',
  '③ 최저가 확인하고 예약하기',
  '④ 병원 방문',
  '',
  '지금 접속해서 합성닥의 특별한 의료복지 혜택을',
  '만나보세요!',
  '24만원 상당 할인 쿠폰팩은 전용 링크 접속 시 자동',
  '지급됩니다.',
  'https://example.io/sign/abcdef',
];
const _adIndent = {0, 3, 10, 11, 12, 13, 14, 18, 24, 26, 28};

const adShort = [
  '[합성대학 총학생회 X 합성닥]',
  '우리 학교 공식 의료복지 제휴 안내',
  '',
  '단순 학교 인증만 하는 앱이랑은 달라요!',
  '• 학생 전용 최저가',
  '',
  '24만원 상당 할인 쿠폰팩은 전용 링크 접속 시 자동',
  '지급됩니다.',
  'https://example.io/sign/abcdef',
];
const _adShortIndent = {0, 3, 6, 8};

/// 3. 단톡 제휴 안내: 위 경고 띠, 경고 띠에 위가 가려진 이전 말풍선 3줄, 아래 파란 첨부 그림(글자 1줄)
OcrScene groupAd({double dy = 0, bool compact = false}) {
  final s = OcrScene(dy: dy)
    ..groupTop('2026 합성학과 2학년 공지방 93')
    ..inputBar();
  final shift = compact ? 300.0 : 0.0;
  s
    ..rect(182, 600 + shift, 1160, 942 + shift, _white)
    ..line('직장인, 대학생, 가족, 지인까지! 안과 치과 피부과', 217, 735 + shift, r: 1003)
    ..line('성형외과 등 ...', 217, 785 + shift, r: 445)
    ..line('example.io', 217, 862 + shift, r: 385, h: 38)
    ..line('1', 1170, 912 + shift, r: 1182, h: 23);
  s.body = compact ? adShort : adBody;
  final bottom = s.bubble(
    967 + shift,
    s.body,
    right: 1197,
    textLeft: 217,
    indent: compact ? _adShortIndent : _adIndent,
  );
  s.picture(bottom + 22, bottom + 700, 0x2F6BFF, [('15개 진료과 약 1,000여 개 시술/수술의 합리적인 병원 이용', 268, bottom + 175)]);
  return s;
}

const surveyBody = [
  '[합성대학]',
  '합성대학 재학생 여러분 안녕하세요.',
  '총무회계팀에서 안내드릴 사항이 있어 이렇게',
  '알림톡을 보냅니다.',
  '등록금의 효율적 수납을 통한 학생의 만족도 향상을',
  '위해 설문조사를 실시하고, 재학생 여러분의 의견을',
  '듣고 반영하고자 하오니 설문조사에 응답해주시기를',
  '부탁드립니다.',
  '하단 링크를 클릭하시면 설문페이지로 넘어갑니다.',
  '감사합니다.',
  'https://example.me/abc123',
];
const surveyTail = [
  '익명설문으로 이미 응답한 학생에게도 알림톡이',
  '발송된점 양해 부탁드리며 많은 설문 참여',
  '부탁드립니다.',
];

/// 4. 알림톡 2건: 위에 잘린 이전 말풍선의 주소 꼬리, 같은 글 두 번(아래 것에 3줄 더), 시각 3개, 구분선 2개
OcrScene alimtalkTwo({double dy = 0, bool compact = false}) {
  final s = OcrScene(dy: dy)
    ..channelTop('합성대학 총무회계팀')
    ..channelHomeBar();
  final first = compact ? [surveyBody[0], surveyBody[1], surveyBody[9], surveyBody[10]] : surveyBody;
  final second = compact
      ? [surveyBody[0], surveyBody[1], surveyBody[4], surveyBody[5], surveyBody[9], surveyBody[10], ...surveyTail]
      : [...surveyBody, ...surveyTail];
  final shift = compact ? 120.0 : 0.0;
  s
    ..rect(182, 300 + shift, 1160, 572 + shift, _white)
    ..line('idx-AB0000000000&memberAuth=Y', 221, 482 + shift, r: 940)
    ..time(540 + shift, '오전 8:4')
    ..datePill(615 + shift, '2026년 10월 26일 월요일 >')
    ..line('합성대학 총무회계팀', 182, 745 + shift, r: 527, h: 35);
  final a = s.bubble(800 + shift, first, alimtalk: true);
  s
    ..time(a - 35, '오전 9:00')
    ..datePill(a + 45, '2026년 11월 9일 월요일 >')
    ..line('합성대학 총무회계팀', 182, a + 175, r: 527, h: 35);
  s.body = second;
  final b = s.bubble(a + 230, second, alimtalk: true);
  s.time(b - 35, '오후 1:35');
  return s;
}

// ── 1130 측정에서 실패한 배치 (합성 글) ──

/// 길이가 정해진 합성 본문. 줄마다 마침표로 끝나 서로 이어 붙지 않는다
List<String> numberedBody(String title, int rows) => [title, for (var i = 1; i < rows; i++) '합성 항목 $i 안내입니다.'];

/// 5. 프로필 그림 글자 + '맨 아래로' 버튼: 본문 마지막 줄 바로 밑에 '<'가 읽히고, 아래 메뉴 시트가 있다
OcrScene avatarScroll() {
  final s = OcrScene()
    ..channelTop('합성대학 원격교육지원센터')
    ..menuSheet(['합성 인증 방법', '합성 출석 안내'])
    ..inputBar();
  s
    ..rect(182, 300, 1160, 724, _white)
    ..line('안내 내용을 반드시 확인해 주시기 바랍니다.', 207, 526, r: 963)
    ..time(695, '오후 1:30')
    ..line('합성대학 원격교육지원센터', 185, 776, r: 620, h: 30)
    ..avatar(770, ['합성대학', '교육지원센']);
  s.body = alimtalkBody;
  var bottom = s.bubble(830, s.body, alimtalk: true);
  // 실제 캡처처럼 마지막 줄(전화번호) 아래 여백이 넓다
  s.rect(182, bottom, 1160, bottom + 30, _white);
  bottom += 30;
  s.scrollDownButton(bottom - 52);
  return s;
}

/// 6. 본문이 길어 아래 '채널 홈 바로가기' 바 밑으로 이어짐(본문 말풍선이 아래에서 잘림) + 프로필 그림 글자
OcrScene longUnderHomeBar() {
  final s = OcrScene()
    ..channelTop('합성대학 글로벌교육센터')
    ..channelHomeBar();
  s
    ..time(501, '오후 4:42')
    ..line('합성대학 글로벌교육센터', 172, 578, r: 586, h: 35)
    ..avatar(560, ['합성대화', '글로별교육센터']);
  s.body = numberedBody('[합성 2학기 어학 안내]', 45);
  s.bubble(680, s.body, alimtalk: true);
  return s;
}

/// 7. 본문 말풍선이 채널 메뉴 시트 밑으로 이어짐(같은 흰색이라 붙어 보임) + 시트 아래 흐린 조각
OcrScene bodyUnderMenuSheet() {
  final s = OcrScene()
    ..channelTop('합성대학 교수학습지원')
    ..menuSheet(['합성 공모전 신청', '합성 센터 홈페이지 안내'])
    ..fadedBelowSheet()
    ..inputBar();
  s.body = numberedBody('[합성대학 교수학습센터]', 45);
  s.bubble(500, s.body, alimtalk: true);
  return s;
}

// ── 본문에 카톡 화면 요소처럼 보이는 줄이 있는 배치 (합성 글, PR #198 검토) ──

const angleBody = [
  '<특강 안내>',
  '',
  '안녕하세요 합성대학 교수학습센터입니다.',
  '이번 주 합성 특강을 아래와 같이 진행합니다.',
  '',
  '일시: 12월 3일(수)',
  '14:00~16:00',
  '오후 2:00',
  '장소: 본관 510호',
  '▶ 신청 바로가기',
  'https://synth.example/apply',
];

/// 8. 단톡(경고 띠 없음): 본문 첫 줄이 꺾쇠 제목 '<특강 안내>'이고 같은 높이 오른쪽에 조각 '(합성 챌린지)'가 따로 읽힌다.
/// 말풍선은 1400에 두고 [dy]로 스크롤해 화면 맨 위 근처로 올린다. 위쪽 상단 바(바탕색)에 덮인 내용은 인식되지 않는다
OcrScene angleTitleBubble({double dy = 0}) {
  final s = OcrScene(dy: dy)
    ..rect(0, 0, 1440, 300, _chatBg, chrome: true)
    ..statusBar()
    ..line('← 합성대학 학생회 공지방', 120, 170, chrome: true)
    ..inputBar();
  s
    ..datePill(1250, '2026년 11월 30일 월요일 >')
    ..line('김합성', 182, 1344, r: 270, h: 33);
  s.body = angleBody;
  final bottom = s.bubble(1400, s.body);
  // 첫 줄과 같은 높이에 따로 읽힌 조각
  s.line('(합성 챌린지)', 221 + 7 * 26 + 30, 1400 + 38);
  s.time(bottom - 40, '오후 2:05');
  return s;
}
