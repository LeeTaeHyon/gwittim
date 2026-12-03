// 기기 마감 알림 (report-reminder-spec §5.2): 가짜 시계·가짜 알림기
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/reminders.dart';

import 'case_fakes.dart';

class FakeNotifier implements ReminderNotifier {
  bool allowed = true;
  bool grantOnRequest = true;
  int requests = 0;
  int replaces = 0;
  List<PlannedReminder> scheduled = [];
  final shown = <({String title, String body, String payload})>[];
  final _taps = StreamController<String>.broadcast();

  @override
  Future<bool> notificationsAllowed() async => allowed;

  @override
  Future<bool> requestPermission() async {
    requests++;
    allowed = grantOnRequest;
    return allowed;
  }

  @override
  Future<void> replaceAll(List<PlannedReminder> plan) async {
    replaces++;
    scheduled = plan;
  }

  @override
  Future<void> showNow({required String title, required String body, required String payload}) async =>
      shown.add((title: title, body: body, payload: payload));

  @override
  Stream<String> get taps => _taps.stream;

  @override
  Future<String?> launchPayload() async => null;
}

ReminderInput input(NoticeSummary n, {DateInfo? start, int? todo, bool preparing = false}) =>
    ReminderInput(notice: n, applicationStart: start, todoLeft: todo, preparing: preparing);

SharedNoticeItem sharedOf(NoticeSummary s, {DateInfo? start, String? kind}) => SharedNoticeItem(
  id: 'sh_${s.noticeId}',
  createdAt: DateTime(2026, 11, 27),
  input: ShareInput.text,
  notice: noticeOf(s, start: start),
  eligibilityStatus: 'needs_check',
  conditionResults: const [],
  noticeKind: kind,
);

