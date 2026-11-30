import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/share/ocr_cleanup.dart';

import 'ocr_scene.dart';

// 실기기 캡처 1장의 문제(상태 표시줄 시각이 제목, 카톡 화면 요소 혼입, 제목 두 줄 쪼개짐)를 합성 줄로 재현한다.
OcrLine _l(String t, double top, {double left = 60, double right = 900}) =>
    OcrLine(t, left: left, top: top, right: right, bottom: top + 48);

void main() {
  realCaptureTests();
  emojiAndSenderTests();
  phoneVariantTests();
  bubbleTests();
  followupTests();
  reviewTests();
  final lines = [
    _l('8:54 ALIR)', 40, right: 300),
    _l('← 명지전문대학 공지사항', 150, right: 700),
    _l('Ch+ 채널 추가', 280, right: 500),
    _l('알림톡 차단', 340, right: 460),
    _l('2026학년도 동계방학 어학아카데미', 700, right: 1000),
    _l('안내', 760, right: 150),
    _l('- 신청 기간: 12월 18일(목)까지', 900, right: 800),
    _l('- 대상: 재학생 누구나 신청 가능하며 선착순으로', 970, right: 1000),
    _l('마감합니다', 1030, right: 280),
    _l('- 문의: 어학교육원', 1130, right: 600),
    _l('채널 홈 바로가기', 2100, right: 700),
    _l('.l 88', 2160, right: 200),
    _l('메시지를 입력하세요', 2300, right: 800),
  ];

  test('제목이 두 줄로 쪼개져도 합치고, 카톡 화면 요소는 뺀다', () {
    final text = cleanOcrLines(lines, imageHeight: 2400);
    expect(text.split('\n').first, '2026학년도 동계방학 어학아카데미 안내');
    expect(text, contains('- 신청 기간: 12월 18일(목)까지'));
    for (final noise in ['8:54', '채널 추가', '알림톡 차단', '바로가기', '.l 88', '공지사항']) {
      expect(text, isNot(contains(noise)));
    }
  });

  test('항목은 합치지 않고, 오른쪽 끝까지 찬 줄의 이어진 줄은 합친다', () {
    final text = cleanOcrLines(lines, imageHeight: 2400).split('\n');
    expect(text, contains('- 대상: 재학생 누구나 신청 가능하며 선착순으로 마감합니다'));
    expect(text, contains('- 문의: 어학교육원'));
  });

  test('이미지 높이를 모르면 위치로 거르지 않고 문구·패턴으로만 거른다', () {
    final text = cleanOcrLines(lines);
    expect(text.split('\n').first, '2026학년도 동계방학 어학아카데미 안내');
    expect(text, isNot(contains('8:54')));
  });

  test('빈 입력은 빈 글', () {
    expect(cleanOcrLines([]), '');
    expect(cleanOcrLines([_l('8:54', 10)], imageHeight: 2400), '');
  });
}

// 실제 카톡 캡처 1장(1440x3120)의 ML Kit 줄·단어·글자 좌표를 그대로 고정한 자료(학교 공지 글자만, 연락처는 가짜 번호로 바꿈).
List<OcrLine> _fixtureLines(Map<String, dynamic> json) => [
  for (final l in json['lines'] as List)
    OcrLine(
      l['t'] as String,
      left: (l['l'] as num).toDouble(),
      top: (l['tp'] as num).toDouble(),
      right: (l['r'] as num).toDouble(),
      bottom: (l['b'] as num).toDouble(),
      words: [
        for (final (i, w) in (l['w'] as List).indexed)
          OcrWord(
            w['t'] as String,
            left: (w['l'] as num).toDouble(),
            top: (l['tp'] as num).toDouble(),
            right: (w['r'] as num).toDouble(),
            bottom: (l['b'] as num).toDouble(),
            confidence: (w['c'] as num?)?.toDouble(),
            symbols: [
              for (final y in (l['sy'] as List)[i] as List)
                OcrWord(
                  y['t'] as String,
                  left: (y['l'] as num).toDouble(),
                  top: (l['tp'] as num).toDouble(),
                  right: (y['r'] as num).toDouble(),
                  bottom: (l['b'] as num).toDouble(),
                  confidence: (y['c'] as num?)?.toDouble(),
                ),
            ],
          ),
      ],
    ),
];

