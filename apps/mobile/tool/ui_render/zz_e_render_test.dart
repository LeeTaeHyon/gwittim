// 작업 E(공고 상세 배치) 전후 비교용 화면 렌더. 실제 공고를 주는 로컬 서버(data/local/visual_hierarchy_1203/tools/ld_server.py,
// 커밋 안 함)를 먼저 띄운다. apps/mobile에서:
//   G_PORT=8795 G_W=360|411 G_SCALE=1.0|1.3 G_DARK=0|1 UICHECK_OUT=<폴더> E_IDS=<id,id,...> E_SAVE=<id> \
//     flutter test tool/ui_render/zz_e_render_test.dart
// E_IDS의 공고마다 상세를 열어 첫 화면(s1)과 아래로 두 번(s2·s3)을 뽑는다. E_SAVE 공고는 상세에서 저장한 뒤 다시 뽑는다(saved_s1·s2).
// 서버에 없는 공고가 있거나 저장 버튼을 못 찾으면 멈춘다(fail). 저장 취소는 E_SAVE 공고만 한다.
// UICHECK_OUT이 없으면 건너뛴다. tool/ 아래라 `flutter test`(test/ 전체)에는 끼지 않는다.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/api_repository.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/components.dart' show gwRoute;
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final env = Platform.environment;
final base = 'http://127.0.0.1:${env['G_PORT'] ?? '8795'}/';
final outDir = env['UICHECK_OUT'] ?? '';
final width = double.parse(env['G_W'] ?? '411');
final scale = double.parse(env['G_SCALE'] ?? '1.0');
final dark = env['G_DARK'] == '1';
final ids = (env['E_IDS'] ?? '').split(',').where((s) => s.isNotEmpty).toList();
final saveId = env['E_SAVE'] ?? '';
final tag = '${width.round()}_${scale.toStringAsFixed(1)}_${dark ? 'dark' : 'light'}';
final today = DateTime(2026, 12, 3, 12);
final boundaryKey = GlobalKey();
final log = StringBuffer();

({int status, List<int> body}) curl(String method, String url) {
  final r = Process.runSync(
    'curl',
    ['-s', '-X', method, '-H', 'Authorization: Bearer dev-token', '-w', '\n%{http_code}', url],
    stdoutEncoding: null,
  );
  final bytes = r.stdout as List<int>;
  final nl = bytes.lastIndexOf(10);
  return (status: int.parse(ascii.decode(bytes.sublist(nl + 1)).trim()), body: bytes.sublist(0, nl));
}

http.Client liveClient() => MockClient((req) async {
  final r = curl(req.method, req.url.toString());
  return http.Response.bytes(r.body, r.status, headers: {'content-type': 'application/json; charset=utf-8'});
});

/// 이 렌더가 저장하는 공고([saveId])만 저장 취소한다(같은 서버의 다른 저장은 건드리지 않음)
void resetSaved() {
  if (saveId.isNotEmpty) curl('DELETE', '${base}v1/saved/${Uri.encodeComponent(saveId)}');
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

final _cached = <Object>{};
Future<void> settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump(const Duration(milliseconds: 120));
  }
  final todo = <(ImageProvider, BuildContext)>[];
  for (final e in find.byType(Image).evaluate()) {
    final img = e.widget as Image;
    if (_cached.add(img.image)) todo.add((img.image, e));
  }
  if (todo.isEmpty) return;
  await tester.runAsync(() async {
    await Future.wait(
      todo.map((t) => precacheImage(t.$1, t.$2, onError: (_, _) {}).timeout(const Duration(seconds: 6), onTimeout: () {})),
    );
  });
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<void> snap(WidgetTester tester, String name) async {
  final ro = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await ro.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$outDir/${tag}_$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
  final ex = tester.takeException();
  log.writeln('[$tag $name] exception=${ex ?? 'none'}');
  if (ex != null) fail('[$tag $name] 캡처 중 예외: $ex');
}

/// 상세 화면의 스크롤을 [dy]만큼 내린다(애니메이션 없이)
Future<void> scrollReport(WidgetTester tester, double dy) async {
  final s = find.descendant(of: find.byType(ReportScreen), matching: find.byType(Scrollable)).first;
  final pos = tester.state<ScrollableState>(s).position;
  pos.jumpTo((pos.pixels + dy).clamp(0, pos.maxScrollExtent));
  await settle(tester, rounds: 6);
}

