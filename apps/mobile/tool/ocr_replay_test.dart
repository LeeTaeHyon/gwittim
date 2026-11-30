// 폰 ML Kit 결과(tool/ocr_bench.dart가 남긴 JSON)의 줄 위치로 cleanOcrLines를 PC에서 다시 돌린다 (D-068 후속).
// 인식은 폰 결과를 그대로 쓰고, 픽셀 읽기(SurfaceProbe)만 PC에서 같은 캡처 이미지를 풀어 만든다.
//
// 실행 (apps/mobile):
//   OCR_BENCH_DIR=<json 폴더> OCR_IMG_DIR=<캡처 폴더> OCR_OUT_DIR=<출력 폴더> flutter test tool/ocr_replay_test.dart
// - 변수가 없거나 폴더가 없으면 건너뛴다(평소 flutter test에는 영향 없음. tool/은 기본 test 대상도 아니다).
// - 출력 <캡처파일명>.json = {file, cleaned, app_text}. app_text 규칙은 text_ocr.dart와 같다(정리 결과 20자 미만이면 원문).
// - 캡처 글자가 그대로 들어가므로 입력·출력 모두 git 제외 폴더(data/local)에만 둔다.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/share/ocr_cleanup.dart';

Directory? _dir(String name) {
  final v = Platform.environment[name];
  if (v == null || v.isEmpty) return null;
  final d = Directory(v);
  return d.existsSync() ? d : null;
}

double _n(Object? v) => (v as num).toDouble();

OcrWord _word(Map<String, dynamic> w, {String key = 'text'}) {
  final b = w['box'] as Map<String, dynamic>;
  return OcrWord(
    w[key] as String,
    left: _n(b['l']),
    top: _n(b['t']),
    right: _n(b['r']),
    bottom: _n(b['b']),
    confidence: (w['conf'] as num?)?.toDouble(),
    symbols: [
      for (final s in (w['symbols'] as List? ?? const []))
        _word(s as Map<String, dynamic>, key: 't'),
    ],
  );
}

List<OcrLine> _lines(Map<String, dynamic> json) => [
  for (final l in json['lines'] as List)
    () {
      final m = l as Map<String, dynamic>;
      final b = m['box'] as Map<String, dynamic>;
      return OcrLine(
        m['text'] as String,
        left: _n(b['l']),
        top: _n(b['t']),
        right: _n(b['r']),
        bottom: _n(b['b']),
        words: [for (final w in m['words'] as List) _word(w as Map<String, dynamic>)],
      );
    }(),
];

/// text_ocr.dart의 _decode와 같은 방식으로 높이와 픽셀 읽기를 만든다
Future<({double height, SurfaceProbe? probe})> _decode(File file) async {
  final codec = await ui.instantiateImageCodec(await file.readAsBytes());
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final w = image.width;
  final h = image.height;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  codec.dispose();
  final probe = data == null
      ? null
      : SurfaceProbe((x, y) {
          if (x < 0 || y < 0 || x >= w || y >= h) return null;
          final i = (y * w + x) * 4;
          return (data.getUint8(i) << 16) | (data.getUint8(i + 1) << 8) | data.getUint8(i + 2);
        });
  return (height: h.toDouble(), probe: probe);
}

void main() {
  final bench = _dir('OCR_BENCH_DIR');
  final images = _dir('OCR_IMG_DIR');
  final outName = Platform.environment['OCR_OUT_DIR'];
  final ready = bench != null && images != null && outName != null && outName.isNotEmpty;

  testWidgets('폰 인식 결과로 정리 다시 돌리기', (tester) async {
    final out = Directory(outName!)..createSync(recursive: true);
    final files = bench!.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    var total = 0, same = 0, sameApp = 0;
    final differ = <String>[];
    await tester.runAsync(() async {
      for (final f in files) {
        final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final name = (json['file'] as String?) ?? f.uri.pathSegments.last.replaceFirst(RegExp(r'\.json$'), '');
        final img = File('${images!.path}${Platform.pathSeparator}$name');
        if (!img.existsSync()) {
          differ.add('$name (이미지 없음)');
          continue;
        }
        final decoded = await _decode(img);
        final cleaned = cleanOcrLines(_lines(json), imageHeight: decoded.height, surface: decoded.probe);
        final raw = (json['raw_text'] as String?) ?? '';
        final appText = cleaned.trim().length < 20 ? raw : cleaned;
        File('${out.path}${Platform.pathSeparator}$name.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert({'file': name, 'cleaned': cleaned, 'app_text': appText}),
        );
        total++;
        if (cleaned == json['cleaned']) {
          same++;
        } else {
          differ.add(name);
        }
        if (appText == json['app_text']) sameApp++;
      }
    });
    // 글은 출력하지 않고 파일 이름과 수만 남긴다
    // ignore: avoid_print
    print('OCR_REPLAY 폰 cleaned와 일치 $same/$total, app_text 일치 $sameApp/$total');
    for (final d in differ) {
      // ignore: avoid_print
      print('OCR_REPLAY 다름 $d');
    }
  }, skip: !ready);
}
