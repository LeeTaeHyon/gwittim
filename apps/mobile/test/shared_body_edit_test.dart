// 넘긴 공고 본문 고치기 (D-091, docs/shared-body-edit-1206-spec.md §4.3). 합성 글만 쓴다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/data/shared_notices.dart';
import 'package:gwittim/share/share_inbox.dart';
import 'package:gwittim/share/share_services.dart';
import 'package:gwittim/share/text_ocr.dart';
import 'package:gwittim/ui/report_screen.dart';
import 'package:gwittim/ui/saved_screen.dart';
import 'package:gwittim/ui/share_flow.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

const _oldText =
    '[합성 샘플] 취업 역량 강화 특강 안내\n'
    '- 신청 기간: 12월 3일(목)까지\n'
    '- 특강 일시: 12월 1O일(목) 14시\n' // 캡처 인식 오탈자 흉내: 0 → O
    '- 문의: <휴대폰>';
const _fixedLine = '- 특강 일시: 12월 10일(목) 14시';
const _newText =
    '[합성 샘플] 취업 역량 강화 특강 안내\n'
    '- 신청 기간: 12월 3일(목)까지\n'
    '$_fixedLine\n'
    '- 문의: <휴대폰>';

SharedNoticeItem _item({required String id, required String text, String input = 'share_image_ocr'}) {
  final m =
      jsonDecode(File('../../fixtures/valid/shared_notice_response/item_with_text.json').readAsStringSync())
          as Map<String, dynamic>;
  m['id'] = id;
  m['text'] = text;
  m['input'] = input;
  final n = m['notice'] as Map<String, dynamic>;
  n['notice_id'] = 'n_$id';
  n['source_notice_id'] = id;
  return SharedNoticeItem.fromJson(m);
}

class _NoOcr implements TextOcr {
  @override
  Future<String> recognize(String imagePath) async => '';
}

enum _Reply { fresh, same, personal, fail }

class _EditRepo extends SampleNoticeRepository implements SharedNoticeApi {
  _EditRepo(this.old) : super(personalized: true) {
    items = [old];
  }

  final SharedNoticeItem old;
  late List<SharedNoticeItem> items;
  _Reply reply = _Reply.fresh;
  int deleteFailures = 0;
  final sent = <({String text, ShareInput input, bool? ocrEdited})>[];
  final deleteCalls = <String>[];
  int listCalls = 0;

  @override
  Future<SubmitSharedResult> submitShared({required String text, required ShareInput input, bool? ocrEdited}) async {
    sent.add((text: text, input: input, ocrEdited: ocrEdited));
    switch (reply) {
      case _Reply.fail:
        throw const RepositoryException(RepositoryErrorKind.rateLimited, fromServer: true);
      case _Reply.personal:
        return const SubmitSharedResult(null);
      case _Reply.same:
        return SubmitSharedResult(old);
      case _Reply.fresh:
        final fresh = _item(id: 'new-1', text: text, input: input.code);
        items = [fresh, ...items];
        return SubmitSharedResult(fresh);
    }
  }

  @override
  Future<List<SharedNoticeItem>> listShared() async {
    listCalls++;
    return items;
  }

  @override
  Future<void> deleteShared(String id) async {
    deleteCalls.add(id);
    if (deleteFailures > 0) {
      deleteFailures--;
      throw const RepositoryException(RepositoryErrorKind.unavailable);
    }
    items = [
      for (final i in items)
        if (i.id != id) i,
    ];
  }
}

ShareServices _services() => ShareServices(
  inbox: ShareInbox(),
  ocr: _NoOcr(),
  consent: MemoryShareConsentStore(shareConsentVersion), // 이미 동의함
);

final _today = DateTime(2026, 11, 26);