void realCaptureTests() {
  final json =
      jsonDecode(File('test/data/ocr_kakao_capture_01.json').readAsStringSync())
          as Map<String, dynamic>;
  final lines = _fixtureLines(json);
  final height = (json['image_height'] as num).toDouble();

  group('실제 카톡 캡처 회귀', () {
    final text = cleanOcrLines(lines, imageHeight: height);
    final out = text.split('\n');

    test('첫 줄은 제목이고 가려진 보낸 이름 줄은 없다', () {
      expect(out.first, '2026학년도 동계방학 어학아카데미 안내');
      expect(text, isNot(contains('명시선문내악')));
    });

    test('채널 화면 문구·상태 표시줄·하단 메뉴는 없다', () {
      for (final noise in ['8:54', '공지사항', '채널 추가', '알림톡 차단', '채널 홈', '바로가', 'l 88']) {
        expect(text, isNot(contains(noise)), reason: noise);
      }
    });

    test('항목 줄은 이어 붙지 않는다', () {
      expect(out, contains('참가비: 5만 원 입금까지 완료해야 신청 완료'));
      expect(out.any((l) => l.startsWith('운영기관:')), isTrue);
      expect(out, contains('교육방법: 실시간 비대면 수업'));
    });

    test('본문 줄은 빠지지 않는다', () {
      for (final must in [
        '안녕하세요 글로벌교육팀입니다.',
        '12월 18일(금)까지 선착순 모집',
        '참가비 5만 원 전액 환급 (이수조건 충족 시)',
        '이수 조건',
        '지금 신청하기',
        '교육기간: 총 36시간 (3시간 x 12회)',
        '문의 : 02-000-0000',
      ]) {
        expect(out, contains(must), reason: must);
      }
      // 인식 38줄 - 채널 화면·상태 표시줄·보낸 이름 7줄 - 이어 붙인 2곳(제목 두 줄, '안내를 드립니다') = 29줄
      expect(out.length, 29);
    });
  });
}

