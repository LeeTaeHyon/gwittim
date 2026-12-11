// 웹에서 찾은 공고 저장(D-095) 전후 화면 렌더. 서버 없이 시험용 가짜 저장소를 쓴다.
// 같은 내용의 항목을 paste(=전)와 web_search(=후)로 그린다. apps/mobile에서:
//   G_W=360 G_SCALE=1.0|1.3 G_DARK=0|1 UICHECK_OUT=<폴더> flutter test tool/ui_render/zz_web_search_render_test.dart
// UICHECK_OUT이 없으면 건너뛴다. tool/ 아래라 `flutter test`(test/ 전체)에는 끼지 않는다.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/data/shared_notices.dart';
import 'package:gwittim/share/share_inbox.dart';
import 'package:gwittim/share/share_services.dart';
import 'package:gwittim/ui/first_tips.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/saved_screen.dart';
import 'package:gwittim/ui/theme.dart';

final env = Platform.environment;
final outDir = env['UICHECK_OUT'] ?? '';
final width = double.parse(env['G_W'] ?? '360');
final scale = double.parse(env['G_SCALE'] ?? '1.0');
final dark = env['G_DARK'] == '1';
final tag = '${width.round()}_${scale.toStringAsFixed(1)}_${dark ? 'dark' : 'light'}';
final today = DateTime(2026, 11, 26, 12);
final boundaryKey = GlobalKey();
final log = StringBuffer();
var failures = 0;

SharedNoticeItem item(String id, String input, {String title = '[합성 샘플] 취업 역량 강화 특강 안내'}) {
  final m =
      jsonDecode(File('../../fixtures/valid/shared_notice_response/item_with_text.json').readAsStringSync())
          as Map<String, dynamic>;
  m['id'] = id;
  m['input'] = input;
  final n = m['notice'] as Map;
  n['title'] = title;
  n['notice_id'] = 'n_$id';
  n['apply_url'] = 'https://example.org/contest/synthetic-0001';
  (m['eligibility'] as Map)['eligibility_status'] = 'needs_check';
  return SharedNoticeItem.fromJson(m);
}

class FakeRepo extends SampleNoticeRepository implements SharedNoticeApi {
  FakeRepo(this.items) : super(personalized: true);

  final List<SharedNoticeItem> items;

  @override
  Future<SubmitSharedResult> submitShared({required String text, required ShareInput input, bool? ocrEdited}) async =>
      const SubmitSharedResult(null);

  @override
  Future<List<SharedNoticeItem>> listShared() async => items;

  @override
  Future<void> deleteShared(String id) async {}
}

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

Future<void> settle(WidgetTester tester, {int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 120));
  }
}

/// 캡처. 예외·넘침이 나면 실패로 기록하고 계속한다
Future<void> snap(WidgetTester tester, String scene) async {
  final ro = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await ro.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$outDir/${tag}_$scene.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
  final ex = tester.takeException();
  log.writeln('[$tag $scene] exception=${ex ?? 'none'}');
  if (ex != null) failures++;
}

Future<void> scrollBottom(WidgetTester tester, Finder scrollables) async {
  final pos = tester.state<ScrollableState>(scrollables.first).position;
  pos.jumpTo(pos.maxScrollExtent);
  await settle(tester, rounds: 6);
}

Future<void> show(WidgetTester tester, Widget home) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundaryKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: gwittimTheme(),
        darkTheme: gwittimTheme(Brightness.dark),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: home,
      ),
    ),
  );
  await settle(tester, rounds: 14);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
    if (outDir.isNotEmpty) Directory(outDir).createSync(recursive: true);
  });
  tearDownAll(() {
    if (outDir.isEmpty) return;
    log.writeln('failures=$failures');
    File('$outDir/log_$tag.txt').writeAsStringSync(log.toString());
  });

  testWidgets('웹 저장 렌더', skip: outDir.isEmpty, (tester) async {
    debugDisableShadows = false;
    const dpr = 3.0;
    tester.view.physicalSize = Size(width * dpr, 800 * dpr);
    tester.view.devicePixelRatio = dpr;
    tester.view.padding = const FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    tester.view.viewPadding = const FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    ShareServices services() =>
        ShareServices(inbox: ShareInbox(), consent: MemoryShareConsentStore(shareConsentVersion));
    Widget saved(FakeRepo repo) => FirstTipScope(
      notifier: FirstTips(),
      child: Scaffold(
        body: SafeArea(
          child: SavedScreen(repository: repo, openUrl: (_) async => true, today: today, share: services()),
        ),
      ),
    );

    // 1. 저장함: 저장 1 + 웹 1 + 카톡 1
    final repo1 = FakeRepo([item('k1', 'paste', title: '[합성 샘플] 카톡에서 넘긴 공고'), item('w1', 'web_search', title: '[합성 샘플] 웹에서 찾은 공고')]);
    await tester.runAsync(repo1.preload);
    final first = (await tester.runAsync(repo1.listRecommendations))!.items.first.notice.noticeId;
    await tester.runAsync(() => repo1.saveNotice(first));
    await show(tester, saved(repo1));
    await snap(tester, 'saved_all_s1');
    await scrollBottom(tester, find.byType(Scrollable));
    await snap(tester, 'saved_all_s2');

    // 2. 저장함: 저장 0 + 웹 1
    final repo2 = FakeRepo([item('w1', 'web_search', title: '[합성 샘플] 웹에서 찾은 공고')]);
    await tester.runAsync(repo2.preload);
    await show(tester, saved(repo2));
    await snap(tester, 'saved_web_only');

    // 3·4. 결과 화면: web_search(후) / paste(전)
    for (final (scene, input) in [('report_web', 'web_search'), ('report_paste_before', 'paste')]) {
      final it = item('r_$input', input);
      final repo = FakeRepo([it]);
      await tester.runAsync(repo.preload);
      await show(
        tester,
        ReportScreen(
          repository: repo,
          noticeId: it.notice.summary.noticeId,
          openUrl: (_) async => true,
          today: today,
          shared: it,
          share: services(),
        ),
      );
      await snap(tester, '${scene}_s1');
      await scrollBottom(tester, find.descendant(of: find.byType(ReportScreen), matching: find.byType(Scrollable)));
      await snap(tester, '${scene}_s2');
    }
    debugDisableShadows = true; // 시험 틀의 변수 검사를 통과시키려고 되돌린다
    if (failures > 0) fail('[$tag] 예외·넘침 $failures건');
  });
}
