import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/common.dart';
import 'package:gwittim/ui/legal.dart';
import 'package:gwittim/ui/profile_screen.dart';

import 'finders.dart';

/// 프로필 저장만 실패한다.
class SaveFails extends SampleNoticeRepository {
  SaveFails() : super(personalized: false);

  @override
  Future<void> updateProfile(UserProfile profile) async =>
      throw const RepositoryException(RepositoryErrorKind.unavailable);
}

void main() {
  Future<T> openProfile<T extends SampleNoticeRepository>(
    WidgetTester tester, {
    T? repository,
    Future<void> Function()? onSignOut,
    OpenUrl? openUrl,
  }) async {
    final repo = repository ?? SampleNoticeRepository(personalized: false) as T;
    await tester.runAsync(repo.preload);
    await tester.pumpWidget(
      GwittimApp(
        repository: repo,
        openUrl: openUrl ?? (_) async => true,
        today: DateTime(2026, 10, 17),
        briefingStore: MemoryBriefingStore(alwaysShown: true),
        onSignOut: onSignOut,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('내 정보')); // 홈 머리 오른쪽
    await tester.pumpAndSettle();
    return repo;
  }

  Finder profileList() => find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first;
  Finder editList() => find.descendant(of: find.byType(ProfileEditScreen), matching: find.byType(Scrollable)).first;

  Future<void> tapIn(WidgetTester tester, Finder list, Finder finder) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: list);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// 고른 개수는 단계 제목 옆에 있다. 아래로 내려가 있으면 위로 올려서 본다.
  Future<void> expectCount(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(find.text(text), -200, scrollable: editList());
    expect(find.text(text), findsOneWidget);
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
  }

  testWidgets('요약 카드 → 안내 → 설정. 비어 있으면 아직 입력하지 않았다고 보인다', (tester) async {
    await openProfile(tester);
    expect(find.text('내 정보'), findsWidgets);
    expect(find.text('입력한 정보 없음'), findsOneWidget);
    expect(find.text('입력하기'), findsOneWidget);
    expect(find.text('입력한 정보는 추천에만 사용'), findsOneWidget);
    expect(findTextContaining('성적·학번은 받지 않습니다'), findsOneWidget);

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('입력한 정보 없음'), lessThan(top('입력한 정보는 추천에만 사용')));
    await tester.scrollUntilVisible(find.text('라이트'), 200, scrollable: profileList());
    await tester.ensureVisible(find.text('다크')); // 이용 칸이 늘어 가장자리에 걸치지 않게
    await tester.pumpAndSettle();
    expect(top('설정'), lessThan(top('화면')));
    expect(find.text('계정'), findsNothing); // 로그인 모드가 아니면 계정 칸이 없다
  });

  testWidgets('졸업이면 학년 대신 졸업만 보인다 (요약 카드·홈 머리)', (tester) async {
    final repo = SampleNoticeRepository(personalized: false);
    await repo.updateProfile(
      const UserProfile(
        universityId: 'mjc',
        majorId: 'mjc.computer_engineering',
        grade: 2,
        enrollmentStatus: 'graduated',
      ),
    );
    await openProfile(tester, repository: repo);
    expect(find.text('명지전문대학 컴퓨터공학과 · 졸업'), findsOneWidget);
    expect(find.textContaining('2학년'), findsNothing);
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(find.text('컴퓨터공학과 졸업'), findsOneWidget);
  });

  testWidgets('세 단계로 고치고 마지막 단계에서 저장하면 요약 카드가 바뀐다', (tester) async {
    final repo = await openProfile(tester);
    await tester.tap(find.text('입력하기'));
    await tester.pumpAndSettle();

    // 1단계 학적
    expect(find.bySemanticsLabel('1/3단계'), findsOneWidget);
    expect(find.text('명지전문대학'), findsNothing); // 학교는 기본값 없이 비어 있다 (사용자가 말하지 않은 값을 채우지 않음)
    expect(find.text('저장하기'), findsNothing);
    await tapIn(tester, editList(), find.text('학교'));
    await tester.tap(find.text('명지전문대학'));
    await tester.pumpAndSettle();
    expect(find.text('명지전문대학'), findsOneWidget);
    await tapIn(tester, editList(), find.text('2학년'));
    await tapIn(tester, editList(), find.text('2학년')); // 고른 칸을 다시 누르면 비운다
    await tapIn(tester, editList(), find.text('3학년'));
    await tapIn(tester, editList(), find.text('휴학'));
    await tapIn(tester, editList(), find.text('학과'));
    await tester.tap(find.text('컴퓨터공학과'));
    await tester.pumpAndSettle();
    expect(find.text('컴퓨터공학과'), findsOneWidget);
    await next(tester);

    // 2단계 관심 분야: 칩을 여러 개 고르면 개수를 보이고, 다시 누르면 뺀다
    expect(find.bySemanticsLabel('2/3단계'), findsOneWidget);
    expect(find.text('0/5개 선택'), findsOneWidget);
    // 학과 졸업생이 많이 가는 분야를 먼저 보이지만 미리 고르지 않는다 (D-020)
    expect(find.text('컴퓨터공학과 졸업생이 많이 가는 분야'), findsOneWidget);
    expect(findTextContaining('커리어넷 학과정보'), findsOneWidget);
    // 추천 칸에 나온 분야는 아래 '그 밖의 분야'에 다시 나오지 않는다(1차 사용성 시험 3회)
    expect(find.text('소프트웨어 개발'), findsOneWidget);
    expect(find.text('그 밖의 분야'), findsOneWidget);
    await tapIn(tester, editList(), find.text('소프트웨어 개발'));
    await tapIn(tester, editList(), find.text('AI·데이터'));
    await expectCount(tester, '2/5개 선택');
    await tapIn(tester, editList(), find.text('소프트웨어 개발'));
    await expectCount(tester, '1/5개 선택');

    // 뒤로 가면 앞 단계로, 고른 값은 남아 있다
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('1/3단계'), findsOneWidget);
    expect(find.text('컴퓨터공학과'), findsOneWidget);
    await next(tester);
    expect(find.text('1/5개 선택'), findsOneWidget);
    await next(tester);

    // 3단계 희망 직무 → 저장하기
    expect(find.bySemanticsLabel('3/3단계'), findsOneWidget);
    await tapIn(tester, editList(), find.text('소프트웨어 개발자'));
    await tester.tap(find.text('저장하기'));
    await tester.pumpAndSettle();
    expect(find.text('프로필이 저장되었습니다.'), findsOneWidget);
    expect(find.byType(ProfileEditScreen), findsNothing);

    final p = (await repo.getProfile())!;
    expect(p.universityId, 'mjc');
    expect(p.majorId, 'mjc.computer_engineering');
    expect(p.grade, 3);
    expect(p.enrollmentStatus, 'on_leave');
    expect(p.interestIds, ['ai_data']);
    expect(p.targetRoleIds, ['software_developer']);

    expect(find.text('명지전문대학 컴퓨터공학과 3학년 · 휴학'), findsOneWidget);
    expect(find.text('AI·데이터'), findsOneWidget);
    expect(find.text('소프트웨어 개발자'), findsOneWidget);
    expect(find.text('고치기'), findsOneWidget);
  });

  group('목록에 없는 학교 (D-043)', () {
    final consent = AgentConsent(version: 'v-test', agreedAt: DateTime.utc(2026, 11, 20));

    Future<SampleNoticeRepository> openEdit(WidgetTester tester, [UserProfile? saved]) async {
      final repo = SampleNoticeRepository(personalized: false);
      if (saved != null) await repo.updateProfile(saved);
      await openProfile(tester, repository: repo);
      await tester.tap(find.text(saved == null ? '입력하기' : '고치기'));
      await tester.pumpAndSettle();
      return repo;
    }

    Finder inDialog(String text) => find.descendant(of: find.byType(Dialog), matching: find.text(text));

    Future<void> pickSchool(WidgetTester tester, String name) async {
      await tapIn(tester, editList(), find.text('학교'));
      await tester.tap(inDialog(name));
      await tester.pumpAndSettle();
    }

    Future<void> saveAll(WidgetTester tester) async {
      await next(tester);
      await next(tester);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
    }

    testWidgets('학교 선택지는 선택 안 함, 명지전문대학, 목록에 없는 학교 세 가지', (tester) async {
      await openEdit(tester);
      await tapIn(tester, editList(), find.text('학교'));
      expect(inDialog('선택 안 함'), findsOneWidget);
      expect(inDialog('명지전문대학'), findsOneWidget);
      expect(inDialog('목록에 없는 학교'), findsOneWidget);
    });

    testWidgets('목록에 없는 학교를 고르면 학과 칸이 꺼지고 안내가 보이며, 저장 값은 학과 없음', (tester) async {
      final repo = await openEdit(
        tester,
        UserProfile(universityId: 'mjc', majorId: 'mjc.computer_engineering', agentConsent: consent),
      );
      expect(find.text('컴퓨터공학과'), findsOneWidget);
      await pickSchool(tester, '목록에 없는 학교');
      expect(find.text('목록에 없는 학교'), findsOneWidget);
      expect(find.text('학과'), findsNothing);
      expect(find.text('컴퓨터공학과'), findsNothing);
      expect(find.text('학교 공지는 지원 학교 학생에게만 보입니다. 교외 공모전은 그대로 추천됩니다.'), findsOneWidget);
      await saveAll(tester);

      final p = (await repo.getProfile())!;
      expect(p.universityId, 'unlisted');
      expect(p.majorId, isNull);
      expect(p.agentConsent?.version, 'v-test'); // 동의 기록은 그대로 이어 보낸다 (#118)
      expect(find.text('목록에 없는 학교'), findsOneWidget); // 요약 카드
    });

    testWidgets('선택 안 함으로 학교를 비우면 null로 저장되고 명지로 채워지지 않는다', (tester) async {
      final repo = await openEdit(tester, const UserProfile(universityId: 'mjc', interestIds: ['software']));
      await pickSchool(tester, '선택 안 함');
      expect(find.text('명지전문대학'), findsNothing);
      await saveAll(tester);
      expect((await repo.getProfile())!.universityId, isNull);
    });
  });

  group('숭의여자대학교 (D-045)', () {
    Finder inDialog(String text) => find.descendant(of: find.byType(Dialog), matching: find.text(text));

    Future<void> pickSchool(WidgetTester tester, String name) async {
      await tapIn(tester, editList(), find.text('학교'));
      await tester.tap(inDialog(name));
      await tester.pumpAndSettle();
    }

    testWidgets('학교 선택지는 사전 순서대로 선택 안 함, 명지, 숭의, 목록에 없는 학교', (tester) async {
      await openProfile(tester);
      await tester.tap(find.text('입력하기'));
      await tester.pumpAndSettle();
      await tapIn(tester, editList(), find.text('학교'));
      final names = tester.widgetList<Text>(find.descendant(of: find.byType(Dialog), matching: find.byType(Text)));
      final order = [for (final t in names) t.data].whereType<String>().where(
        (s) => ['선택 안 함', '명지전문대학', '숭의여자대학교', '목록에 없는 학교'].contains(s),
      );
      expect(order.toList(), ['선택 안 함', '명지전문대학', '숭의여자대학교', '목록에 없는 학교']);
    });

    testWidgets('숭의를 고르면 숭의 학과만 보이고 sewu로 저장되며, 학교를 바꾸면 학과가 비워진다', (tester) async {
      final repo = await openProfile(tester);
      await tester.tap(find.text('입력하기'));
      await tester.pumpAndSettle();

      await pickSchool(tester, '숭의여자대학교');
      await tapIn(tester, editList(), find.text('학과'));
      final sewuMajors = (await tester.runAsync(() => repo.dictionary('majors')))!.where((m) => m.universityId == 'sewu');
      expect(sewuMajors, isNotEmpty);
      expect(inDialog('컴퓨터공학과'), findsNothing); // 명지 학과
      final first = sewuMajors.first;
      await tester.tap(inDialog(first.name));
      await tester.pumpAndSettle();
      expect(find.text(first.name), findsOneWidget);

      // 관심 분야 단계: 통계가 없는 학과라도 화면이 정상이다
      await next(tester);
      expect(findTextContaining('졸업생이 많이 가는 분야'), findsNothing);
      expect(find.text('소프트웨어 개발'), findsOneWidget);
      await tester.tap(find.byTooltip('뒤로'));
      await tester.pumpAndSettle();

      await pickSchool(tester, '명지전문대학');
      expect(find.text(first.name), findsNothing); // 다른 학교 학과는 남지 않는다
      expect(findTextContaining('학교가 바뀌어 학과 선택을 지웠습니다'), findsOneWidget);
      await pickSchool(tester, '숭의여자대학교');
      expect(find.text(first.name), findsNothing);
      await tapIn(tester, editList(), find.text('학과'));
      await tester.tap(inDialog(first.name));
      await tester.pumpAndSettle();

      await next(tester);
      await next(tester);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      final p = (await repo.getProfile())!;
      expect(p.universityId, 'sewu');
      expect(p.majorId, first.id);
      expect(find.text('숭의여자대학교 ${first.name}'), findsOneWidget);
    });

    testWidgets('학과를 먼저 고르고 그 학과의 학교를 고르면 학과가 남는다 (1차 사용성 시험 3회)', (tester) async {
      final repo = await openProfile(tester);
      await tester.tap(find.text('입력하기'));
      await tester.pumpAndSettle();
      await pickSchool(tester, '선택 안 함');
      await tapIn(tester, editList(), find.text('학과'));
      await tester.tap(inDialog('컴퓨터공학과'));
      await tester.pumpAndSettle();

      await pickSchool(tester, '명지전문대학');
      expect(find.text('컴퓨터공학과'), findsOneWidget);
      expect(findTextContaining('학교가 바뀌어 학과 선택을 지웠습니다'), findsNothing);

      await next(tester);
      await next(tester);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      final p = (await repo.getProfile())!;
      expect(p.universityId, 'mjc');
      expect(p.majorId, isNotNull);
    });

    testWidgets('학교를 선택 안 함으로 두면 학과 칸은 그대로 있다 (기존 동작)', (tester) async {
      await openProfile(tester);
      await tester.tap(find.text('입력하기'));
      await tester.pumpAndSettle();
      expect(find.text('학과'), findsWidgets);
    });
  });

  testWidgets('학과를 고르지 않았으면 관심 분야 단계에 학과 통계 칸이 없다', (tester) async {
    await openProfile(tester);
    await tester.tap(find.text('입력하기'));
    await tester.pumpAndSettle();
    await next(tester);
    expect(find.textContaining('졸업생이 많이 가는 분야'), findsNothing);
    expect(find.text('전체 분야'), findsNothing);
    expect(find.text('소프트웨어 개발'), findsOneWidget);
  });

  testWidgets('관심 분야는 최대 5개, 3개를 넘기면 안내가 남는다 (D-031)', (tester) async {
    await openProfile(tester);
    await tester.tap(find.text('입력하기'));
    await tester.pumpAndSettle();
    await next(tester);
    for (final name in ['AI·데이터', '소프트웨어 개발', '정보보안']) {
      await tapIn(tester, editList(), find.text(name));
    }
    expect(findTextContaining('추천이 더 정확'), findsNothing);
    await tapIn(tester, editList(), find.text('전자·하드웨어'));
    await expectCount(tester, '4/5개 선택');
    expect(findTextContaining('추천이 더 정확'), findsOneWidget);
    await tapIn(tester, editList(), find.text('기계·제조'));
    // 6번째는 고르지 않고 짧게 알린다
    await tapIn(tester, editList(), find.text('건설·공간정보'));
    expect(find.text('최대 5개까지 선택할 수 있습니다.'), findsOneWidget);
    await expectCount(tester, '5/5개 선택');
    await tapIn(tester, editList(), find.text('AI·데이터')); // 빼는 것은 언제나 된다
    await expectCount(tester, '4/5개 선택');
  });

  testWidgets('예전에 5개보다 많이 저장했으면 줄여야 넘어간다 (D-031)', (tester) async {
    final repo = SampleNoticeRepository(personalized: false);
    await repo.updateProfile(
      const UserProfile(
        universityId: 'mjc',
        interestIds: ['ai_data', 'construction_spatial', 'design', 'electronics_hw', 'mechanical_manufacturing', 'security'],
      ),
    );
    await openProfile(tester, repository: repo);
    await tester.tap(find.text('고치기'));
    await tester.pumpAndSettle();
    await next(tester);
    expect(findTextContaining('1개를 해제해'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '다음')).onPressed, isNull);
    await tapIn(tester, editList(), find.text('디자인'));
    await expectCount(tester, '5/5개 선택');
    expect(findTextContaining('추천이 더 정확'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '다음')).onPressed, isNotNull);
  });

  testWidgets('저장에 실패하면 알리고 입력은 남긴다', (tester) async {
    await openProfile(tester, repository: SaveFails());
    await tester.tap(find.text('입력하기'));
    await tester.pumpAndSettle();
    await next(tester);
    await tapIn(tester, editList(), find.text('AI·데이터'));
    await next(tester);
    await tester.tap(find.text('저장하기'));
    await tester.pumpAndSettle();
    expect(find.text('잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.byType(ProfileEditScreen), findsOneWidget);
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(find.text('1/5개 선택'), findsOneWidget);
  });

  testWidgets('학과 선택 팝업: 가운데에 뜨고, 고른 학과에 체크, 이름으로 찾고 고르면 닫힌다', (tester) async {
    await openProfile(tester);
    await tester.tap(find.text('입력하기'));
    await tester.pumpAndSettle();
    await tapIn(tester, editList(), find.text('학교'));
    await tester.tap(find.text('명지전문대학'));
    await tester.pumpAndSettle();
    await tapIn(tester, editList(), find.text('학과'));
    final sheet = find.byType(Dialog);
    Finder inSheet(Finder f) => find.descendant(of: sheet, matching: f);
    expect(inSheet(find.text('학과 선택')), findsOneWidget);
    final screen = tester.getRect(find.byType(MaterialApp));
    final card = tester.getRect(inSheet(find.byType(Material)).first);
    expect(card.center.dx, moreOrLessEquals(screen.center.dx));
    expect(card.bottom, lessThan(screen.bottom)); // 바닥에 붙지 않는다
    expect(inSheet(find.byIcon(Icons.check_rounded)), findsOneWidget); // '선택 안 함'에 체크
    expect(inSheet(find.text('선택 안 함')), findsOneWidget);

    await tester.enterText(inSheet(find.byType(TextField)), '보안');
    await tester.pumpAndSettle();
    expect(inSheet(find.text('컴퓨터보안공학과')), findsOneWidget);
    expect(inSheet(find.text('컴퓨터공학과')), findsNothing);
    expect(inSheet(find.text('선택 안 함')), findsNothing);

    await tester.enterText(inSheet(find.byType(TextField)), '없는학과');
    await tester.pumpAndSettle();
    expect(inSheet(find.text('일치하는 학과가 없습니다')), findsOneWidget);

    await tester.enterText(inSheet(find.byType(TextField)), '보안');
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text('컴퓨터보안공학과')));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(find.text('컴퓨터보안공학과'), findsOneWidget); // 학과 줄에 보인다

    // 닫기 버튼은 고르지 않고 닫는다
    await tapIn(tester, editList(), find.text('학과'));
    await tester.tap(find.descendant(of: sheet, matching: find.byTooltip('닫기')));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(find.text('컴퓨터보안공학과'), findsOneWidget);
  });

  testWidgets('학과를 "선택 안 함"으로 되돌리면 비워 저장한다', (tester) async {
    final repo = await openProfile(tester);
    await tester.tap(find.text('입력하기'));
    await tester.pumpAndSettle();
    await tapIn(tester, editList(), find.text('학교'));
    await tester.tap(find.text('명지전문대학'));
    await tester.pumpAndSettle();
    await tapIn(tester, editList(), find.text('학과'));
    await tester.tap(find.text('컴퓨터공학과'));
    await tester.pumpAndSettle();
    await tapIn(tester, editList(), find.text('학과'));
    await tester.tap(find.text('선택 안 함').last);
    await tester.pumpAndSettle();
    await next(tester);
    await next(tester);
    await tester.tap(find.text('저장하기'));
    await tester.pumpAndSettle();
    expect((await repo.getProfile())!.majorId, isNull);
    expect((await repo.getProfile())!.grade, isNull); // 고르지 않은 항목은 추정하지 않음
    expect((await repo.getProfile())!.interestIds, isEmpty);
  });

  testWidgets('고른 칸 바탕은 양옆으로 미끄러지고, 비우면 그 자리에서 흐려진다', (tester) async {
    await openProfile(tester);
    final thumb = find.byKey(const ValueKey('segment-thumb'));
    await tester.scrollUntilVisible(find.text('라이트'), 200, scrollable: profileList());
    await tester.ensureVisible(find.text('다크')); // 이용 칸이 늘어 가장자리에 걸치지 않게
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    double x() => tester.getCenter(thumb).dx;
    double center(String label) => tester.getCenter(find.text(label)).dx;
    expect(x(), moreOrLessEquals(center('시스템 설정'), epsilon: 1));

    await tester.tap(find.text('다크'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(x(), greaterThan(center('시스템 설정') + 1)); // 가는 중
    expect(x(), lessThan(center('다크') - 1));
    Brightness brightness() => Theme.of(tester.element(find.byType(ProfileScreen))).brightness;
    expect(brightness(), Brightness.light); // 테마는 바탕이 다 미끄러진 뒤에 바뀐다
    await tester.pumpAndSettle();
    expect(x(), moreOrLessEquals(center('다크'), epsilon: 1));
    expect(brightness(), Brightness.dark);

    // 고치기의 학년: 고른 칸을 다시 누르면 바탕이 그 자리에서 흐려진다
    await tester.scrollUntilVisible(find.text('입력하기'), -200, scrollable: profileList());
    await tester.ensureVisible(find.text('입력하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('입력하기'));
    await tester.pumpAndSettle();
    final grade = find.descendant(
      of: find.ancestor(of: find.text('2학년'), matching: find.byType(LayoutBuilder)).first,
      matching: thumb,
    );
    double opacity() =>
        tester.widget<AnimatedOpacity>(find.descendant(of: grade, matching: find.byType(AnimatedOpacity))).opacity;
    expect(opacity(), 0); // 아직 고르지 않음
    await tapIn(tester, editList(), find.text('3학년'));
    expect(opacity(), 1);
    expect(tester.getCenter(grade).dx, moreOrLessEquals(center('3학년'), epsilon: 1));
    await tapIn(tester, editList(), find.text('3학년'));
    expect(opacity(), 0);
    expect(tester.getCenter(grade).dx, moreOrLessEquals(center('3학년'), epsilon: 1));
  });

  testWidgets('애니메이션 줄이기 설정이면 고른 칸 바탕이 바로 옮겨 간다', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await openProfile(tester);
    await tester.scrollUntilVisible(find.text('라이트'), 200, scrollable: profileList());
    await tester.ensureVisible(find.text('다크')); // 이용 칸이 늘어 가장자리에 걸치지 않게
    await tester.pumpAndSettle();
    await tester.tap(find.text('다크'));
    await tester.pump();
    await tester.pump();
    expect(
      tester.getCenter(find.byKey(const ValueKey('segment-thumb'))).dx,
      moreOrLessEquals(tester.getCenter(find.text('다크')).dx, epsilon: 1),
    );
  });

  testWidgets('앱 정보: 이용약관·개인정보 처리방침 줄을 누르면 문서가 열린다 (D-030)', (tester) async {
    final opened = <Uri>[];
    await openProfile(
      tester,
      openUrl: (url) async {
        opened.add(url);
        return true;
      },
    );
    await tapIn(tester, profileList(), find.text('이용약관'));
    await tapIn(tester, profileList(), find.text('개인정보 처리방침'));
    expect(opened, [termsUrl, privacyUrl]);
  });

  testWidgets('계정: 로그아웃은 동작하고, 탈퇴 연결이 없으면 준비 중으로 안내한다', (tester) async {
    var signedOut = 0;
    // 프로필이 없으면 로그인 모드에서 입력 단계가 먼저 뜬다. 계정 칸만 보므로 프로필이 있는 상태로 시작한다.
    await openProfile(tester, repository: SampleNoticeRepository(), onSignOut: () async => signedOut++);
    await tapIn(tester, profileList(), find.text('탈퇴하기'));
    expect(find.text('탈퇴 기능은 준비 중입니다.'), findsOneWidget);
    expect(findText('탈퇴하면 프로필과 저장한 공고가 삭제됩니다. 공고 자체는 그대로 남습니다.'), findsOneWidget);
    expect(signedOut, 0);

    await tapIn(tester, profileList(), find.text('로그아웃'));
    expect(signedOut, 1);
  });
}
