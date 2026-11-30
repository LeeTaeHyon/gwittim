// 폰에서 카톡 캡처 여러 장을 앱과 같은 방식(ML Kit 한국어 + cleanOcrLines)으로 인식해 JSON으로 남긴다.
// 오탈자 보정을 넣기 전 표본 측정용 (D-068 후속). 이미지는 폰 안에서만 읽는다.
//
// 실행 (apps/mobile, 폰 연결):
//   flutter build apk --debug -t tool/ocr_bench.dart   (run-as를 쓰려면 debug 빌드)
//   adb install -r --user 0 build/app/outputs/flutter-apk/app-debug.apk
//   adb push <캡처 폴더>/. /data/local/tmp/ocr_in/
//   adb shell run-as kr.gwittim.gwittim sh -c 'mkdir -p files/ocr_bench/in && cp /data/local/tmp/ocr_in/* files/ocr_bench/in/'
//   앱 실행 → 끝나면  adb exec-out run-as kr.gwittim.gwittim tar -cf - files/ocr_bench/out | tar -xf -
// - debug 빌드라 시간(ms)은 참고용이다. 인식은 ML Kit 네이티브라 크게 다르지 않다.
// - 같은 패키지 이름이라 폰의 귀띔 앱이 이 측정 화면으로 바뀐다. 끝나면 배포용 APK를 다시 설치한다.
// - 결과에는 캡처 글자가 그대로 들어 있다. PC의 git 제외 폴더(data/local)에만 둔다.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:gwittim/share/ocr_cleanup.dart';

const _base = '/data/user/0/kr.gwittim.gwittim/files/ocr_bench'; // 앱 내부 저장소(run-as로 넣고 뺀다)

Map<String, num> _box(Rect r) => {'l': r.left, 't': r.top, 'r': r.right, 'b': r.bottom};

Future<Map<String, Object?>> _one(TextRecognizer recognizer, File file) async {
  final total = Stopwatch()..start();
  final rec = Stopwatch()..start();
  final result = await recognizer.processImage(InputImage.fromFilePath(file.path));
  rec.stop();
  final lines = [
    for (final b in result.blocks)
      for (final l in b.lines)
        OcrLine(
          l.text,
          left: l.boundingBox.left,
          top: l.boundingBox.top,
          right: l.boundingBox.right,
          bottom: l.boundingBox.bottom,
          words: [
            for (final e in l.elements)
              OcrWord(
                e.text,
                left: e.boundingBox.left,
                top: e.boundingBox.top,
                right: e.boundingBox.right,
                bottom: e.boundingBox.bottom,
                confidence: e.confidence,
                symbols: [
                  for (final y in e.symbols)
                    OcrWord(
                      y.text,
                      left: y.boundingBox.left,
                      top: y.boundingBox.top,
                      right: y.boundingBox.right,
                      bottom: y.boundingBox.bottom,
                      confidence: y.confidence,
                    ),
                ],
              ),
          ],
        ),
  ];
  // text_ocr.dart의 _decode와 같은 방식: 높이 + 픽셀 읽기
  final decode = Stopwatch()..start();
  final codec = await ui.instantiateImageCodec(await file.readAsBytes());
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final w = image.width, h = image.height;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final probe = data == null
      ? null
      : SurfaceProbe((x, y) {
          if (x < 0 || y < 0 || x >= w || y >= h) return null;
          final i = (y * w + x) * 4;
          return (data.getUint8(i) << 16) | (data.getUint8(i + 1) << 8) | data.getUint8(i + 2);
        });
  decode.stop();
  final clean = Stopwatch()..start();
  final cleaned = cleanOcrLines(lines, imageHeight: h.toDouble(), surface: probe);
  clean.stop();
  image.dispose();
  codec.dispose();
  total.stop();
  return {
    'file': file.uri.pathSegments.last,
    'width': w,
    'height': h,
    'ms_recognize': rec.elapsedMilliseconds,
    'ms_decode': decode.elapsedMilliseconds,
    'ms_clean': clean.elapsedMilliseconds,
    'ms_total': total.elapsedMilliseconds,
    'cleaned': cleaned,
    // 앱(MlkitTextOcr.recognize)이 실제로 확인 화면에 넣는 글: 정리 결과가 20자 미만이면 원문
    'app_text': cleaned.trim().length < 20 ? result.text : cleaned,
    'raw_text': result.text,
    'lines': [
      for (final b in result.blocks)
        for (final l in b.lines)
          {
            'text': l.text,
            'box': _box(l.boundingBox),
            'conf': l.confidence,
            'words': [
              for (final e in l.elements)
                {
                  'text': e.text,
                  'box': _box(e.boundingBox),
                  'conf': e.confidence,
                  'symbols': [
                    for (final y in e.symbols) {'t': y.text, 'conf': y.confidence, 'box': _box(y.boundingBox)},
                  ],
                },
            ],
          },
    ],
  };
}

Stream<String> _run() async* {
    final inDir = Directory('$_base/in')..createSync(recursive: true);
  final outDir = Directory('$_base/out')..createSync(recursive: true);
  final files = inDir.listSync().whereType<File>().where((f) => RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(f.path)).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  if (files.isEmpty) {
    File('${outDir.path}/_ready.txt').writeAsStringSync('ready');
    yield '입력 폴더를 만들었습니다. 캡처를 넣고 다시 실행: ${inDir.path}';
    return;
  }
  final recognizer = TextRecognizer(script: TextRecognitionScript.korean);
  // 첫 장은 모델 준비 시간이 섞이므로 한 번 미리 돌린다
  if (files.isNotEmpty) await recognizer.processImage(InputImage.fromFilePath(files.first.path));
  var n = 0;
  for (final f in files) {
    try {
      final r = await _one(recognizer, f);
      File('${outDir.path}/${f.uri.pathSegments.last}.json').writeAsStringSync(jsonEncode(r));
      n++;
      yield '$n/${files.length} ${r['file']} ${r['ms_total']}ms';
    } catch (e) {
      yield '실패 ${f.uri.pathSegments.last}: ${e.runtimeType}';
    }
  }
  await recognizer.close();
  File('${outDir.path}/_done.txt').writeAsStringSync('$n/${files.length}');
  yield '끝: $n/${files.length}';
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: _Bench()));
}

class _Bench extends StatefulWidget {
  const _Bench();
  @override
  State<_Bench> createState() => _BenchState();
}

class _BenchState extends State<_Bench> {
  final _log = <String>[];
  @override
  void initState() {
    super.initState();
    _run().listen((s) {
      debugPrint('OCR_BENCH $s');
      if (mounted) setState(() => _log.add(s));
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [for (final s in _log) Text(s)]),
        ),
      );
}
