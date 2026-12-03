// 상세에서 저장·저장 취소할 때 '내 지원' 카드가 생기거나 사라져도 보던 줄이 밀리지 않는가
// (usability-round1-loop-spec 작업 B)
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/shell_nav.dart';
import 'package:gwittim/ui/theme.dart';

import 'case_fakes.dart';

final today = DateTime(2026, 11, 24, 12);

const _long =
    '이 공모전은 재학생과 휴학생 모두 참여할 수 있으며, 팀 단위로 지원합니다. 제출물은 기획서와 시연 영상이며, '
    '1차 서류 심사 뒤 2차 발표 심사를 거칩니다. 시상은 대상·최우수상·우수상으로 나뉘고, 수상팀에는 상금과 상장을 줍니다. '
    '자세한 제출 양식과 유의 사항은 원문 첨부 파일을 확인해 주십시오.';

// 화면 밖(캐시 영역)으로 밀려나도 위치를 잴 수 있게 skipOffstage를 끈다
final _ref = find.byWidgetPredicate(
  (w) => w is Text && (w.data ?? w.textSpan?.toPlainText()) == '지원 전 체크리스트',
  skipOffstage: false,
);
final _vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);

/// 판정을 [eligibility]가 끝날 때까지 늦게 주는 저장소(자리표시 상태)
class _LateEligRepo extends FakeCaseRepository {
  _LateEligRepo({required this.eligibility, super.saved, super.notices});

  final Completer<Recommendation?> eligibility;

  @override
  Future<Recommendation?> getEligibility(String noticeId) => eligibility.future;
}

Future<ApplicationCaseStore> _pump(
  WidgetTester tester, {
  required bool saved,
  required Size size,
  required double scale,
  bool shell = false,
  bool firstSaveDialog = false,
  Completer<Recommendation?>? lateElig,
  bool seenDeadlineChange = false,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final a = summaryOf('a', deadline: seoul('2026-12-01', '10:00'), title: '2026 대학생 아이디어 공모전 참가팀 모집');
  final base = noticeOf(a, description: _long);
  // 저장 취소로 카드가 빠져도 스크롤 끝에 닿지 않게 아래에 관련 공고를 둔다
  final notice = Notice(
    summary: base.summary,
    description: base.description,
    applicationStart: null,
    activityPeriod: null,
    eligibility: base.eligibility,
    lastVerifiedAt: null,
    relatedNotices: [for (var i = 1; i <= 8; i++) (noticeId: 'r$i', title: '관련 공고 $i')],
  );
  // seenDeadlineChange: 저장한 뒤 마감이 바뀌었고, 그 바뀐 마감을 지난번에 이미 확인함(변경 배너 숨김)
  final savedList = !saved
      ? const <SavedEntry>[]
      : [seenDeadlineChange ? savedOf(a, snapshot: seoul('2026-11-28', '10:00'), sameSnapshot: false) : savedOf(a)];
  final repo = lateElig == null
      ? FakeCaseRepository(saved: savedList, notices: {'a': notice})
      : _LateEligRepo(eligibility: lateElig, saved: savedList, notices: {'a': notice});
  final navKey = GlobalKey<NavigatorState>();
  final store = ApplicationCaseStore(
    storage: MemoryCaseStorage(
      saved
          ? {
              'a': caseOf(
                'a',
                CaseState.saved,
                seenDeadline: seenDeadlineChange ? deadlineKey(a.applicationDeadline) : null,
              ),
            }
          : const {},
    ),
    now: () => today,
  );
  await store.load();
  Widget home = ReportScreen(
    repository: CaseTrackingRepository(
      repo,
      store,
      // 첫 저장 알림 안내 창(#214)처럼 저장 직후 화면 위에 창이 뜨는 경우
      afterSave: firstSaveDialog
          ? (_) => showDialog<void>(
              context: navKey.currentContext!,
              builder: (_) => const AlertDialog(content: Text('마감 알림을 받을까요')),
            )
          : null,
    ),
    noticeId: 'a',
    openUrl: (_) async => true,
    today: today,
  );
  if (shell) {
    home = ShellNavScope(nav: ShellNav()..attach(showCalendarFor: (_) {}, isRoot: () => true), child: home);
  }
  await tester.pumpWidget(
    ApplicationCaseScope(
      notifier: store,
      child: MaterialApp(theme: gwittimTheme(), navigatorKey: navKey, home: home),
    ),
  );
  if (lateElig == null) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(seconds: 2)); // 자리표시가 보일 때까지(판정은 아직)
  }
  return store;
}

