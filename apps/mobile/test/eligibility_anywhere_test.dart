// 공고 1건 판정: 어느 경로로 열어도 같은 판정 (docs/eligibility-anywhere-spec.md, D-073)
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/api_repository.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/cached_repository.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/ui/components.dart' show Marker;
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/skeleton.dart';
import 'package:gwittim/ui/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'app_test.dart' show OneNoticeRepository;
import 'finders.dart';
import 'report_verdict_test.dart' show reportNotice, statusLine, verdict;

final _today = DateTime(2026, 10, 17, 9);

const _missing = [
  ConditionResult(
    field: 'enrollment_status',
    status: 'unknown',
    evidence: '재학생',
    unknownReason: 'profile_missing',
  ),
];
const _met = [
  ConditionResult(field: 'enrollment_status', status: 'met', evidence: '재학생'),
];

Notice noticeV(int version) {
  final base = reportNotice(
    conditions: const [
      EligibilityCondition(field: 'enrollment_status', evidence: '재학생'),
    ],
  );
  return Notice(
    summary: NoticeSummary(
      noticeId: 'n',
      noticeVersion: version,
      title: base.summary.title,
      category: base.summary.category,
      sourceUrl: base.summary.sourceUrl,
      published: null,
      applicationDeadline: null,
      deadlineNote: null,
      lifecycleStatus: 'open',
    ),
    description: null,
    applicationStart: null,
    activityPeriod: null,
    eligibility: base.eligibility,
    lastVerifiedAt: null,
  );
}

Recommendation eligV(
  int? version, {
  String status = 'needs_check',
  List<ConditionResult> results = _missing,
  List<String> reasons = const [],
}) => Recommendation(
  noticeId: 'n',
  noticeVersion: version,
  score: null,
  eligibilityStatus: status,
  reasonCodes: reasons,
  conditionResults: results,
);

Recommendation metV(int version) =>
    eligV(version, status: 'met', results: _met);

/// 공고·판정 응답을 호출마다 정하는 가짜 저장소
class EligRepo extends OneNoticeRepository {
  EligRepo({required this.noticeAt, required this.eligAt}) : super(noticeV(1));

  final Notice Function(int call) noticeAt;
  final Future<Recommendation?> Function(int call) eligAt;
  int noticeCalls = 0;
  int eligCalls = 0;

  @override
  Future<Notice?> getNotice(String noticeId) async => noticeAt(noticeCalls++);

  @override
  Future<Recommendation?> getEligibility(String noticeId) =>
      eligAt(eligCalls++);
}

Future<void> pumpReport(
  WidgetTester tester,
  NoticeRepository repository, {
  Recommendation? recommendation,
}) async {
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: gwittimTheme(),
      home: ReportScreen(
        key: UniqueKey(),
        repository: repository,
        noticeId: 'n',
        openUrl: (_) async => true,
        today: _today,
        recommendation: recommendation,
      ),
    ),
  );
}

Finder get _skeleton => find.byType(GwSkeleton);

