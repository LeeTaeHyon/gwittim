import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/share/text_ocr.dart';

// 긴 캡처 메모리 (PR #198 검토): 픽셀 수가 상한을 넘을 때만 줄여서 풀고, 줄 좌표(원본 기준)는 비율만큼 바꿔 읽는다
void main() {
  group('픽셀 읽기용 크기', () {
    test('보통 캡처는 원본 그대로', () {
      expect(probeTargetSize(1440, 3120), isNull);
      expect(probeTargetSize(1080, 2400), isNull);
      expect(probeTargetSize(1440, 4800), isNull); // 상한과 같음
    });

    test('긴 캡처는 같은 비율로 상한 안까지 줄인다', () {
      final t = probeTargetSize(1440, 20000)!;
      expect(t.width * t.height, lessThanOrEqualTo(maxProbePixels));
      expect(t.width * t.height, greaterThan(maxProbePixels * 0.99));
      expect(t.height / t.width, closeTo(20000 / 1440, 0.05));
    });
  });

  group('원본 좌표로 읽기', () {
    // 2x2로 줄여 푼 그림: 왼쪽 위 빨강, 오른쪽 위 초록, 왼쪽 아래 파랑, 오른쪽 아래 흰색
    final data = ByteData(2 * 2 * 4);
    const colors = [0xFF0000, 0x00FF00, 0x0000FF, 0xFFFFFF];
    for (final (i, c) in colors.indexed) {
      data
        ..setUint8(i * 4, c >> 16)
        ..setUint8(i * 4 + 1, (c >> 8) & 0xFF)
        ..setUint8(i * 4 + 2, c & 0xFF)
        ..setUint8(i * 4 + 3, 0xFF);
    }

    test('원본 400x600 좌표를 2x2 픽셀로 바꿔 읽는다', () {
      final read = rgbaReader(data, width: 2, height: 2, srcWidth: 400, srcHeight: 600);
      expect(read(0, 0), 0xFF0000);
      expect(read(199, 299), 0xFF0000);
      expect(read(200, 0), 0x00FF00);
      expect(read(0, 300), 0x0000FF);
      expect(read(399, 599), 0xFFFFFF);
      expect(read(400, 0), isNull);
      expect(read(0, 600), isNull);
      expect(read(-1, 0), isNull);
    });

    test('줄이지 않았으면 좌표 그대로', () {
      final read = rgbaReader(data, width: 2, height: 2, srcWidth: 2, srcHeight: 2);
      expect(read(1, 0), 0x00FF00);
      expect(read(1, 1), 0xFFFFFF);
      expect(read(2, 1), isNull);
    });
  });
}