ScrollPosition _position(WidgetTester tester) => tester.state<ScrollableState>(_vertical.first).position;

/// 기준 줄이 화면 위쪽(y=[top])에 오도록 스크롤한다
Future<void> _scrollRefTo(WidgetTester tester, double top, {bool settle = true}) async {
  // 아래 칸들이 처음 보일 때 높이가 정해지므로(지연 배치·등장 효과) 몇 번 나눠 맞춘다
  for (var i = 0; i < 10; i++) {
    if (_ref.hitTestable().evaluate().isEmpty) await tester.scrollUntilVisible(_ref, 100, scrollable: _vertical.first);
    final position = _position(tester);
    final dy = tester.getTopLeft(_ref).dy - top;
    if (dy.abs() < 1) return;
    position.jumpTo((position.pixels + dy.clamp(-200, 200)).clamp(0, position.maxScrollExtent));
    await _settle(tester, settle);
  }
  fail('기준 줄을 y=$top에 맞추지 못함: ${tester.getTopLeft(_ref).dy}');
}

/// 자리표시처럼 계속 움직이는 화면은 끝까지 기다리지 않고 0.5초만 보낸다
Future<void> _settle(WidgetTester tester, bool settle) =>
    settle ? tester.pumpAndSettle() : tester.pump(const Duration(milliseconds: 500));

/// [action](저장 단추 누르기·판정 도착)을 하고, 바로 다음 프레임부터 끝날 때까지 매 프레임 기준 줄 y의 가장 큰 변화를 잰다.
/// [onFrame]은 프레임마다 불린다(측정 중에 뜨는 알림 확인 등).
Future<double> _track(
  WidgetTester tester,
  FutureOr<void> Function() action, {
  bool settle = true,
  void Function()? onFrame,
}) async {
  final before = tester.getTopLeft(_ref).dy;
  var worst = 0.0;
  await action();
  for (var i = 0; i < 60; i++) {
    await tester.pump(i == 0 ? Duration.zero : const Duration(milliseconds: 16));
    onFrame?.call();
    final d = (tester.getTopLeft(_ref).dy - before).abs();
    if (d > worst) worst = d;
  }
  await _settle(tester, settle);
  final d = (tester.getTopLeft(_ref).dy - before).abs();
  return d > worst ? d : worst;
}

Future<double> _tapAndTrack(WidgetTester tester, String tooltip, {bool settle = true}) =>
    _track(tester, () => tester.tap(find.byTooltip(tooltip)), settle: settle);

bool _caseCardVisible(WidgetTester tester) {
  final head = find.text('내 지원');
  if (head.evaluate().isEmpty) return false;
  final y = tester.getTopLeft(head).dy;
  final viewport = tester.getRect(_vertical.first);
  return y >= viewport.top && y < viewport.bottom;
}