void emojiAndSenderTests() {
  OcrWord sym(String t, double l, double r, double c) =>
      OcrWord(t, left: l, top: 0, right: r, bottom: 40, confidence: c);

  OcrLine withSymbols(String text, List<OcrWord> symbols, {double top = 500}) =>
      OcrLine(
        text,
        left: symbols.first.left,
        top: top,
        right: symbols.last.right,
        bottom: top + 40,
        words: [
          OcrWord(
            text.replaceAll(' ', ''),
            left: symbols.first.left,
            top: top,
            right: symbols.last.right,
            bottom: top + 40,
            symbols: symbols,
          ),
        ],
      );

  group('이모지 자리 글자', () {
    test('줄 맨 앞에서 간격이 벌어진 낮은 신뢰도 1글자 조각은 지운다', () {
      final l = withSymbols('수지금', [
        sym('수', 221, 275, 0.2),
        sym('지', 292, 327, 0.9),
        sym('금', 327, 362, 0.9),
      ]);
      final out = cleanOcrLines([l, _lineAt('본문입니다 안내 12월 3일까지', 600)]);
      expect(out.split('\n').first, '지금');
    });

    test('간격이 붙은 정상 단어의 첫 글자·신뢰도 높은 글자·숫자는 지우지 않는다', () {
      final attached = withSymbols('지금', [
        sym('지', 210, 240, 0.2),
        sym('금', 242, 272, 0.9),
        sym('요', 272, 300, 0.9),
      ]);
      final confident = withSymbols('수지금', [
        sym('수', 221, 275, 0.9),
        sym('지', 292, 327, 0.9),
        sym('금', 327, 362, 0.9),
      ]);
      final digit = withSymbols('5만원', [
        sym('5', 221, 245, 0.2),
        sym('만', 262, 297, 0.9),
        sym('원', 297, 332, 0.9),
      ]);
      expect(cleanOcrLines([attached]), '지금');
      expect(cleanOcrLines([confident]), '수지금');
      expect(cleanOcrLines([digit]), '5만원');
    });
  });

  group('주소 앞 이모지 글자', () {
    test('주소 바로 앞 영문 한 글자는 지우고, 정상 줄·숫자 한 글자는 그대로 둔다', () {
      expect(cleanOcrLines([_lineAt('G https://synth.example/abc', 600)]), 'https://synth.example/abc');
      expect(cleanOcrLines([_lineAt('G www.example.kr/abc', 600)]), 'www.example.kr/abc');
      expect(cleanOcrLines([_lineAt('A 조 신청', 600)]), 'A 조 신청');
      expect(cleanOcrLines([_lineAt('1 https://synth.example/abc', 600)]), '1 https://synth.example/abc');
      expect(cleanOcrLines([_lineAt('가 https://synth.example/abc', 600)]), '가 https://synth.example/abc');
    });
  });

  group('가려진 보낸 이름 줄', () {
    final bar = OcrLine('← 명지전문대학 공지사항', left: 53, top: 196, right: 639, bottom: 251);
    OcrLine content(String t, double top) => _lineAt(t, top);

    test('채널 이름과 자모가 비슷한 첫 줄은 지운다', () {
      final out = cleanOcrLines([
        bar,
        content('명시선문내악', 478),
        content('2026학년도 동계방학 어학아카데미 안내', 528),
      ], imageHeight: 3120);
      expect(out, '2026학년도 동계방학 어학아카데미 안내');
    });

    test('공백이 있거나 숫자가 있거나 이름과 다른 첫 줄은 지우지 않는다', () {
      for (final title in ['합격자 안내입니다', '전문대학 안내', '장학금신청안내', '2026학년도안내']) {
        final out = cleanOcrLines([bar, content(title, 478), content('신청 기간: 12월 3일까지', 540)], imageHeight: 3120);
        expect(out.split('\n').first, title, reason: title);
      }
    });

    test('채널 이름 줄이 없으면 아무것도 지우지 않는다', () {
      final out = cleanOcrLines([content('명시선문내악', 478), content('신청 기간: 12월 3일까지', 540)], imageHeight: 3120);
      expect(out.split('\n').first, '명시선문내악');
    });

    test('자모 비슷함', () {
      expect(jamoSimilarity('명시선문내악', '명지전문대학'), greaterThan(0.6));
      expect(jamoSimilarity('합격자안내', '명지전문대학'), lessThan(0.4));
    });
  });
}

OcrLine _lineAt(String t, double top) =>
    OcrLine(t, left: 289, top: top, right: 289 + t.length * 30.0, bottom: top + 40);

// 실기기(S25 Ultra, 0.10.13)에서 같은 캡처가 다르게 읽힌 경우: 채널 이름 '명자전문대학', 보낸 이름 '멍시선분내악'
void phoneVariantTests() {
  group('기기마다 다르게 읽힌 보낸 이름 줄', () {
    List<OcrLine> capture(String header) => [
      OcrLine('8:54 ALIR)', left: 54, top: 30, right: 211, bottom: 80),
      OcrLine(header, left: 53, top: 196, right: 639, bottom: 251),
      OcrLine('Ch+ 채널 추가', left: 260, top: 379, right: 503, bottom: 419),
      _lineAt('멍시선분내악', 478),
      // 실제 캡처 좌표: 제목 528~584, '안내' 608~660 (줄 간격 24, 줄 높이 56)
      OcrLine('2026학년도 동계방학 어학아카데미', left: 225, top: 528, right: 1104, bottom: 584),
      OcrLine('안내', left: 225, top: 608, right: 329, bottom: 660),
      _lineAt('안녕하세요 글로벌교육팀입니다.', 754),
      _lineAt('12월 18일(금)까지 선착순 모집', 920),
    ];

    for (final header in ['← 명자전문대학 공지사항', '명자전문대학 공지사항', '← 명지전문대학 공지사항']) {
      test('채널 줄이 "$header"여도 보낸 이름 줄을 뺀다', () {
        final text = cleanOcrLines(capture(header), imageHeight: 3120);
        expect(text.split('\n').first, '2026학년도 동계방학 어학아카데미 안내');
        expect(text, isNot(contains('멍시선분내악')));
        expect(text, contains('12월 18일(금)까지 선착순 모집'));
      });
    }

    test('정상 제목은 채널 이름과 비교해도 지우지 않는다', () {
      final text = cleanOcrLines([
        OcrLine('← 명지전문대학 공지사항', left: 53, top: 196, right: 639, bottom: 251),
        _lineAt('장학금신청안내', 528),
        _lineAt('12월 18일(금)까지', 600),
      ], imageHeight: 3120);
      expect(text.split('\n').first, '장학금신청안내');
    });
  });
}

