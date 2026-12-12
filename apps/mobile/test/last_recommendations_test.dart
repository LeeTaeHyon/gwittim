import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/api_repository.dart';
import 'package:gwittim/data/application_case.dart';
import 'package:gwittim/data/cached_repository.dart';
import 'package:gwittim/data/last_recommendations.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/common.dart';
import 'package:gwittim/ui/skeleton.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'case_fakes.dart';
import 'finders.dart';
import 'home_v2_test.dart' show SlowHomeRepo, headerEnabled, rel, today;

class _Repo extends SlowHomeRepo implements HasLastRecommendations {
  _Repo(this.lastRecommendations);

  @override
  final LastRecommendations lastRecommendations;
}

const body = '''
{
  "mode":"latest","generated_at":"2026-11-29T00:00:00Z","next_cursor":null,
  "items":[{
    "recommendation":{"notice_id":"old","eligibility_status":"needs_check"},
    "notice":{"notice_id":"old","notice_version":1,"title":"지난 목록","category":"etc","lifecycle_status":"active"}
  }]
}
''';

void main() {
  late SharedPreferences prefs;
  late LastRecommendations last;
  late DateTime now;
  String? uid;
  LastRecommendations session() =>
      LastRecommendations(prefs, const {}, () => uid, now: () => now);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    now = today;
    uid = 'first';
    last = session();
  });

  Future<_Repo> start(WidgetTester tester) async {
    final repo = _Repo(session());
    await tester.pumpWidget(
      GwittimApp(
        repository: CachedNoticeRepository(repo),
        openUrl: (_) async => true,
        today: today,
        briefingStore: MemoryBriefingStore(alwaysShown: true),
      ),
    );
    return repo;
  }

  testWidgets('재시작 첫 프레임 → 서버 미리보기 → 최종 홈', (tester) async {
    await last.save(body);
    final repo = await start(tester);
    expect(findText('지난 목록'), findsOneWidget);
    expect(headerEnabled(tester, '내 정보'), isFalse);
    repo.recommendationsGate.complete(
      RecommendationList(
        mode: 'personalized',
        generatedAt: now,
        items: [
          rel(
            summaryOf('new', title: '새 목록', deadline: dateOnly('2026-12-03')),
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // 기존 목록 줄의 퇴장
    await tester.pump();
    expect(findText('지난 목록'), findsNothing);
    expect(findText('새 목록'), findsOneWidget);
    expect(headerEnabled(tester, '내 정보'), isFalse);
    repo.savedGate.complete([]);
    repo.profileGate.complete(const UserProfile());
    await tester.pumpAndSettle();
    expect(headerEnabled(tester, '내 정보'), isTrue);
    expect(findText('지난 목록'), findsNothing);
    expect(findText('새 목록'), findsWidgets);
  });

  testWidgets('서버 미리보기 뒤 저장본이 생겨도 기존 목록을 다시 읽지 않는다', (tester) async {
    final repo = await start(tester);
    repo.recommendationsGate.complete(
      RecommendationList(
        mode: 'personalized',
        generatedAt: now,
        items: [rel(summaryOf('new', title: '새 목록', deadline: dateOnly('2026-12-03')))],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(findText('새 목록'), findsOneWidget);
    await last.save(body);
    repo.savedGate.complete([]);
    repo.profileGate.complete(const UserProfile());
    await tester.pumpAndSettle();
    expect(findText('지난 목록'), findsNothing);
    expect(findText('새 목록'), findsWidgets);
  });

  testWidgets('저장본 첫 프레임부터 신청을 끝낸 공고는 제외한다', (tester) async {
    await last.save(body);
    await PrefsCaseStorage().save({'old': caseOf('old', CaseState.applied)});
    await start(tester);
    expect(findText('지난 목록'), findsNothing);
    expect(find.byType(HomeSkeleton), findsOneWidget);
  });

  for (final reason in ['없음', '다른 계정', '만료', '깨진 JSON', '깨진 응답']) {
    testWidgets('저장본 $reason → 스켈레톤', (tester) async {
      if (reason != '없음') await last.save(body);
      if (reason == '다른 계정') uid = 'other';
      if (reason == '만료') now = now.add(const Duration(hours: 73));
      if (reason == '깨진 JSON') {
        await prefs.setString(LastRecommendations.key, '{');
      }
      if (reason == '깨진 응답') await last.save('{');
      await start(tester);
      expect(find.byType(HomeSkeleton), findsOneWidget);
    });
  }

  testWidgets('추천 요청 실패 시 저장본 대신 오류 화면', (tester) async {
    await last.save(body);
    final repo = await start(tester);
    repo.savedGate.complete([]);
    repo.profileGate.complete(null);
    repo.recommendationsGate.completeError(Exception());
    await tester.pumpAndSettle();
    expect(findText('지난 목록'), findsNothing);
    expect(find.byType(MessageView), findsOneWidget);
    expect(last.read(), isNotNull);
  });

  test('uid 미확인·계정 전환·로그아웃 후에는 쓰지 않는다', () async {
    uid = null;
    await session().save(body);
    uid = 'second';
    await last.save(body);
    expect(prefs.containsKey(LastRecommendations.key), isFalse);
    uid = 'first';
    await last.clear();
    await last.save(body);
    expect(prefs.containsKey(LastRecommendations.key), isFalse);
  });

  test('검색·분류 제외, 프로필 변경과 새로 고침은 원문 교체, 실패하면 유지', () async {
    var response = body;
    final repo = CachedNoticeRepository(
      ApiNoticeRepository(
        baseUrl: Uri.parse('https://api.example.invalid/'),
        tokenProvider: ({refresh = false}) async => 'test',
        lastRecommendations: last,
        client: MockClient(
          (_) async => http.Response.bytes(utf8.encode(response), 200),
        ),
      ),
    );
    String savedBody() =>
        jsonDecode(prefs.getString(LastRecommendations.key)!)['body'] as String;
    await repo.listRecommendations();
    expect(savedBody(), body);
    response = body.replaceAll('지난 목록', '검색');
    await repo.searchNotices(query: '검색');
    await repo.searchNotices(category: 'etc');
    expect(savedBody(), body);
    await repo.updateProfile(const UserProfile());
    response = body.replaceAll('지난 목록', '수정');
    await repo.listRecommendations();
    expect(savedBody(), response);
    repo.forget();
    response = body.replaceAll('지난 목록', '갱신');
    await repo.listRecommendations();
    expect(savedBody(), response);
    repo.forget();
    response = '{';
    await expectLater(repo.listRecommendations(), throwsFormatException);
    expect(last.read()!.items.single.notice.title, '갱신');
  });

  test('새로 고침 응답이 먼저 오면 늦은 이전 응답은 저장하지 않는다', () async {
    final first = Completer<http.Response>();
    var count = 0;
    final repo = ApiNoticeRepository(
      baseUrl: Uri.parse('https://api.example.invalid/'),
      tokenProvider: ({refresh = false}) async => 'test',
      lastRecommendations: last,
      client: MockClient(
        (_) async => ++count == 1
            ? first.future
            : http.Response.bytes(
                utf8.encode(body.replaceAll('지난 목록', '최신')),
                200,
              ),
      ),
    );
    final old = repo.listRecommendations();
    await repo.listRecommendations();
    first.complete(http.Response.bytes(utf8.encode(body), 200));
    await old;
    expect(session().read()!.items.single.notice.title, '최신');
  });
}
