import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'ocr_cleanup.dart';

/// 캡처 이미지의 글자 인식. 기기 안에서만 돌고 이미지는 서버로 보내지 않는다 (D-058).
/// 인식 글자는 틀릴 수 있어 사용자가 확인·수정한 뒤에만 보낸다 (D-014).
abstract class TextOcr {
  Future<String> recognize(String imagePath);
}

/// Google ML Kit 글자 인식(한국어, 기기 안 처리)
class MlkitTextOcr implements TextOcr {
  @override
  Future<String> recognize(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.korean);
    try {
      final result = await recognizer.processImage(
        InputImage.fromFilePath(imagePath),
      );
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
      final image = await _decode(imagePath);
      final cleaned = cleanOcrLines(
        lines,
        imageHeight: image?.height,
        surface: image?.probe,
      );
      // 정리가 거의 다 지웠다면 틀린 정리일 수 있어 원문을 그대로 쓴다(어차피 확인·수정 단계가 있다)
      return cleaned.trim().length < 20 ? result.text : cleaned;
    } finally {
      await recognizer.close();
    }
  }

  /// 이미지를 한 번 풀어 높이와 픽셀 읽기를 만든다. 색을 못 읽으면 높이만, 그것도 못 하면 null(위치로는 거르지 않는다).
  /// 크기를 먼저 읽고, 픽셀 수가 [maxProbePixels]를 넘는 긴 캡처는 줄여서 푼다(메모리). 높이·좌표는 원본 기준 그대로다.
  Future<({double height, SurfaceProbe? probe})?> _decode(String path) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(await File(path).readAsBytes());
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width;
      final h = descriptor.height;
      SurfaceProbe? probe;
      try {
        final target = probeTargetSize(w, h);
        final codec = await descriptor.instantiateCodec(
          targetWidth: target?.width,
          targetHeight: target?.height,
        );
        final image = (await codec.getNextFrame()).image;
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (data != null) {
            // 바탕색 비교로 말풍선 경계를 찾는다 (D-068). 이미지는 기기 안에서만 읽고 버린다
            probe = SurfaceProbe(
              rgbaReader(data, width: image.width, height: image.height, srcWidth: w, srcHeight: h),
            );
          }
        } finally {
          image.dispose();
          codec.dispose();
        }
      } catch (_) {
        probe = null; // 색을 못 읽으면 비율 자르기로 거른다
      }
      return (height: h.toDouble(), probe: probe);
    } catch (_) {
      return null; // 크기를 모르면 위치로는 거르지 않는다
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}

/// 픽셀 읽기용으로 풀 이미지의 픽셀 수 상한. 1440x3200의 1.5배(약 690만 화소, RGBA 약 28MB).
/// 보통 캡처(1440x3120)는 원본 그대로 풀고, 긴 스크롤 캡처만 줄여서 푼다
const maxProbePixels = 1440 * 3200 * 3 ~/ 2;

/// 원본 [width]x[height]를 픽셀 읽기용으로 풀 크기. 상한 안이면 null(원본 그대로), 넘으면 가로세로 같은 비율로 줄인 크기
({int width, int height})? probeTargetSize(int width, int height, {int maxPixels = maxProbePixels}) {
  if (width <= 0 || height <= 0 || width * height <= maxPixels) return null;
  final scale = math.sqrt(maxPixels / (width * height));
  return (
    width: math.max(1, (width * scale).floor()),
    height: math.max(1, (height * scale).floor()),
  );
}

/// [width]x[height]로 푼 RGBA 바이트를 원본([srcWidth]x[srcHeight]) 좌표로 읽는다.
/// ML Kit 줄 좌표는 원본 기준이라 줄여서 풀었으면 비율만큼 바꿔 읽는다. 원본 밖이면 null
PixelReader rgbaReader(
  ByteData data, {
  required int width,
  required int height,
  required int srcWidth,
  required int srcHeight,
}) {
  final same = width == srcWidth && height == srcHeight;
  return (x, y) {
    if (x < 0 || y < 0 || x >= srcWidth || y >= srcHeight) return null;
    final sx = same ? x : math.min(width - 1, x * width ~/ srcWidth);
    final sy = same ? y : math.min(height - 1, y * height ~/ srcHeight);
    final i = (sy * width + sx) * 4;
    return (data.getUint8(i) << 16) | (data.getUint8(i + 1) << 8) | data.getUint8(i + 2);
  };
}
