// 넘긴 공고 결과 화면 마감 알림 한 줄·이 공고 알림 끄기 (docs/shared-reminder-line-1206-spec.md). 합성 공고만 쓴다.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/reminders.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart' show GwMaterialApp;
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'case_fakes.dart';
import 'finders.dart';
import 'reminders_test.dart' show FakeNotifier;

final _now = DateTime(2026, 11, 27, 12);

SharedNoticeItem _shared(NoticeSummary s, {String? kind, String? text = '[합성] 넘긴 글 본문'}) => SharedNoticeItem(
  id: 'sh_${s.noticeId}',
  createdAt: DateTime(2026, 11, 27),
  input: ShareInput.text,
  notice: noticeOf(s, sourceId: 'user_share'),
  eligibilityStatus: 'needs_check',
  conditionResults: const [],
  noticeKind: kind,
  text: text,
);

String _d(DateTime day) =>
    '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

void main() {
  late FakeNotifier notifier;
  late MemoryReminderPrefs prefs;
  late ApplicationCaseStore store;
  late ReminderService service;
  final target = summaryOf('t', title: '넘긴 공고', deadline: dateOnly('2026-12-08'));
  final other = summaryOf('o', title: '다른 넘긴 공고', deadline: dateOnly('2026-12-10'));

  setUp(() async {
    notifier = FakeNotifier();
    prefs = MemoryReminderPrefs();
    store = ApplicationCaseStore(storage: MemoryCaseStorage(), now: () => _now);
    await store.load();
    service = ReminderService(notifier: notifier, prefs: prefs, clock: () => _now)..attach(store);
  });

  Future<void> start(List<SharedNoticeItem> Function() shared, {List<SavedEntry> saved = const []}) async {
    service.savedLoader = () async => saved;
    service.sharedLoader = () async => shared();
    await service.load();
    await service.refresh();
  }

  Iterable<String> titles() => notifier.scheduled.map((p) => p.title);

  group('예약기', () {
    test('끈 넘긴 공고는 예약에서 빠지고 다른 공고는 그대로, 다시 켜면 돌아옴', () async {
      await start(() => [_shared(target), _shared(other)]);
      expect(titles(), containsAll(['넘긴 공고', '다른 넘긴 공고']));
      await service.setSharedMuted('t', true);
      expect(prefs.mutedNow, {'t'});
      expect(titles(), isNot(contains('넘긴 공고')));
      expect(titles(), contains('다른 넘긴 공고'));
      await service.setSharedMuted('t', false);
      expect(prefs.mutedNow, isEmpty);
      expect(titles(), contains('넘긴 공고'));
    });

    test('끔 기록은 기기에 남아 다음 실행에도 따른다', () async {
      prefs.mutedNow = {'t'};
      await start(() => [_shared(target)]);
      expect(notifier.scheduled, isEmpty);
      expect((await service.lineFor(_shared(target))).muted, isTrue);
    });

    test('목록에 없는 id는 refresh 뒤 끔 기록에서 지워짐', () async {
      var shared = [_shared(target), _shared(other)];
      await start(() => shared);
      await service.setSharedMuted('t', true);
      await service.setSharedMuted('o', true);
      shared = [_shared(other)];
      await service.refresh();
      expect(prefs.mutedNow, {'o'});
    });

    test('본문 고치기로 id가 바뀌면 끔이 새 id로 옮겨짐', () async {
      final fresh = summaryOf('t2', title: '넘긴 공고', deadline: dateOnly('2026-12-08'));
      var shared = [_shared(target)];
      await start(() => shared);
      await service.setSharedMuted('t', true);
      await service.moveSharedMute('t', 't2');
      shared = [_shared(fresh)];
      await service.refresh();
      expect(prefs.mutedNow, {'t2'});
      expect(notifier.scheduled, isEmpty);
    });

    test('lineFor: 건수·첫 시각이 최종 예약 계획과 같음', () async {
      await start(() => [_shared(target), _shared(other)]);
      final line = await service.lineFor(_shared(target));
      expect(line.times, [DateTime(2026, 12, 6, 9), DateTime(2026, 12, 8, 9)]);
      final planned = {for (final p in notifier.scheduled) p.at};
      expect(line.times.every(planned.contains), isTrue);
      expect(line.muted || line.overlapsSaved, isFalse);
    });

    test('60개 경계: 상한 안 알림만 세고, 전부 밖이면 0개', () async {
      // 다른 넘긴 공고 58건(마감 12/3~1/29)이 12/1~1/29 하루 09:00 시각 60개를 채운다
      final fillers = [
        for (var i = 0; i < 58; i++)
          _shared(summaryOf('f$i', title: '채움 $i', deadline: dateOnly(_d(DateTime(2026, 12, 3 + i))))),
      ];
      // 마감 1/31: 2일 전(1/29)은 60번째 시각과 같아 예약, 마감 당일(1/31)은 상한 밖
      final edge = summaryOf('e', title: '경계', deadline: dateOnly('2027-01-31'));
      await start(() => [...fillers, _shared(edge)]);
      expect(notifier.scheduled, hasLength(maxScheduled));
      expect(reminderTimesFor([ReminderInput(notice: edge, shared: true)], 'e', _now), hasLength(2));
      final line = await service.lineFor(_shared(edge));
      expect(line.times, [DateTime(2027, 1, 29, 9)]);
      // 마감 2/10: 후보 두 개 모두 상한 밖
      final far = summaryOf('x', title: '먼 공고', deadline: dateOnly('2027-02-10'));
      expect((await service.lineFor(_shared(far))).times, isEmpty);
    });

    test('저장 목록과 같은 공고면 겹침으로 알리고, 넘긴 공고 끔으로는 알림이 남음', () async {
      final both = summaryOf('t', title: '저장도 한 공고', deadline: dateOnly('2026-12-08'));
      store = ApplicationCaseStore(storage: MemoryCaseStorage({'t': caseOf('t', CaseState.saved)}), now: () => _now);
      await store.load();
      service = ReminderService(notifier: notifier, prefs: prefs, clock: () => _now)..attach(store);
      await start(() => [_shared(both)], saved: [savedOf(both)]);
      final line = await service.lineFor(_shared(both));
      expect(line.overlapsSaved, isTrue);
      await service.setSharedMuted('t', true);
      expect(titles(), contains('저장도 한 공고'));
    });

    test('안내 글은 시각 없음, 저장 목록을 받기 전이면 알 수 없음', () async {
      expect((await service.lineFor(_shared(target))).known, isFalse);
      await start(() => [_shared(target, kind: 'info')]);
      expect((await service.lineFor(_shared(target, kind: 'info'))).times, isEmpty);
    });
  });

  group('결과 화면', () {
    // 위젯 시험의 가짜 시간 영역 안에서 예약기를 새로 만든다(setUp 영역에서 만든 것을 섞으면 끝나지 않음)
    Future<void> fresh({Map<String, ApplicationCase>? cases}) async {
      notifier = FakeNotifier();
      prefs = MemoryReminderPrefs();
      store = ApplicationCaseStore(storage: MemoryCaseStorage(cases), now: () => _now);
      await store.load();
      service = ReminderService(notifier: notifier, prefs: prefs, clock: () => _now)..attach(store);
    }

    Future<void> pump(WidgetTester tester, SharedNoticeItem item, {ReminderService? scope}) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = SampleNoticeRepository(personalized: true);
      await tester.runAsync(repo.preload);
      final report = ReportScreen(
        key: UniqueKey(),
        repository: repo,
        noticeId: item.notice.summary.noticeId,
        openUrl: (_) async => true,
        today: DateTime(2026, 11, 27),
        shared: item,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: scope == null ? report : ReminderScope(notifier: scope, child: report),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder line() => find.byKey(const ValueKey('shared-reminder-line'));

    testWidgets('알림 줄 → 끄기 → 꺼짐·다시 켜기 → 원래 줄', (tester) async {
      await fresh();
      await start(() => [_shared(target)]);
      await pump(tester, _shared(target), scope: service);
      final first = reminderTimeText(DateTime(2026, 12, 6, 9));
      expect(findText('마감 알림 2개 · 첫 알림 $first'), findsOneWidget);
      await tester.tap(find.text('이 공고 알림 끄기'));
      await tester.pumpAndSettle();
      expect(findText('이 공고 알림 꺼짐'), findsOneWidget);
      expect(prefs.mutedNow, {'t'});
      await tester.tap(find.text('다시 켜기'));
      await tester.pumpAndSettle();
      expect(findText('마감 알림 2개 · 첫 알림 $first'), findsOneWidget);
      expect(prefs.mutedNow, isEmpty);
    });

    testWidgets('내 정보에서 끔·기기 권한 없음은 안내만, 버튼 없음', (tester) async {
      await fresh();
      await start(() => [_shared(target)]);
      await service.setEnabled(false);
      await pump(tester, _shared(target), scope: service);
      expect(findText('마감 알림 꺼짐 · 내 정보에서 켤 수 있습니다.'), findsOneWidget);
      expect(find.text('이 공고 알림 끄기'), findsNothing);

      notifier.allowed = false;
      notifier.grantOnRequest = false;
      await service.setEnabled(true);
      await pump(tester, _shared(target), scope: service);
      expect(findText('기기 알림 권한이 없어 알림이 오지 않습니다.'), findsOneWidget);
      expect(find.text('이 공고 알림 끄기'), findsNothing);
    });

    testWidgets('안내 글·예약 0개·저장 목록과 겹침·예약기 없음이면 줄 없음', (tester) async {
      await fresh();
      final noDate = summaryOf('n', title: '날짜 없음');
      await start(() => [_shared(target, kind: 'info'), _shared(noDate)]);
      await pump(tester, _shared(target, kind: 'info'), scope: service);
      expect(line(), findsNothing);
      await pump(tester, _shared(noDate), scope: service);
      expect(line(), findsNothing);
      await pump(tester, _shared(target));
      expect(line(), findsNothing);

      await fresh(cases: {'t': caseOf('t', CaseState.saved)});
      await start(() => [_shared(target)], saved: [savedOf(target)]);
      await pump(tester, _shared(target), scope: service);
      expect(line(), findsNothing);
      expect(find.text('이 공고 알림 끄기'), findsNothing);
    });

    testWidgets('결과 화면을 먼저 열고 목록을 나중에 받아도 줄이 나타난다', (tester) async {
      await fresh();
      service.savedLoader = () async => const [];
      service.sharedLoader = () async => [_shared(target)];
      await service.load();
      await pump(tester, _shared(target), scope: service);
      expect(line(), findsNothing);
      await service.refresh();
      await tester.pumpAndSettle();
      final first = reminderTimeText(DateTime(2026, 12, 6, 9));
      expect(findText('마감 알림 2개 · 첫 알림 $first'), findsOneWidget);
    });

    testWidgets('날짜 없는 공고는 내 정보 끔·권한 없음이어도 줄 없음', (tester) async {
      await fresh();
      final noDate = summaryOf('n', title: '날짜 없음');
      await start(() => [_shared(noDate)]);
      await service.setEnabled(false);
      await pump(tester, _shared(noDate), scope: service);
      expect(line(), findsNothing);
      expect(findText('마감 알림 꺼짐 · 내 정보에서 켤 수 있습니다.'), findsNothing);

      notifier.allowed = false;
      notifier.grantOnRequest = false;
      await service.setEnabled(true);
      await pump(tester, _shared(noDate), scope: service);
      expect(line(), findsNothing);
      expect(findText('기기 알림 권한이 없어 알림이 오지 않습니다.'), findsNothing);
    });

    testWidgets('날짜 안내: 날짜가 있고 본문 고치기가 있는 항목에만', (tester) async {
      const hint = "날짜가 틀리면 위 '본문 고치기'로 글을 고친 뒤 다시 분석하십시오.";
      await pump(tester, _shared(target));
      expect(findText(hint), findsOneWidget);
      await pump(tester, _shared(target, text: null));
      expect(findText(hint), findsNothing);
      await pump(tester, _shared(summaryOf('n', title: '날짜 없음')));
      expect(findText(hint), findsNothing);
    });

    testWidgets('글자 2배·360 폭에서도 넘치지 않는다', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await fresh();
      await start(() => [_shared(target)]);
      final repo = SampleNoticeRepository(personalized: true);
      await tester.runAsync(repo.preload);
      await tester.pumpWidget(
        ReminderScope(
          notifier: service,
          child: GwMaterialApp(
            themeController: ThemeController(),
            home: ReportScreen(
              repository: repo,
              noticeId: 't',
              openUrl: (_) async => true,
              today: DateTime(2026, 11, 27),
              shared: _shared(target),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // 일정 칸은 첫 화면 아래라 스크롤해 만든다
      await tester.scrollUntilVisible(line(), 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(line(), findsOneWidget);
      expect(tester.getRect(line()).right, lessThanOrEqualTo(360));
    });
  });
}
