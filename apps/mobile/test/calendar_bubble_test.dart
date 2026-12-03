// 달력 말풍선이 오늘 칸과 마감일 칸을 가리지 않는다 (usability-round1-loop-spec 작업 C)
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/ui/calendar_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'case_fakes.dart';

/// BUBBLE_PNG_OUT 폴더가 주어지면 장면마다 PNG를 남긴다(검토용, 커밋하지 않음)
final _pngOut = Platform.environment['BUBBLE_PNG_OUT'];

Future<void> _loadFonts() async {
  final manifest = json.decode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in manifest) {
    final loader = FontLoader(f['family'] as String);
    for (final a in f['fonts'] as List) {
      loader.addFont(rootBundle.load(a['asset'] as String));
    }
    await loader.load();
  }
}

RecommendationEntry _rec(NoticeSummary n) => RecommendationEntry(
  recommendation: Recommendation(
    noticeId: n.noticeId,
    score: 50,
    eligibilityStatus: 'met',
    reasonCodes: const ['interest_match'],
  ),
  notice: n,
);

String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 한 장면: 오늘, 미리 저장해 둔 공고 마감일, 새로 저장할 공고 마감일과 '달력에서 보기'로 들어오는지
class _Scene {
  const _Scene(this.name, this.today, this.before, this.added, {required this.focus, required this.target});

  final String name;
  final DateTime today;
  final List<DateTime> before;
  final List<DateTime> added;

  /// 참이면 마지막에 저장한 공고로 reload(focusNoticeId:)
  final bool focus;

  /// 말풍선이 붙어야 할 마감일
  final DateTime target;
}

final _scenes = [
  // 관찰 장면: 12/2, 12/11 저장해 둔 상태에서 상세에서 12/31 저장 → '달력에서 보기'
  _Scene(
    'dec-focus-1231',
    DateTime(2026, 12, 2, 12),
    [DateTime(2026, 12, 11)],
    [DateTime(2026, 12, 31)],
    focus: true,
    target: DateTime(2026, 12, 31),
  ),
  // 두 건을 새로 저장하고 달력 탭으로 들어옴(가까운 12/11이 대상)
  _Scene(
    'dec-tab-1211',
    DateTime(2026, 12, 2, 12),
    [],
    [DateTime(2026, 12, 31), DateTime(2026, 12, 11)],
    focus: false,
    target: DateTime(2026, 12, 11),
  ),
  // '달력에서 보기'로 12/11
  _Scene(
    'dec-focus-1211',
    DateTime(2026, 12, 2, 12),
    [DateTime(2026, 12, 31)],
    [DateTime(2026, 12, 11)],
    focus: true,
    target: DateTime(2026, 12, 11),
  ),
  // 마감이 첫 주(오늘과 같은 줄)
  _Scene(
    'dec-first-week',
    DateTime(2026, 12, 2, 12),
    [],
    [DateTime(2026, 12, 4)],
    focus: true,
    target: DateTime(2026, 12, 4),
  ),
  // 위·아래 모두 오늘 칸을 가리는 경우: 지난 마감(12/4, 첫 주)을 '달력에서 보기'로, 오늘은 둘째 주 → 달력 아래
  _Scene(
    'dec-past-first-week',
    DateTime(2026, 12, 9, 12),
    [],
    [DateTime(2026, 12, 4)],
    focus: true,
    target: DateTime(2026, 12, 4),
  ),
  // 6주 배치(2027년 1월): 오늘 1/2(첫 주 토), 마감 1/5(둘째 주) · 1/31(여섯째 주)
  _Scene(
    'jan6-second-week',
    DateTime(2027, 1, 2, 12),
    [],
    [DateTime(2027, 1, 5)],
    focus: true,
    target: DateTime(2027, 1, 5),
  ),
  _Scene(
    'jan6-last-week',
    DateTime(2027, 1, 2, 12),
    [],
    [DateTime(2027, 1, 31)],
    focus: true,
    target: DateTime(2027, 1, 31),
  ),
  // 6주 배치에서 오늘이 마지막 주 바로 윗줄, 마감이 마지막 주
  _Scene(
    'jan6-today-row4',
    DateTime(2027, 1, 25, 12),
    [],
    [DateTime(2027, 1, 31)],
    focus: true,
    target: DateTime(2027, 1, 31),
  ),
];