Future<void> _pumpReport(WidgetTester tester, _EditRepo repo, {ShareServices? share}) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(repo.preload);
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: gwittimTheme(),
      home: ReportScreen(
        repository: repo,
        noticeId: repo.old.notice.summary.noticeId,
        openUrl: (_) async => true,
        today: _today,
        shared: repo.old,
        share: share ?? _services(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Text _body(WidgetTester tester) => tester.widget<Text>(
  find.descendant(
    of: find.byType(SharedBodySection),
    matching: find.byWidgetPredicate((w) => w is Text && w.style?.fontSize == 15 && w.style?.height == 1.6),
  ),
);

/// '본문 고치기' → 입력 칸을 [text]로 바꾸고 '고쳐서 다시 분석'
Future<void> _editAndSend(WidgetTester tester, {String text = _newText}) async {
  await tester.tap(find.text('본문 고치기'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('share-input')), text);
  await tester.pumpAndSettle();
  await tester.tap(find.text('고쳐서 다시 분석'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('고치기 모드 확인 화면: 저장된 본문·고치기 제목·버튼', (tester) async {
    final repo = _EditRepo(_item(id: 'old-1', text: _oldText));
    await _pumpReport(tester, repo);
    await tester.tap(find.text('본문 고치기'));
    await tester.pumpAndSettle();
    expect(find.text('넘긴 글 고치기'), findsOneWidget);
    expect(find.text('넘길 공고 확인'), findsNothing);
    expect(find.text('고쳐서 다시 분석'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('share-input'))).controller!.text, _oldText);
    // 캡처 글이면 확인 화면의 기존 인식 안내도 그대로
    expect(findTextContaining('인식한 글자가 틀릴 수 있습니다'), findsOneWidget);
  });

  testWidgets('새 항목이면 예전 항목을 지우고 결과 화면을 새 항목으로 바꾼다', (tester) async {
    final repo = _EditRepo(_item(id: 'old-1', text: _oldText));
    await _pumpReport(tester, repo);
    await _editAndSend(tester);
    expect(repo.sent.single.input, ShareInput.imageOcr);
    expect(repo.sent.single.ocrEdited, isTrue);
    expect(repo.sent.single.text, contains(_fixedLine));
    expect(repo.deleteCalls, ['old-1']);
    expect(find.byType(ShareConfirmScreen), findsNothing);
    expect(find.byType(ReportScreen), findsOneWidget);
    expect(_body(tester).data, contains(_fixedLine));
    expect(findText('고친 글로 다시 분석했습니다.'), findsOneWidget);
    // 바뀐 결과 화면에서도 다시 고칠 수 있다
    expect(find.text('본문 고치기'), findsOneWidget);
    // 뒤로 가면 예전 결과 화면이 남아 있지 않다
    expect(Navigator.of(tester.element(find.byType(ReportScreen))).canPop(), isFalse);
  });

  testWidgets('캡처가 아닌 글은 ocrEdited를 보내지 않는다', (tester) async {
    final repo = _EditRepo(_item(id: 'old-1', text: _oldText, input: 'paste'));
    await _pumpReport(tester, repo);
    await _editAndSend(tester);
    expect(repo.sent.single.input, ShareInput.paste);
    expect(repo.sent.single.ocrEdited, isNull);
    expect(repo.deleteCalls, ['old-1']);
  });

  testWidgets('같은 id(서버 중복 처리)면 지우지 않고 확인 화면만 닫는다', (tester) async {
    final repo = _EditRepo(_item(id: 'old-1', text: _oldText))..reply = _Reply.same;
    await _pumpReport(tester, repo);
    await _editAndSend(tester, text: '$_oldText  ');
    expect(repo.sent, hasLength(1));
    expect(repo.deleteCalls, isEmpty);
    expect(find.byType(ShareConfirmScreen), findsNothing);
    expect(_body(tester).data, _oldText);
    expect(findText('고친 글로 다시 분석했습니다.'), findsNothing);
  });

  testWidgets('개인 알림으로 거절되면 예전 항목을 두고 확인 화면에 안내', (tester) async {
    final repo = _EditRepo(_item(id: 'old-1', text: _oldText))..reply = _Reply.personal;
    await _pumpReport(tester, repo);
    await _editAndSend(tester);
    expect(repo.deleteCalls, isEmpty);
    expect(find.byType(ShareConfirmScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('share-problem')), findsOneWidget);
    expect(findText('개인 알림이라 분류하지 않습니다.'), findsOneWidget);
  });

  testWidgets('오류(상한 등)면 예전 항목을 두고 기존 오류 문구', (tester) async {
    final repo = _EditRepo(_item(id: 'old-1', text: _oldText))..reply = _Reply.fail;
    await _pumpReport(tester, repo);
    await _editAndSend(tester);
    expect(repo.deleteCalls, isEmpty);
    expect(find.byType(ShareConfirmScreen), findsOneWidget);
    expect(findText('오늘 넘길 수 있는 공고 수를 넘었습니다. 내일 다시 시도해 주세요.'), findsOneWidget);
  });

  testWidgets('예전 항목 지우기가 한 번 실패하면 다시 시도한다', (tester) async {
    final repo = _EditRepo(_item(id: 'old-1', text: _oldText))..deleteFailures = 1;
    await _pumpReport(tester, repo);
    await _editAndSend(tester);
    expect(repo.deleteCalls, ['old-1', 'old-1']);
    expect(repo.items.map((i) => i.id), ['new-1']);
    expect(_body(tester).data, contains(_fixedLine));
  });

  testWidgets('다시 시도해도 지우지 못하면 둘 다 남기고 새 항목을 보인다(알려진 한계)', (tester) async {
    final repo = _EditRepo(_item(id: 'old-1', text: _oldText))..deleteFailures = 5;
    await _pumpReport(tester, repo);
    await _editAndSend(tester);
    expect(repo.deleteCalls, ['old-1', 'old-1']);
    expect(repo.items.map((i) => i.id), ['new-1', 'old-1']);
    expect(_body(tester).data, contains(_fixedLine));
  });

  testWidgets('저장함: 고친 뒤 돌아오면 넘긴 공고 목록을 다시 읽는다', (tester) async {
    final repo = _EditRepo(_item(id: 'old-1', text: _oldText));
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(repo.preload);
    await tester.pumpWidget(
      MaterialApp(
        theme: gwittimTheme(),
        home: Scaffold(
          body: SavedScreen(repository: repo, openUrl: (_) async => true, today: _today, share: _services()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final before = repo.listCalls;
    await tester.tap(findText(repo.old.notice.summary.title).first); // 목록 제목은 keepTitle로 감쌈
    await tester.pumpAndSettle();
    await _editAndSend(tester);
    expect(repo.listCalls, greaterThan(before));
    Navigator.of(tester.element(find.byType(ReportScreen))).pop(); // 앱 머리줄은 기본 뒤로 버튼이 아니다
    await tester.pumpAndSettle();
    expect(find.byType(SavedScreen), findsOneWidget);
    expect(find.byType(ReportScreen), findsNothing);
    expect(repo.items.map((i) => i.id), ['new-1']);
    expect(findText(repo.old.notice.summary.title), findsOneWidget); // 목록에 고친 항목 한 건만
  });
}