void main() {
  for (final width in [360.0, 411.0]) {
    for (final scale in [1.0, 1.3]) {
      final size = Size(width, 740);
      group('${width.toInt()} 폭·글자 $scale배', () {
        testWidgets('저장: 카드가 보이는 영역 위에 생겨도 기준 줄 y 변화 1px 이하', (tester) async {
          final store = await _pump(tester, saved: false, size: size, scale: scale);
          await _scrollRefTo(tester, 140);
          expect(_position(tester).pixels, greaterThan(0));
          expect(find.text('내 지원'), findsNothing);
          final moved = await _tapAndTrack(tester, '저장');
          expect(store['a'], isNotNull, reason: '저장으로 지원 건이 생김');
          expect(moved, lessThanOrEqualTo(1), reason: '기준 줄이 ${moved}px 움직임');
          // 위로 올리면 카드가 있다
          await tester.drag(_vertical.first, const Offset(0, 3000));
          await tester.pumpAndSettle();
          expect(_caseCardVisible(tester), isTrue);
        });

        testWidgets('저장 취소: 카드가 보이는 영역 위에서 사라져도 기준 줄 y 변화 1px 이하', (tester) async {
          final store = await _pump(tester, saved: true, size: size, scale: scale);
          await _scrollRefTo(tester, 140);
          expect(_caseCardVisible(tester), isFalse);
          final moved = await _tapAndTrack(tester, '저장 취소');
          expect(store['a'], isNull, reason: '저장 취소로 지원 건이 사라짐');
          expect(find.text('내 지원', skipOffstage: false), findsNothing);
          expect(moved, lessThanOrEqualTo(1), reason: '기준 줄이 ${moved}px 움직임');
        });

        testWidgets('이미 확인한 마감 변경 배너는 저장 취소 뒤에도 다시 나오지 않고 기준 줄이 그대로', (tester) async {
          await _pump(tester, saved: true, size: size, scale: scale, seenDeadlineChange: true);
          final banner = find.textContaining('저장한 뒤', skipOffstage: false);
          expect(banner, findsNothing, reason: '이미 확인한 변경이라 배너가 없음');
          await _scrollRefTo(tester, 140);
          final moved = await _tapAndTrack(tester, '저장 취소');
          expect(banner, findsNothing, reason: '저장 취소 뒤에도 배너가 다시 나오지 않음');
          expect(moved, lessThanOrEqualTo(1), reason: '기준 줄이 ${moved}px 움직임');
        });

        testWidgets('달력에서 보기 알림이 떠도 기준 줄이 그대로', (tester) async {
          await _pump(tester, saved: false, size: size, scale: scale, shell: true);
          await _scrollRefTo(tester, 140);
          var snackShown = false;
          final moved = await _track(
            tester,
            () => tester.tap(find.byTooltip('저장')),
            onFrame: () => snackShown |= find.text('달력에서 보기').evaluate().isNotEmpty,
          );
          expect(snackShown, isTrue, reason: '측정하는 동안 달력에서 보기 알림이 떠야 함');
          expect(moved, lessThanOrEqualTo(1), reason: '기준 줄이 ${moved}px 움직임');
        });

        testWidgets('첫 저장 안내 창이 떠도 기준 줄이 그대로', (tester) async {
          await _pump(tester, saved: false, size: size, scale: scale, firstSaveDialog: true);
          await _scrollRefTo(tester, 140);
          final moved = await _tapAndTrack(tester, '저장');
          expect(find.byType(AlertDialog), findsOneWidget);
          expect(moved, lessThanOrEqualTo(1), reason: '기준 줄이 ${moved}px 움직임');
        });

        testWidgets('판정을 기다리는 자리표시에서 저장해도 기준 줄이 그대로', (tester) async {
          final elig = Completer<Recommendation?>();
          await _pump(tester, saved: false, size: size, scale: scale, lateElig: elig);
          await _scrollRefTo(tester, 140, settle: false);
          final moved = await _tapAndTrack(tester, '저장', settle: false);
          expect(moved, lessThanOrEqualTo(1), reason: '저장 때 기준 줄이 ${moved}px 움직임');
          // 판정이 늦게 와 결론 카드가 바뀌는 높이 변화는 이번 범위 밖. 크게 튀지 않는지만 본다
          final arrived = await _track(
            tester,
            () => elig.complete(
              const Recommendation(
                noticeId: 'a',
                noticeVersion: 1,
                score: null,
                eligibilityStatus: 'needs_check',
                reasonCodes: [],
                conditionResults: [
                  ConditionResult(field: 'enrollment_status', status: 'met', evidence: '재학생'),
                  ConditionResult(field: 'grade', status: 'unknown', evidence: '3학년 이상', unknownReason: 'value_unconfirmed'),
                ],
              ),
            ),
          );
          debugPrint('판정 도착 때 기준 줄 이동 ${arrived}px (${width.toInt()} 폭·$scale배)');
          expect(arrived, lessThanOrEqualTo(48), reason: '판정 도착 때 기준 줄이 ${arrived}px 움직임');
        });

        testWidgets('맨 위에서 저장하면 카드가 그 자리에 보인다', (tester) async {
          await _pump(tester, saved: false, size: size, scale: scale);
          expect(_position(tester).pixels, 0);
          await tester.tap(find.byTooltip('저장'));
          await tester.pumpAndSettle();
          expect(_position(tester).pixels, 0);
          expect(_caseCardVisible(tester), isTrue);
        });
      });
    }
  }
}