// 말풍선 묶기·고르기 (D-068, docs/kakao-capture-ocr-spec.md §1·§3). 기준 캡처 4장의 배치를 본뜬 합성 장면.
void bubbleTests() {
  final cases = <(String, OcrScene Function({double dy, bool compact}), String, String)>[
    ('1 알림톡 1건', alimtalkOne, '<합성 챌린지 : 기초 글쓰기(심화)> 안내사항', '02-000-0000'),
    ('2 단톡+경고 띠+아래 그림', groupElection, '[2027학년도 합성학생회장 선거 결과 안내]', '제51대 합성공학과 학생회'),
    ('3 단톡+위 말풍선+아래 그림', groupAd, '[합성대학 총학생회 X 합성닥]', 'https://example.io/sign/abcdef'),
    ('4 알림톡 2건', alimtalkTwo, '[합성대학]', '부탁드립니다.'),
  ];
  // 말풍선 밖 줄이 섞이지 않았고(모든 줄이 본문을 이은 것) 본문 줄이 빠지지 않았는지
  void expectOnlyBody(OcrScene scene, List<String> out, String reason) {
    final body = [for (final t in scene.body) if (t.isNotEmpty) t];
    final joined = body.join(' ');
    for (final l in out) {
      expect(joined.contains(l), isTrue, reason: '$reason: 본문 밖 줄 "$l"');
    }
    final outJoined = out.join(' ');
    for (final t in body) {
      expect(outJoined.contains(t), isTrue, reason: '$reason: 빠진 본문 줄 "$t"');
    }
  }

  group('말풍선 고르기: 기준 캡처 배치', () {
    for (final (name, scene, first, last) in cases) {
      test('$name: 첫 줄·마지막 줄, 말풍선 밖 줄 없음', () {
        final s = scene(dy: 0, compact: false);
        final out = s.clean().split('\n');
        expect(out.first, first);
        expect(out.last, last);
        expectOnlyBody(s, out, name);
      });
    }

    test('알림톡 2건이면 글자가 많은 아래 말풍선을 고르고, 위 말풍선 줄은 섞이지 않는다', () {
      final text = alimtalkTwo().clean();
      expect('[합성대학]'.allMatches(text).length, 1);
      expect(text, contains('익명설문으로 이미 응답한 학생에게도 알림톡이'));
    });

    test('앞 이모지가 안 읽혀 들여 시작한 줄도 같은 말풍선', () {
      final out = groupAd().clean().split('\n');
      expect(out, contains('대학생 인기시술 라인업'));
      expect(out, contains('① 전용 링크 접속 및 카카오 로그인'));
    });
  });

  group('말풍선 고르기: 스크롤만 위·아래로 15% 옮긴 경우', () {
    for (final (name, scene, first, last) in cases) {
      for (final dy in [-0.15 * sceneHeight, 0.0, 0.15 * sceneHeight]) {
        test('$name, ${dy.round()}px', () {
          final s = scene(dy: dy, compact: true);
          final out = s.clean().split('\n');
          expect(out.first, first);
          expect(out.last, last);
          expectOnlyBody(s, out, '$name $dy');
        });
      }
    }
  });

  group('색을 못 읽으면 차선 경로', () {
    test('비율 자르기 + 시각·구분선·kakao·머리띠·경고 띠 줄 제외', () {
      for (final (name, scene, _, _) in cases) {
        final out = scene(dy: 0, compact: false).clean(withSurface: false).split('\n');
        for (final noise in ['212:5F', '오전 9:30', '오전 8:4', '오후 1:35', '수요일 >', '월요일 >', 'kakao', '알림톡 도착', '친구로 등록', '등으로 인한 피해', '주의사항 보기']) {
          expect(out.any((l) => l.contains(noise)), isFalse, reason: '$name: $noise');
        }
      }
    });

    test('시각·구분선 규칙', () {
      for (final t in ['오전 9:00', '오후 12:55', '오전 8:4', '2026년 11월 25일 수요일 >', '2026년 11월 9일 월요일', 'kakao', '알림톡 도착', '212:5F']) {
        expect(cleanOcrLines([_lineAt(t, 500), _lineAt('본문 안내 12월 3일까지 신청', 600)]), '본문 안내 12월 3일까지 신청', reason: t);
      }
      for (final t in ['오전 9시 30분 집합', '2026년 11월 25일 수요일 특강', '피해를 입지 않도록 주의해 주세요.']) {
        expect(cleanOcrLines([_lineAt(t, 500)]), t, reason: t);
      }
    });
  });

  group('픽셀 경계 판정', () {
    test('줄 사이가 같은 색이면 같은 면, 바탕이 끼면 다른 면', () {
      final s = alimtalkOne();
      final lines = s.lines;
      OcrLine byText(String t) => lines.firstWhere((l) => l.text == t);
      final probe = s.probe;
      expect(probe.sameSurface(byText('안녕하세요'), byText('합성대학 교수학습센터입니다.')), isTrue);
      expect(probe.sameSurface(byText('합성대학 교수학습센터입니다.'), byText('홍길동님에게 <합성 챌린지 : 기초 글쓰기(심화)>')), isTrue);
      expect(probe.sameSurface(byText('알림톡 도착'), byText('<합성 챌린지 : 기초 글쓰기(심화)> 안내사항')), isFalse);
      expect(probe.sameSurface(byText('합성대학 교수학습지원'), byText('알림톡 도착')), isFalse);
    });

    test('다크 배경처럼 차이가 작아도 기준 색과의 차이로 가른다', () {
      // 바탕 0x1E2A36, 말풍선 0x3A3F47: 채널 차이 28 이상
      int? pixel(int x, int y) => (y >= 100 && y < 400) ? 0x3A3F47 : 0x1E2A36;
      final probe = SurfaceProbe(pixel);
      const a = OcrLine('첫 줄 본문입니다', left: 100, top: 150, right: 600, bottom: 194);
      const b = OcrLine('같은 말풍선 둘째 줄', left: 100, top: 205, right: 600, bottom: 249);
      const c = OcrLine('다른 말풍선 줄', left: 100, top: 450, right: 600, bottom: 494);
      expect(probe.sameSurface(a, b), isTrue);
      expect(probe.sameSurface(b, c), isFalse);
    });
  });

  group('줄 첫 글자 (§3)', () {
    OcrWord sym(String t, double l, double r, double c) => OcrWord(t, left: l, top: 0, right: r, bottom: 40, confidence: c);
    test('띄어쓰기가 잘못 들어가 떨어진 보통 너비 한글 첫 글자는 지우지 않는다', () {
      // '익 명설문으로': '익'이 따로 단어로 읽히고 신뢰도가 낮아도 너비가 뒤 글자와 같으면 남긴다
      final l = OcrLine(
        '익 명설문으로 이미 응답한',
        left: 221,
        top: 500,
        right: 900,
        bottom: 540,
        words: [
          OcrWord('익', left: 221, top: 500, right: 263, bottom: 540, symbols: [sym('익', 221, 263, 0.3)]),
          OcrWord('명설문으로', left: 285, top: 500, right: 495, bottom: 540, symbols: [sym('명', 285, 327, 0.9), sym('설', 327, 369, 0.9)]),
        ],
      );
      expect(cleanOcrLines([l]), '익 명설문으로 이미 응답한');
    });
  });
}

