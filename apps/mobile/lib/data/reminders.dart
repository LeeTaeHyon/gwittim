import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/case_view.dart';
import '../ui/format.dart' show shortDay;
import 'application_case.dart';
import 'models.dart';

/// 기기 안 마감 알림 (report-reminder-spec §5.2, D-061, D-084).
///
/// 서버 푸시가 아니라 이 기기가 알림을 예약한다. 진행 중 지원 건(저장·준비 중)과 카톡에서 넘긴 공고(D-084)가 대상이고,
/// 정확한 알람 권한은 쓰지 않아(inexact) 몇 분 늦을 수 있다. 마감 시각을 지어내지 않는다.
/// 언제 알릴지는 내 정보에서 고른다(날짜 단위, D-084). 마감 시각을 모르는 공고가 많아 'N분 전'은 두지 않는다.

/// 알림이 울리는 시각(기기 시간대)
const reminderHour = 9;

/// 마감 시각이 이 시각 이전이면 마감 당일 09:00이 이미 늦으므로 전날 [eveHour]시에 알린다
const earlyDeadlineBefore = '10:00';
const eveHour = 20;

/// 예약하는 최대 건수(앞날부터). 하루 최대 2번이라 60건이면 한 달 치다
const maxScheduled = 60;

enum ReminderKind { start, sevenDays, threeDays, twoDays, oneDay, due, dueEve }

/// 내 정보 '알림 받을 때'에서 고를 수 있는 때(표시 순서). [ReminderKind.dueEve]는 '마감 당일'에 딸려 간다
const reminderChoices = [
  (ReminderKind.start, '신청 시작일'),
  (ReminderKind.sevenDays, '7일 전'),
  (ReminderKind.threeDays, '3일 전'),
  (ReminderKind.twoDays, '2일 전'),
  (ReminderKind.oneDay, '1일 전'),
  (ReminderKind.due, '마감 당일'),
];

/// 처음 고른 때(D-061 그대로). 준비 중이고 할 일이 남은 지원 건의 7일·3일 전(D-072)은 고르지 않아도 알린다
const defaultReminderTimings = {ReminderKind.start, ReminderKind.twoDays, ReminderKind.due};

/// 알림을 만들 지원 건·넘긴 공고 한 건의 자료
class ReminderInput {
  const ReminderInput({
    required this.notice,
    this.applicationStart,
    this.todoLeft,
    this.preparing = false,
    this.shared = false,
  });

  final NoticeSummary notice;

  /// 지원 건에 복사해 둔 신청 시작. 모르면 null
  final DateInfo? applicationStart;

  /// 남은 할 일 수. 상세 분석이 없으면 null
  final int? todoLeft;

  /// 지금 상태가 준비 중인가(D-072: 준비 중이면서 할 일이 남았으면 마감 7일·3일 전도 알림)
  final bool preparing;

  /// 카톡에서 넘긴 공고인가(D-084). 공용 공고 id로 열 수 없어 누르면 저장함으로 간다
  final bool shared;
}

/// 예약할 알림 한 건. [payload]는 한 공고면 공고 id, 묶음이면 '' (누르면 저장함으로).
class PlannedReminder {
  const PlannedReminder({required this.at, required this.title, required this.body, required this.payload});

  final DateTime at;
  final String title;
  final String body;
  final String payload;

  @override
  bool operator ==(Object other) =>
      other is PlannedReminder &&
      other.at == at &&
      other.title == title &&
      other.body == body &&
      other.payload == payload;

  @override
  int get hashCode => Object.hash(at, title, body, payload);

  @override
  String toString() => 'PlannedReminder($at, $title, $body)';
}

class _Event {
  const _Event(this.at, this.kind, this.input);

  final DateTime at;
  final ReminderKind kind;
  final ReminderInput input;
}

DateTime _on(DateInfo d, int dayOffset, int hour) => DateTime(d.day.year, d.day.month, d.day.day + dayOffset, hour);

