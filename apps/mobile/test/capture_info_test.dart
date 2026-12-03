// 넘긴 공고 안내 글 표시·캡처 주소 링크·넘기기 이름 가리기 (D-068, docs/kakao-capture-ocr-spec.md §2~§4). 합성 글만 쓴다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/classifier/kakao_filter.dart' show detectNamesInOne;
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart' show GwMaterialApp, maxTextScale;
import 'package:gwittim/share/share_prepare.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/share_flow.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';
import 'report_verdict_test.dart' show pumpReport, reportNotice, statusLine, verdict;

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

/// 혜택이 있는 안내 글 샘플(info_item_with_benefits). [benefits]가 null이면 예전 서버 응답(benefits 없음)
SharedNoticeItem _withBenefits({String kind = 'info', List<Object?>? benefits = const ['선착순 500명 2,000원 쿠폰 증정']}) {
  final m = _json('info_item_with_benefits');
  m['notice_kind'] = kind;
  if (benefits == null) {
    m.remove('benefits');
  } else {
    m['benefits'] = benefits;
  }
  return SharedNoticeItem.fromJson(m);
}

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
      expect(find.byKey(reportStatusLineKey), findsNothing); // 안내 글은 '상태 미확인'·'마감일 미상'을 두지 않아 줄이 없다
      expect(findText('마감일 미상'), findsNothing);
      expect(_containing('마감일이 공고에 나와 있지 않습니다'), findsNothing);
      expect(find.byKey(reportVerdictKey), findsNothing); // 보일 줄이 없으면 결론 카드도 없다
      expect(findText('일정'), findsOneWidget); // 넘긴 날·오늘 일정은 그대로
    });

    testWidgets('info라도 행사일은 머리 상태 줄과 일정에 그대로 보인다', (tester) async {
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
      expect(statusLine(tester), '행사일 11월 26일');
      expect(findText('행사'), findsOneWidget);
      expect(findText('지원 전 체크리스트'), findsNothing);
      expect(findText('조건 충족'), findsNothing);
    });

    testWidgets('값이 없으면(예전 서버) 지금 화면 그대로', (tester) async {
      await _pumpShared(tester, _shared(kind: null));
      expect(findText('안내 글'), findsNothing);
      expect(findText('지원 전 체크리스트'), findsOneWidget);
      expect(findText('조건 충족'), findsWidgets);
      expect(statusLine(tester), '상태 미확인 · 마감일 미상');
      expect(_containing('마감일이 공고에 나와 있지 않습니다'), findsOneWidget);
    });

    testWidgets('신청 글(application)도 지금 화면 그대로', (tester) async {
      await _pumpShared(tester, _shared(kind: 'application'));
      expect(findText('안내 글'), findsNothing);
      expect(findText('지원 전 체크리스트'), findsOneWidget);
      expect(statusLine(tester), '상태 미확인 · 마감일 미상');
    });

    testWidgets('저장 탭 목록 카드: 안내 글은 마감일 없음 대신 안내 글', (tester) async {
      final info = _shared();
      final old = SharedNoticeItem.fromJson({..._json('info_item'), 'id': 'synthetic-old'}..remove('notice_kind'));
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SharedNoticesSection(items: [info, old], onOpen: (_) {}, onDelete: (_) {}),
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

    test("앞에 한글이 붙어도 '님' 바로 앞 3자를 이름으로 본다", () {
      expect(detectNamesInOne('안녕하세요홍길동님 특강 안내입니다.'), {'홍길동'});
      expect(detectNamesInOne('안내홍길동님과 김합성님'), {'홍길동', '김합성'});
      final p = prepareShare('[합성 센터] 특강 안내\n안녕하세요홍길동님 특강 안내사항을 전달해 드립니다.');
      expect(p.masked, contains('안녕하세요<이름>님'));
      expect(p.maskedCount, 1);
    });

    test('붙은 말이 호칭으로 끝나거나 3자보다 짧으면 이름이 아니다', () {
      for (final t in ['담당교수님', '참여학생님', '센터담당자님', '선생님', '교수님', '고객님', '여러분참가자님', '봉사자님', '신청인님']) {
        expect(detectNamesInOne('$t 안내입니다.'), isEmpty, reason: t);
      }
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

  group('혜택 줄 (D-068 후속)', () {
    testWidgets('넘긴 안내 글에 혜택이 있으면 결론 카드에 혜택 줄, 선착순 혜택은 마감으로 보이지 않는다', (tester) async {
      await _pumpShared(tester, _withBenefits());
      expect(verdict(tester), ['혜택', '선착순 500명 2,000원 쿠폰 증정']); // 서버가 deadline_note를 지워 마감 줄도 없다
      expect(find.byIcon(Icons.card_giftcard_rounded), findsOneWidget);
      expect(findTextContaining('선착순'), findsOneWidget); // 일정 아래 마감 설명 문장도 없다
      expect(findText('마감일 미상'), findsNothing);
    });

    testWidgets('신청 글도 혜택 줄이 마감 줄 아래에 한 줄씩', (tester) async {
      await _pumpShared(tester, _withBenefits(kind: 'application', benefits: const ['마일리지 50점', '수료증 발급']));
      final lines = verdict(tester);
      expect(lines.indexOf('혜택'), greaterThan(lines.indexOf('마감')));
      expect(lines.sublist(lines.indexOf('혜택')), ['혜택', '마일리지 50점', '수료증 발급']);
      expect(findText('지원 전 체크리스트'), findsOneWidget);
    });

    testWidgets('혜택이 비었거나 값이 없으면(예전 서버) 혜택 줄이 없다', (tester) async {
      await _pumpShared(tester, _withBenefits(benefits: const []));
      expect(findText('혜택'), findsNothing);
      expect(find.byIcon(Icons.card_giftcard_rounded), findsNothing);
      await _pumpShared(tester, _withBenefits(benefits: null));
      expect(findText('혜택'), findsNothing);
      expect(_withBenefits(benefits: const ['쿠폰', 3, null, ' ']).benefits, ['쿠폰']); // 문자열이 아닌 값·빈 값은 버린다
    });

    testWidgets('공용 공고에는 혜택 줄이 없다', (tester) async {
      await pumpReport(tester, reportNotice(note: '참여 혜택: 선착순 마감'));
      expect(verdict(tester), isNot(contains('혜택')));
      expect(find.byIcon(Icons.card_giftcard_rounded), findsNothing);
    });

    testWidgets('글자 2배·360 폭에서도 넘치지 않고 줄바꿈한다', (tester) async {
      // text_scale_test의 큰 글자 폰과 같은 조건: 기기 글자 2배(앱은 maxTextScale로 묶음), 360 폭
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      tester.view.padding = const FakeViewPadding(top: 72, bottom: 72);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const long = '참여자 전원 합성 뮤지컬 초대권 증정(동반 1인 가능), 마일리지 포인트 120점과 수료증 발급, 간식 제공까지 모두';
      final item = _withBenefits(kind: 'application', benefits: const [long, '마일리지 포인트 120점', '수료증 발급']);
      final repo = SampleNoticeRepository(personalized: true);
      await tester.runAsync(repo.preload);
      await tester.pumpWidget(
        GwMaterialApp(
          themeController: ThemeController(),
          home: ReportScreen(
            repository: repo,
            noticeId: item.notice.summary.noticeId,
            openUrl: (_) async => true,
            today: _today,
            shared: item,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final value = find.descendant(of: find.byKey(reportVerdictKey), matching: findText(long));
      expect(value, findsOneWidget);
      expect(tester.widget<Text>(value).maxLines, isNull); // 말줄임 없이 줄바꿈
      expect(tester.getSize(value).height, greaterThan(15 * maxTextScale * 1.4 * 2)); // 두 줄 넘게
      expect(tester.getRect(find.byKey(reportVerdictKey)).right, lessThanOrEqualTo(360));
      expect(verdict(tester).sublist(verdict(tester).indexOf('혜택')), ['혜택', long, '마일리지 포인트 120점', '수료증 발급']);
    });
  });
}
