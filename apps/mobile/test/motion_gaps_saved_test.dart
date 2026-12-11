import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/ui/share_flow.dart';
import 'package:gwittim/ui/theme.dart';

/// 넘긴 공고 줄·복사 제안 줄이 움직이며 사라짐 (motion-gaps-1211). 합성 샘플만 쓴다.
SharedNoticeItem _item(String id) {
  final json = jsonDecode(
    File('../../fixtures/valid/shared_notice_response/item.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  return SharedNoticeItem.fromJson({...json, 'id': id});
}

Widget _section(List<SharedNoticeItem> items) => MaterialApp(
  theme: gwittimTheme(),
  home: Scaffold(
    body: ListView(
      children: [SharedNoticesSection(items: items, onOpen: (_) {}, onDelete: (_) {})],
    ),
  ),
);

Widget _entry(String? clip) => MaterialApp(
  theme: gwittimTheme(),
  home: Scaffold(
    body: ListView(
      children: [ShareEntryCard(onPaste: () {}, onPickImage: () {}, clipPreview: clip, onCloseClip: () {})],
    ),
  ),
);

void main() {
  testWidgets('넘긴 공고 한 줄을 지우면 그 줄이 접히며 사라진다', (tester) async {
    await tester.pumpWidget(_section([_item('a'), _item('b')]));
    expect(find.byKey(const ValueKey('shared-a')), findsOneWidget);
    final before = tester.getSize(find.byKey(const ValueKey('shared-b'))).height;

    await tester.pumpWidget(_section([_item('b')]));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const ValueKey('shared-a')), findsOneWidget, reason: '접히는 중에는 아직 있음');
    final mid = tester.getTopLeft(find.byKey(const ValueKey('shared-b'))).dy;

    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shared-a')), findsNothing);
    expect(find.byKey(const ValueKey('shared-b')), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('shared-b'))).dy, lessThan(mid));
    expect(before, greaterThan(0));
  });

  testWidgets('마지막 한 건을 지우면 묶음 상자가 통째로 접힌다', (tester) async {
    await tester.pumpWidget(_section([_item('a')]));
    await tester.pumpWidget(_section(const []));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('카톡에서 넘긴 공고'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('카톡에서 넘긴 공고'), findsNothing);
  });

  testWidgets('복사한 글 제안을 닫으면 카드 안 묶음이 접히고 안내는 남는다', (tester) async {
    await tester.pumpWidget(_entry('합성 알림톡 글'));
    expect(find.byKey(const ValueKey('clip-preview')), findsOneWidget);
    await tester.pumpWidget(_entry(null));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const ValueKey('clip-preview')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clip-preview')), findsNothing);
    expect(find.text('카톡 공고 넘기기'), findsOneWidget);
  });

  testWidgets('애니메이션 줄이기면 바로 바뀐다', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(_section([_item('a'), _item('b')]));
    await tester.pumpWidget(_section([_item('b')]));
    await tester.pump();
    expect(find.byKey(const ValueKey('shared-a')), findsNothing);
    await tester.pumpWidget(_section(const []));
    await tester.pump();
    expect(find.text('카톡에서 넘긴 공고'), findsNothing);
  });
}