const _kindLabel = {
  ReminderKind.start: '오늘 신청 시작',
  ReminderKind.sevenDays: '마감 7일 전',
  ReminderKind.threeDays: '마감 3일 전',
  ReminderKind.twoDays: '마감 2일 전',
  ReminderKind.oneDay: '마감 1일 전',
  ReminderKind.due: '오늘 마감',
  ReminderKind.dueEve: '내일 마감',
};

/// 지금 예약해야 할 알림 전체. 진행 중인 지원 건·넘긴 공고만 [inputs]로 넘긴다(끝난 건·지난 마감은 호출하는 쪽이 거른다).
///
/// | 언제 | 시각 | 문구 |
/// | 신청 시작 당일 | 09:00 | 오늘 신청 시작 |
/// | 마감 7일 전 | 09:00 | 마감 7일 전 · 할 일 N개 남음 |
/// | 마감 3일 전 | 09:00 | 마감 3일 전 · 할 일 N개 남음 |
/// | 마감 2일 전 | 09:00 | 마감 2일 전 · 준비 단계 문구([_stageText]) |
/// | 마감 1일 전 | 09:00 | 마감 1일 전 · 준비 단계 문구 |
/// | 마감 당일 | 09:00(마감 시각이 10:00 이전이면 전날 20:00) | 오늘 18:00 마감 / 오늘 마감 |
///
/// [timings]에 든 때만 알린다(D-084). 준비 중이고 할 일이 남은 지원 건은 고르지 않아도 7일·3일 전에 알린다(D-072).
/// 같은 시각이면 한 알림으로 묶는다. 시각이 하루 두 개(09:00·20:00)뿐이라 하루 최대 2번이다.
List<PlannedReminder> planReminders(
  Iterable<ReminderInput> inputs,
  DateTime now, {
  Set<ReminderKind> timings = defaultReminderTimings,
}) => _merged(_events(inputs, now, timings));

List<_Event> _events(Iterable<ReminderInput> inputs, DateTime now, Set<ReminderKind> timings) {
  final events = <_Event>[];
  for (final input in inputs) {
    final start = input.applicationStart;
    if (start != null && timings.contains(ReminderKind.start)) {
      events.add(_Event(_on(start, 0, reminderHour), ReminderKind.start, input));
    }
    final deadline = input.notice.applicationDeadline;
    if (deadline != null && !deadlinePassed(deadline, now)) {
      final todoPrep = input.preparing && (input.todoLeft ?? 0) > 0;
      if (todoPrep || timings.contains(ReminderKind.sevenDays)) {
        events.add(_Event(_on(deadline, -7, reminderHour), ReminderKind.sevenDays, input));
      }
      if (todoPrep || timings.contains(ReminderKind.threeDays)) {
        events.add(_Event(_on(deadline, -3, reminderHour), ReminderKind.threeDays, input));
      }
      if (timings.contains(ReminderKind.twoDays)) {
        events.add(_Event(_on(deadline, -2, reminderHour), ReminderKind.twoDays, input));
      }
      if (timings.contains(ReminderKind.oneDay)) {
        events.add(_Event(_on(deadline, -1, reminderHour), ReminderKind.oneDay, input));
      }
      if (timings.contains(ReminderKind.due)) {
        final early = deadline.hasTime && deadline.time!.compareTo(earlyDeadlineBefore) < 0;
        events.add(
          early
              ? _Event(_on(deadline, -1, eveHour), ReminderKind.dueEve, input)
              : _Event(_on(deadline, 0, reminderHour), ReminderKind.due, input),
        );
      }
    }
  }
  return [
    for (final e in events)
      if (e.at.isAfter(now)) e,
  ];
}

/// 한 공고([noticeId])에 예약될 알림 시각들(앞날부터). 예약 확인 알림 문구에 쓴다
List<DateTime> reminderTimesFor(
  Iterable<ReminderInput> inputs,
  String noticeId,
  DateTime now, {
  Set<ReminderKind> timings = defaultReminderTimings,
}) {
  final mine = [
    for (final i in inputs)
      if (i.notice.noticeId == noticeId) i,
  ];
  return {for (final e in _events(mine, now, timings)) e.at}.toList()..sort();
}

