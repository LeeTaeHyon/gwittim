// 웹에서 찾은 공고 저장(D-095, docs/web-search-save-1211-spec.md §5). 합성 글만 쓴다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/api_repository.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/data/shared_notices.dart';
import 'package:gwittim/share/share_inbox.dart';
import 'package:gwittim/share/share_services.dart';
import 'package:gwittim/ui/first_tips.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/saved_screen.dart';
import 'package:gwittim/ui/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'finders.dart';

Map<String, dynamic> _json() =>
    jsonDecode(File('../../fixtures/valid/shared_notice_response/item_with_text.json').readAsStringSync())
        as Map<String, dynamic>;

SharedNoticeItem _item({
  required String id,
  required String input,
  String? url,
  String title = '[합성 샘플] 취업 역량 강화 특강 안내',
  String? status,
}) {
  final m = _json();
  m['id'] = id;
  m['input'] = input;
  (m['notice'] as Map)['title'] = title;
  (m['notice'] as Map)['notice_id'] = 'n_$id';
  (m['notice'] as Map)['apply_url'] = url;
  if (status != null) (m['eligibility'] as Map)['eligibility_status'] = status;
  return SharedNoticeItem.fromJson(m);
}

class _Repo extends SampleNoticeRepository implements SharedNoticeApi {
  _Repo(this.items) : super(personalized: true);

  List<SharedNoticeItem> items;
  final deleted = <String>[];

  @override
  Future<SubmitSharedResult> submitShared({required String text, required ShareInput input, bool? ocrEdited}) async =>
      const SubmitSharedResult(null);

  @override
  Future<List<SharedNoticeItem>> listShared() async => items;

  @override
  Future<void> deleteShared(String id) async {
    deleted.add(id);
    items = [
      for (final i in items)
        if (i.id != id) i,
    ];
  }
}

ShareServices _services() => ShareServices(inbox: ShareInbox(), consent: MemoryShareConsentStore(shareConsentVersion));

