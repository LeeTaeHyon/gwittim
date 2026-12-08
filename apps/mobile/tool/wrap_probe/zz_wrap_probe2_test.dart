// 안내 글 줄바꿈 점검 2: 스낵바·체크리스트 메모·프로필 시작 화면 설명을 실제 글꼴로 그려 줄을 출력한다.
//   flutter test tool/wrap_probe/zz_wrap_probe2_test.dart
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: use_build_context_synchronously
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/format.dart' show nbsp;
import 'package:gwittim/ui/theme.dart';

Future<void> loadFonts() async {
  final manifest = json.decode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in manifest) {
    final loader = FontLoader(f['family'] as String);
    for (final a in f['fonts'] as List) {
      loader.addFont(rootBundle.load(a['asset'] as String));
    }
    await loader.load();
  }
}

/// [GuideText] 하나의 줄(문장마다, 줄바꿈은 ' / ')
String lines(WidgetTester tester, Finder guide) {
  final out = <String>[];
  for (final p in tester.renderObjectList<RenderParagraph>(find.descendant(of: guide, matching: find.byType(RichText)))) {
    final text = p.text.toPlainText();
    final tp = TextPainter(text: p.text, textDirection: TextDirection.ltr, textScaler: p.textScaler)
      ..layout(maxWidth: p.size.width);
    var offset = 0;
    while (offset < text.length) {
      final r = tp.getLineBoundary(TextPosition(offset: offset));
      if (r.end <= offset) break;
      out.add(text.substring(r.start, r.end).replaceAll(String.fromCharCode(0x2060), '').replaceAll(String.fromCharCode(0xA0), ' ').trim());
      offset = r.end;
    }
  }
  return out.join(' / ');
}

void main() {
  for (final w in [360.0, 384.0, 393.0, 412.0]) {
    testWidgets('폭 $w', (tester) async {
      await tester.runAsync(loadFonts);
      tester.view.physicalSize = Size(w * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                ctx = context;
                final c = context.gw;
                return ListView(
                  children: [
                    // 프로필 시작 화면 설명(좌우 24)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: GuideText(
                        key: const ValueKey('intro'),
                        '입력한 정보에 맞는 공고가 먼저 나오고, 공고마다 지원$nbsp조건을 내 정보와 비교한 결과를 확인할 수 있습니다.',
                        style: TextStyle(fontSize: 15, height: 1.6, color: c.sub),
                      ),
                    ),
                    // 체크리스트 메모(화면 좌우 24, 왼쪽 36, 안쪽 14)
                    for (final (i, note) in const [
                      '귀띔은 나이를 받지 않습니다. 이 조건은 공고 원문에서 직접 확인해 주세요.',
                      '포스터 이미지 속 내용은 읽지 못했습니다. 원문에서 한 번 확인해 주세요.',
                      '조건이 없다는 뜻은 아닙니다. 공고 원문을 확인해 주세요.',
                    ].indexed)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24 + 36 + 14, 8, 24 + 14, 0),
                        child: GuideText(key: ValueKey('note$i'), note, style: TextStyle(fontSize: 14, height: 1.55, color: c.body)),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                      child: GuideText(
                        key: const ValueKey('caption'),
                        '지원 자격을 모두 확인하지 못했습니다. 자세한 자격은 원문에서 확인해 주세요.',
                        style: captionStyle(context),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      ScaffoldMessenger.of(ctx).showSnackBar(
        const SnackBar(
          content: GuideText(key: ValueKey('snack'), '복사한 글이 있을 때만 홈에 표시합니다. 오른쪽 위 공유 아이콘으로 언제든 열 수 있습니다.'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final b = StringBuffer('== 폭 $w\n');
      for (final k in ['intro', 'note0', 'note1', 'note2', 'caption', 'snack']) {
        b.writeln('  $k: ${lines(tester, find.byKey(ValueKey(k)))}');
      }
      // ignore: avoid_print
      print(b);
    });
  }
}
