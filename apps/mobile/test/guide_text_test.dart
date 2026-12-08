// 안내 글 줄바꿈(GuideText): 문장마다 새 줄, 여러 줄 문장은 줄 길이를 고르게
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/format.dart';

import 'finders.dart';

Widget _host(Widget child, {double width = 200}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: child),
    ),
  ),
);

void main() {
  test('문장 끝 뒤 띄어쓰기에서만 나누고, 있던 줄바꿈은 그대로 둔다', () {
    expect(guideSentences('알림이 옵니다. 이 기기에만 저장됩니다.'), ['알림이 옵니다.', '이 기기에만 저장됩니다.']);
    expect(guideSentences('한 문장입니다.'), ['한 문장입니다.']);
    expect(guideSentences('첫 줄\n둘째 줄입니다. 셋째입니다.'), ['첫 줄', '둘째 줄입니다.', '셋째입니다.']);
    expect(guideSentences('평점 3.5 이상, 7일·3일 전'), ['평점 3.5 이상, 7일·3일 전']);
    expect(guideSentences(''), ['']);
  });

  testWidgets('문장마다 Text 하나, 화면 읽기는 전체 글 한 번', (tester) async {
    final handle = tester.ensureSemantics();
    const text = '알림이 옵니다. 이 기기에만 저장됩니다.';
    await tester.pumpWidget(_host(const GuideText(text, style: TextStyle(fontSize: 10)), width: 400));
    final texts = find.descendant(of: find.byType(GuideText), matching: find.byType(Text));
    expect(texts, findsNWidgets(2));
    expect(tester.getTopLeft(texts.at(1)).dy, greaterThan(tester.getTopLeft(texts.at(0)).dy));
    expect(tester.getTopLeft(texts.at(1)).dx, tester.getTopLeft(texts.at(0)).dx);
    expect(findText(text), findsOneWidget);
    expect(find.bySemanticsLabel(text), findsOneWidget);
    handle.dispose();
  });

  testWidgets('여러 줄이 되는 문장은 줄 수를 늘리지 않고 폭을 줄여 줄 길이를 맞춘다', (tester) async {
    // 시험 글꼴은 글자 폭이 글자 크기와 같다. 10 크기 20어절(어절 2자 + 띄어쓰기) = 590 → 폭 400에서 2줄
    final text = List.filled(20, '가나').join(' ');
    await tester.pumpWidget(_host(GuideText(text, style: const TextStyle(fontSize: 10, height: 1)), width: 400));
    final box = tester.renderObject<RenderBox>(
      find.descendant(of: find.byType(GuideText), matching: find.byType(Text)),
    );
    expect(box.size.height, 20); // 2줄 그대로
    expect(box.size.width, lessThan(330)); // 400을 다 쓰지 않고 반쯤에서 나눔
    expect(box.size.width, greaterThanOrEqualTo(290));
    expect(tester.takeException(), isNull);
  });

  testWidgets('한 줄이면 그대로, 가운데 맞춤도 넘치지 않는다', (tester) async {
    await tester.pumpWidget(
      _host(const GuideText('짧은 안내입니다. 둘째 문장입니다.', style: TextStyle(fontSize: 10), textAlign: TextAlign.center)),
    );
    expect(tester.takeException(), isNull);
    final texts = find.descendant(of: find.byType(GuideText), matching: find.byType(Text));
    final a = tester.getCenter(texts.at(0)).dx, b = tester.getCenter(texts.at(1)).dx;
    expect((a - b).abs(), lessThan(1));
  });
}