Future<void> _pumpSaved(
  WidgetTester tester,
  _Repo repo, {
  bool withShare = true,
  Size size = const Size(800, 2400),
  double ratio = 1,
  FirstTips? tips,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  await tester.runAsync(repo.preload);
  Widget home = Scaffold(
    body: SavedScreen(
      repository: repo,
      openUrl: (_) async => true,
      today: DateTime(2026, 11, 26),
      share: withShare ? _services() : null,
    ),
  );
  if (tips != null) home = FirstTipScope(notifier: tips, child: home);
  await tester.pumpWidget(MaterialApp(theme: gwittimTheme(), home: home));
  await tester.pumpAndSettle();
}

Future<void> _pumpReport(WidgetTester tester, SharedNoticeItem item, {ShareServices? share}) async {
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = SampleNoticeRepository(personalized: true);
  await tester.runAsync(repo.preload);
  await tester.pumpWidget(
    MaterialApp(
      theme: gwittimTheme(),
      home: ReportScreen(
        key: UniqueKey(),
        repository: repo,
        noticeId: item.notice.summary.noticeId,
        openUrl: (_) async => true,
        today: DateTime(2026, 11, 26),
        shared: item,
        share: share,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('입력 방법·요청 본문', () {
    test('fromCode: web_search는 webSearch, 모르는 값은 paste', () {
      expect(ShareInput.fromCode('web_search'), ShareInput.webSearch);
      expect(ShareInput.fromCode('unknown'), ShareInput.paste);
      expect(_item(id: 'w', input: 'web_search').fromWebSearch, isTrue);
      expect(_item(id: 'p', input: 'paste').fromWebSearch, isFalse);
    });

    test('submitShared: webSearch 본문에는 consent_version 키가 없고 paste에는 있다', () async {
      final seen = <Map<String, dynamic>>[];
      final repo = ApiNoticeRepository(
        baseUrl: Uri.parse('https://api.example.invalid/'),
        tokenProvider: ({refresh = false}) async => 'good',
        client: MockClient((req) async {
          seen.add(jsonDecode(req.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({'stored': false}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      await repo.submitShared(text: '글', input: ShareInput.webSearch);
      await repo.submitShared(text: '글', input: ShareInput.paste);
      expect(seen[0], {'text': '글', 'input': 'web_search'});
      expect(seen[0].containsKey('consent_version'), isFalse);
      expect(seen[1]['consent_version'], shareConsentVersion);
    });
  });

  group('저장함', () {
    testWidgets('웹·카톡 두 묶음: 제목 순서, 머리줄 건수, 줄 끝 저장·넘김', (tester) async {
      final repo = _Repo([
        _item(id: 'k1', input: 'paste', title: '카톡 합성 공고'),
        _item(id: 'w1', input: 'web_search', title: '웹 합성 공고'),
      ]);
      await _pumpSaved(tester, repo);
      expect(findText('웹 1 · 카톡 1'), findsOneWidget);
      final web = tester.getTopLeft(findText('웹에서 찾은 공고')).dy;
      final kakao = tester.getTopLeft(findText('카톡에서 넘긴 공고')).dy;
      expect(web, lessThan(kakao));
      expect(find.descendant(of: find.byKey(const ValueKey('shared-w1')), matching: findTextContaining('11월 26일 저장')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('shared-k1')), matching: findTextContaining('11월 26일 넘김')), findsOneWidget);
    });

    testWidgets('웹 묶음은 카톡 넘기기 기능이 없어도 보이고, 카톡 묶음은 숨는다', (tester) async {
      final repo = _Repo([
        _item(id: 'k1', input: 'paste', title: '카톡 합성 공고'),
        _item(id: 'w1', input: 'web_search', title: '웹 합성 공고'),
      ]);
      await _pumpSaved(tester, repo, withShare: false);
      expect(findText('웹에서 찾은 공고'), findsOneWidget);
      expect(findText('카톡에서 넘긴 공고'), findsNothing);
    });

    testWidgets('웹만 있으면 머리줄은 웹 건수만', (tester) async {
      await _pumpSaved(tester, _Repo([_item(id: 'w1', input: 'web_search')]));
      expect(findText('웹 1'), findsOneWidget);
    });

    testWidgets('웹만 있으면 첫 1회 말풍선이 없다', (tester) async {
      await _pumpSaved(tester, _Repo([_item(id: 'w1', input: 'web_search')]), tips: FirstTips());
      expect(findTextContaining('카톡에서 넘긴 공고가 여기 모입니다'), findsNothing);
      expect(findText('웹에서 찾은 공고'), findsOneWidget);
    });

    testWidgets('카톡이 있으면 말풍선이 카톡 묶음 위에 뜬다', (tester) async {
      final repo = _Repo([_item(id: 'k1', input: 'paste'), _item(id: 'w1', input: 'web_search', title: '웹 합성 공고')]);
      await _pumpSaved(tester, repo, tips: FirstTips());
      final tip = findTextContaining('카톡에서 넘긴 공고가 여기 모입니다');
      expect(tip, findsOneWidget);
      expect(tester.getTopLeft(tip).dy, greaterThan(tester.getTopLeft(findText('웹에서 찾은 공고')).dy));
      expect(tester.getTopLeft(tip).dy, lessThan(tester.getTopLeft(findText('카톡에서 넘긴 공고')).dy));
    });

    testWidgets('웹 항목 삭제: 저장한 공고가 삭제되었습니다, 카톡 항목은 넘긴 공고가 삭제되었습니다', (tester) async {
      final repo = _Repo([
        _item(id: 'k1', input: 'paste', title: '카톡 합성 공고'),
        _item(id: 'w1', input: 'web_search', title: '웹 합성 공고'),
      ]);
      await _pumpSaved(tester, repo);
      await tester.tap(find.byKey(const ValueKey('shared-delete-w1')));
      await tester.pumpAndSettle();
      expect(repo.deleted, ['w1']);
      expect(findText('저장한 공고가 삭제되었습니다.'), findsOneWidget);
      expect(findText('웹에서 찾은 공고'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('shared-delete-k1')));
      await tester.pumpAndSettle();
      expect(findText('넘긴 공고가 삭제되었습니다.'), findsOneWidget);
    });

    // 시험 글꼴은 실제보다 넓다(Ahem). 넘침 오류와 오른쪽 끝만 본다
    testWidgets('360 폭: 건수가 가장 긴 머리줄(저장·웹·카톡)도 넘치지 않는다', (tester) async {
      final repo = _Repo([
        _item(id: 'k1', input: 'paste', title: '카톡 합성 공고'),
        _item(id: 'w1', input: 'web_search', title: '웹 합성 공고'),
      ]);
      await _pumpSaved(tester, repo, size: const Size(1080, 2340), ratio: 3);
      expect(tester.takeException(), isNull);
      final count = tester.getRect(findText('웹 1 · 카톡 1'));
      expect(count.right, lessThanOrEqualTo(360));
    });
  });

  group('결과 화면', () {
    testWidgets('웹 항목: 출처·저장 표시, 넘긴 글 칸·본문 고치기·날짜 안내 없음, 원문에서 보기', (tester) async {
      await _pumpReport(
        tester,
        _item(id: 'w1', input: 'web_search', url: 'https://example.org/contest/1', status: 'met'),
        share: _services(), // 카톡 항목이면 '본문 고치기'가 뜨는 조건
      );
      expect(findText('웹에서 찾은 공고'), findsOneWidget);
      expect(findText('카카오톡에서 넘긴 공고'), findsNothing);
      expect(findTextContaining('26일(목) 저장'), findsWidgets);
      expect(findTextContaining('넘김'), findsNothing);
      expect(find.byType(SharedBodySection), findsNothing);
      expect(findText('본문 고치기'), findsNothing);
      expect(findTextContaining("위 '본문 고치기'"), findsNothing);
      await tester.scrollUntilVisible(findText('원문에서 보기'), 300, scrollable: find.byType(Scrollable).first);
      expect(findText('원문에서 보기'), findsOneWidget);
      expect(findText('링크 열기'), findsNothing);
    });

    testWidgets('웹 항목이 확인 필요면 원문에서 확인하기, 학교 사이트 주소여도 신청 사이트로 바꾸지 않는다', (tester) async {
      await _pumpReport(
        tester,
        _item(id: 'w2', input: 'web_search', url: 'https://www.mjc.ac.kr/board/1', status: 'needs_check'),
      );
      await tester.scrollUntilVisible(findText('원문에서 확인하기'), 300, scrollable: find.byType(Scrollable).first);
      expect(findText('원문에서 확인하기'), findsOneWidget);
      expect(findText('신청 사이트 열기'), findsNothing);
    });

    testWidgets('웹 항목 주소가 없으면 원문 주소가 없습니다', (tester) async {
      await _pumpReport(tester, _item(id: 'w3', input: 'web_search'));
      await tester.scrollUntilVisible(findText('원문 주소가 없습니다.'), 300, scrollable: find.byType(Scrollable).first);
      expect(findText('원문 주소가 없습니다.'), findsOneWidget);
    });

    testWidgets('카톡 paste 항목은 그대로(넘김·넘긴 글 칸·링크 열기)', (tester) async {
      await _pumpReport(tester, _item(id: 'k1', input: 'paste', url: 'https://example.org/contest/1'), share: _services());
      expect(findText('본문 고치기'), findsOneWidget);
      expect(findTextContaining("날짜가 틀리면 위 '본문 고치기'"), findsOneWidget);
      expect(findText('카카오톡에서 넘긴 공고'), findsOneWidget);
      expect(findTextContaining('26일(목) 넘김'), findsWidgets);
      expect(find.byType(SharedBodySection), findsOneWidget);
      await tester.scrollUntilVisible(findText('링크 열기'), 300, scrollable: find.byType(Scrollable).first);
      expect(findText('링크 열기'), findsOneWidget);
    });
  });
}