/// 예약 확인 알림 본문의 시각: '12월 16일(수) 오전 9시'
String reminderTimeText(DateTime at) {
  final half = at.hour < 12 ? '오전' : '오후';
  final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
  return '${shortDay(at)} $half $hour시';
}

List<PlannedReminder> _merged(List<_Event> events) {
  final byTime = <DateTime, List<_Event>>{};
  for (final e in events) {
    (byTime[e.at] ??= []).add(e);
  }
  final times = byTime.keys.toList()..sort();
  final out = <PlannedReminder>[];
  for (final at in times.take(maxScheduled)) {
    out.add(_merge(at, byTime[at]!));
  }
  return out;
}

/// 마감 N일 전 알림 뒤에 붙는 준비 단계 문구(D-072). 사용자가 직접 누른 기록(상태·할 일 체크)만 옮긴다.
/// 할 일 목록이 없는 공고(상세 분석 없음)는 붙이지 않는다.
///
/// | 저장만 함 | 준비 시작 전 |
/// | 준비 중, 할 일 남음 | 할 일 N개 남음 |
/// | 준비 중, 할 일 다 체크 | 할 일 완료, 신청 전 |
String? _stageText(ReminderInput input) {
  final left = input.todoLeft;
  if (left == null) return null;
  if (!input.preparing) return '준비 시작 전';
  return left > 0 ? '할 일 $left개 남음' : '할 일 완료, 신청 전';
}

String _body(_Event e) => switch (e.kind) {
  ReminderKind.start => '오늘 신청 시작',
  ReminderKind.sevenDays || ReminderKind.threeDays || ReminderKind.twoDays || ReminderKind.oneDay => [
    _kindLabel[e.kind]!,
    ?_stageText(e.input),
  ].join(' · '),
  // 마감 문구는 앱 안 남은 날 문구와 같은 함수(care-loop-impl-spec §3.3). 울리는 시각 기준으로 만든다
  ReminderKind.due || ReminderKind.dueEve => remainingText(e.input.notice, e.at),
};

PlannedReminder _merge(DateTime at, List<_Event> group) {
  // 같은 공고의 여러 사건(예: 신청 시작과 마감 2일 전이 같은 날)은 한 줄로
  final byNotice = <String, List<_Event>>{};
  for (final e in group) {
    (byNotice[e.input.notice.noticeId] ??= []).add(e);
  }
  final ids = byNotice.keys.toList()..sort((a, b) => byNotice[a]!.first.input.notice.title.compareTo(byNotice[b]!.first.input.notice.title));
  if (ids.length == 1) {
    final events = byNotice[ids.first]!..sort((a, b) => a.kind.index.compareTo(b.kind.index));
    return PlannedReminder(
      at: at,
      title: events.first.input.notice.title,
      body: events.map(_body).join(' · '),
      payload: events.first.input.shared ? '' : ids.first,
    );
  }
  // 묶음: 같은 종류면 제목에 종류를, 섞이면 종류별 건수를 본문에
  final kinds = <ReminderKind, int>{};
  for (final id in ids) {
    for (final k in {for (final e in byNotice[id]!) e.kind}) {
      kinds[k] = (kinds[k] ?? 0) + 1;
    }
  }
  final titles = [for (final id in ids) byNotice[id]!.first.input.notice.title];
  final sameKind = kinds.length == 1;
  final shown = titles.take(2).join(' · ');
  return PlannedReminder(
    at: at,
    title: '저장한 공고 ${ids.length}건${sameKind ? ' ${_kindLabel[kinds.keys.first]}' : ''}',
    body: sameKind
        ? (titles.length > 2 ? '$shown 외 ${titles.length - 2}건' : shown)
        : [
            for (final k in ReminderKind.values)
              if (kinds[k] case final n?) '${_kindLabel[k]} $n건',
          ].join(' · '),
    payload: '',
  );
}

/// 기기 알림 예약기. 실제 구현은 flutter_local_notifications(local_notifier.dart), 시험은 가짜.
abstract class ReminderNotifier {
  /// 알림 표시 권한이 있는가. 권한을 물어볼 수 없는 기기는 true
  Future<bool> notificationsAllowed();

  /// 권한을 묻는다(Android 13+ 시스템 창). 허용하면 true
  Future<bool> requestPermission();

