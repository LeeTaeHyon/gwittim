// 작업 G(D-082) 전후 비교용 화면 렌더. 실제 공고를 주는 로컬 서버(data/local/visual_hierarchy_1203/tools/ld_server.py,
// 커밋 안 함)를 먼저 띄운다. apps/mobile에서:
//   G_PORT=8793 G_W=360|411 G_SCALE=1.0|1.3 G_DARK=0|1 UICHECK_OUT=<폴더> flutter test tool/ui_render/zz_g_render_test.dart
// 홈(저장 없음 → 아래로 두 번 → 첫 공고 저장 뒤), 공고 탭(기본·필터 켬·검색어 있음)을 뽑는다.
// 이름 붙은 캡처(n2_filter_on·n3_search·h4_home_saved)는 저장 직전에 그 상태(고른 필터·검색어·저장 뒤 카드)를
// 확인하고, 아니면 캡처하지 않고 그 자리에서 테스트를 멈춘다(fail). 누를 버튼을 못 찾아도 멈춘다.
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
import 'package:gwittim/ui/notice_filters.dart';
import 'package:gwittim/ui/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../test/finders.dart';

final env = Platform.environment;
final base = 'http://127.0.0.1:${env['G_PORT'] ?? '8793'}/';
final outDir = env['UICHECK_OUT'] ?? '';
final width = double.parse(env['G_W'] ?? '411');
final scale = double.parse(env['G_SCALE'] ?? '1.0');
final dark = env['G_DARK'] == '1';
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