const _longTitle = '2026학년도 동계 산학협력 현장실습 지원사업 참여 학생 모집 안내';

/// 말풍선이 마감 칸 근처 몇 칸만 덮는 짧은 제목(오늘 칸에 가로로 닿지 않아도 오늘이 든 주는 피해야 함)
const _shortTitle = '공모전';

Future<void> _check(
  WidgetTester tester,
  _Scene s,
  String title,
  double width,
  double scale,
  Brightness brightness,
) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // 애니메이션 줄이기: 말풍선이 바로 보인다(위치 계산은 같음)
  tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

  NoticeSummary notice(DateTime d) => summaryOf('n${d.month}-${d.day}', deadline: dateOnly(_ymd(d)), title: title);
  final all = [...s.before, ...s.added].map(notice).toList();
  final repo = FakeCaseRepository(
    recommendations: [for (final n in all) _rec(n)],
    saved: [for (final d in s.before) savedOf(notice(d))],
    notices: {for (final n in all) n.noticeId: noticeOf(n)},
  );
  final boundary = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        theme: gwittimTheme(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: CalendarScreen(repository: repo, openUrl: (_) async => true, today: s.today),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final state = tester.state<CalendarScreenState>(find.byType(CalendarScreen));
  for (final d in s.added) {
    await repo.saveNotice(notice(d).noticeId);
  }
  state.reload(focusNoticeId: s.focus ? notice(s.added.last).noticeId : null);
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));

  final bubble = find.byKey(const ValueKey('calendar-bubble'));
  expect(bubble, findsOneWidget);
  expect(state.bandNoticeId, notice(s.target).noticeId);
  final bubbleRect = tester.getRect(bubble);
  final todayRect = tester.getRect(find.byKey(ValueKey('day-${s.today.month}-${s.today.day}')));
  // 오늘이 든 주: 오늘 칸과 같은 높이의 줄 전체
  final weekRect = Rect.fromLTRB(-1e6, todayRect.top, 1e6, todayRect.bottom);
  final dueRect = tester.getRect(find.byKey(ValueKey('day-${s.target.month}-${s.target.day}')));
  final tag = '${s.name}-${title == _shortTitle ? 'short' : 'long'}-w${width.toInt()}-x$scale-${brightness.name}';

  final out = _pngOut;
  if (out != null) {
    final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await ro.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(out).createSync(recursive: true);
      File('$out/$tag.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
    File('$out/rects.txt').writeAsStringSync(
      '$tag bubble=$bubbleRect today=$todayRect due=$dueRect '
      'coversWeek=${bubbleRect.overlaps(weekRect)} coversDue=${bubbleRect.overlaps(dueRect)}\n',
      mode: FileMode.append,
    );
  }

  expect(
    bubbleRect.overlaps(weekRect),
    isFalse,
    reason: '$tag: 말풍선 $bubbleRect 가 오늘이 든 주(${todayRect.top}~${todayRect.bottom})를 가림',
  );
  expect(bubbleRect.overlaps(dueRect), isFalse, reason: '$tag: 말풍선 $bubbleRect 가 마감일 칸 $dueRect 를 가림');
  // 4초 뒤 사라지는 타이머를 흘려 보낸다
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadFonts);

  for (final s in _scenes) {
    for (final title in [_longTitle, _shortTitle]) {
      for (final width in [360.0, 411.0]) {
        for (final scale in [1.0, 1.3]) {
          for (final b in Brightness.values) {
            testWidgets(
              '말풍선이 오늘이 든 주·마감일 칸을 가리지 않음: ${s.name} ${title == _shortTitle ? '짧은' : '긴'} 제목 폭 ${width.toInt()} 글자 $scale ${b.name}',
              (tester) async {
                await _check(tester, s, title, width, scale, b);
              },
            );
          }
        }
      }
    }
  }
}
