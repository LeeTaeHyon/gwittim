import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/theme.dart';

/// 그 자리에 생기고 없어지는 것의 움직임 (motion-gaps-1211)
Widget _host(Widget child, {bool still = false}) => MaterialApp(
  theme: gwittimTheme(),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(
      body: Align(alignment: Alignment.topLeft, child: SizedBox(width: 300, child: child)),
    ),
  ),
);

Widget _reveal(bool open, {bool still = false}) => _host(
  Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 20, child: Text('위')),
      GwReveal(child: open ? const SizedBox(height: 100, child: Text('펼친 칸')) : null),
      const Text('아래'),
    ],
  ),
  still: still,
);

Widget _chip(bool selected, {bool still = false}) =>
    _host(AnswerChip(label: '1일 전', selected: selected, onTap: () {}), still: still);

Color _chipFill(WidgetTester tester) => tester
    .widget<Material>(find.descendant(of: find.byType(AnswerChip), matching: find.byType(Material)).first)
    .color!;

void main() {
  group('GwReveal', () {
    testWidgets('처음 그릴 때는 움직이지 않는다', (tester) async {
      await tester.pumpWidget(_reveal(true));
      expect(tester.getTopLeft(find.text('아래')).dy, 120);
    });

    testWidgets('켜면 높이가 열리며 아래 내용이 밀려 내려간다', (tester) async {
      await tester.pumpWidget(_reveal(false));
      expect(find.text('펼친 칸'), findsNothing);
      expect(tester.getTopLeft(find.text('아래')).dy, 20);

      await tester.pumpWidget(_reveal(true));
      await tester.pump(const Duration(milliseconds: 80));
      final mid = tester.getTopLeft(find.text('아래')).dy;
      expect(mid, greaterThan(20));
      expect(mid, lessThan(120));

      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('아래')).dy, 120);
    });

    testWidgets('끄면 접히는 동안은 누를 수 없고, 다 접히면 트리에서 빠진다', (tester) async {
      await tester.pumpWidget(_reveal(true));
      await tester.pumpWidget(_reveal(false));
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('펼친 칸'), findsOneWidget);
      final mid = tester.getTopLeft(find.text('아래')).dy;
      expect(mid, greaterThan(20));
      expect(mid, lessThan(120));
      expect(find.text('펼친 칸').hitTestable(), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('펼친 칸'), findsNothing);
      expect(tester.getTopLeft(find.text('아래')).dy, 20);
    });

    testWidgets('애니메이션 줄이기면 바로 바뀐다', (tester) async {
      await tester.pumpWidget(_reveal(false, still: true));
      await tester.pumpWidget(_reveal(true, still: true));
      await tester.pump();
      expect(tester.getTopLeft(find.text('아래')).dy, 120);
      await tester.pumpWidget(_reveal(false, still: true));
      await tester.pump();
      expect(find.text('펼친 칸'), findsNothing);
      expect(tester.getTopLeft(find.text('아래')).dy, 20);
    });
  });

  group('GwKeyedFlex', () {
    Widget rows(List<String> names, {bool still = false}) => _host(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GwKeyedFlex(
            gap: 10,
            children: [for (final n in names) SizedBox(key: ValueKey(n), height: 40, child: Text(n))],
          ),
          const Text('끝'),
        ],
      ),
      still: still,
    );

    testWidgets('줄이 빠지면 접히며 아래 줄이 올라오고, 다 접히면 트리에서 빠진다', (tester) async {
      await tester.pumpWidget(rows(['가', '나', '다']));
      expect(tester.getTopLeft(find.text('다')).dy, 100);
      await tester.pumpWidget(rows(['가', '다']));
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('나'), findsOneWidget);
      final mid = tester.getTopLeft(find.text('다')).dy;
      expect(mid, greaterThan(50));
      expect(mid, lessThan(100));
      await tester.pumpAndSettle();
      expect(find.text('나'), findsNothing);
      expect(tester.getTopLeft(find.text('다')).dy, 50);
    });

    testWidgets('새 줄은 펼쳐지며 나타나고, 마지막 줄이 빠지면 앞 줄 간격도 따라 줄어든다', (tester) async {
      await tester.pumpWidget(rows(['가', '나']));
      await tester.pumpWidget(rows(['가', '새', '나']));
      await tester.pump(const Duration(milliseconds: 80));
      final mid = tester.getTopLeft(find.text('나')).dy;
      expect(mid, greaterThan(50));
      expect(mid, lessThan(100));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('나')).dy, 100);

      await tester.pumpWidget(rows(['가', '새']));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('끝')).dy, 90); // 40 + 10 + 40, 마지막 줄 뒤 간격 없음
    });

    testWidgets('한 번에 많이 바뀌거나 애니메이션 줄이기면 바로 바뀐다', (tester) async {
      await tester.pumpWidget(rows(['가', '나', '다', '라']));
      await tester.pumpWidget(rows(['마', '바', '사', '아']));
      await tester.pump();
      expect(find.text('가'), findsNothing);

      await tester.pumpWidget(rows(['가', '나', '다'], still: true));
      await tester.pumpWidget(rows(['가', '다'], still: true));
      await tester.pump();
      expect(find.text('나'), findsNothing);
      expect(tester.getTopLeft(find.text('다')).dy, 50);
    });
  });

  group('GwSwap', () {
    Widget swap(bool denied, {bool still = false}) => _host(
      GwSwap(id: denied, child: Text(denied ? '허용해야 합니다' : '알림이 옵니다')),
      still: still,
    );

    testWidgets('글자가 바뀌면 옛 글이 사라진 뒤 새 글이 나타나고, 둘이 함께 보이는 때가 없다', (tester) async {
      double opacity(String text) =>
          tester.widget<Opacity>(find.ancestor(of: find.text(text), matching: find.byType(Opacity)).first).opacity;
      await tester.pumpWidget(swap(false));
      await tester.pumpWidget(swap(true));
      for (var ms = 0; ms < 220; ms += 20) {
        await tester.pump(const Duration(milliseconds: 20));
        final before = opacity('알림이 옵니다');
        final after = opacity('허용해야 합니다');
        expect(before == 0 || after == 0, isTrue, reason: '$ms ms: $before / $after');
        if (ms == 40) expect(before, greaterThan(0));
        if (ms == 160) expect(after, greaterThan(0));
      }
      await tester.pumpAndSettle();
      expect(find.text('알림이 옵니다'), findsNothing);
      expect(find.text('허용해야 합니다'), findsOneWidget);
    });

    testWidgets('애니메이션 줄이기면 바로 바뀐다', (tester) async {
      await tester.pumpWidget(swap(false, still: true));
      await tester.pumpWidget(swap(true, still: true));
      await tester.pump();
      await tester.pump();
      expect(find.text('알림이 옵니다'), findsNothing);
    });
  });

  group('AnswerChip 색', () {
    testWidgets('고르면 바탕색이 중간 색을 거쳐 cta로 바뀐다', (tester) async {
      await tester.pumpWidget(_chip(false));
      final c = tester.element(find.byType(AnswerChip)).gw;
      expect(_chipFill(tester), c.card);

      await tester.pumpWidget(_chip(true));
      await tester.pump(const Duration(milliseconds: 60));
      final mid = _chipFill(tester);
      expect(mid, isNot(c.card));
      expect(mid, isNot(c.cta));

      await tester.pumpAndSettle();
      expect(_chipFill(tester), c.cta);
    });

    testWidgets('처음 그릴 때와 애니메이션 줄이기면 바로 그 색', (tester) async {
      await tester.pumpWidget(_chip(true));
      final c = tester.element(find.byType(AnswerChip)).gw;
      expect(_chipFill(tester), c.cta);

      await tester.pumpWidget(_chip(true, still: true));
      await tester.pumpWidget(_chip(false, still: true));
      await tester.pump();
      expect(_chipFill(tester), c.card);
    });
  });
}