void resetSaved() {
  final r = curl('GET', '${base}v1/saved?limit=100');
  final items = (json.decode(utf8.decode(r.body))['items'] as List);
  for (final it in items) {
    final id = (it as Map)['notice_id'] ?? (it['notice'] as Map?)?['notice_id'];
    if (id != null) curl('DELETE', '${base}v1/saved/${Uri.encodeComponent(id as String)}');
  }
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

Future<void> scrollDown(WidgetTester tester, [double dy = 480]) async {
  await tester.dragFrom(Offset(width / 2, 600), Offset(0, -dy));
  await settle(tester, rounds: 8);
}

/// 누를 것을 못 찾으면 그 자리에서 멈춘다(뒤 캡처가 엉뚱한 상태로 찍히지 않게)
Future<bool> tapIf(WidgetTester tester, Finder f, String what) async {
  if (f.evaluate().isEmpty) {
    log.writeln('[$tag] 중단 — 못 찾음: $what');
    fail('[$tag] 누를 것을 못 찾음: $what');
  }
  await tester.tap(f.first, warnIfMissed: false);
  await settle(tester, rounds: 6);
  return true;
}

/// 기대한 화면 상태일 때만 [name]으로 저장한다. 하나라도 아니면 캡처하지 않고 그 자리에서 멈춘다
Future<void> snapIf(WidgetTester tester, String name, List<(String, bool)> checks) async {
  final bad = [for (final (what, ok) in checks) if (!ok) what];
  if (bad.isNotEmpty) {
    log.writeln('[$tag $name] 중단 — 상태 불일치, 캡처 안 함: ${bad.join(', ')}');
    fail('[$tag $name] 상태 불일치: ${bad.join(', ')}');
  }
  await snap(tester, name);
}

/// 공고 탭 칩 줄(_ChipRow, 비공개)에 실제로 넘겨진 필터 값. 칩 줄이 하나가 아니면 null.
NoticeFilters? appliedFilters() {
  final rows = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_ChipRow').evaluate().toList();
  return rows.length == 1 ? (rows.single.widget as dynamic).filters as NoticeFilters : null;
}

int savedCount() => (json.decode(utf8.decode(curl('GET', '${base}v1/saved?limit=100').body))['items'] as List).length;

class _RealHttp extends HttpOverrides {}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    await loadFonts();
    if (outDir.isNotEmpty) Directory(outDir).createSync(recursive: true);
  });
  tearDownAll(() => outDir.isEmpty ? null : File('$outDir/log_$tag.txt').writeAsStringSync(log.toString()));

  testWidgets('G 렌더', skip: outDir.isEmpty, (tester) async {
    debugDisableShadows = false;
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
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: GwittimApp(
          repository: repo,
          openUrl: (_) async => true,
          today: today,
          briefingStore: MemoryBriefingStore(alwaysShown: true),
          caseStore: ApplicationCaseStore(storage: MemoryCaseStorage(const {}), now: () => today),
          themeController: ThemeController(initial: dark ? ThemeMode.dark : ThemeMode.light),
        ),
      ),
    );
    await settle(tester, rounds: 24);
    await snap(tester, 'h1_home');
    await scrollDown(tester);
    await snap(tester, 'h2_home_scroll');
    await scrollDown(tester);
    await snap(tester, 'h3_home_scroll2');

    // 공고 탭: 기본 → 필터 켬(7일 안 마감) → 검색어 있음
    await tester.tap(findText('공고').last);
    await settle(tester, rounds: 30);
    await snap(tester, 'n1_notices');
    final f1 = await tapIf(tester, find.textContaining('필터'), '필터 칩') &&
        await tapIf(tester, find.text('7일 안 마감'), '7일 안 마감') &&
        await tapIf(tester, find.text('적용'), '적용');
    await settle(tester, rounds: 20);
    // 고른 필터가 하나면 칩 글자가 '필터 1'(D-077), 필터 창은 닫혀 있어야 함
    await snapIf(tester, 'n2_filter_on', [
      ('필터 단계', f1),
      ("칩 '필터 1'", find.text('필터 1').evaluate().isNotEmpty),
      ('필터 창 닫힘', find.text('적용').evaluate().isEmpty),
      ('적용된 필터 = 7일 안 마감만', () {
        final f = appliedFilters();
        return f != null &&
            f.deadline == DeadlineFilter.soon &&
            f.eligibility == const NoticeFilters().eligibility &&
            f.source == const NoticeFilters().source &&
            f.sort == const NoticeFilters().sort;
      }()),
    ]);
    await tapIf(tester, find.textContaining('필터'), '필터 칩(되돌림)');
    await tapIf(tester, find.text('초기화'), '초기화');
    await tapIf(tester, find.text('적용'), '적용(되돌림)');
    await settle(tester, rounds: 12);
    await tapIf(tester, find.bySemanticsLabel('검색'), '검색 칩');
    if (find.byType(TextField).evaluate().isNotEmpty) {
      await tester.enterText(find.byType(TextField), '공모전');
      await tester.pump(const Duration(seconds: 1));
      await settle(tester, rounds: 24);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester, rounds: 4);
    }
    final field = find.byType(TextField);
    await snapIf(tester, 'n3_search', [
      ('검색 칸 열림', field.evaluate().isNotEmpty),
      ("검색어 '공모전'", field.evaluate().isNotEmpty && tester.widget<TextField>(field.first).controller?.text == '공모전'),
      ("필터 되돌림('필터 1' 없음)", find.text('필터 1').evaluate().isEmpty),
    ]);
    await tapIf(tester, find.text('닫기'), '닫기');

    // 홈으로 돌아가 첫 할 일(또는 커버 카드 책갈피)로 저장
    await tester.tap(findText('오늘').last);
    await settle(tester, rounds: 12);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await settle(tester, rounds: 8);
    if (find.text('저장하고 챙기기').evaluate().isNotEmpty) {
      await tapIf(tester, find.text('저장하고 챙기기'), '저장하고 챙기기');
    } else {
      await tapIf(tester, find.byTooltip('저장'), '커버 저장');
    }
    await settle(tester, rounds: 24);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await settle(tester, rounds: 8);
    // 저장 뒤: 서버에 1건 저장, 홈 맨 위가 '지금 할 일' 카드, 첫 할 일 버튼은 없음
    await snapIf(tester, 'h4_home_saved', [
      ('서버 저장 1건', savedCount() == 1),
      ("'지금 할 일' 카드", find.textContaining('지금 할 일').evaluate().isNotEmpty),
      ("'저장하고 챙기기' 없음", find.text('저장하고 챙기기').evaluate().isEmpty),
    ]);
    debugDisableShadows = true;
    resetSaved();
    log.writeln('[$tag] 모든 단계 통과');
    // 그림 디버그 변수는 테스트 본문 안에서 되돌린다(끝난 뒤 되돌리면 flutter_test 점검이 실패로 셈)
    debugNetworkImageHttpClientProvider = null;
    // 앱이 남긴 타이머(저장 알림 등)를 정리해 진짜 실패만 실패로 남긴다
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
