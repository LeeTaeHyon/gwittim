// 리포트 결론 카드와 체크리스트 순서·충족 접기 (home-report-clarity-spec B1~B3)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/ui/format.dart' show reportStatusLine;
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/theme.dart';

import 'app_test.dart' show OneNoticeRepository;
import 'finders.dart';

final today = DateTime(2026, 10, 17, 9);

const _tz = 'Asia/Seoul';

DateInfo _day(String date, {String? time}) => DateInfo(
  date: date,
  time: time,
  timezone: time == null ? null : _tz,
  precision: time == null ? 'date' : 'minute',
  evidence: date,
);

Notice reportNotice({
  DateInfo? deadline,
  String? note,
  String lifecycle = 'open',
  List<EligibilityCondition> conditions = const [],
  List<String> unresolved = const [],
  bool complete = true,
}) => Notice(
  summary: NoticeSummary(
    noticeId: 'n',
    noticeVersion: 1,
    title: '[합성 샘플] 결론 카드 확인 공고',
    category: 'contest',
    sourceUrl: 'https://example.invalid/n',
    published: null,
    applicationDeadline: deadline,
    deadlineNote: note,
    lifecycleStatus: lifecycle,
  ),
  description: null,
  applicationStart: null,
  activityPeriod: null,
  eligibility: Eligibility(
    conditions: conditions,
    unresolved: [for (final u in unresolved) UnresolvedItem(u)],
    extractionComplete: complete,
    explicitlyUnrestricted: false,
    unrestrictedEvidence: null,
  ),
  lastVerifiedAt: null,
);

Recommendation rec(String status, {List<ConditionResult> results = const [], List<String> reasons = const []}) =>
    Recommendation(
      noticeId: 'n',
      noticeVersion: 1, // reportNotice의 버전과 같아야 리포트가 판정을 쓴다 (D-073)
      score: null,
      eligibilityStatus: status,
      reasonCodes: reasons,
      conditionResults: results,
    );

Future<void> pumpReport(WidgetTester tester, Notice notice, {Recommendation? recommendation}) async {
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      theme: gwittimTheme(),
      home: ReportScreen(
        key: UniqueKey(),
        repository: OneNoticeRepository(notice),
        noticeId: 'n',
        openUrl: (_) async => true,
        today: today,
        recommendation: recommendation,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _plain(Text w) => (w.data ?? w.textSpan?.toPlainText() ?? '').replaceAll('⁠', '').replaceAll(' ', ' ');

/// 머리 상태 줄 글자
String statusLine(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(of: find.byKey(reportStatusLineKey), matching: find.byType(Text)))
    .map(_plain)
    .join();

/// 결론 카드 안 글자를 위에서부터: [이름표, 값, 이름표, 값, ...]
List<String> verdict(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.descendant(of: find.byKey(reportVerdictKey), matching: find.byType(Text))))
    _plain(t),
];

Color verdictColor(WidgetTester tester, String value) =>
    tester.widget<Text>(find.descendant(of: find.byKey(reportVerdictKey), matching: findText(value))).style!.color!;

const _grade = ConditionResult(field: 'grade', status: 'unknown', evidence: '2~3학년', unknownReason: 'profile_missing');
const _majorMet = ConditionResult(field: 'major_id', status: 'met', evidence: '컴퓨터공학과');
const _uniMet = ConditionResult(field: 'university_id', status: 'met', evidence: '명지전문대');
const _gradeNotMet = ConditionResult(field: 'grade', status: 'not_met', evidence: '4학년');