  /// 예약을 모두 지우고 [plan]대로 다시 예약한다. 빈 목록이면 모두 지우기만
  Future<void> replaceAll(List<PlannedReminder> plan);

  /// 지금 바로 알림 하나를 띄운다(예약 확인 알림, D-084)
  Future<void> showNow({required String title, required String body, required String payload});

  /// 알림을 눌렀을 때의 payload(공고 id, 묶음이면 '')
  Stream<String> get taps;

  /// 알림을 눌러 앱이 새로 열렸으면 그 payload. 아니면 null
  Future<String?> launchPayload();
}

/// 알림 켬·끔, 고른 때, 권한을 물었는지 기록하는 곳(기기 저장)
abstract class ReminderPrefs {
  Future<bool> enabled();
  Future<void> setEnabled(bool value);
  Future<bool> asked();
  Future<void> setAsked();

  /// 고른 때(D-084). 기록이 없거나 비었으면 [defaultReminderTimings]
  Future<Set<ReminderKind>> timings();
  Future<void> setTimings(Set<ReminderKind> value);

  /// 알림을 끈 넘긴 공고의 notice_id(결과 화면 '이 공고 알림 끄기'). 기기에만 둔다
  Future<Set<String>> mutedShared();
  Future<void> setMutedShared(Set<String> value);
}

Set<ReminderKind> _timingsFrom(List<String>? names) {
  if (names == null) return defaultReminderTimings;
  final choosable = {for (final (k, _) in reminderChoices) k.name: k};
  final out = {for (final n in names) ?choosable[n]};
  return out.isEmpty ? defaultReminderTimings : out;
}

class PrefsReminderPrefs implements ReminderPrefs {
  static const enabledKey = 'reminder_enabled';
  static const askedKey = 'reminder_asked';
  static const timingsKey = 'reminder_timings';
  static const mutedSharedKey = 'reminder_muted_shared';

  @override
  Future<Set<String>> mutedShared() async =>
      {...?(await SharedPreferences.getInstance()).getStringList(mutedSharedKey)};

  @override
  Future<void> setMutedShared(Set<String> value) async =>
      (await SharedPreferences.getInstance()).setStringList(mutedSharedKey, value.toList()..sort());

  @override
  Future<Set<ReminderKind>> timings() async =>
      _timingsFrom((await SharedPreferences.getInstance()).getStringList(timingsKey));

  @override
  Future<void> setTimings(Set<ReminderKind> value) async =>
      (await SharedPreferences.getInstance()).setStringList(timingsKey, [for (final k in value) k.name]);

  @override
  Future<bool> enabled() async => (await SharedPreferences.getInstance()).getBool(enabledKey) ?? true;

  @override
  Future<void> setEnabled(bool value) async => (await SharedPreferences.getInstance()).setBool(enabledKey, value);

  @override
  Future<bool> asked() async => (await SharedPreferences.getInstance()).getBool(askedKey) ?? false;

  @override
  Future<void> setAsked() async => (await SharedPreferences.getInstance()).setBool(askedKey, true);
}

class MemoryReminderPrefs implements ReminderPrefs {
  MemoryReminderPrefs({
    this.enabledNow = true,
    this.askedNow = false,
    this.timingsNow = defaultReminderTimings,
    Set<String>? mutedNow,
  }) : mutedNow = mutedNow ?? {};

  bool enabledNow;
  bool askedNow;
  Set<ReminderKind> timingsNow;
  Set<String> mutedNow;

  @override
  Future<Set<String>> mutedShared() async => {...mutedNow};

  @override
  Future<void> setMutedShared(Set<String> value) async => mutedNow = {...value};

  @override
  Future<Set<ReminderKind>> timings() async => timingsNow;

  @override
  Future<void> setTimings(Set<ReminderKind> value) async => timingsNow = value;

  @override
  Future<bool> enabled() async => enabledNow;

  @override
  Future<void> setEnabled(bool value) async => enabledNow = value;

  @override
  Future<bool> asked() async => askedNow;

  @override
  Future<void> setAsked() async => askedNow = true;
}

