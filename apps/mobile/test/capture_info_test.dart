// 넘긴 공고 안내 글 표시·캡처 주소 링크·넘기기 이름 가리기 (D-068, docs/kakao-capture-ocr-spec.md §2~§4). 합성 글만 쓴다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/share/share_prepare.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/share_flow.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('../../fixtures/valid/shared_notice_response/$name.json').readAsStringSync()) as Map<String, dynamic>;

/// 안내 글 샘플을 고쳐 쓴다. [kind]가 null이면 예전 서버 응답(notice_kind 없음)
SharedNoticeItem _shared({
  String? kind = 'info',
  String input = 'share_image_ocr',
  Map<String, dynamic>? activity,
  String? applyUrl,
}) {
  final m = _json('info_item');
  if (kind == null) {
    m.remove('notice_kind');
  } else {
    m['notice_kind'] = kind;
  }
  m['input'] = input;
  final n = m['notice'] as Map<String, dynamic>;
  n['activity_period'] = activity;
  n['apply_url'] = applyUrl;
  return SharedNoticeItem.fromJson(m);
}

final _today = DateTime(2026, 11, 25);

Future<void> _pumpShared(WidgetTester tester, SharedNoticeItem item) async {
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = SampleNoticeRepository(personalized: true);
  await tester.runAsync(repo.preload);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      theme: gwittimTheme(),
      home: ReportScreen(
        key: UniqueKey(),
        repository: repo,
        noticeId: item.notice.summary.noticeId,
        openUrl: (_) async => true,
        today: _today,
        shared: item,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _containing(String part) =>
    find.byWidgetPredicate((w) => w is Text && (w.data ?? w.textSpan?.toPlainText() ?? '').replaceAll('⁠', '').contains(part));

void main() {
  group('안내 글 표시 (§4.3)', () {
    testWidgets('info면 체크리스트·조건 줄·마감 미상 문구가 없고 안내 글 칩이 있다', (tester) async {
      await _pumpShared(tester, _shared());
      expect(findText('안내 글'), findsOneWidget);
      expect(findText('지원 전 체크리스트'), findsNothing);
      expect(findText('조건 충족'), findsNothing);
      expect(findText('조건'), findsNothing);
      expect(findText('마감일 미상'), findsNothing);
      expect(_containing('마감일이 공고에 나와 있지 않습니다'), findsNothing);
      expect(find.byKey(reportVerdictKey), findsNothing); // 보일 줄이 없으면 결론 카드도 없다
      expect(findText('일정'), findsOneWidget); // 넘긴 날·오늘 일정은 그대로
    });

    testWidgets('info라도 행사일은 마감 칸과 일정에 그대로 보인다', (tester) async {
      await _pumpShared(
        tester,
        _shared(
          activity: {
            'start': {'date': '2026-11-26', 'time': '12:00', 'timezone': null, 'precision': 'minute', 'evidence': '특강 일시 : 2026.11.26.(목) 12:00~14:00'},
            'end': null,
            'evidence': '특강 일시 : 2026.11.26.(목) 12:00~14:00',
          },
        ),
      );
      expect(findText('행사일 11월 26일'), findsOneWidget);
      expect(findText('행사'), findsOneWidget);
      expect(findText('지원 전 체크리스트'), findsNothing);
      expect(findText('조건 충족'), findsNothing);
    });

    testWidgets('값이 없으면(예전 서버) 지금 화면 그대로', (tester) async {
      await _pumpShared(tester, _shared(kind: null));
      expect(findText('안내 글'), findsNothing);
      expect(findText('지원 전 체크리스트'), findsOneWidget);
      expect(findText('조건 충족'), findsWidgets);
      expect(findText('마감일 미상'), findsOneWidget);
      expect(_containing('마감일이 공고에 나와 있지 않습니다'), findsOneWidget);
    });

    testWidgets('신청 글(application)도 지금 화면 그대로', (tester) async {
      await _pumpShared(tester, _shared(kind: 'application'));
      expect(findText('안내 글'), findsNothing);
      expect(findText('지원 전 체크리스트'), findsOneWidget);
      expect(findText('마감일 미상'), findsOneWidget);
    });

    testWidgets('저장 탭 목록 카드: 안내 글은 마감일 없음 대신 안내 글', (tester) async {
      final info = _shared();
      final old = SharedNoticeItem.fromJson({..._json('info_item'), 'id': 'synthetic-old'}..remove('notice_kind'));
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SharedNoticesSection(items: [info, old], onPaste: () {}, onPickImage: () {}, onOpen: (_) {}, onDelete: (_) {}),
            ),
          ),
        ),
      );
      expect(_containing('안내 글 · '), findsOneWidget);
      expect(_containing('마감일 없음 · '), findsOneWidget);
    });
  });

  group('캡처 주소 링크 (§3)', () {
    testWidgets('캡처 글자 인식으로 넘긴 글의 주소는 신청 사이트 버튼으로 쓰지 않는다', (tester) async {
      await _pumpShared(tester, _shared(input: 'share_image_ocr', applyUrl: 'https://www.mjc.ac.kr/synthetic'));
      expect(findText('신청 사이트 열기'), findsNothing);
      expect(_containing('원문 링크가 없습니다'), findsOneWidget);
    });

    testWidgets('붙여넣기·공유 글은 지금처럼 신청 사이트 버튼', (tester) async {
      await _pumpShared(tester, _shared(input: 'paste', applyUrl: 'https://www.mjc.ac.kr/synthetic'));
      expect(findText('신청 사이트 열기'), findsOneWidget);
    });
  });

  group('가림 안내 문구', () {
    test('실제로 가린 종류만 센다', () {
      expect(maskedSummary('<이름>님에게 안내'), '이름 1곳을 가렸습니다.');
      expect(maskedSummary('<휴대폰> <이름> <이름>'), '휴대폰 번호 1곳·이름 2곳을 가렸습니다.');
      expect(maskedSummary('<학번> <계좌> <교수>'), '학번 1곳·계좌번호 1곳·교수 이름 1곳을 가렸습니다.');
      expect(maskedSummary('가린 것 없음'), '가려진 개인정보가 없습니다.');
    });

    test('원문에 원래 있던 표지는 세지 않는다', () {
      expect(maskedSummary('<이름> <이름>', original: '<이름> 홍길동'), '이름 1곳을 가렸습니다.');
      expect(maskedSummary('<이름>', original: '<이름>'), '가려진 개인정보가 없습니다.');
    });

    test('prepareShare 결과 문구', () {
      final p = prepareShare('[합성 센터] 특강 안내\n홍길동님에게 특강 안내사항을 전달해 드립니다.\n문의: 합성 센터');
      expect(p.maskedSummaryText, '이름 1곳을 가렸습니다.');
    });
  });

  group('넘기기 이름 가리기 (§2)', () {
    test("'○○○님'이 한 번만 나와도 가리고, 가린 개수가 맞다", () {
      final p = prepareShare('[합성 센터] 특강 안내\n홍길동님에게 특강 안내사항을 전달해 드립니다.\n문의: 합성 센터');
      expect(p.masked, contains('<이름>님에게'));
      expect(p.masked, isNot(contains('홍길동')));
      expect(p.maskedCount, 1);
      expect(p.sendable, isTrue);
    });

    test('호칭은 가리지 않는다', () {
      const text = '[합성 센터] 특강 안내\n수강생님과 학부모님, 담당자님께 안내드립니다. 신입생님 환영합니다.\n문의: 합성 센터';
      final p = prepareShare(text);
      expect(p.masked, text);
      expect(p.maskedCount, 0);
    });

    test('로그인 계정 표시 이름도 가린다(기기 안에서만)', () {
      final p = prepareShare('[합성 센터] 특강 안내\n가나다 학생 특강 안내사항을 전달해 드립니다.', accountName: ' 가나다 ');
      expect(p.masked, contains('<이름> 학생'));
      expect(p.maskedCount, 1);
      // 한 글자·빈 이름은 쓰지 않는다
      expect(prepareShare('[합성 센터] 가 특강 안내사항을 전달해 드립니다.', accountName: '가').maskedCount, 0);
    });

    test('종류 판정은 예전처럼 두 번 이상 나온 이름만 본다', () {
      // 이름이 한 번 + '완료되었'이어도 개인 알림으로 바꾸지 않는다(가림만 넓힘)
      final p = prepareShare('[합성 센터] 특강 안내\n홍길동님 등록이 완료되었습니다. 다음 주 특강도 안내드립니다.');
      expect(p.kind, 'broadcast');
      expect(p.masked, contains('<이름>님'));
    });
  });
}
