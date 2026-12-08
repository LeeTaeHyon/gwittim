// 안내 문장 줄바꿈 점검: 실제 글꼴로 내 정보 > 설정과 첫 1회 말풍선을 그려 여러 줄 문단의 줄을 출력한다.
// ignore_for_file: invalid_use_of_visible_for_testing_member
//   flutter test tool/wrap_probe/zz_wrap_probe_test.dart
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gwittim/data/reminders.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/first_tips.dart';
import 'package:gwittim/ui/profile_screen.dart';
import 'package:gwittim/ui/theme.dart';

import '../../test/reminders_test.dart' show FakeNotifier;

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

String plain(String s) => s.replaceAll('⁠', '').replaceAll(' ', ' ');

/// 화면에 있는 문단 중 두 줄 이상이고 [only]를 담은 것의 줄을 모은다
List<String> dump(WidgetTester tester, {bool Function(String)? only}) {
  final out = <String>[];
  for (final p in tester.allRenderObjects.whereType<RenderParagraph>()) {
    final text = p.text.toPlainText();
    if (!p.attached || !p.hasSize) continue;
    if (only != null && !only(plain(text))) continue;
    final lines = <String>[];
    final tp = TextPainter(text: p.text, textDirection: TextDirection.ltr, textScaler: p.textScaler)
      ..layout(maxWidth: p.size.width);
    var offset = 0;
    while (offset < text.length) {
      final r = tp.getLineBoundary(TextPosition(offset: offset));
      if (r.end <= offset) break;
      lines.add(plain(text.substring(r.start, r.end)).trim());
      offset = r.end;
      while (offset < text.length && text[offset] == '\n') {
        offset++;
      }
    }
    if (lines.length < 2 && only == null) continue;
    out.add('  [${p.size.width.toStringAsFixed(0)}] ${lines.join(' / ')}');
  }
  return out;
}

void main() {
  const widths = [360.0, 384.0, 393.0, 412.0];
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final w in widths) {
    testWidgets('내 정보 설정 $w', (tester) async {
      await tester.runAsync(loadFonts);
      tester.view.physicalSize = Size(w * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final reminders = ReminderService(notifier: FakeNotifier(), prefs: MemoryReminderPrefs(), clock: () => DateTime(2026, 10, 17));
      final repo = SampleNoticeRepository(personalized: false);
      await tester.runAsync(repo.preload);
      await tester.pumpWidget(GwittimApp(
        repository: repo,
        openUrl: (_) async => true,
        today: DateTime(2026, 10, 17),
        briefingStore: MemoryBriefingStore(alwaysShown: true),
        reminders: reminders,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('내 정보'));
      await tester.pumpAndSettle();
      final list = find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('마감 당일'), 200, scrollable: list);
      await tester.pumpAndSettle();
      // ignore: avoid_print
      print('== 내 정보 $w\n${dump(tester, only: (t) => t.contains('니다')).join('\n')}');
    });

    testWidgets('말풍선 $w', (tester) async {
      await tester.runAsync(loadFonts);
      tester.view.physicalSize = Size(w * 3, 1400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(FirstTipScope(
        notifier: FirstTips(),
        child: MaterialApp(
          theme: gwittimTheme(Brightness.light),
          home: Scaffold(
            body: ListView(padding: const EdgeInsets.symmetric(horizontal: 20), children: [
              for (final id in firstTipTexts.keys) FirstTip(id: id, padding: const EdgeInsets.only(top: 8)),
            ]),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      // ignore: avoid_print
      print('== 말풍선 $w\n${dump(tester).join('\n')}');
    });
  }
}