/// 넘긴 공고 결과 화면의 마감 알림 줄 상태(shared-reminder-line-1206-spec §3.2)
class ReminderLine {
  const ReminderLine({
    this.times = const [],
    this.muted = false,
    this.overlapsSaved = false,
    this.enabled = true,
    this.permissionDenied = false,
    this.known = true,
  });

  /// 실제로 예약되는(예약 상한 안) 이 공고 알림 시각, 앞날부터. 끈 공고는 계산하지 않아 빈 목록
  final List<DateTime> times;

  /// 이 공고만 끔
  final bool muted;

  /// 끝나지 않은 저장 공고와 같은 공고. 알림은 저장 목록 쪽으로 가므로 넘긴 공고 끔으로 거둘 수 없다
  final bool overlapsSaved;
  final bool enabled;
  final bool permissionDenied;

  /// 저장 목록을 받기 전이면 false(예약기도 아직 예약하지 않음)
  final bool known;
}

/// 지원 건·저장 목록이 바뀔 때마다 알림 예약을 다시 맞춘다 (report-reminder-spec §5.2).
///
/// 다시 맞추는 때: 앱을 열 때, 저장 목록을 새로 받을 때(마감 변경), 지원 건 상태·할 일이 바뀔 때, 켬·끔·고른 때를 바꿀 때,
/// 공고를 넘기거나 지울 때(D-084).
/// 끔이거나 권한이 없으면 예약은 0건이다. 권한은 처음 저장하거나 넘길 때 한 번 묻는다(앱 첫 실행이 아니다).
/// 저장·넘김 직후에는 그 공고에 예약한 알림 수와 첫 시각을 바로 알림 하나로 보인다(예약 확인 알림, D-084).
class ReminderService extends ChangeNotifier {
  ReminderService({required this.notifier, ReminderPrefs? prefs, DateTime Function()? clock})
    : prefs = prefs ?? PrefsReminderPrefs(),
      _clock = clock ?? DateTime.now;

  final ReminderNotifier notifier;
  final ReminderPrefs prefs;
  final DateTime Function() _clock;

  /// 시스템 권한 창 전에 앱 안에서 먼저 묻는 창(11/30 팀장: 권한 창이 대뜸 뜨지 않게). '알림 받기'면 true.
  /// 없으면(시험 등) 바로 권한을 묻는다.
  Future<bool> Function()? confirmAsk;

  bool _enabled = true;
  Set<ReminderKind> _timings = defaultReminderTimings;
  bool _denied = false;
  bool _disposed = false;
  List<SavedEntry> _saved = const [];
  List<SharedNoticeItem> _shared = const [];

  /// 알림을 끈 넘긴 공고(notice_id). load()에서 기기 기록을 읽는다
  Set<String> _muted = {};

  /// 저장 목록을 한 번이라도 받았는가. 받기 전에는 예약을 건드리지 않는다(앱을 막 열어 목록이 비어 있을 때 기존 예약을 지우지 않게)
  bool _savedKnown = false;
  ApplicationCaseStore? _cases;
  Future<void> _chain = Future.value();
  String? _lastSignature;

  /// 저장 목록을 새로 받는 함수(저장 직후·앱을 열 때 쓴다). GwittimApp이 넣는다.
  Future<List<SavedEntry>> Function()? savedLoader;

  /// 넘긴 공고 목록을 새로 받는 함수(D-084). 로그인 서버가 아니면 없다.
  Future<List<SharedNoticeItem>> Function()? sharedLoader;

  /// 마감 알림 켬. 기본 켬(권한이 없으면 예약은 0건)
  bool get enabled => _enabled;

  /// 알림 받을 때(내 정보, D-084)
  Set<ReminderKind> get timings => _timings;

  /// 마지막 확인에서 기기 알림 권한이 없었는가(내 정보 줄 안내용)
  bool get permissionDenied => _denied;

  /// 알림 누름
  Stream<String> get taps => notifier.taps;
  Future<String?> launchPayload() => notifier.launchPayload();

  /// 앞서 시작한 예약 작업이 모두 끝날 때까지(테스트용)
  Future<void> get idle => _chain;

