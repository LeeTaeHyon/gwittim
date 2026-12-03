// 기능 첫 1회 말풍선 (D-085)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/ui/first_tips.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'app_test.dart' show OneNoticeRepository;
import 'finders.dart';
import 'report_verdict_test.dart' show rec, reportNotice, today;

class _BrokenStore implements FirstTipStore {
  @override
  Future<Set<String>> load() async => throw StateError('기기 저장 실패');

  @override
  Future<void> save(Set<String> seen) async => throw StateError('기기 저장 실패');
}

Widget _host(Widget child, {FirstTips? tips, Brightness brightness = Brightness.light}) {
  final app = MaterialApp(
    theme: gwittimTheme(brightness),
    home: Scaffold(body: ListView(children: [child, const Text('아래 내용')])),
  );
  return tips == null ? app : FirstTipScope(notifier: tips, child: app);
}

String _text(String id) => firstTipTexts[id]!;

void main() {
  group('본 기록', () {
    test('닫으면 기기에 남고, 다시 읽으면 뜨지 않는다', () async {
      final store = MemoryFirstTipStore();
      final tips = await FirstTips.load(store);
      expect(tips.shows(FirstTipId.homeShare), isTrue);
      await tips.markSeen(FirstTipId.homeShare);
      expect(store.seenNow, {FirstTipId.homeShare});
      final again = await FirstTips.load(store);
      expect(again.shows(FirstTipId.homeShare), isFalse);
    });

    test('앞 말풍선을 닫아야 다음 말풍선', () async {
      final tips = FirstTips();
      const after = [FirstTipId.reportVerdict];
      expect(tips.shows(FirstTipId.reportAnalysis, after: after), isFalse);
      await tips.markSeen(FirstTipId.reportVerdict);
      expect(tips.shows(FirstTipId.reportAnalysis, after: after), isTrue);
    });

    test('기기 저장을 못 읽거나 못 써도 앱은 그대로', () async {
      final tips = await FirstTips.load(_BrokenStore());
      expect(tips.shows(FirstTipId.homeNow), isTrue);
      await tips.markSeen(FirstTipId.homeNow);
      expect(tips.shows(FirstTipId.homeNow), isFalse);
    });

    test('문구는 해요체가 아니다(D-020)', () {
      for (final t in firstTipTexts.values) {
        expect(t.contains('요.'), isFalse, reason: t);
        expect(t.contains('요?'), isFalse, reason: t);
      }
    });
  });

  group('말풍선', () {
    testWidgets('본 기록이 없으면(샘플·시험) 뜨지 않는다', (tester) async {
      await tester.pumpWidget(_host(const FirstTip(id: FirstTipId.homeNow)));
      expect(find.byKey(const ValueKey('first-tip')), findsNothing);
    });

    testWidgets('누르면 닫히고 자리도 사라진다', (tester) async {
      final store = MemoryFirstTipStore();
      final tips = FirstTips(store: store);
      await tester.pumpWidget(_host(const FirstTip(id: FirstTipId.homeNow), tips: tips));
      expect(findText(_text(FirstTipId.homeNow)), findsOneWidget);
      final before = tester.getTopLeft(find.text('아래 내용')).dy;
      await tester.tap(find.byKey(const ValueKey('first-tip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('first-tip')), findsNothing);
      expect(store.seenNow, {FirstTipId.homeNow});
      expect(tester.getTopLeft(find.text('아래 내용')).dy, lessThan(before));
      expect(tester.getTopLeft(find.text('아래 내용')).dy, 0);
    });

    testWidgets('기능이 안 보이면(enabled false) 뜨지 않는다', (tester) async {
      await tester.pumpWidget(_host(const FirstTip(id: FirstTipId.homeNow, enabled: false), tips: FirstTips()));
      expect(find.byKey(const ValueKey('first-tip')), findsNothing);
    });

    testWidgets('화면 읽기: 문구와 닫기 안내를 한 번에 읽고, 눌러 닫는다', (tester) async {
      final handle = tester.ensureSemantics();
      final tips = FirstTips();
      await tester.pumpWidget(_host(const FirstTip(id: FirstTipId.savedShared, pointsUp: false), tips: tips));
      expect(
        tester.getSemantics(find.byKey(const ValueKey('first-tip'))),
        isSemantics(label: _text(FirstTipId.savedShared), hint: '눌러서 닫기', isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    for (final brightness in Brightness.values) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('360 폭·글자 $scale배·$brightness: 넘치지 않음', (tester) async {
          tester.view.physicalSize = const Size(360, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(size: const Size(360, 800), textScaler: TextScaler.linear(scale)),
              child: _host(
                const Column(
                  children: [
                    FirstTip(id: FirstTipId.reportAnalysis),
                    FirstTip(id: FirstTipId.homeShare, arrowEnd: 72),
                  ],
                ),
                tips: FirstTips(),
                brightness: brightness,
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('first-tip')), findsNWidgets(2));
        });
      }
    }
  });

  group('공고 상세', () {
    Future<void> pump(WidgetTester tester, FirstTips tips, Notice notice) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        FirstTipScope(
          notifier: tips,
          child: MaterialApp(
            theme: gwittimTheme(),
            home: ReportScreen(
              repository: OneNoticeRepository(notice),
              noticeId: 'n',
              openUrl: (_) async => true,
              today: today,
              recommendation: rec('needs_check'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('결론 카드 바로 아래에 먼저 뜨고, 닫으면 다시 뜨지 않는다', (tester) async {
      final tips = FirstTips();
      await pump(tester, tips, reportNotice());
      final tip = find.byKey(const ValueKey('first-tip'));
      expect(tip, findsOneWidget);
      expect(findText(_text(FirstTipId.reportVerdict)), findsOneWidget);
      expect(findText(_text(FirstTipId.reportAnalysis)), findsNothing); // 한 화면에 하나씩
      final cardBottom = tester.getBottomLeft(find.byKey(reportVerdictKey)).dy;
      expect(tester.getTopLeft(tip).dy - cardBottom, inInclusiveRange(0, 12));
      await tester.tap(tip);
      await tester.pumpAndSettle();
      expect(tips.seen(FirstTipId.reportVerdict), isTrue);
      expect(findText(_text(FirstTipId.reportVerdict)), findsNothing);
    });

    testWidgets('모집이 끝난 공고(결론 카드 없음)에는 결론 카드 말풍선이 없다', (tester) async {
      await pump(tester, FirstTips(), reportNotice(lifecycle: 'closed'));
      expect(findText(_text(FirstTipId.reportVerdict)), findsNothing);
    });
  });
}