void main() {
  final now = DateTime(2026, 11, 27, 12);

  group('시점 표', () {
    test('신청 시작 당일 09:00', () {
      final n = summaryOf('a', title: '공모전 A');
      final plan = planReminders([input(n, start: dateOnly('2026-11-30'))], now);
      expect(plan, [
        PlannedReminder(at: DateTime(2026, 11, 30, 9), title: '공모전 A', body: '오늘 신청 시작', payload: 'a'),
      ]);
    });

    test('마감 2일 전 09:00 할 일 남음, 마감 당일 09:00 시각 있음·없음', () {
      final timed = summaryOf('a', title: 'A', deadline: seoul('2026-12-05', '18:00'));
      final plan = planReminders([input(timed, todo: 2, preparing: true)], now);
      expect(plan.map((p) => (p.at, p.body)), [
        (DateTime(2026, 11, 28, 9), '마감 7일 전 · 할 일 2개 남음'),
        (DateTime(2026, 12, 2, 9), '마감 3일 전 · 할 일 2개 남음'),
        (DateTime(2026, 12, 3, 9), '마감 2일 전 · 할 일 2개 남음'),
        (DateTime(2026, 12, 5, 9), '오늘 18:00 마감'),
      ]);
      final dateOnlyN = summaryOf('b', title: 'B', deadline: dateOnly('2026-12-05'));
      final p2 = planReminders([input(dateOnlyN)], now);
      expect(p2.map((p) => p.body), ['마감 2일 전', '오늘 마감']); // 시각을 지어내지 않음(11/30: '시각 미상' 문구는 뺌)
    });

    test('마감 시각이 10:00 이전이면 전날 20:00', () {
      final n = summaryOf('a', title: 'A', deadline: seoul('2026-12-05', '09:30'));
      final plan = planReminders([input(n)], now);
      expect(plan.last.at, DateTime(2026, 12, 4, 20));
      expect(plan.last.body, '내일 09:30 마감');
      final ten = summaryOf('b', title: 'B', deadline: seoul('2026-12-05', '10:00'));
      expect(planReminders([input(ten)], now).last.at, DateTime(2026, 12, 5, 9));
    });

    test('이미 지난 시각, 지난 마감은 예약하지 않음', () {
      final n = summaryOf('a', deadline: seoul('2026-11-27', '10:00'));
      expect(planReminders([input(n)], now), isEmpty);
      final past = summaryOf('b', deadline: dateOnly('2026-11-20'));
      expect(planReminders([input(past, start: dateOnly('2026-11-21'))], now), isEmpty);
    });
  });

  test('같은 시각은 한 알림으로 묶고, 하루 최대 2번', () {
    final ns = [
      for (final i in ['a', 'b', 'c']) summaryOf(i, title: '공고 $i', deadline: seoul('2026-12-05', '18:00')),
      summaryOf('d', title: '공고 d', deadline: seoul('2026-12-05', '09:00')), // 전날 20:00
    ];
    final plan = planReminders([for (final n in ns) input(n)], now);
    expect(plan.where((p) => p.at.day == 5).single.title, '저장한 공고 3건 오늘 마감');
    expect(plan.where((p) => p.at.day == 3).single.title, '저장한 공고 4건 마감 2일 전');
    final perDay = <int, int>{};
    for (final p in plan) {
      perDay[p.at.day] = (perDay[p.at.day] ?? 0) + 1;
    }
    expect(perDay.values.every((v) => v <= 2), isTrue);
    // 종류가 섞이면 종류별 건수
    final mixed = planReminders([
      input(summaryOf('x', title: 'X', deadline: dateOnly('2026-12-05'))),
      input(summaryOf('y', title: 'Y'), start: dateOnly('2026-12-03')),
    ], now);
    expect(mixed.firstWhere((p) => p.at.day == 3).body, '오늘 신청 시작 1건 · 마감 2일 전 1건');
  });

  // D-072: 준비 중이면서 할 일이 남은 공고는 마감 7일·3일 전 09:00도 알림
  group('준비 중 7일·3일 전', () {
    test('준비 중·할 일 2개·마감 12/10 18:00', () {
      final n = summaryOf('a', title: 'A', deadline: seoul('2026-12-10', '18:00'));
      final plan = planReminders([input(n, todo: 2, preparing: true)], now);
      expect(plan.map((p) => (p.at, p.body)), [
        (DateTime(2026, 12, 3, 9), '마감 7일 전 · 할 일 2개 남음'),
        (DateTime(2026, 12, 7, 9), '마감 3일 전 · 할 일 2개 남음'),
        (DateTime(2026, 12, 8, 9), '마감 2일 전 · 할 일 2개 남음'),
        (DateTime(2026, 12, 10, 9), '오늘 18:00 마감'),
      ]);
    });

    test('대상 아님: saved, 할 일 0, 할 일 null, 마감 없음', () {
      final n = summaryOf('a', title: 'A', deadline: seoul('2026-12-10', '18:00'));
      for (final i in [input(n, todo: 2), input(n, todo: 0, preparing: true), input(n, preparing: true)]) {
        expect(planReminders([i], now).map((p) => p.at), [DateTime(2026, 12, 8, 9), DateTime(2026, 12, 10, 9)]);
      }
      final none = summaryOf('b', title: 'B');
      expect(planReminders([input(none, todo: 2, preparing: true)], now), isEmpty);
    });

    test('이른 마감이어도 7일·3일 전은 09:00', () {
      final n = summaryOf('a', title: 'A', deadline: seoul('2026-12-10', '09:30'));
      final plan = planReminders([input(n, todo: 1, preparing: true)], now);
      expect(plan.map((p) => p.at), [
        DateTime(2026, 12, 3, 9),
        DateTime(2026, 12, 7, 9),
        DateTime(2026, 12, 8, 9),
        DateTime(2026, 12, 9, 20),
      ]);
    });

    test('이미 지난 7일 전은 빼고 3일 전만', () {
      final n = summaryOf('a', title: 'A', deadline: seoul('2026-12-01', '18:00'));
      final soon = DateTime(2026, 11, 27, 12);
      final plan = planReminders([input(n, todo: 1, preparing: true)], soon);
      expect(plan.map((p) => p.body), ['마감 3일 전 · 할 일 1개 남음', '마감 2일 전 · 할 일 1개 남음', '오늘 18:00 마감']);
      expect(plan.first.at, DateTime(2026, 11, 28, 9));
    });

    test('다른 공고의 7일 전과 2일 전이 섞이면 한 알림, 하루 최대 2번', () {
      final x = summaryOf('x', title: 'X', deadline: dateOnly('2026-12-10'));
      final y = summaryOf('y', title: 'Y', deadline: dateOnly('2026-12-05'));
      final plan = planReminders([input(x, todo: 1, preparing: true), input(y)], now);
      expect(plan.firstWhere((p) => p.at.day == 3).body, '마감 7일 전 1건 · 마감 2일 전 1건');
      final perDay = <int, int>{};
      for (final p in plan) {
        perDay[p.at.day] = (perDay[p.at.day] ?? 0) + 1;
      }
      expect(perDay.values.every((v) => v <= 2), isTrue);
    });

    test('한 공고의 신청 시작과 7일 전이 같은 날이면 한 줄', () {
      final n = summaryOf('a', title: 'A', deadline: seoul('2026-12-10', '18:00'));
      final plan = planReminders([input(n, start: dateOnly('2026-12-03'), todo: 2, preparing: true)], now);
      expect(plan.first.body, '오늘 신청 시작 · 마감 7일 전 · 할 일 2개 남음');
    });
  });

  test('마감 2일 전 준비 단계 문구 (D-072)', () {
    final n = summaryOf('a', title: 'A', deadline: dateOnly('2026-12-05'));
    String twoDays(ReminderInput i) => planReminders([i], now).firstWhere((p) => p.at.day == 3).body;
    expect(twoDays(input(n, todo: 2)), '마감 2일 전 · 준비 시작 전');
    expect(twoDays(input(n, todo: 1, preparing: true)), '마감 2일 전 · 할 일 1개 남음');
    expect(twoDays(input(n, todo: 0, preparing: true)), '마감 2일 전 · 할 일 완료, 신청 전');
    // 할 일 목록이 없으면(상세 분석 없음) 단계 문구를 붙이지 않음
    expect(twoDays(input(n)), '마감 2일 전');
    expect(twoDays(input(n, preparing: true)), '마감 2일 전');
  });

  // D-084: 내 정보에서 고른 때만
  group('알림 받을 때', () {
    final n = summaryOf('a', title: 'A', deadline: seoul('2026-12-10', '18:00'));

    test('고른 때만: 1일 전·마감 당일', () {
      final plan = planReminders(
        [input(n, start: dateOnly('2026-11-30'))],
        now,
        timings: {ReminderKind.oneDay, ReminderKind.due},
      );
      expect(plan.map((p) => (p.at, p.body)), [
        (DateTime(2026, 12, 9, 9), '마감 1일 전'),
        (DateTime(2026, 12, 10, 9), '오늘 18:00 마감'),
      ]);
    });

    test('7일 전·3일 전을 고르면 할 일 없이도', () {
      final plan = planReminders([input(n)], now, timings: {ReminderKind.sevenDays, ReminderKind.threeDays});
      expect(plan.map((p) => (p.at, p.body)), [
        (DateTime(2026, 12, 3, 9), '마감 7일 전'),
        (DateTime(2026, 12, 7, 9), '마감 3일 전'),
      ]);
    });

    test('준비 중이고 할 일이 남으면 고르지 않아도 7일·3일 전(D-072)', () {
      final plan = planReminders([input(n, todo: 1, preparing: true)], now, timings: {ReminderKind.due});
      expect(plan.map((p) => p.at.day), [3, 7, 10]);
    });

    test('마감 당일을 빼면 이른 마감의 전날 저녁도 없음', () {
      final early = summaryOf('b', deadline: seoul('2026-12-10', '09:00'));
      expect(planReminders([input(early)], now, timings: {ReminderKind.twoDays}).map((p) => p.at), [
        DateTime(2026, 12, 8, 9),
      ]);
    });

    test('넘긴 공고 한 건을 누르면 저장함으로(payload 빈 값)', () {
      final plan = planReminders([ReminderInput(notice: n, shared: true)], now);
      expect(plan.map((p) => p.payload).toSet(), {''});
    });

    test('예약 확인 문구용 시각', () {
      expect(reminderTimesFor([input(n), input(summaryOf('z', deadline: dateOnly('2026-12-01')))], 'a', now), [
        DateTime(2026, 12, 8, 9),
        DateTime(2026, 12, 10, 9),
      ]);
      expect(reminderTimeText(DateTime(2026, 12, 8, 9)), '12월 8일(화) 오전 9시');
      expect(reminderTimeText(DateTime(2026, 12, 7, 20)), '12월 7일(월) 오후 8시');
    });
  });

  group('예약기', () {
    late FakeNotifier notifier;
    late ApplicationCaseStore store;
    late ReminderService service;
    late DateTime clock;
    final a = summaryOf('a', title: '공고 a', deadline: seoul('2026-12-05', '18:00'));

    setUp(() async {
      clock = now;
      notifier = FakeNotifier();
      store = ApplicationCaseStore(storage: MemoryCaseStorage({'a': caseOf('a', CaseState.saved)}), now: () => clock);
      await store.load();
      service = ReminderService(notifier: notifier, prefs: MemoryReminderPrefs(), clock: () => clock)..attach(store);
    });

    test('저장 목록을 받기 전에는 예약을 건드리지 않고, 받으면 예약', () async {
      await service.load();
      expect(notifier.replaces, 0);
      await service.onSavedList([savedOf(a)]);
      await service.idle;
      expect(notifier.scheduled.length, 2);
    });

    test('상태가 끝나면 취소, 되돌리면 다시 예약', () async {
      await service.onSavedList([savedOf(a)]);
      await store.markApplied('a');
      await service.idle;
      expect(notifier.scheduled, isEmpty);
      await store.undo('a');
      await service.idle;
      expect(notifier.scheduled.length, 2);
      await store.markSkipped('a');
      await service.idle;
      expect(notifier.scheduled, isEmpty);
    });

    test('마감이 지나거나 저장을 취소하면 취소', () async {
      await service.onSavedList([savedOf(a)]);
      clock = DateTime(2026, 12, 6);
      await service.sync();
      expect(notifier.scheduled, isEmpty);
      clock = now;
      await service.sync();
      expect(notifier.scheduled.length, 2);
      await store.forget('a');
      await service.idle;
      expect(notifier.scheduled, isEmpty);
    });

    test('마감 연장, 당김이면 목록을 새로 받을 때 다시 예약', () async {
      await service.onSavedList([savedOf(a)]);
      final moved = summaryOf('a', title: '공고 a', deadline: seoul('2026-12-10', '18:00'));
      await service.onSavedList([savedOf(moved)]);
      expect(notifier.scheduled.map((p) => p.at.day), [8, 10]);
      final earlier = summaryOf('a', title: '공고 a', deadline: seoul('2026-11-30', '18:00'));
      await service.onSavedList([savedOf(earlier)]);
      expect(notifier.scheduled.map((p) => p.at.day), [28, 30]);
    });

    test('남은 할 일이 바뀌면 문구도 다시', () async {
      await service.onSavedList([savedOf(a)]);
      await store.recordTodoLines('a', ['가', '나']);
      await service.idle;
      expect(notifier.scheduled.first.body, '마감 2일 전 · 준비 시작 전');
      await store.startPreparing('a');
      await service.idle;
      String twoDays() => notifier.scheduled.firstWhere((p) => p.body.startsWith('마감 2일 전')).body;
      expect(twoDays(), '마감 2일 전 · 할 일 2개 남음');
      await store.toggleTodo('a', '가');
      await service.idle;
      expect(twoDays(), '마감 2일 전 · 할 일 1개 남음');
    });

    test('준비 중 7일·3일 전: 마지막 할 일을 체크하면 사라지고, 신청함이면 전부 취소', () async {
      final b = summaryOf('a', title: '공고 a', deadline: seoul('2026-12-10', '18:00'));
      await service.onSavedList([savedOf(b)]);
      await store.recordTodoLines('a', ['가', '나']);
      await store.startPreparing('a');
      await store.toggleTodo('a', '가');
      await service.idle;
      expect(notifier.scheduled.map((p) => p.body), [
        '마감 7일 전 · 할 일 1개 남음',
        '마감 3일 전 · 할 일 1개 남음',
        '마감 2일 전 · 할 일 1개 남음',
        '오늘 18:00 마감',
      ]);
      await store.toggleTodo('a', '나');
      await service.idle;
      expect(notifier.scheduled.map((p) => p.body), ['마감 2일 전 · 할 일 완료, 신청 전', '오늘 18:00 마감']);
      await store.toggleTodo('a', '나'); // 다시 풀면 돌아옴
      await service.idle;
      expect(notifier.scheduled.length, 4);
      await store.markApplied('a');
      await service.idle;
      expect(notifier.scheduled, isEmpty);
    });

    test('끔 설정이면 0건, 다시 켜면 예약', () async {
      await service.onSavedList([savedOf(a)]);
      await service.setEnabled(false);
      expect(notifier.scheduled, isEmpty);
      await store.markApplied('a');
      await store.undo('a');
      await service.idle;
      expect(notifier.scheduled, isEmpty);
      await service.setEnabled(true);
      expect(notifier.scheduled.length, 2);
    });

    test('권한이 없으면 0건', () async {
      notifier.allowed = false;
      await service.onSavedList([savedOf(a)]);
      expect(notifier.scheduled, isEmpty);
      expect(service.permissionDenied, isTrue);
      notifier.allowed = true; // 기기 설정에서 허용
      await service.sync();
      expect(notifier.scheduled.length, 2);
      expect(service.permissionDenied, isFalse);
    });

    test('권한은 처음 저장할 때 한 번만 묻고, 거부하면 앱 안 표시만', () async {
      notifier
        ..allowed = false
        ..grantOnRequest = false;
      service.savedLoader = () async => [savedOf(a)];
      await service.load(); // 앱 시작에서는 묻지 않음
      expect(notifier.requests, 0);
      await service.afterSave();
      await service.afterSave();
      expect(notifier.requests, 1);
      expect(notifier.scheduled, isEmpty);
      expect(service.permissionDenied, isTrue);
    });

    // 11/30 팀장: 시스템 권한 창 전에 앱 안 안내 창으로 먼저 묻는다
    test('안내 창에서 나중에: 권한 창을 띄우지 않고 알림을 끔', () async {
      notifier.allowed = false;
      service.confirmAsk = () async => false;
      service.savedLoader = () async => [savedOf(a)];
      await service.afterSave();
      expect(notifier.requests, 0);
      expect(service.enabled, isFalse);
      expect(notifier.scheduled, isEmpty);
    });

    test('안내 창에서 알림 받기: 그다음 권한 창', () async {
      notifier.allowed = false;
      service.confirmAsk = () async => true;
      service.savedLoader = () async => [savedOf(a)];
      await service.afterSave();
      expect(notifier.requests, 1);
      expect(notifier.scheduled.length, 2);
    });

    test('허용하면 첫 저장 직후 예약됨', () async {
      notifier.allowed = false;
      service.savedLoader = () async => [savedOf(a)];
      await service.afterSave();
      expect(notifier.requests, 1);
      expect(notifier.scheduled.length, 2);
    });

    test('같은 계획이면 다시 예약하지 않음', () async {
      await service.onSavedList([savedOf(a)]);
      final n = notifier.replaces;
      await service.sync();
      await service.sync();
      expect(notifier.replaces, n);
    });

    test('저장 직후 예약 확인 알림: 개수와 첫 시각', () async {
      service.savedLoader = () async => [savedOf(a)];
      await service.load();
      await service.afterSave('a');
      expect(notifier.shown.single, (title: '마감 알림 2개 예약', body: '공고 a · 첫 알림 12월 3일(목) 오전 9시', payload: 'a'));
    });

    test('끔·권한 없음·예약 0개면 확인 알림 없음', () async {
      service.savedLoader = () async => [savedOf(summaryOf('a'))]; // 마감 없음
      await service.load();
      await service.afterSave('a');
      expect(notifier.shown, isEmpty);
      service.savedLoader = () async => [savedOf(a)];
      await service.setEnabled(false);
      await service.afterSave('a');
      expect(notifier.shown, isEmpty);
    });

    test('넘긴 공고도 예약하고, 안내 글은 빼고, 지우면 거둠', () async {
      final s = summaryOf('s', title: '넘긴 공고', deadline: dateOnly('2026-12-08'));
      final info = summaryOf('i', title: '안내', deadline: dateOnly('2026-12-08'));
      var shared = [sharedOf(s), sharedOf(info, kind: 'info')];
      service.savedLoader = () async => const [];
      service.sharedLoader = () async => shared;
      await service.load();
      await service.afterShare('s');
      expect(notifier.scheduled.map((p) => (p.title, p.payload)), [('넘긴 공고', ''), ('넘긴 공고', '')]);
      expect(notifier.shown.single.title, '마감 알림 2개 예약');
      expect(notifier.shown.single.payload, '');
      shared = [];
      await service.refresh();
      expect(notifier.scheduled, isEmpty);
    });

    test('고른 때를 바꾸면 기기에 남기고 다시 예약', () async {
      final prefs = MemoryReminderPrefs();
      service = ReminderService(notifier: notifier, prefs: prefs, clock: () => clock)..attach(store);
      await service.load();
      await service.onSavedList([savedOf(a)]);
      expect(notifier.scheduled.map((p) => p.at.day), [3, 5]);
      await service.setTimings({ReminderKind.oneDay});
      expect(prefs.timingsNow, {ReminderKind.oneDay});
      expect(notifier.scheduled.map((p) => p.at.day), [4]);
      final again = ReminderService(notifier: notifier, prefs: prefs, clock: () => clock);
      await again.load();
      expect(again.timings, {ReminderKind.oneDay});
    });
  });
}