/// 1130 캡처 40장 측정에서 실패한 배치(합성 글·합성 좌표)와 글머리표 규칙
void followupTests() {
  group('말풍선 고르기: 1130 측정 실패 배치', () {
    test("'맨 아래로' 버튼이 '<'로 읽혀도 본문 밑을 고정 영역으로 보지 않고, 프로필 그림 글자는 고르지 않는다", () {
      final out = avatarScroll().clean().split('\n');
      expect(out.first, '<합성 챌린지 : 기초 글쓰기(심화)> 안내사항');
      expect(out.last, '02-000-0000');
      for (final noise in ['교육지원센', '합성대학 원격교육지원센터', '합성 인증 방법', '합성 출석 안내', '<', '메시지 입력']) {
        expect(out, isNot(contains(noise)), reason: noise);
      }
    });

    test('본문이 하단 바 밑으로 이어져 잘려도, 잘리지 않은 후보가 없으면 본문 말풍선을 고른다', () {
      final out = longUnderHomeBar().clean().split('\n');
      expect(out.first, '[합성 2학기 어학 안내]');
      expect(out.last, '합성 항목 36 안내입니다.');
      expect(out, hasLength(37));
      for (final noise in ['글로별교육센터', '합성대화', '채널 홈 바로가기']) {
        expect(out.any((l) => l.contains(noise)), isFalse, reason: noise);
      }
    });

    test('본문 말풍선이 메뉴 시트 밑으로 이어지면 시트 위 본문만 남는다(메뉴 이름·시트 아래 조각·입력칸 없음)', () {
      final out = bodyUnderMenuSheet().clean().split('\n');
      expect(out.first, '[합성대학 교수학습센터]');
      expect(out.last, '합성 항목 31 안내입니다.');
      for (final noise in ['합성 공모전 신청', '합성 센터 홈페이지 안내', '일부 합성 프로그램', '마감될 수 있습니다', '메시지 입력', '합성 항목 39']) {
        expect(out.any((l) => l.contains(noise)), isFalse, reason: noise);
      }
    });

    test('메뉴 이름이 달라도 같은 결과(문구가 아니라 면의 폭으로 가른다)', () {
      final a = bodyUnderMenuSheet().clean();
      final s = OcrScene()
        ..channelTop('합성대학 교수학습지원')
        ..menuSheet(['아무 메뉴', '다른 메뉴 바로 열기', '셋째 메뉴'])
        ..inputBar();
      s.body = numberedBody('[합성대학 교수학습센터]', 45);
      s.bubble(500, s.body, alimtalk: true);
      expect(s.clean(), a);
    });

    test('화면 폭을 다 쓰는 카드 판정: 시트·입력칸은 맞고, 말풍선 줄·대화방 바탕 위 줄은 아니다', () {
      final s = bodyUnderMenuSheet();
      OcrLine byText(String t) => s.lines.firstWhere((l) => l.text == t);
      expect(s.probe.onWideCard(byText('합성 공모전 신청')), isTrue);
      expect(s.probe.onWideCard(byText('메시지 입력')), isTrue);
      expect(s.probe.onWideCard(byText('합성 항목 31 안내입니다.')), isFalse);
      final t = avatarScroll();
      expect(t.probe.onWideCard(t.lines.firstWhere((l) => l.text == '합성대학 원격교육지원센터' && l.top > 700)), isFalse);
    });
  });

  group('줄 머리 글머리표', () {
    test("한 글자 '0'·'O'·'o' + 공백 + 한글이면 '○'로 바꾼다", () {
      expect(fixMisreadBullet('O 신청 기간'), '○ 신청 기간');
      expect(fixMisreadBullet('0 참여 링크 :'), '○ 참여 링크 :');
      expect(fixMisreadBullet('o  장소 : 합성관'), '○  장소 : 합성관');
    });

    test("공백 없이 붙어 읽혀도 한글이 이어지면 '○ '로 바꾼다", () {
      expect(fixMisreadBullet('0신청 링크'), '○ 신청 링크');
      expect(fixMisreadBullet('O주제 : 합성'), '○ 주제 : 합성');
    });

    test('숫자·영문이 이어지거나 줄 중간이면 그대로 둔다', () {
      for (final t in ['0 1', 'O2O 서비스', 'OK 확인', '0.5점', '10 신청', 'Oh 합성', '기간 O 신청']) {
        expect(fixMisreadBullet(t), t, reason: t);
      }
    });

    test('정리 결과의 줄 머리에 적용되고, 앞 줄에 이어 붙지 않는다', () {
      final lines = [
        _lineAt('합성대학 교수학습센터에서 다양한 학습지원 프로그램을', 500),
        OcrLine('O 신청 기간 : 12월 3일까지', left: 60, top: 552, right: 600, bottom: 596),
        OcrLine('0 1차 모집', left: 60, top: 604, right: 300, bottom: 648),
      ];
      expect(cleanOcrLines(lines).split('\n'), [
        '합성대학 교수학습센터에서 다양한 학습지원 프로그램을',
        '○ 신청 기간 : 12월 3일까지',
        '0 1차 모집',
      ]);
    });
  });
}