  /// 기기 설정을 읽고 처음 한 번 맞춘다.
  Future<void> load() async {
    try {
      _enabled = await prefs.enabled();
    } catch (_) {
      _enabled = true;
    }
    try {
      _timings = await prefs.timings();
    } catch (_) {
      _timings = defaultReminderTimings;
    }
    try {
      _muted = await prefs.mutedShared();
    } catch (_) {
      _muted = {};
    }
    _notify();
    await _schedule();
  }

  /// 시연 초기화(booth-kiosk-build-1218-spec §5): 예약을 모두 거두고 기본 설정(켬·기본 시점)으로 돌아간다.
  /// 기기 기록은 부른 쪽이 지운다. 다음 로그인에서 목록을 받을 때까지 예약을 건드리지 않는다.
  Future<void> resetForDemo() async {
    _enabled = true;
    _timings = defaultReminderTimings;
    _muted = {};
    _saved = const [];
    _shared = const [];
    _savedKnown = false;
    _lastSignature = null;
    await _chain;
    try {
      await notifier.replaceAll(const []);
    } catch (_) {
      // 거두지 못해도 초기화는 이어 간다
    }
    _notify();
  }

  /// 지원 건 기록이 바뀔 때마다 다시 맞춘다.
  void attach(ApplicationCaseStore cases) {
    _cases?.removeListener(_onCases);
    _cases = cases..addListener(_onCases);
  }

  void _onCases() => _schedule();

