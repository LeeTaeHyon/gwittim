import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/ui/components.dart' show GuideText;
import 'package:gwittim/ui/format.dart' show nbsp;

/// keepAll이 넣은 보이지 않는 문자(단어 연결자, 줄바꿈 없는 공백)를 빼고 보이는 글자로 찾는다.
/// 안내 글([GuideText])은 문장마다 Text가 나뉘므로 전체 글로 찾고, 그 안의 Text는 세지 않는다.
String? _plain(Element e) {
  final w = e.widget;
  if (w is GuideText) return w.text.replaceAll(nbsp, ' ');
  if (w is! Text) return null;
  if (e.findAncestorWidgetOfExactType<GuideText>() != null) return null;
  return (w.data ?? w.textSpan?.toPlainText(includeSemanticsLabels: false) ?? '')
      .replaceAll('\u2060', '')
      .replaceAll('\u00A0', ' ');
}

Finder findText(String text) => find.byElementPredicate((e) => _plain(e) == text, description: 'text "$text"');

Finder findTextContaining(String part) =>
    find.byElementPredicate((e) => _plain(e)?.contains(part) ?? false, description: 'text containing "$part"');