/// PR #198 검토: 고른 말풍선 안의 본문 줄이 카톡 화면 요소 규칙에 걸려 빠지던 문제와 작은 규칙들
void reviewTests() {
  group('고른 말풍선 안 본문 줄 보존', () {
    // 0: 화면 가운데, -1070: 말풍선이 상단 바 바로 밑(위 비율 영역 1.5배 안), -800: 화면 위 30% 안,
    // 400: '▶ 신청 바로가기' 줄이 화면 아래 30% 안
    for (final dy in [0.0, -1070.0, -800.0, 400.0]) {
      test('꺾쇠 제목·시간 범위·오후 시각·▶ 신청 바로가기 줄이 남는다 (스크롤 ${dy.round()}px)', () {
        final out = angleTitleBubble(dy: dy).clean().split('\n');
        expect(out.first, '<특강 안내> (합성 챌린지)');
        for (final must in ['14:00~16:00', '오후 2:00', '▶ 신청 바로가기', 'https://synth.example/apply', '장소: 본관 510호']) {
          expect(out, contains(must), reason: must);
        }
        for (final noise in ['오후 2:05', '김합성', '월요일 >', '학생회 공지방', '메시지 입력']) {
          expect(out.any((l) => l.contains(noise)), isFalse, reason: noise);
        }
      });
    }

    test('진짜 상단 바의 뒤로 가기 줄은 그대로 위 고정 영역 경계로 본다', () {
      final s = angleTitleBubble(dy: -1070);
      final out = s.clean();
      expect(out, isNot(contains('←')));
      expect(out, isNot(contains('4:44')));
    });

    test('색을 못 읽는 차선 경로도 꺾쇠로 닫히는 제목은 남기고 화살표 줄은 뺀다', () {
      final out = cleanOcrLines([
        OcrLine('← 합성대학 공지사항', left: 53, top: 196, right: 639, bottom: 251),
        _lineAt('<특강 안내>', 500),
        _lineAt('일시: 12월 3일(수) 본관 510호', 560),
      ]).split('\n');
      expect(out.first, '<특강 안내>');
      expect(out.any((l) => l.contains('공지사항')), isFalse);
    });
  });

  group('주소 앞 한 글자', () {
    test('영문 한 글자만 지우고 글머리표는 남긴다', () {
      expect(cleanOcrLines([_lineAt('a https://synth.example/abc', 600)]), 'https://synth.example/abc');
      for (final bullet in ['-', '•', '▶', '※', '①']) {
        expect(
          cleanOcrLines([_lineAt('$bullet https://synth.example/abc', 600)]),
          '$bullet https://synth.example/abc',
          reason: bullet,
        );
      }
    });
  });

  group('가로 경계 찾기 상한', () {
    test('이미지 밖에서도 색을 주는 픽셀 읽기여도 끝난다', () {
      // 어디서나 같은 색: 경계가 없고 null도 안 준다
      final probe = SurfaceProbe((x, y) => y < 0 ? null : 0xABC1D1);
      const l = OcrLine('합성 본문 줄입니다', left: 100, top: 500, right: 600, bottom: 544);
      expect(probe.onWideCard(l), isFalse);
    });
  });
}
