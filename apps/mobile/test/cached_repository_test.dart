import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/cached_repository.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/theme.dart';

/// 샘플 저장소에 요청 횟수를 센다. [failNext]이면 다음 추천 목록 요청이 실패한다.
class CountingRepository extends SampleNoticeRepository {
  final calls = <String, int>{};
  bool failNext = false;
  Completer<void>? gate;

  void _count(String name) => calls[name] = (calls[name] ?? 0) + 1;

  @override
  Future<RecommendationList> listRecommendations() async {
    _count('recommendations');
    await gate?.future;
    if (failNext) {
      failNext = false;
      throw const RepositoryException(RepositoryErrorKind.unavailable);
    }
    return super.listRecommendations();
  }

  @override
  Future<List<SavedEntry>> listSaved() {
    _count('saved');
    return super.listSaved();
  }

  @override
  Future<UserProfile?> getProfile() {
    _count('profile');
    return super.getProfile();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CountingRepository inner;
  late DateTime now;
  late CachedNoticeRepository repo;

  setUp(() async {
    inner = CountingRepository();
    await inner.preload();
    now = DateTime(2026, 11, 1, 9);
    repo = CachedNoticeRepository(inner, now: () => now);
  });

  test('동시에 부른 같은 요청은 한 번만 보낸다', () async {
    inner.gate = Completer();
    final a = repo.listRecommendations();
    final b = repo.listRecommendations();
    inner.gate!.complete();
    expect(identical(await a, await b), isTrue);
    expect(inner.calls['recommendations'], 1);
  });

  test('받은 응답은 5분 동안 다시 쓰고, 지나면 다시 받는다', () async {
    await repo.listRecommendations();
    now = now.add(const Duration(minutes: 4));
    await repo.listRecommendations();
    expect(inner.calls['recommendations'], 1);
    now = now.add(const Duration(minutes: 2));
    await repo.listRecommendations();
    expect(inner.calls['recommendations'], 2);
  });

  test('저장·저장 취소는 저장 목록을, 프로필 저장은 프로필과 추천 목록을 버린다', () async {
    await repo.listSaved();
    await repo.listRecommendations();
    await repo.saveNotice('n_synthetic_0001');
    await repo.listSaved();
    await repo.listRecommendations();
    expect(inner.calls['saved'], 2);
    expect(inner.calls['recommendations'], 1);

    await repo.deleteSaved('n_synthetic_0001');
    await repo.listSaved();
    expect(inner.calls['saved'], 3);

    final profile = await repo.getProfile();
    await repo.getProfile();
    final before = inner.calls['profile']!; // 샘플 저장소는 추천 목록을 만들 때도 프로필을 읽는다
    await repo.updateProfile(profile!);
    await repo.getProfile();
    expect(inner.calls['profile'], before + 1);
    await repo.listRecommendations();
    expect(inner.calls['recommendations'], 2);
  });

  test('실패한 응답은 남기지 않는다', () async {
    inner.failNext = true;
    await expectLater(repo.listRecommendations(), throwsA(isA<RepositoryException>()));
    await repo.listRecommendations();
    expect(inner.calls['recommendations'], 2);
  });

  test('당겨서 새로 고침은 모두 버린다', () async {
    await repo.listRecommendations();
    await repo.listSaved();
    forgetCached(repo);
    await repo.listRecommendations();
    await repo.listSaved();
    expect(inner.calls['recommendations'], 2);
    expect(inner.calls['saved'], 2);
  });

  testWidgets('앱을 켜면 네 탭이 추천 목록·저장 목록을 한 번씩만 받는다', (tester) async {
    tester.view.physicalSize = const Size(800, 2400); // 홈 전체가 한 화면에 보이게
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final counting = CountingRepository();
    await tester.runAsync(counting.preload);
    await tester.pumpWidget(
      GwittimApp(
        repository: CachedNoticeRepository(counting),
        openUrl: (_) async => true,
        today: DateTime(2026, 10, 17),
        briefingStore: MemoryBriefingStore(alwaysShown: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('첫 할 일'), findsOneWidget); // 홈이 다 그려졌다 (D-050). D-082: 저장 없는 샘플의 다음 마감 1건은 첫 할 일 카드로 올라온다
    expect(counting.calls['recommendations'], 1);
    expect(counting.calls['saved'], 1);
  });

  testWidgets('뒤로 갔던 앱이 돌아오면: 같은 날 잠깐이면 그대로, 날짜가 바뀌었거나 30분 지났으면 다시 받는다', (tester) async {
    final counting = CountingRepository();
    await tester.runAsync(counting.preload);
    var now = DateTime(2026, 10, 17, 23, 40);
    await tester.pumpWidget(
      GwMaterialApp(
        themeController: ThemeController(),
        home: HomeShell(
          repository: CachedNoticeRepository(counting),
          openUrl: (_) async => true,
          briefingStore: MemoryBriefingStore(alwaysShown: true),
          themeController: ThemeController(),
          today: DateTime(2026, 10, 17),
          clock: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(counting.calls['recommendations'], 1);

    Future<void> away(Duration d) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(d);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    await away(const Duration(minutes: 5)); // 23:45, 같은 날
    expect(counting.calls['recommendations'], 1);

    await away(const Duration(minutes: 20)); // 다음 날 00:05
    expect(counting.calls['recommendations'], 2);
    expect(counting.calls['saved'], 2);

    await away(const Duration(minutes: 30)); // 같은 날 00:35, 30분 지남
    expect(counting.calls['recommendations'], 3);
  });

  testWidgets('화면을 켜 둔 채 자정을 넘기면 다시 받는다', (tester) async {
    final counting = CountingRepository();
    await tester.runAsync(counting.preload);
    await tester.pumpWidget(
      GwMaterialApp(
        themeController: ThemeController(),
        home: HomeShell(
          repository: CachedNoticeRepository(counting),
          openUrl: (_) async => true,
          briefingStore: MemoryBriefingStore(alwaysShown: true),
          themeController: ThemeController(),
          today: DateTime(2026, 10, 17),
          clock: () => DateTime(2026, 10, 17, 23, 59, 30),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(counting.calls['recommendations'], 1);

    await tester.pump(const Duration(seconds: 29));
    expect(counting.calls['recommendations'], 1);
    await tester.pump(const Duration(seconds: 2)); // 00:00:01
    await tester.pumpAndSettle();
    expect(counting.calls['recommendations'], 2);
    expect(counting.calls['saved'], 2);
  });
}