void main() {
  final light = GwColors.light;

  group('결론 카드: 조건', () {
    testWidgets('met: 조건 충족(accent), 추천 순서, 마감 줄은 없고 머리 상태 줄이 맡는다', (tester) async {
      await pumpReport(
        tester,
        reportNotice(deadline: _day('2026-10-30', time: '17:00')),
        recommendation: rec('met', results: const [_majorMet], reasons: const ['interest_match']),
      );
      expect(verdict(tester), ['조건', '조건 충족', '추천', '관심 분야 관련']);
      expect(verdictColor(tester, '조건 충족'), light.accent);
      expect(statusLine(tester), '모집 중 · 10월 30일 17:00 마감(D-13)');
      expect(verdictColor(tester, '관심 분야 관련'), light.accent);
    });

    testWidgets('not_met: 조건 미충족(urgent)과 바로 아래 이유 한 줄(미충족 항목 이름 · 원문 근거)', (tester) async {
      await pumpReport(
        tester,
        reportNotice(deadline: _day('2026-10-20')),
        recommendation: rec('not_met', results: const [_majorMet, _gradeNotMet]),
      );
      expect(verdict(tester), ['조건', '조건 미충족', '학년 · 4학년']);
      expect(verdictColor(tester, '조건 미충족'), light.urgent);
      expect(find.byKey(reportVerdictReasonKey), findsOneWidget);
      expect(statusLine(tester), '모집 중 · 10월 20일 마감(D-3)'); // 7일 안
    });

    testWidgets('추천 정보 없이 연 공고는 조건 줄이 없다', (tester) async {
      await pumpReport(tester, reportNotice(deadline: _day('2026-10-30')));
      expect(verdict(tester), isEmpty); // 줄이 하나도 없으면 카드 자체가 없다
      expect(find.byKey(reportVerdictKey), findsNothing);
      expect(statusLine(tester), '모집 중 · 10월 30일 마감(D-13)');
    });

    testWidgets('needs_check: 체크리스트 안내 문장과 같은 개수, 값에는 항목 이름 없이 개수만, 이유 한 줄은 첫 확인 줄 + 외 N개', (tester) async {
      await pumpReport(
        tester,
        reportNotice(deadline: _day('2026-10-30'), unresolved: ['자격증 소지자', '주말 근무 가능자']),
        recommendation: rec('needs_check', results: const [_majorMet, _grade], reasons: const ['major_match']),
      );
      expect(verdict(tester), ['조건', '확인 필요 3개', '학년 · 2~3학년 외 2개', '추천', '전공 관련']);
      expect(findText('조건 1개 충족. 3개는 직접 확인해 주세요.'), findsOneWidget);
      expect(verdictColor(tester, '확인 필요 3개'), light.check);
      // 화면 읽기는 카드 하나로
      final handle = tester.ensureSemantics();
      expect(tester.getSemantics(find.byKey(reportVerdictKey)).label, '조건 확인 필요 3개, 학년 2~3학년 외 2개, 전공 관련');
      handle.dispose();
    });

    testWidgets('needs_check인데 셀 수 있는 확인 항목이 0개면 지원 조건 확인 필요', (tester) async {
      await pumpReport(tester, reportNotice(deadline: _day('2026-10-30')), recommendation: rec('needs_check'));
      expect(verdict(tester), ['조건', '지원 조건 확인 필요']);
      expect(findText('공고에서 지원 조건을 찾지 못했습니다'), findsOneWidget);
      // 비교한 조건이 없으니 '내 프로필과 비교했습니다'라고 쓰지 않는다
      expect(findText('자동으로 비교한 조건이 없습니다.'), findsOneWidget);
      expect(findTextContaining('비교했습니다'), findsNothing);
    });

    testWidgets('조건이 다 추출되지 않아도 조건 값 뒤에 덧붙이지 않고 체크리스트 아래 안내에 맡긴다', (tester) async {
      await pumpReport(
        tester,
        reportNotice(
          deadline: _day('2026-10-30'),
          complete: false,
          conditions: const [EligibilityCondition(field: 'major_id', evidence: '컴퓨터공학과')],
        ),
        recommendation: rec('met', results: const [_majorMet]),
      );
      expect(verdict(tester).take(2), ['조건', '조건 충족']);
      expect(findTextContaining('지원 자격을 모두 확인하지 못했습니다'), findsOneWidget);
    });
  });

  test('이유 한 줄 원문 근거: 글머리표를 떼고 공백을 모은다 (D-083)', () {
    expect(cleanEvidence('자격증 소지자'), '자격증 소지자');
    expect(cleanEvidence('  - 방진복,\n 방진모 착용가능한 자'), '방진복, 방진모 착용가능한 자');
    expect(cleanEvidence('※ 토목·건축 분야(관련 학과 졸업자 또는 졸업 예정자)'), '토목·건축 분야(관련 학과 졸업자 또는 졸업 예정자)');
    expect(cleanEvidence(' - '), isNull);
    expect(cleanEvidence(null), isNull);
  });

  test('이유 한 줄: 확인 필요는 첫 확인 줄, 미충족은 첫 미충족 줄, 더 있으면 외 N개, 충족·판정 없음은 없음 (E.3)', () {
    String? none(String _) => null;
    final n = reportNotice(unresolved: ['자격증 소지자']);
    final rows = checklistRows(n, rec('needs_check', results: const [_majorMet, _grade]), none);
    expect(verdictReasonLine('needs_check', rows), ('학년 · 2~3학년', ' 외 1개'));
    final notMetRows = checklistRows(n, rec('not_met', results: const [_gradeNotMet, _majorMet]), none);
    expect(verdictReasonLine('not_met', notMetRows), ('학년 · 4학년', ''));
    expect(verdictReasonLine('met', notMetRows), isNull);
    expect(verdictReasonLine('needs_check', const []), isNull);
  });

  test('이유 한 줄: 이름표 없는 확인 줄 1개는 직접 확인 · 근거, 묶인 줄은 개수를 떼고 외 N개, 근거 없으면 이름표 · 줄 이름 (E.3)', () {
    String? none(String _) => null;
    // 다산크루처럼 확인 필요 1개(이름표 없는 원문 조건)
    final one = checklistRows(reportNotice(unresolved: ['- 국가기술자격증 취득을 희망하는 분']), rec('needs_check'), none);
    expect(verdictReasonLine('needs_check', one), ('직접 확인 · 국가기술자격증 취득을 희망하는 분', ''));
    // 같은 종류 3개는 '직접 확인 3개' 한 줄로 묶이지만 이유 줄은 첫 근거 + 외 2개
    final grouped = checklistRows(reportNotice(unresolved: ['자격증 소지자', '주말 근무 가능자', '운전 가능자']), rec('needs_check'), none);
    expect(grouped.first.label, '직접 확인 3개');
    expect(verdictReasonLine('needs_check', grouped), ('직접 확인 · 자격증 소지자', ' 외 2개'));
    // 근거 없는 이름표 줄
    const noEvidence = [CheckRow(CheckState.check, '프로필 미입력', field: '학년')];
    expect(verdictReasonLine('needs_check', noEvidence), ('학년 · 프로필 미입력', ''));
    // 이름표도 근거도 없으면 줄 없음, 우대 사항(안내)만 있으면 줄 없음
    expect(verdictReasonLine('needs_check', const [CheckRow(CheckState.check, '직접 확인')]), isNull);
    expect(verdictReasonLine('needs_check', const [CheckRow(CheckState.info, '우대 사항', evidence: '군필자')]), isNull);
  });

  testWidgets('이유 한 줄이 두 줄을 넘으면 근거 끝을 줄이고 외 N개는 남긴다, 글자 1.3배도 두 줄 (E.3)', (tester) async {
    final long = '${'가나다라마바사 아자차카타파하 ' * 12}끝';
    for (final scale in [1.0, 1.3]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(360, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: ReportScreen(
            key: UniqueKey(),
            repository: OneNoticeRepository(reportNotice(unresolved: [long, '주말 근무 가능자'])),
            noticeId: 'n',
            openUrl: (_) async => true,
            today: today,
            recommendation: rec('needs_check'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final reason = find.descendant(of: find.byKey(reportVerdictReasonKey), matching: find.byType(Text));
      final text = _plain(tester.widget<Text>(reason));
      expect(text, startsWith('직접 확인 · 가나다라'), reason: '$scale배');
      expect(text, endsWith('… 외 1개'), reason: '$scale배');
      expect(text, isNot(contains('끝')), reason: '$scale배');
      final style = DefaultTextStyle.of(tester.element(reason)).style.merge(tester.widget<Text>(reason).style);
      final lineH = MediaQuery.textScalerOf(tester.element(reason)).scale(style.fontSize!) * style.height!;
      expect(tester.getSize(reason).height, lessThanOrEqualTo(lineH * 2 + 1), reason: '$scale배 두 줄 이하');
    }
  });

  test('머리 상태 줄: 확인된 시각이 지나면 오늘이어도 (지남), 시각 전이면 (오늘), 날짜만이면 그날 끝까지 (오늘) (Codex 검토)', () {
    // 시각·시간대가 확인된 마감은 마감 순간으로 판정한다: 서울 12월 3일 20:10엔 아직 (오늘), 23:01엔 (지남).
    // (기기 달력이 하루 앞선 다른 시간대 경우는 테스트 기기 시간대를 바꿀 수 없어 여기서 재현하지 않는다)
    final seoul2010 = DateTime.utc(2026, 12, 3, 11, 10);
    final s23 = reportNotice(deadline: _day('2026-12-03', time: '23:00')).summary;
    expect(reportStatusLine(s23, seoul2010).text, '모집 중 · 12월 3일 23:00 마감(오늘)');
    expect(reportStatusLine(s23, DateTime.utc(2026, 12, 3, 14, 1)).text, '12월 3일 23:00 마감(지남)');
    // 10월 17일 09:00 서울(= 00:00 UTC)
    final now = DateTime.utc(2026, 10, 17, 0);
    NoticeSummary s(DateInfo d) => reportNotice(deadline: d).summary;
    expect(reportStatusLine(s(_day('2026-10-17', time: '08:00')), now).text, '10월 17일 08:00 마감(지남)');
    expect(reportStatusLine(s(_day('2026-10-17', time: '08:00')), now).left, isNull);
    expect(reportStatusLine(s(_day('2026-10-17', time: '10:00')), now).text, '모집 중 · 10월 17일 10:00 마감(오늘)');
    expect(reportStatusLine(s(_day('2026-10-17')), now).text, '모집 중 · 10월 17일 마감(오늘)');
  });

  testWidgets('이유 한 줄: 두 줄을 넘으면 긴 괄호 안을 먼저 (…)로 접어 끝말을 남긴다 (Codex 검토, 다산크루 360 폭)', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const evidence = '국가기술자격증(기사, 산업기사, 기능사, 서비스 분야 등) 취득을 희망하는 분';
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: ReportScreen(
          repository: OneNoticeRepository(reportNotice(unresolved: [evidence])),
          noticeId: 'n',
          openUrl: (_) async => true,
          today: today,
          recommendation: rec('needs_check'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final reason = find.descendant(of: find.byKey(reportVerdictReasonKey), matching: find.byType(Text));
    expect(_plain(tester.widget<Text>(reason)), '직접 확인 · 국가기술자격증(…) 취득을 희망하는 분');
    // 화면 읽기는 줄이기 전 전문
    final handle = tester.ensureSemantics();
    expect(tester.getSemantics(find.byKey(reportVerdictKey)).label, contains(evidence));
    handle.dispose();
  });

  testWidgets('체크리스트 묶음 제목: 우대 사항이 둘 이상 묶여도 우대 사항, 섞이면 우대 사항·안내 (Codex 검토)', (tester) async {
    final withPreferred = Notice(
      summary: reportNotice().summary,
      description: null,
      applicationStart: null,
      activityPeriod: null,
      eligibility: Eligibility(
        conditions: const [],
        unresolved: const [
          UnresolvedItem('자격증 소지자'),
          UnresolvedItem('군필자', '우대 사항'),
          UnresolvedItem('영어 가능자', '우대 사항'),
        ],
        extractionComplete: true,
        explicitlyUnrestricted: false,
        unrestrictedEvidence: null,
      ),
      lastVerifiedAt: null,
    );
    await pumpReport(tester, withPreferred, recommendation: rec('needs_check'));
    expect(find.text('확인할 조건'), findsOneWidget);
    expect(find.text('우대 사항'), findsOneWidget);
    expect(find.text('참고'), findsNothing);
  });

  test('이유 한 줄 괄호 접기: 나열 예시만 접고 제외·한정 조건은 접지 않는다 (Codex 검토)', () {
    String fold(String s) => s.replaceAllMapped(foldableParen, (_) => '(…)');
    expect(fold('국가기술자격증(기사, 산업기사, 기능사 등) 취득을 희망하는 분'), '국가기술자격증(…) 취득을 희망하는 분');
    expect(fold('국내외 대학에 재학 중인 학생(휴학생, 졸업예정자는 제외) 중 희망자'), '국내외 대학에 재학 중인 학생(휴학생, 졸업예정자는 제외) 중 희망자');
    expect(fold('만 19세(2007년생 이후) 이상'), '만 19세(2007년생 이후) 이상'); // 나열이 아니면 그대로
    expect(fold('전공(전자, 전기 계열만 해당) 학생'), '전공(전자, 전기 계열만 해당) 학생');
    expect(fold('지원 대상(전자공학과, 전기공학과 재학생만) 중 희망자'), '지원 대상(전자공학과, 전기공학과 재학생만) 중 희망자');
    expect(fold('국가기술자격증(기사, 산업기사, 기능사, 기술사 등) 취득을 희망하는 분'), '국가기술자격증(…) 취득을 희망하는 분');
  });

  group('머리 상태 줄: 모집 상태와 마감', () {
    testWidgets('모집 상태 unknown이어도 조건 판정·추천 이유는 카드에, 확인된 마감은 상태 줄에 보인다', (tester) async {
      await pumpReport(
        tester,
        reportNotice(deadline: _day('2026-10-30'), lifecycle: 'unknown'),
        recommendation: rec('met', results: const [_majorMet], reasons: const ['interest_match']),
      );
      expect(verdict(tester), ['조건', '조건 충족', '추천', '관심 분야 관련']);
      expect(statusLine(tester), '상태 미확인 · 10월 30일 마감(D-13)'); // 상태 미확인은 '모집 중'으로 단정하지 않고 미확인으로 보인다
    });

    testWidgets('마감 날짜가 없으면 원문 설명, 설명도 없으면 마감일 미상(null은 미상)', (tester) async {
      await pumpReport(tester, reportNotice(note: '예산 소진 시까지', lifecycle: 'unknown'), recommendation: rec('met'));
      expect(verdict(tester), ['조건', '조건 충족']);
      expect(statusLine(tester), '상태 미확인 · 예산 소진 시까지');
      await pumpReport(tester, reportNotice(), recommendation: rec('met'));
      expect(statusLine(tester), '모집 중 · 마감일 미상');
      await pumpReport(tester, reportNotice(lifecycle: 'unknown'), recommendation: rec('met'));
      expect(statusLine(tester), '상태 미확인 · 마감일 미상'); // 모르는 것을 '마감일 없음'으로 단정하지 않는다
      expect(find.textContaining('마감일 없음'), findsNothing);
    });

    testWidgets('closed는 마감, removed는 삭제된 공고 한 줄만, 결론 카드는 없다', (tester) async {
      final r = rec('met', results: const [_majorMet], reasons: const ['interest_match']);
      await pumpReport(tester, reportNotice(deadline: _day('2026-10-10'), lifecycle: 'closed'), recommendation: r);
      expect(find.byKey(reportVerdictKey), findsNothing);
      expect(statusLine(tester), '마감');
      await pumpReport(tester, reportNotice(deadline: _day('2026-10-30'), lifecycle: 'removed'), recommendation: r);
      expect(find.byKey(reportVerdictKey), findsNothing);
      expect(statusLine(tester), '삭제된 공고');
    });

    testWidgets('오늘 마감: 시각이 확인되면 17:00 마감(오늘), 날짜만이면 마감(오늘), 지난 날짜는 (지남)', (tester) async {
      await pumpReport(tester, reportNotice(deadline: _day('2026-10-17', time: '17:00')));
      expect(statusLine(tester), '모집 중 · 10월 17일 17:00 마감(오늘)');
      await pumpReport(tester, reportNotice(deadline: _day('2026-10-17')));
      expect(statusLine(tester), '모집 중 · 10월 17일 마감(오늘)');
      await pumpReport(tester, reportNotice(deadline: _day('2026-10-10')));
      expect(statusLine(tester), '10월 10일 마감(지남)');
    });

    testWidgets('7일 안이면 남은 날 부분만 urgent 강조, 화면 읽기는 쉼표로 이어 읽는다', (tester) async {
      await pumpReport(tester, reportNotice(deadline: _day('2026-10-20')));
      final text = tester.widget<Text>(find.descendant(of: find.byKey(reportStatusLineKey), matching: find.byType(Text)));
      final spans = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
      expect(spans.firstWhere((s) => s.text == 'D-3').style!.color, light.urgent);
      expect(spans.first.style?.color, isNull);
      final handle = tester.ensureSemantics();
      expect(tester.getSemantics(find.byKey(reportStatusLineKey)).label, '모집 중, 10월 20일 마감, D-3');
      handle.dispose();
    });
  });

  testWidgets('서버는 확인 필요인데 충족 줄만 있으면(누구나 지원 가능 + 첨부 미확인) 원문 확인 안내', (tester) async {
    await pumpReport(
      tester,
      Notice(
        summary: reportNotice(deadline: _day('2026-10-30')).summary,
        description: null,
        applicationStart: null,
        activityPeriod: null,
        eligibility: const Eligibility(
          conditions: [],
          unresolved: [],
          extractionComplete: false,
          explicitlyUnrestricted: true,
          unrestrictedEvidence: '참가대상: 누구나',
        ),
        lastVerifiedAt: null,
      ),
      recommendation: rec('needs_check'),
    );
    expect(verdict(tester).take(2), ['조건', '지원 조건 확인 필요']);
    expect(findText('조건 1개 충족. 원문에서 한 번 더 확인해 주세요.'), findsOneWidget);
    expect(findTextContaining('비교했습니다'), findsNothing);
  });

  testWidgets('큰 글자(1.3배)에서 결론 카드 아이콘·이름표가 값 첫 줄과 세로 가운데로 맞는다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpReport(
      tester,
      reportNotice(deadline: _day('2026-10-30')),
      recommendation: rec('needs_check', results: const [_grade], reasons: const ['interest_match']),
    );
    final card = find.byKey(reportVerdictKey);
    for (final (icon, name, value) in [
      (Icons.checklist_rounded, '조건', '확인 필요 1개'),
      (Icons.star_outline_rounded, '추천', '관심 분야 관련'),
    ]) {
      final v = tester.getRect(find.descendant(of: card, matching: findText(value)));
      final i = tester.getRect(find.descendant(of: card, matching: find.byIcon(icon)));
      final n = tester.getRect(find.descendant(of: card, matching: find.text(name)));
      expect(i.center.dy, closeTo(v.center.dy, 1), reason: name); // 값이 한 줄이면 줄 가운데
      expect(n.center.dy, closeTo(v.center.dy, 1), reason: name);
      expect(i.height, closeTo(18 * 1.3, 0.5), reason: name); // 아이콘도 글자 배율을 따른다
    }
  });

  group('순서', () {
    testWidgets('제목·출처 → 머리 상태 줄 → 결론 카드 → 추천 이유 → 체크리스트 → 일정', (tester) async {
      await pumpReport(
        tester,
        reportNotice(deadline: _day('2026-10-30')),
        recommendation: rec('met', results: const [_majorMet], reasons: const ['interest_match']),
      );
      double top(Finder f) => tester.getTopLeft(f).dy;
      final status = top(find.byKey(reportStatusLineKey));
      final card = top(find.byKey(reportVerdictKey));
      expect(top(find.text('학교 공지')), lessThan(status));
      expect(status, lessThan(card));
      expect(card, lessThan(top(find.text('추천 이유'))));
      expect(top(find.text('추천 이유')), lessThan(top(find.text('지원 전 체크리스트'))));
      expect(top(find.text('지원 전 체크리스트')), lessThan(top(find.text('일정'))));
      expect(findTextContaining('합격 가능성과는 관계없습니다.'), findsOneWidget);
    });
  });

  group('체크리스트: 확인할 것 먼저, 충족 접기', () {
    String? none(String _) => null;

    test('미충족 → 확인 필요 → 충족 → 안내, 같은 상태 안에서는 원래 순서', () {
      final rows = checklistRows(
        reportNotice(unresolved: ['자격증 소지자']),
        rec('not_met', results: const [_majorMet, _uniMet, _gradeNotMet, _grade]),
        none,
      );
      expect(rows.map((r) => (r.state, r.field)), [
        (CheckState.notMet, '학년'),
        (CheckState.check, '학년'),
        (CheckState.check, null),
        (CheckState.met, '학과'),
        (CheckState.met, '학교'),
      ]);
      final info = checklistRows(
        Notice(
          summary: reportNotice().summary,
          description: null,
          applicationStart: null,
          activityPeriod: null,
          eligibility: const Eligibility(
            conditions: [],
            unresolved: [UnresolvedItem('운전면허 소지자', '우대 사항'), UnresolvedItem('야간 근무 가능자')],
            extractionComplete: true,
            explicitlyUnrestricted: false,
            unrestrictedEvidence: null,
          ),
          lastVerifiedAt: null,
        ),
        rec('needs_check', results: const [_majorMet]),
        none,
      );
      expect(info.map((r) => r.state), [CheckState.check, CheckState.met, CheckState.info]);
    });

    testWidgets('확인할 줄이 있고 충족이 2개 이상이면 충족 N개로 접고 눌러 펼친다', (tester) async {
      await pumpReport(
        tester,
        reportNotice(deadline: _day('2026-10-30')),
        recommendation: rec('needs_check', results: const [_majorMet, _uniMet, _grade]),
      );
      expect(findText('충족 2개'), findsOneWidget);
      expect(find.text('명지전문대'), findsNothing); // 충족 근거는 접혀 있다
      expect(findText('조건 2개 충족. 1개는 직접 확인해 주세요.'), findsOneWidget); // 안내 문장은 그대로
      // 확인 필요 줄이 접힌 충족 줄보다 위
      expect(tester.getTopLeft(find.text('프로필 미입력')).dy, lessThan(tester.getTopLeft(findText('충족 2개')).dy));
      await tester.tap(findText('충족 2개'));
      await tester.pumpAndSettle();
      expect(find.text('명지전문대'), findsOneWidget);
      expect(find.text('접기'), findsOneWidget);
      await tester.tap(find.text('접기'));
      await tester.pumpAndSettle();
      expect(find.text('명지전문대'), findsNothing);
    });

    testWidgets('충족 줄만 있으면 접지 않는다', (tester) async {
      await pumpReport(tester, reportNotice(), recommendation: rec('met', results: const [_majorMet, _uniMet]));
      expect(findTextContaining('충족 2개'), findsNothing);
      expect(find.text('명지전문대'), findsOneWidget);
      expect(find.text('컴퓨터공학과'), findsOneWidget);
    });

    testWidgets('충족이 1개면 접지 않는다', (tester) async {
      await pumpReport(tester, reportNotice(), recommendation: rec('needs_check', results: const [_majorMet, _grade]));
      expect(findTextContaining('충족 1개'), findsNothing);
      expect(find.text('컴퓨터공학과'), findsOneWidget);
    });
  });
}
