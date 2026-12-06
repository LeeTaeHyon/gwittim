// 넘긴 공고 결과 화면의 '넘긴 글' 칸 (D-091, docs/shared-body-edit-1206-spec.md §4.1·§4.2). 합성 글만 쓴다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart' show GwMaterialApp;
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

Map<String, dynamic> _json() =>
    jsonDecode(File('../../fixtures/valid/shared_notice_response/item_with_text.json').readAsStringSync())
        as Map<String, dynamic>;

/// [text]가 null이면 예전 서버 응답(text 없음)
SharedNoticeItem _shared({Object? text = _short, String input = 'share_image_ocr'}) {
  final m = _json();
  if (text == null) {
    m.remove('text');
  } else {
    m['text'] = text;
  }
  m['input'] = input;
  return SharedNoticeItem.fromJson(m);
}

const _short = '[합성 샘플] 짧은 넘긴 글\n- 신청: 12월 10일까지';
final _long = [for (var i = 1; i <= 12; i++) '$i번째 줄 합성 본문입니다.'].join('\n');
final _today = DateTime(2026, 11, 25);

Future<void> _pump(WidgetTester tester, SharedNoticeItem item) async {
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

Text _bodyText(WidgetTester tester) => tester.widget<Text>(
  find.descendant(of: find.byType(SharedBodySection), matching: find.byWidgetPredicate((w) => w is Text && w.style?.fontSize == 15 && w.style?.height == 1.6)),
);

Finder _inSection(String label) => find.descendant(of: find.byType(SharedBodySection), matching: find.text(label));

void main() {
  group('SharedNoticeItem.text', () {
    test('있으면 그대로, 없거나 빈 값이면 null', () {
      expect(_shared(text: 'a\nb').text, 'a\nb');
      expect(_shared(text: null).text, isNull);
      expect(_shared(text: '').text, isNull);
      expect(_shared(text: '   ').text, isNull);
      expect(_shared(text: 3).text, isNull);
    });
  });

  group('넘긴 글 칸', () {
    testWidgets('결론 카드 아래에 본문이 보인다', (tester) async {
      await _pump(tester, _shared(input: 'paste'));
      expect(find.byType(SharedBodySection), findsOneWidget);
      expect(find.text('넘긴 글'), findsOneWidget);
      expect(_bodyText(tester).data, _short);
      // 짧은 글은 접고 펼칠 것이 없다
      expect(_inSection('전체 보기'), findsNothing);
      // 넘기기 기기 기능(share)을 받지 않은 결과 화면에는 본문 고치기 버튼이 없다
      expect(find.text('본문 고치기'), findsNothing);
    });

    testWidgets('긴 글은 6줄로 접히고 전체 보기·접기로 펼친다', (tester) async {
      await _pump(tester, _shared(text: _long));
      expect(_bodyText(tester).maxLines, sharedBodyPreviewLines);
      await tester.tap(_inSection('전체 보기'));
      await tester.pumpAndSettle();
      expect(_bodyText(tester).maxLines, isNull);
      expect(_inSection('접기'), findsOneWidget);
      await tester.tap(_inSection('접기'));
      await tester.pumpAndSettle();
      expect(_bodyText(tester).maxLines, sharedBodyPreviewLines);
      expect(_inSection('전체 보기'), findsOneWidget);
    });

    testWidgets('줄바꿈 없는 글: 폭에 따라 6줄→7줄로 넘어가면 그때부터 전체 보기', (tester) async {
      // 테마 글꼴·자간을 물려받은 실제 본문과 측정이 같아야 한다(측정은 6줄인데 화면은 7줄이면 끝이 잘리고 버튼도 없음)
      final paragraph = [for (var i = 1; i <= 9; i++) '합성 본문 $i번 문장은 줄바꿈 없이 이어집니다.'].join(' ');
      var sawFit = false, sawOverflow = false;
      for (var width = 240.0; width <= 720; width += 6) {
        await tester.pumpWidget(
          MaterialApp(
            theme: gwittimTheme(),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: width, child: SharedBodySection(text: paragraph, fromCapture: false)),
              ),
            ),
          ),
        );
        final body = find.descendant(
          of: find.byType(SharedBodySection),
          matching: find.byWidgetPredicate((w) => w is Text && w.style?.fontSize == 15 && w.style?.height == 1.6),
        );
        final rendered = tester.renderObject<RenderParagraph>(find.descendant(of: body, matching: find.byType(RichText)));
        final clipped = rendered.didExceedMaxLines;
        expect(_inSection('전체 보기').evaluate().isNotEmpty, clipped, reason: 'width $width');
        if (clipped) {
          sawOverflow = true;
        } else {
          sawFit = true;
        }
      }
      expect(sawFit && sawOverflow, isTrue, reason: '시험 폭 범위가 6줄·7줄 경계를 지나야 한다');
    });

    testWidgets('캡처 글자 인식 글에만 오탈자 안내', (tester) async {
      await _pump(tester, _shared(input: 'share_image_ocr'));
      expect(findTextContaining('캡처에서 읽은 글자라 틀린 곳이 있을 수 있습니다.'), findsOneWidget);
      for (final input in ['share_text', 'paste']) {
        await _pump(tester, _shared(input: input));
        expect(findTextContaining('캡처에서 읽은 글자라'), findsNothing, reason: input);
      }
    });

    testWidgets('본문이 없으면(예전 서버·예전 문서) 칸이 없다', (tester) async {
      await _pump(tester, _shared(text: null));
      expect(find.byType(SharedBodySection), findsNothing);
      expect(find.text('넘긴 글'), findsNothing);
      expect(findTextContaining('캡처에서 읽은 글자라'), findsNothing);
    });

    testWidgets('onEdit이 있으면 본문 고치기 버튼', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: Scaffold(body: SharedBodySection(text: _short, fromCapture: false, onEdit: () => taps++)),
        ),
      );
      await tester.tap(find.text('본문 고치기'));
      expect(taps, 1);
    });

    testWidgets('글자 2배·360 폭에서도 넘치지 않는다', (tester) async {
      // text_scale_test의 큰 글자 폰과 같은 조건: 기기 글자 2배(앱은 maxTextScale로 묶음), 360 폭
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      tester.view.padding = const FakeViewPadding(top: 72, bottom: 72);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final item = _shared(text: _long);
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
      expect(_bodyText(tester).maxLines, sharedBodyPreviewLines);
      // 아래 고정 버튼 줄에 가리지 않게 화면 가운데로
      await Scrollable.ensureVisible(tester.element(_inSection('전체 보기')), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(_inSection('전체 보기'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_bodyText(tester).maxLines, isNull);
      expect(tester.getRect(find.byType(SharedBodySection)).right, lessThanOrEqualTo(360));
    });
  });
}
