// 시연용 아이폰 빌드에서만 달라지는 설정 (iOS 기본 화면 전환)
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/theme.dart';

void main() {
  test('iOS는 기본 화면 전환(밀어서 뒤로 가기), 나머지 플랫폼은 앱 전환', () {
    for (final brightness in Brightness.values) {
      final builders = gwittimTheme(brightness).pageTransitionsTheme.builders;
      expect(builders[TargetPlatform.iOS], isA<CupertinoPageTransitionsBuilder>());
      for (final p in TargetPlatform.values.where((p) => p != TargetPlatform.iOS)) {
        expect(builders[p], isA<GwPageTransitions>(), reason: '$p');
      }
    }
  });

  testWidgets('iOS에서 화면 왼쪽 끝을 밀면 앞 화면으로 돌아간다', variant: TargetPlatformVariant.only(TargetPlatform.iOS), (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, theme: gwittimTheme(), home: const Scaffold(body: Text('첫 화면'))));
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Center(child: Text('둘째 화면')))));
    await tester.pumpAndSettle();
    expect(find.text('둘째 화면'), findsOneWidget);
    await tester.dragFrom(const Offset(5, 300), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('둘째 화면'), findsNothing);
    expect(find.text('첫 화면'), findsOneWidget);
  });
}