/// '추천 이유' 구역 본문 문장(형광펜 낱말은 Marker 글자로 풀어 씀)
List<String> _reasonSentences(WidgetTester tester) {
  String plain(InlineSpan span) {
    final out = StringBuffer();
    span.visitChildren((s) {
      if (s is TextSpan) out.write(s.text ?? '');
      if (s is WidgetSpan && s.child is Marker) out.write((s.child as Marker).text);
      return true;
    });
    return out.toString();
  }

  return [
    for (final t in tester.widgetList<Text>(find.byType(Text)))
      if (t.textSpan case final span?)
        if (plain(span) case final s when s.contains('관련 있') || s.contains('마감됩니다')) s,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('모델', () {
    test('Recommendation.fromJson이 notice_version을 읽고, 없으면 null (reason_codes 없는 판정 응답도 읽음)', () {
      final json = {
        'notice_id': 'n',
        'notice_version': 3,
        'score': null,
        'eligibility_status': 'needs_check',
        'reason_codes': <String>[],
        'condition_results': <Object>[],
      };
      expect(Recommendation.fromJson(json).noticeVersion, 3);
      expect(
        Recommendation.fromJson({...json}..remove('notice_version'))
            .noticeVersion,
        isNull,
      );
      final only = {...json}
        ..remove('reason_codes')
        ..remove('score');
      expect(Recommendation.fromJson(only).reasonCodes, isEmpty);
    });
  });

  group('ApiNoticeRepository.getEligibility', () {
    ApiNoticeRepository api(
      Future<http.Response> Function(http.Request) handler,
    ) => ApiNoticeRepository(
      baseUrl: Uri.parse('https://api.example.invalid/'),
      tokenProvider: ({refresh = false}) async => 'good',
      client: MockClient(handler),
    );
    final body = jsonEncode({
      'notice_id': 'n',
      'notice_version': 2,
      'eligibility_status': 'needs_check',
      'condition_results': [
        {
          'field': 'enrollment_status',
          'status': 'unknown',
          'evidence': '재학생',
          'unknown_reason': 'profile_missing',
        },
      ],
      'generated_at': '2026-12-01T00:00:00Z',
      'ranking_version': 'rank-0.8',
    });

    test('200은 판정(점수 없음, 이유 없음), 404·503은 null', () async {
      late http.Request sent;
      final ok = await api((r) async {
        sent = r;
        return http.Response(
          body,
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }).getEligibility('n');
      expect(sent.url.path, '/v1/notices/n/eligibility');
      expect(ok!.noticeVersion, 2);
      expect(ok.eligibilityStatus, 'needs_check');
      expect(ok.score, isNull);
      expect(ok.reasonCodes, isEmpty);
      expect(ok.conditionResults.single.unknownReason, 'profile_missing');
      expect(
        await api(
          (_) async => http.Response(
            '{"error":{"code":"not_found","message":"x"}}',
            404,
          ),
        ).getEligibility('n'),
        isNull,
      );
      expect(
        await api(
          (_) async => http.Response(
            '{"error":{"code":"unavailable","message":"x"}}',
            503,
          ),
        ).getEligibility('n'),
        isNull,
      );
    });

    testWidgets('응답 머리는 바로 오지만 본문이 끝나지 않아도 8초에 null', (tester) async {
      final repo = ApiNoticeRepository(
        baseUrl: Uri.parse('https://api.example.invalid/'),
        tokenProvider: ({refresh = false}) async => 'good',
        client: MockClient.streaming((request, _) async {
          final body = StreamController<List<int>>(); // 닫지 않는다
          body.add(utf8.encode('{"notice_id":'));
          return http.StreamedResponse(body.stream, 200, headers: {'content-type': 'application/json'});
        }),
      );
      Recommendation? out = eligV(9);
      var done = false;
      repo.getEligibility('n').then((v) {
        out = v;
        done = true;
      });
      await tester.pump(const Duration(seconds: 7));
      expect(done, isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(done, isTrue);
      expect(out, isNull);
    });

    testWidgets('8초를 넘기면 null', (tester) async {
      final never = Completer<http.Response>();
      final repo = api((_) => never.future);
      Recommendation? out = eligV(9);
      var done = false;
      repo.getEligibility('n').then((v) {
        out = v;
        done = true;
      });
      await tester.pump(const Duration(seconds: 7));
      expect(done, isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(done, isTrue);
      expect(out, isNull);
    });
  });

  group('CachedNoticeRepository 판정 캐시', () {
    late EligRepo inner;
    late CachedNoticeRepository repo;
    setUp(() {
      inner = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => eligV(1),
      );
      repo = CachedNoticeRepository(inner);
    });

    test('두 번 불러도 한 번 요청한다', () async {
      await repo.getEligibility('n');
      await repo.getEligibility('n');
      expect(inner.eligCalls, 1);
    });

    test('프로필을 고치면 판정만 다시 받고, 공고 본문은 다시 받지 않는다', () async {
      await repo.getNotice('n');
      await repo.getEligibility('n');
      await repo.updateProfile(const UserProfile());
      await repo.getEligibility('n');
      await repo.getNotice('n');
      expect(inner.eligCalls, 2);
      expect(inner.noticeCalls, 1);
    });

    test('한 공고 버리기는 그 공고의 본문·판정 두 키만 버린다 (감싼 저장소 안쪽까지)', () async {
      await repo.getNotice('n');
      await repo.getEligibility('n');
      await repo.getNotice('other');
      final wrapped = CaseTrackingRepository(
        repo,
        ApplicationCaseStore(storage: MemoryCaseStorage()),
      );
      forgetCachedNotice(wrapped, 'n');
      await repo.getNotice('n');
      await repo.getEligibility('n');
      await repo.getNotice('other');
      expect(inner.noticeCalls, 3); // n 두 번 + other 한 번
      expect(inner.eligCalls, 2);
    });

    test('받지 못한 판정(null)은 남기지 않아 다음에 다시 묻는다', () async {
      var n = 0;
      final flaky = CachedNoticeRepository(
        EligRepo(
          noticeAt: (_) => noticeV(1),
          eligAt: (_) async => n++ == 0 ? null : eligV(1),
        ),
      );
      expect(await flaky.getEligibility('n'), isNull);
      expect(await flaky.getEligibility('n'), isNotNull);
    });
  });

  group('리포트: 같은 판정', () {
    testWidgets('저장함 경로(목록 판정 없음): 받은 판정으로 결론 카드와 체크리스트가 보인다', (tester) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => eligV(1),
      );
      await pumpReport(tester, repo);
      await tester.pumpAndSettle();
      expect(verdict(tester).take(3), ['조건', '확인 필요 1개', '재학 상태 · 재학생']);
      expect(findText('프로필 미입력'), findsWidgets);
      expect(_skeleton, findsNothing);
      expect(repo.eligCalls, 1);
    });

    testWidgets('목록 판정으로 연 화면과 받은 판정으로 연 화면의 체크리스트 줄이 같다', (tester) async {
      List<String> lines() => [
        for (final t in tester.widgetList<Text>(find.byType(Text)))
          if ((t.data ?? '').contains('프로필 미입력') ||
              (t.data ?? '').contains('재학'))
            t.data!,
      ];
      final fromList = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => null,
      );
      await pumpReport(tester, fromList, recommendation: eligV(1));
      await tester.pumpAndSettle();
      final a = lines();
      final verdictA = verdict(tester).take(2).toList();
      expect(a, isNotEmpty);
      final fetched = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => eligV(1),
      );
      await pumpReport(tester, fetched);
      await tester.pumpAndSettle();
      expect(lines(), a);
      expect(verdict(tester).take(2), verdictA);
    });

    testWidgets('목록 판정과 받은 판정(reason_codes 있음)으로 연 화면의 결론 카드(조건·이유·추천)와 추천 이유가 같다', (tester) async {
      const reasons = ['interest_match', 'major_match', 'deadline_timing', 'eligibility_needs_check'];
      await pumpReport(
        tester,
        EligRepo(noticeAt: (_) => noticeV(1), eligAt: (_) async => null),
        recommendation: eligV(1, reasons: reasons),
      );
      await tester.pumpAndSettle();
      final verdictA = verdict(tester);
      final whyA = _reasonSentences(tester);
      expect(verdictA, containsAllInOrder(['조건', '추천', '관심·전공 관련']));
      expect(find.text('추천 이유'), findsOneWidget);
      expect(whyA, ['관심 분야, 전공과 관련 있고 2주 안에 마감됩니다.']);

      final fetched = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => eligV(1, reasons: reasons),
      );
      await pumpReport(tester, fetched);
      await tester.pumpAndSettle();
      expect(fetched.eligCalls, 1);
      expect(verdict(tester), verdictA);
      expect(find.text('추천 이유'), findsOneWidget);
      expect(_reasonSentences(tester), whyA);
    });

    testWidgets('받은 판정에 reason_codes가 없거나 판정 이유뿐이면 추천 줄·추천 이유 구역이 없다', (tester) async {
      for (final reasons in [const <String>[], const ['eligibility_needs_check']]) {
        await pumpReport(
          tester,
          EligRepo(noticeAt: (_) => noticeV(1), eligAt: (_) async => eligV(1, reasons: reasons)),
        );
        await tester.pumpAndSettle();
        expect(verdict(tester), isNot(contains('추천')), reason: '$reasons');
        expect(verdict(tester).take(2), ['조건', startsWith('확인 필요 1개')]);
        expect(find.text('추천 이유'), findsNothing, reason: '$reasons');
      }
    });

    testWidgets('마감 임박(deadline_timing)과 판정 이유뿐이면 목록·저장함 경로 모두 추천 이유 구역이 없다', (tester) async {
      const reasons = ['deadline_timing', 'eligibility_needs_check'];
      await pumpReport(
        tester,
        EligRepo(noticeAt: (_) => noticeV(1), eligAt: (_) async => null),
        recommendation: eligV(1, reasons: reasons),
      );
      await tester.pumpAndSettle();
      expect(find.text('추천 이유'), findsNothing, reason: '목록 경로');
      expect(_reasonSentences(tester), isEmpty);

      final fetched = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => eligV(1, reasons: reasons),
      );
      await pumpReport(tester, fetched);
      await tester.pumpAndSettle();
      expect(fetched.eligCalls, 1);
      expect(find.text('추천 이유'), findsNothing, reason: '저장함 경로');
      expect(_reasonSentences(tester), isEmpty);
    });

    testWidgets('버전이 같은 목록 판정이 있으면 판정을 부르지 않는다', (tester) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => eligV(1),
      );
      await pumpReport(tester, repo, recommendation: eligV(1));
      await tester.pumpAndSettle();
      expect(repo.eligCalls, 0);
      expect(verdict(tester).take(2), ['조건', startsWith('확인 필요 1개')]);
    });

    testWidgets('넘긴 공고(shared)는 서버에 판정을 묻지 않는다', (tester) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => eligV(1),
      );
      final shared = SharedNoticeItem(
        id: 's1',
        createdAt: DateTime(2026, 10, 16),
        input: ShareInput.text,
        notice: noticeV(1),
        eligibilityStatus: 'needs_check',
        conditionResults: _missing,
      );
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: ReportScreen(
            key: UniqueKey(),
            repository: repo,
            noticeId: 'n',
            openUrl: (_) async => true,
            today: _today,
            shared: shared,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.eligCalls, 0);
      expect(repo.noticeCalls, 0);
      expect(verdict(tester).take(2), ['조건', startsWith('확인 필요 1개')]);
    });

    testWidgets('옛 서버(경로 없음, null): 지금처럼 판정 없이 보이고 기다림·오류·다시 시도가 없다', (
      tester,
    ) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => null,
      );
      await pumpReport(tester, repo);
      await tester.pumpAndSettle();
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(_skeleton, findsNothing);
      expect(findText('다시 시도'), findsNothing);
      expect(find.text('지원 전 체크리스트'), findsOneWidget);
    });
  });

  group('리포트: 버전 일치', () {
    testWidgets('목록 판정 v1 + 공고 v2: v1 판정을 보이지 않고 받은 v2 판정을 보인다', (
      tester,
    ) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(2),
        eligAt: (_) async => metV(2),
      );
      await pumpReport(tester, repo, recommendation: eligV(1)); // v1: 확인 필요
      await tester.pumpAndSettle();
      expect(repo.eligCalls, 1);
      expect(verdict(tester).take(2), ['조건', isNot(startsWith('확인 필요'))]);
      expect(find.text('확인 필요'), findsNothing);
      expect(find.text('조건 충족'), findsWidgets);
    });

    testWidgets('noticeVersion이 null인 목록 판정은 쓰지 않는다', (tester) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => metV(1),
      );
      await pumpReport(tester, repo, recommendation: eligV(null));
      await tester.pumpAndSettle();
      expect(repo.eligCalls, 1);
      expect(find.text('조건 충족'), findsWidgets);
      expect(find.text('확인 필요'), findsNothing);
    });

    testWidgets('캐시 판정 v1 + 공고 v2: 두 캐시를 버리고 한 번 다시 받아 v2 판정을 보인다', (
      tester,
    ) async {
      var serverVersion = 1;
      final inner = EligRepo(
        noticeAt: (_) => noticeV(serverVersion),
        eligAt: (_) async =>
            serverVersion == 1 ? eligV(1) : metV(serverVersion),
      );
      final repo = CachedNoticeRepository(inner);
      await repo.getEligibility('n'); // 판정 v1이 캐시에 남음
      serverVersion = 2; // 조건 수정
      inner.noticeCalls = 0;
      inner.eligCalls = 0;
      // 본문 캐시는 없으므로 공고는 v2, 판정은 캐시의 v1
      await pumpReport(tester, repo);
      await tester.pumpAndSettle();
      expect(inner.noticeCalls, 2); // 처음 한 번 + 버린 뒤 다시 한 번
      expect(inner.eligCalls, 1); // 캐시를 버린 뒤 다시 한 번만
      expect(find.text('조건 충족'), findsWidgets);
      expect(find.text('확인 필요'), findsNothing);
    });

    testWidgets('다시 받아도 어긋나면: 판정 없는 화면, 오류 문구 없음, 더 부르지 않음', (tester) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(2),
        eligAt: (_) async => eligV(1),
      );
      await pumpReport(tester, repo);
      await tester.pumpAndSettle();
      expect(repo.eligCalls, 2); // 처음 + 다시 한 번
      expect(repo.noticeCalls, 2);
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(find.text('확인 필요'), findsNothing);
      expect(findText('다시 시도'), findsNothing);
      await tester.pump(const Duration(seconds: 20));
      expect(repo.eligCalls, 2);
    });
  });

  group('리포트: 대기 한도', () {
    testWidgets('1.5초 안에 판정이 오면 자리표시 없이 한 번에 판정 있는 화면', (tester) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) =>
            Future.delayed(const Duration(milliseconds: 800), () => eligV(1)),
      );
      await pumpReport(tester, repo);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('지원 전 체크리스트'), findsNothing); // 아직 스켈레톤 화면
      await tester.pump(const Duration(milliseconds: 500)); // 900ms: 판정이 800ms에 왔으므로 한 번에 그림
      expect(verdict(tester).take(2), ['조건', startsWith('확인 필요 1개')]);
      expect(_skeleton, findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('판정이 늦으면(5초) 1.5초에 본문과 원문 버튼이 보이고, 5초에 판정으로 바뀐다', (
      tester,
    ) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) =>
            Future.delayed(const Duration(seconds: 5), () => eligV(1)),
      );
      await pumpReport(tester, repo);
      await tester.pump(const Duration(milliseconds: 1400));
      expect(find.text('지원 전 체크리스트'), findsNothing); // 1.5초 한도 안: 아직 스켈레톤 화면
      await tester.pump(const Duration(milliseconds: 200));
      // 본문은 보이고 조건 줄·체크리스트는 자리표시
      expect(find.text('[합성 샘플] 결론 카드 확인 공고'), findsWidgets);
      expect(find.text('지원 전 체크리스트'), findsOneWidget);
      expect(_skeleton, findsWidgets);
      expect(findText('프로필 미입력'), findsNothing);
      expect(verdict(tester).take(1), ['조건']);
      // 원문 버튼은 '보기'이고 눌린다
      final button = find.ancestor(
        of: findText('학교 공지에서 보기'),
        matching: find.byType(FilledButton),
      );
      expect(button, findsOneWidget);
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      await tester.pump(const Duration(seconds: 4));
      expect(_skeleton, findsNothing);
      expect(verdict(tester).take(2), ['조건', startsWith('확인 필요 1개')]);
      expect(findText('프로필 미입력'), findsWidgets);
      expect(
        findText('학교 공지에서 확인하기'),
        findsOneWidget,
      ); // needs_check 판정이 오면 이름이 바뀐다
      await tester.pumpAndSettle();
    });

    testWidgets('판정이 8초를 넘기면(null) 자리표시가 판정 없는 체크리스트로 바뀐다, 오류 문구 없음', (
      tester,
    ) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) => Future.delayed(const Duration(seconds: 8), () => null),
      );
      await pumpReport(tester, repo);
      await tester.pump(const Duration(milliseconds: 1600));
      expect(_skeleton, findsWidgets);
      await tester.pump(const Duration(seconds: 7));
      expect(_skeleton, findsNothing);
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(findText('학교 공지에서 보기'), findsOneWidget);
      expect(findText('다시 시도'), findsNothing);
      expect(find.text('지원 전 체크리스트'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('판정이 바로 실패(null)하면 기다림 없이 판정 없는 화면', (tester) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) async => null,
      );
      await pumpReport(tester, repo);
      await tester.pump(); // 공고·판정 응답
      await tester.pump(const Duration(milliseconds: 50));
      expect(_skeleton, findsNothing);
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      await tester.pumpAndSettle();
    });

    testWidgets('판정 요청이 예외로 끝나도 판정 없는 화면(오류 화면 아님)', (tester) async {
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) => Future.error(
          const RepositoryException(RepositoryErrorKind.unavailable),
        ),
      );
      await pumpReport(tester, repo);
      await tester.pumpAndSettle();
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(findText('다시 시도'), findsNothing);
    });

    testWidgets('자리표시 상태의 화면 읽기: 결론 카드가 조건 불러오는 중으로 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      final repo = EligRepo(
        noticeAt: (_) => noticeV(1),
        eligAt: (_) =>
            Future.delayed(const Duration(seconds: 5), () => eligV(1)),
      );
      await pumpReport(tester, repo);
      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.bySemanticsLabel(RegExp('조건 불러오는 중')), findsWidgets);
      await tester.pumpAndSettle();
      handle.dispose();
    });
  });

  group('리포트: 8초 한도와 닫힌 화면', () {
    testWidgets('늦게 온 어긋난 판정 + 다시 받기가 끝나지 않으면: 요청 시작 8초에 자리표시가 사라지고 버튼이 눌린다', (tester) async {
      final hang = Completer<Notice?>();
      final repo = _HangRefetchRepo(
        eligAt: (_) => Future.delayed(const Duration(seconds: 3), () => eligV(2)), // 공고는 v1
        hang: hang,
      );
      await pumpReport(tester, repo);
      await tester.pump(const Duration(milliseconds: 1600));
      expect(_skeleton, findsWidgets); // 자리표시
      await tester.pump(const Duration(seconds: 2)); // 3.6초: 어긋난 판정이 와서 다시 받는 중
      expect(_skeleton, findsWidgets);
      await tester.pump(const Duration(seconds: 3)); // 6.6초
      expect(_skeleton, findsWidgets);
      await tester.pump(const Duration(milliseconds: 1500)); // 8.1초: 판정 요청 시작 8초 지남
      expect(_skeleton, findsNothing);
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(find.text('지원 전 체크리스트'), findsOneWidget);
      final open = find.ancestor(of: findText('학교 공지에서 보기'), matching: find.byType(FilledButton));
      expect(tester.widget<FilledButton>(open).onPressed, isNotNull);
      expect(find.byTooltip('저장'), findsOneWidget);
      expect(findText('다시 시도'), findsNothing);
      // 한도 뒤에 끝나는 다시 받기는 무시한다
      hang.complete(noticeV(2));
      await tester.pumpAndSettle();
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(tester.takeException(), isNull);
    });

    testWidgets('화면을 닫은 뒤 어긋난 판정이 와도 다시 받지 않고 오류도 없다', (tester) async {
      final late = Completer<Recommendation?>();
      final repo = EligRepo(noticeAt: (_) => noticeV(1), eligAt: (_) => late.future);
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(theme: gwittimTheme(), navigatorKey: navKey, home: const Scaffold(body: Text('홈'))),
      );
      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ReportScreen(repository: repo, noticeId: 'n', openUrl: (_) async => true, today: _today),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1600));
      expect(_skeleton, findsWidgets); // 자리표시
      navKey.currentState!.pop();
      await tester.pumpAndSettle();
      final notices = repo.noticeCalls;
      final eligs = repo.eligCalls;
      late.complete(eligV(2)); // 공고는 v1이라 어긋남
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(repo.noticeCalls, notices);
      expect(repo.eligCalls, eligs);
    });

    testWidgets('공고가 8초 넘게 늦어도 한도 안(1초)에 온 같은 버전 판정은 버리지 않는다', (tester) async {
      final repo = _SlowNoticeRepo(
        delay: const Duration(seconds: 9),
        eligAt: (_) => Future.delayed(const Duration(seconds: 1), () => eligV(1)),
      );
      await pumpReport(tester, repo);
      await tester.pump(const Duration(seconds: 9)); // 공고 도착(판정 한도 8초는 이미 지남)
      await tester.pump();
      expect(_skeleton, findsNothing);
      expect(verdict(tester).take(2), ['조건', startsWith('확인 필요 1개')]);
      expect(findText('프로필 미입력'), findsWidgets);
      expect(repo.eligCalls, 1);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('한도(8초) 뒤 8.5초에 온 판정은 공고(9초)보다 먼저 와 있어도 버리고, 본문·원문 버튼은 보인다', (tester) async {
      final repo = _SlowNoticeRepo(
        delay: const Duration(seconds: 9),
        eligAt: (_) => Future.delayed(const Duration(milliseconds: 8500), () => eligV(1)),
      );
      await pumpReport(tester, repo);
      await tester.pump(const Duration(milliseconds: 8600)); // 한도 8초 지남, 판정 8.5초 도착, 공고는 아직
      expect(find.text('지원 전 체크리스트'), findsNothing); // 아직 공고를 기다리는 화면
      await tester.pump(const Duration(milliseconds: 400)); // 9초: 공고 도착
      await tester.pump();
      expect(_skeleton, findsNothing);
      expect(find.text('[합성 샘플] 결론 카드 확인 공고'), findsWidgets);
      expect(verdict(tester), isEmpty); // 조건 줄 없음(결론 카드 자체가 없음)
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(findText('프로필 미입력'), findsNothing);
      expect(find.text('지원 전 체크리스트'), findsOneWidget);
      final open = find.ancestor(of: findText('학교 공지에서 보기'), matching: find.byType(FilledButton));
      expect(tester.widget<FilledButton>(open).onPressed, isNotNull);
      expect(find.byTooltip('저장'), findsOneWidget);
      expect(findText('다시 시도'), findsNothing);
      expect(repo.eligCalls, 1);
      await tester.pumpAndSettle();
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(tester.takeException(), isNull);
    });

    testWidgets('공고가 8초 넘게 늦고 판정도 아직 안 왔으면 다시 받지 않고 판정 없이 보인다', (tester) async {
      final late = Completer<Recommendation?>();
      final repo = _SlowNoticeRepo(delay: const Duration(seconds: 9), eligAt: (_) => late.future);
      await pumpReport(tester, repo);
      await tester.pump(const Duration(seconds: 9));
      await tester.pump();
      expect(_skeleton, findsNothing);
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(find.text('지원 전 체크리스트'), findsOneWidget);
      late.complete(eligV(1)); // 한도 뒤 도착은 무시
      await tester.pumpAndSettle();
      expect(verdict(tester), isEmpty); // 판정 없음: 결론 카드 없이 머리 상태 줄만
      expect(statusLine(tester), '모집 중 · 마감일 없음');
      expect(repo.noticeCalls, 1);
      expect(tester.takeException(), isNull);
    });
  });
}

/// 공고 응답만 [delay]만큼 늦는 저장소
class _SlowNoticeRepo extends EligRepo {
  _SlowNoticeRepo({required this.delay, required super.eligAt}) : super(noticeAt: (_) => noticeV(1));

  final Duration delay;

  @override
  Future<Notice?> getNotice(String noticeId) {
    noticeCalls++;
    return Future.delayed(delay, () => noticeV(1));
  }
}

class _HangRefetchRepo extends EligRepo {
  _HangRefetchRepo({required super.eligAt, required this.hang}) : super(noticeAt: (_) => noticeV(1));

  final Completer<Notice?> hang;

  @override
  Future<Notice?> getNotice(String noticeId) {
    if (noticeCalls++ == 0) return Future.value(noticeV(1));
    return hang.future; // 다시 받기는 끝나지 않는다
  }
}