class _RealHttp extends HttpOverrides {}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    await loadFonts();
    if (outDir.isNotEmpty) Directory(outDir).createSync(recursive: true);
  });
  tearDownAll(() => outDir.isEmpty ? null : File('$outDir/log_$tag.txt').writeAsStringSync(log.toString()));

  testWidgets('E 렌더', skip: outDir.isEmpty, (tester) async {
    debugDisableShadows = false;
    if (saveId.isNotEmpty && !ids.contains(saveId)) fail('[$tag] E_SAVE가 E_IDS에 없음: $saveId');
    resetSaved();
    final realHttp = HttpOverrides.runWithHttpOverrides(() => HttpClient()..autoUncompress = false, _RealHttp());
    debugNetworkImageHttpClientProvider = () => realHttp;
    final dpr = width == 360 ? 3.0 : 2.625;
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 또는 411×914 논리 크기
    tester.view.devicePixelRatio = dpr;
    tester.view.padding = FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    tester.view.viewPadding = FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final repo = ApiNoticeRepository(
      baseUrl: Uri.parse(base),
      tokenProvider: ({refresh = false}) async => 'dev-token',
      client: liveClient(),
    );
    final cases = ApplicationCaseStore(storage: MemoryCaseStorage(const {}), now: () => today);
    // 앱이 상세에 넘기는 것과 같이 저장을 지원 건 기록에 반영하는 저장소로 감싼다
    final tracked = CaseTrackingRepository(repo, cases);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: GwittimApp(
          repository: repo,
          openUrl: (_) async => true,
          today: today,
          briefingStore: MemoryBriefingStore(alwaysShown: true),
          caseStore: cases,
          themeController: ThemeController(initial: dark ? ThemeMode.dark : ThemeMode.light),
        ),
      ),
    );
    await settle(tester, rounds: 24);
    final viewH = tester.view.physicalSize.height / dpr;
    for (final id in ids) {
      if (curl('GET', '${base}v1/notices/${Uri.encodeComponent(id)}').status != 200) {
        log.writeln('[$tag] 중단 — 서버에 없음: $id');
        fail('[$tag] 서버에 없는 공고: $id');
      }
      final nav = Navigator.of(tester.element(find.byType(Scaffold).first));
      nav.push(
        gwRoute(
          tester.element(find.byType(Scaffold).first),
          (_) => ReportScreen(repository: tracked, noticeId: id, openUrl: (_) async => true, today: today),
        ),
      );
      await settle(tester, rounds: 30);
      final short = id.substring(0, 8);
      await snap(tester, '${short}_s1');
      await scrollReport(tester, viewH * 0.75);
      await snap(tester, '${short}_s2');
      await scrollReport(tester, viewH * 0.75);
      await snap(tester, '${short}_s3');
      if (id == saveId) {
        await scrollReport(tester, -1e6);
        final save = find.byTooltip('저장');
        if (save.evaluate().isEmpty) fail('[$tag] 저장 버튼을 못 찾음: $id');
        await tester.tap(save.first, warnIfMissed: false);
        await settle(tester, rounds: 20);
        // 첫 저장 안내 창이 뜨면 닫는다
        for (final label in ['확인', '닫기', '나중에']) {
          final b = find.widgetWithText(TextButton, label);
          if (b.evaluate().isNotEmpty) {
            await tester.tap(b.first, warnIfMissed: false);
            await settle(tester, rounds: 8);
          }
        }
        ScaffoldMessenger.maybeOf(tester.element(find.byType(ReportScreen)))?.removeCurrentSnackBar();
        await settle(tester, rounds: 8);
        // 저장이 실제로 됐을 때만 '저장 뒤'로 남긴다(저장 실패 화면을 저장 뒤로 기록하지 않게)
        final savedOk = find.byTooltip('저장 취소').evaluate().isNotEmpty && find.text('내 지원').evaluate().isNotEmpty;
        if (!savedOk) {
          log.writeln('[$tag] 중단 — 저장 상태 아님: $id');
          fail('[$tag] 저장 뒤 상태가 아님(저장 취소 버튼·내 지원 카드 없음): $id');
        }
        await snap(tester, '${short}_saved_s1');
        await scrollReport(tester, viewH * 0.75);
        await snap(tester, '${short}_saved_s2');
      }
      nav.pop();
      await settle(tester, rounds: 8);
    }
    debugDisableShadows = true;
    resetSaved();
    log.writeln('[$tag] 모든 단계 통과');
    debugNetworkImageHttpClientProvider = null;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