  @override
  void dispose() {
    _disposed = true;
    _cases?.removeListener(_onCases);
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// 저장 목록을 새로 받았을 때(CaseTrackingRepository.listSaved)
  Future<void> onSavedList(List<SavedEntry> saved) async {
    _saved = saved;
    _savedKnown = true;
    await _schedule();
    // 목록을 받기 전에 연 결과 화면의 알림 줄이 다시 계산되게 알린다
    _notify();
  }

  /// 저장 목록·넘긴 공고 목록을 다시 받아 맞춘다(앱을 열 때, 저장·넘김·지움 직후). 받지 못하면 지금 목록으로
  Future<void> refresh() async {
    final load = savedLoader;
    if (load != null) {
      try {
        _saved = await load();
        _savedKnown = true;
      } catch (_) {
        // 목록을 못 받으면 마지막으로 받은 목록으로 맞춘다
      }
    }
    final loadShared = sharedLoader;
    if (loadShared != null) {
      try {
        _shared = await loadShared();
        await _pruneMuted();
      } catch (_) {
        // 넘긴 공고를 못 받으면 마지막으로 받은 목록으로
      }
    }
    await _schedule();
    // 목록 반영·예약 계산이 끝났음을 알린다(결과 화면 알림 줄이 다시 계산)
    _notify();
  }

  /// 넘긴 공고 목록에 없는 끔 기록(지운 공고·본문을 고친 예전 공고)을 지운다
  Future<void> _pruneMuted() async {
    final live = {for (final i in _shared) i.notice.summary.noticeId};
    final kept = _muted.intersection(live);
    if (kept.length == _muted.length) return;
    _muted = kept;
    try {
      await prefs.setMutedShared(_muted);
    } catch (_) {
      // 기기 저장을 못 써도 이번 실행에는 따른다
    }
  }

  /// 결과 화면 '이 공고 알림 끄기'·'다시 켜기'. 기기 기록을 먼저 쓰고(실패하면 예외, 화면은 원래대로) 예약을 다시 맞춘다
  Future<void> setSharedMuted(String noticeId, bool muted) async {
    final next = {..._muted};
    muted ? next.add(noticeId) : next.remove(noticeId);
    await prefs.setMutedShared(next);
    _muted = next;
    _notify();
    await _schedule();
  }

  /// 본문 고치기(D-091)로 넘긴 공고가 새 항목이 되면 끔을 새 notice_id로 옮긴다
  Future<void> moveSharedMute(String fromNoticeId, String toNoticeId) async {
    if (!_muted.contains(fromNoticeId)) return;
    final next = {..._muted}
      ..remove(fromNoticeId)
      ..add(toNoticeId);
    try {
      await prefs.setMutedShared(next);
    } catch (_) {
      // 기기 저장을 못 써도 이번 실행에는 따른다
    }
    _muted = next;
    _notify();
  }

  /// 넘긴 공고 결과 화면의 알림 줄(shared-reminder-line-1206-spec §3.2). [item]을 직접 받아,
  /// 예약기가 가진 넘긴 공고 목록이 아직 옛것이어도 이 공고는 넣고 계산한다.
  /// 건수·첫 시각은 최종 예약 계획(전체 공고를 합쳐 앞의 [maxScheduled]개)에 든 시각만 센다.
  Future<ReminderLine> lineFor(SharedNoticeItem item) async {
    await _chain;
    final id = item.notice.summary.noticeId;
    final muted = _muted.contains(id);
    final base = ReminderLine(muted: muted, enabled: _enabled, permissionDenied: _denied, known: _savedKnown);
    if (!_savedKnown) return base;
    final now = _clock();
    final inputs = await _inputs(now);
    final savedIds = {
      for (final i in inputs)
        if (!i.shared) i.notice.noticeId,
    };
    if (savedIds.contains(id)) {
      return ReminderLine(muted: muted, overlapsSaved: true, enabled: _enabled, permissionDenied: _denied);
    }
    if (muted || item.isInfo) return base;
    final mineInput = ReminderInput(notice: item.notice.summary, applicationStart: item.notice.applicationStart, shared: true);
    final all = [
      for (final i in inputs)
        if (i.notice.noticeId != id) i,
      mineInput,
    ];
    final planned = {for (final p in planReminders(all, now, timings: _timings)) p.at};
    final times = [
      for (final t in reminderTimesFor([mineInput], id, now, timings: _timings))
        if (planned.contains(t)) t,
    ];
    return ReminderLine(times: times, enabled: _enabled, permissionDenied: _denied);
  }

  /// 지금 목록 그대로 다시 맞춘다(앱이 앞으로 나왔을 때 등)
  Future<void> sync() => _schedule();

  /// 공고를 저장한 직후: 처음이면 권한을 한 번 묻고, 목록을 다시 받아 맞춘 뒤 예약 확인 알림을 띄운다.
  /// 거부하면 앱 안 표시만 남는다.
  Future<void> afterSave([String? noticeId]) async {
    if (_enabled) await _askOnce();
    await refresh();
    if (noticeId != null) await _confirm(noticeId);
  }

  /// 카톡 글을 넘긴 직후(D-084): 저장과 같이 처음이면 권한을 묻고, 맞춘 뒤 예약 확인 알림을 띄운다.
  /// [noticeId]는 넘긴 공고의 notice_id.
  Future<void> afterShare(String noticeId) => afterSave(noticeId);

  /// 그 공고에 예약한 알림이 있으면 '마감 알림 N개 예약'을 바로 띄운다. 끔·권한 없음·예약 0개면 띄우지 않는다.
  Future<void> _confirm(String noticeId) async {
    await _chain;
    if (!_enabled || _denied) return;
    try {
      final inputs = await _inputs(_clock());
      final mine = [
        for (final i in inputs)
          if (i.notice.noticeId == noticeId) i,
      ];
      if (mine.isEmpty) return;
      final times = reminderTimesFor(mine, noticeId, _clock(), timings: _timings);
      if (times.isEmpty) return;
      await notifier.showNow(
        title: '마감 알림 ${times.length}개 예약',
        body: '${mine.first.notice.title} · 첫 알림 ${reminderTimeText(times.first)}',
        payload: mine.first.shared ? '' : noticeId,
      );
    } catch (_) {
      // 확인 알림을 못 띄워도 예약은 그대로
    }
  }

  Future<void> _askOnce() async {
    try {
      if (await prefs.asked()) return;
      await prefs.setAsked();
      if (await notifier.notificationsAllowed()) return;
      // 앱 안 안내 창에서 '나중에'를 고르면 권한 창을 띄우지 않고 알림을 끈다(내 정보에서 켜면 그때 권한을 묻는다)
      final confirm = confirmAsk;
      if (confirm != null && !await confirm()) {
        _enabled = false;
        await prefs.setEnabled(false);
        _notify();
        return;
      }
      _denied = !await notifier.requestPermission();
      _notify();
    } catch (_) {
      // 권한 창을 못 띄워도 앱은 그대로 쓴다
    }
  }

  /// 내 정보의 켬·끔. 켤 때 권한이 없으면 권한을 묻는다. 끄면 예약을 모두 지운다.
  Future<void> setEnabled(bool value) async {
    _enabled = value;
    try {
      await prefs.setEnabled(value);
    } catch (_) {
      // 기기 저장을 못 써도 이번 실행에는 따른다
    }
    if (value) {
      try {
        await prefs.setAsked();
        if (!await notifier.notificationsAllowed()) _denied = !await notifier.requestPermission();
      } catch (_) {
        // 권한 창을 못 띄움
      }
    }
    _notify();
    await _schedule();
  }

  /// 내 정보 '알림 받을 때'(D-084). 비우면 처음 값으로 돌린다(화면은 마지막 하나를 끄지 못하게 한다).
  Future<void> setTimings(Set<ReminderKind> value) async {
    _timings = value.isEmpty ? defaultReminderTimings : Set.unmodifiable(value);
    try {
      await prefs.setTimings(_timings);
    } catch (_) {
      // 기기 저장을 못 써도 이번 실행에는 따른다
    }
    _notify();
    await _schedule();
  }

  Future<void> _schedule() => _chain = _chain.then((_) => _apply()).catchError((Object _) {});

  /// 알림을 만들 지원 건·넘긴 공고. 끝난 지원 건과 안내 글(D-068)은 뺀다
  Future<List<ReminderInput>> _inputs(DateTime now) async {
    final cases = _cases;
    await cases?.load();
    final inputs = <ReminderInput>[];
    if (cases != null) {
      for (final e in _saved) {
        final kase = cases[e.notice.noticeId];
        if (kase == null) continue;
        final state = effectiveState(kase, e.notice, now);
        if (isEnded(state)) continue;
        inputs.add(
          ReminderInput(
            notice: e.notice,
            applicationStart: kase.applicationStart,
            todoLeft: cases.todoRemaining(e.notice.noticeId),
            preparing: state == CaseState.preparing,
          ),
        );
      }
    }
    final savedIds = {for (final i in inputs) i.notice.noticeId};
    for (final item in _shared) {
      final id = item.notice.summary.noticeId;
      // 결과 화면에서 이 공고만 끈 넘긴 공고는 뺀다(저장 목록과 겹치면 위의 저장 공고 입력이 쓰인다)
      if (item.isInfo || savedIds.contains(id) || _muted.contains(id)) continue;
      inputs.add(
        ReminderInput(notice: item.notice.summary, applicationStart: item.notice.applicationStart, shared: true),
      );
    }
    return inputs;
  }

  Future<void> _apply() async {
    if (!_enabled) {
      if (_lastSignature != 'off') await notifier.replaceAll(const []);
      _lastSignature = 'off';
      return;
    }
    final allowed = await notifier.notificationsAllowed();
    if (_denied == allowed) {
      _denied = !allowed;
      _notify();
    }
    if (!allowed) {
      if (_lastSignature != 'denied') await notifier.replaceAll(const []);
      _lastSignature = 'denied';
      return;
    }
    if (!_savedKnown) return;
    final now = _clock();
    final plan = planReminders(await _inputs(now), now, timings: _timings);
    final signature = plan.map((p) => '${p.at.toIso8601String()}|${p.title}|${p.body}|${p.payload}').join('\n');
    if (signature == _lastSignature) return;
    await notifier.replaceAll(plan);
    _lastSignature = signature;
  }
}

/// 화면이 알림 예약기를 찾는 곳(내 정보 켬·끔 줄, 알림 누름 처리). 없으면(샘플·시험) 알림 기능이 없다.
class ReminderScope extends InheritedNotifier<ReminderService> {
  const ReminderScope({super.key, required ReminderService super.notifier, required super.child});

  static ReminderService? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReminderScope>()?.notifier;

  static ReminderService? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ReminderScope>()?.notifier;
}
