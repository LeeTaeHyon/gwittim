import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/data/shared_notices.dart';
import 'package:gwittim/share/clipboard_suggest.dart';
import 'package:gwittim/share/image_pick.dart';
import 'package:gwittim/share/share_guide.dart';
import 'package:gwittim/share/share_inbox.dart';
import 'package:gwittim/share/share_prepare.dart';
import 'package:gwittim/share/share_services.dart';
import 'package:gwittim/share/text_ocr.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/home_screen.dart';
import 'package:gwittim/ui/saved_screen.dart';
import 'package:gwittim/ui/share_flow.dart';
import 'package:gwittim/ui/theme.dart';

import 'finders.dart';

// 카카오톡 공고 넘기기 (D-058). 합성 글만 쓴다.

const _notice =
    '[합성 샘플] 취업 역량 강화 특강 안내\n'
    '- 신청 기간: 12월 3일(목)까지\n'
    '- 특강 일시: 12월 10일(목) 14시\n'
    '- 대상: 재학생 누구나\n'
    '- 문의: 학번 2024123456, 010-1234-5678';

SharedNoticeItem _item() {
  final json = jsonDecode(
    File('../../fixtures/valid/shared_notice_response/item.json')
        .readAsStringSync(),
  );
  return SharedNoticeItem.fromJson(json as Map<String, dynamic>);
}

class _FakeOcr implements TextOcr {
  _FakeOcr(this.text);

  final String text;
  final paths = <String>[];

  @override
  Future<String> recognize(String imagePath) async {
    paths.add(imagePath);
    return text;
  }
}

class _FakePicker implements ShareImagePicker {
  _FakePicker(this.path);

  final String? path;
  int calls = 0;

  @override
  Future<String?> pick() async {
    calls++;
    return path;
  }
}

class _FakeClip implements ClipboardSource {
  _FakeClip(this.text);

  String? text;
  int reads = 0;

  @override
  Future<bool> hasStrings() async => text != null;

  @override
  Future<String?> readText() async {
    reads++;
    return text;
  }
}

/// 저장한 공고가 없는 넘기기 저장소
class _NoSavedShareRepo extends _ShareRepo {
  @override
  Future<List<SavedEntry>> listSaved() async => const [];
}

class _ShareRepo extends SampleNoticeRepository implements SharedNoticeApi {
  _ShareRepo() : super(personalized: true);

  final sent = <({String text, ShareInput input, bool? ocrEdited})>[];
  final deleted = <String>[];
  List<SharedNoticeItem> items = [];
  bool personal = false;
  bool fail = false;

  @override
  Future<SubmitSharedResult> submitShared({
    required String text,
    required ShareInput input,
    bool? ocrEdited,
  }) async {
    if (fail) throw Exception('synthetic failure');
    sent.add((text: text, input: input, ocrEdited: ocrEdited));
    return SubmitSharedResult(personal ? null : _item());
  }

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

ShareServices _services({String ocrText = '', String? consentVersion, ShareGuideStore? guide}) =>
    ShareServices(
      inbox: ShareInbox(),
      ocr: _FakeOcr(ocrText),
      consent: MemoryShareConsentStore(consentVersion),
      guide: guide ?? MemoryShareGuideStore(),
    );

Future<void> _pump(WidgetTester tester, Widget home, _ShareRepo repo) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(repo.preload);
  await tester.pumpWidget(MaterialApp(key: UniqueKey(), theme: gwittimTheme(), home: home));
  await tester.pumpAndSettle();
}

Widget _confirm(
  _ShareRepo repo,
  ShareServices share, {
  String text = '',
  ShareInput input = ShareInput.paste,
  String? image,
}) => ShareConfirmScreen(
  key: UniqueKey(),
  repository: repo,
  openUrl: (_) async => true,
  share: share,
  input: input,
  initialText: text,
  imagePath: image,
  today: DateTime(2026, 11, 26),
);

void main() {
  group('보내기 전 가리기', () {
    test('학번·휴대폰을 가리고 개수를 센다', () {
      final prep = prepareShare(_notice);
      expect(prep.masked, contains('<학번>'));
      expect(prep.masked, contains('<휴대폰>'));
      expect(prep.masked, isNot(contains('2024123456')));
      expect(prep.masked, isNot(contains('010-1234-5678')));
      expect(prep.maskedCount, 2);
      expect(prep.sendable, isTrue);
    });

    test('개인 알림·잡음은 보낼 수 없다, 참여 학생 안내는 보낼 수 있다', () {
      expect(
        prepareShare(
          '[합성 과목] 합성프로그래밍 801반 학습 안내입니다.\n아직 수강하지 않았습니다. 수강기한 안에 수강해 주세요.',
        ).isPersonal,
        isTrue,
      );
      expect(
        prepareShare('[합성 센터] 합성 결과 안내\n2024000001 학생의 결과: 합격 처리가 완료되었습니다.')
            .isPersonal,
        isTrue,
      );
      expect(
        prepareShare('안녕하세요. 합성 센터입니다.\n문의: 합성센터 000-0000\n[합성 센터]').isPersonal,
        isTrue,
      );
      expect(
        prepareShare('[합성 센터] 합성 프로그램에 참여해 주셔서 감사합니다. 다음 주 일정을 안내합니다.')
            .isPersonal,
        isFalse,
      );
    });

    test('너무 짧은 글은 보낼 수 없다', () {
      expect(prepareShare('짧은 글').sendable, isFalse);
    });
  });

  group('공유 받기', () {
    test('네이티브 값을 글·이미지로 읽는다', () {
      expect(
        (parseShare({'kind': 'text', 'text': '합성 글'}) as SharedText).text,
        '합성 글',
      );
      expect(
        (parseShare({
          'kind': 'image',
          'path': '/cache/a.img',
        }) as SharedImage).path,
        '/cache/a.img',
      );
      expect(parseShare({'kind': 'text', 'text': '  '}), isNull);
      expect(parseShare({'kind': 'video'}), isNull);
    });

    testWidgets('콜드 스타트로 받은 공유를 한 번만 넘겨준다', (tester) async {
      const channel = MethodChannel('kr.gwittim.gwittim/share');
      var calls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls++;
            return calls == 1 ? {'kind': 'text', 'text': '합성 공유 글'} : null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final inbox = ShareInbox(channel: channel);
      await inbox.start();
      expect((inbox.consume() as SharedText).text, '합성 공유 글');
      expect(inbox.consume(), isNull);
    });
  });

  group('확인 화면', () {
    testWidgets('가려지는 부분을 미리 보이고, 동의 전에는 보내지 않는다', (tester) async {
      final repo = _ShareRepo();
      final share = _services();
      await _pump(
        tester,
        _confirm(repo, share, text: _notice, input: ShareInput.text),
        repo,
      );
      expect(findText('학번 1곳·휴대폰 번호 1곳을 가렸습니다.'), findsOneWidget);
      final preview = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('share-preview')),
          matching: find.byType(Text),
        ),
      );
      expect(
        preview.textSpan!.toPlainText(),
        allOf(
          contains('<학번>'),
          contains('<휴대폰>'),
          isNot(contains('2024123456')),
        ),
      );

      await tester.tap(find.text('보내기'));
      await tester.pumpAndSettle();
      expect(findText('카톡 공고 넘기기 안내'), findsOneWidget);
      await tester.tap(find.text('동의하지 않음'));
      await tester.pumpAndSettle();
      expect(repo.sent, isEmpty); // 동의 전에는 서버로 보내지 않는다
      expect(await share.consent.readVersion(), isNull);
    });

    testWidgets('동의하면 가린 글만 보내고 결과 화면을 연다', (tester) async {
      final repo = _ShareRepo();
      final share = _services();
      await _pump(
        tester,
        _confirm(repo, share, text: _notice, input: ShareInput.text),
        repo,
      );
      await tester.tap(find.text('보내기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('동의하고 보내기'));
      await tester.pumpAndSettle();
      expect(repo.sent, hasLength(1));
      expect(repo.sent.single.input, ShareInput.text);
      expect(repo.sent.single.ocrEdited, isNull);
      expect(
        repo.sent.single.text,
        allOf(
          contains('<학번>'),
          isNot(contains('2024123456')),
          isNot(contains('010-1234-5678')),
        ),
      );
      expect(await share.consent.readVersion(), shareConsentVersion);
      expect(findText('카카오톡에서 넘긴 공고'), findsWidgets); // 결과 화면 출처 표시
      expect(findTextContaining('원문 링크가 없습니다'), findsOneWidget);
    });

    testWidgets('이미 동의했으면 바로 보낸다. 개인 알림은 보내기가 막힌다', (tester) async {
      final repo = _ShareRepo();
      final share = _services(consentVersion: shareConsentVersion);
      await _pump(
        tester,
        _confirm(repo, share, text: _notice, input: ShareInput.paste),
        repo,
      );
      await tester.tap(find.text('보내기'));
      await tester.pumpAndSettle();
      expect(repo.sent, hasLength(1));
      expect(repo.sent.single.input, ShareInput.paste);

      final personal = _ShareRepo();
      await _pump(
        tester,
        _confirm(
          personal,
          share,
          text:
              '[합성 과목] 합성프로그래밍 801반 학습 안내입니다.\n아직 수강하지 않았습니다. 수강기한 안에 수강해 주세요.',
        ),
        personal,
      );
      expect(findText('개인 알림이라 분류하지 않습니다.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '보내기'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('캡처 이미지는 글자 인식 뒤 입력칸에 넣고, 고치면 수정으로 표시한다', (tester) async {
      final repo = _ShareRepo();
      final ocr = _FakeOcr(_notice);
      final share = ShareServices(
        inbox: ShareInbox(),
        ocr: ocr,
        consent: MemoryShareConsentStore(shareConsentVersion),
      );
      await _pump(
        tester,
        _confirm(
          repo,
          share,
          input: ShareInput.imageOcr,
          image: '/cache/none.img',
        ),
        repo,
      );
      expect(ocr.paths, ['/cache/none.img']);
      expect(findText('인식한 글자가 틀릴 수 있습니다. 확인 뒤 보내십시오.'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('share-input')))
            .controller!
            .text,
        _notice,
      );

      await tester.enterText(
        find.byKey(const ValueKey('share-input')),
        '$_notice\n- 장소: 합성관 101호',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('보내기'));
      await tester.pumpAndSettle();
      expect(repo.sent.single.input, ShareInput.imageOcr);
      expect(repo.sent.single.ocrEdited, isTrue);
    });

    testWidgets('캡처 입력 글에 주소가 있을 때만 주소 확인 안내를 입력칸 아래에 보인다', (tester) async {
      const note = '캡처에서 읽은 주소는 틀릴 수 있습니다. 원문에서 확인하십시오.';
      const withUrl = '$_notice\n- 신청: https://example.kr/apply';
      final repo = _ShareRepo();
      ShareServices services(String text) => ShareServices(
        inbox: ShareInbox(),
        ocr: _FakeOcr(text),
        consent: MemoryShareConsentStore(shareConsentVersion),
      );

      // 캡처 + 주소: 보인다. 위쪽 '인식한 글자' 안내와 따로, 입력칸 아래에 있다
      await _pump(
        tester,
        _confirm(repo, services(withUrl), input: ShareInput.imageOcr, image: '/cache/a.img'),
        repo,
      );
      expect(findText(note), findsOneWidget);
      expect(findText('인식한 글자가 틀릴 수 있습니다. 확인 뒤 보내십시오.'), findsOneWidget);
      final input = tester.getRect(find.byKey(const ValueKey('share-input')));
      final noteRect = tester.getRect(find.byKey(const ValueKey('share-ocr-url-note')));
      expect(noteRect.top, greaterThanOrEqualTo(input.bottom));
      expect(
        tester.getRect(findText('인식한 글자가 틀릴 수 있습니다. 확인 뒤 보내십시오.')).bottom,
        lessThan(input.top),
      );

      // 주소를 지우면 사라진다
      await tester.enterText(find.byKey(const ValueKey('share-input')), _notice);
      await tester.pumpAndSettle();
      expect(findText(note), findsNothing);

      // www. 도 주소로 본다
      await _pump(
        tester,
        _confirm(repo, services('$_notice\n- 안내: www.example.kr'), input: ShareInput.imageOcr, image: '/cache/b.img'),
        repo,
      );
      expect(findText(note), findsOneWidget);

      // 캡처지만 주소 없음: 안 보인다
      await _pump(
        tester,
        _confirm(repo, services(_notice), input: ShareInput.imageOcr, image: '/cache/c.img'),
        repo,
      );
      expect(findText(note), findsNothing);

      // 붙여넣기·텍스트 공유는 주소가 있어도 안 보인다
      for (final input in [ShareInput.paste, ShareInput.text]) {
        await _pump(tester, _confirm(repo, services(''), text: withUrl, input: input), repo);
        expect(findText(note), findsNothing, reason: '$input');
      }
    });
  });

  group('복사한 글 제안', () {
    Future<(_FakeClip, MemorySuggestMemory)> pumpHome(
      WidgetTester tester,
      String? clip, {
      List<String>? seen,
    }) async {
      final repo = _ShareRepo();
      final fake = _FakeClip(clip);
      final memory = MemorySuggestMemory(seen);
      await _pump(
        tester,
        Scaffold(
          body: HomeScreen(
            repository: repo,
            openUrl: (_) async => true,
            briefingStore: MemoryBriefingStore(alwaysShown: true),
            today: DateTime(2026, 11, 26),
            share: ShareServices(
              inbox: ShareInbox(),
              ocr: _FakeOcr(_notice),
              consent: MemoryShareConsentStore(shareConsentVersion),
              suggester: ClipboardSuggester(clipboard: fake, memory: memory),
              guide: MemoryShareGuideStore(),
            ),
          ),
        ),
        repo,
      );
      return (fake, memory);
    }

    testWidgets('공고 글이면 카드가 보이고, 불러오기로 확인 화면을 연다(보내지 않음)', (tester) async {
      await pumpHome(tester, _notice);
      expect(findText('복사한 알림톡'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('clip-preview'))).data,
        startsWith('[합성 샘플] 취업 역량'),
      );
      await tester.tap(find.byKey(const ValueKey('clip-load')));
      await tester.pumpAndSettle();
      expect(findText('넘길 공고 확인'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('share-input')))
            .controller!
            .text,
        _notice,
      );
    });

    testWidgets('넘기기 카드는 홈 맨 위에 하나만 있고, 제안이 있을 때만 같은 카드 안에 제안이 붙는다', (tester) async {
      await pumpHome(tester, _notice);
      final card = find.byType(ShareEntryCard);
      expect(card, findsOneWidget);
      for (final key in ['clip-load', 'clip-close', 'share-pick-image', 'share-paste']) {
        expect(
          find.descendant(of: card, matching: find.byKey(ValueKey(key))),
          findsOneWidget,
          reason: key,
        );
      }
      // 제안 줄이 캡처 고르기보다 위, 카드는 마감 구역보다 위
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('clip-load'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('share-pick-image'))).dy),
      );
      expect(
        tester.getBottomLeft(card).dy,
        lessThan(tester.getTopLeft(find.text('오늘의 귀띔')).dy),
      );
      expect(tester.getTopLeft(card).dy, lessThan(300));

      await pumpHome(tester, null);
      expect(find.byType(ShareEntryCard), findsOneWidget);
      expect(find.byKey(const ValueKey('clip-load')), findsNothing);
      expect(find.byKey(const ValueKey('share-pick-image')), findsOneWidget);
      expect(findText('복사한 알림톡'), findsNothing);
    });

    testWidgets('닫으면 기억하고, 닫은 글은 다시 제안하지 않는다', (tester) async {
      final (_, memory) = await pumpHome(tester, _notice);
      await tester.tap(find.byKey(const ValueKey('clip-close')));
      await tester.pumpAndSettle();
      expect(findText('복사한 알림톡'), findsNothing);
      expect(await memory.read(), hasLength(1));
      await pumpHome(tester, _notice, seen: await memory.read());
      expect(findText('복사한 알림톡'), findsNothing);
    });

    testWidgets('짧은 글·개인 알림·공고 말이 없는 글·빈 클립보드는 제안하지 않는다', (tester) async {
      for (final t in [
        '짧은 글입니다 12월 3일',
        '[합성 과목] 합성프로그래밍 801반 학습 안내입니다.\n아직 수강하지 않았습니다. 수강기한 안에 수강해 주세요.',
        '오늘 점심은 학생식당에서 먹고 도서관에서 공부했습니다 날씨가 좋았습니다',
        null,
      ]) {
        final (fake, _) = await pumpHome(tester, t);
        expect(findText('복사한 알림톡'), findsNothing, reason: '$t');
        if (t == null) expect(fake.reads, 0); // 있는지부터 보고 없으면 읽지 않는다
      }
    });

    test('iOS 방식(readOnCheck: false)은 열 때 내용을 읽지 않고, 불러올 때 읽는다', () async {
      final fake = _FakeClip('[시험] 겨울방학 SW 캠프 참가자 모집 안내. 신청 기간: 12월 10일(수)까지');
      final s = ClipboardSuggester(clipboard: fake, memory: MemorySuggestMemory(), readOnCheck: false);
      final got = await s.check();
      expect(got, isNotNull);
      expect(got!.unread, isTrue);
      expect(got.firstLine, isNull);
      expect(fake.reads, 0); // '붙여넣기 허용' 창을 띄우지 않는다
      expect(await s.readFor(got), contains('12월 10일'));
      expect(fake.reads, 1);

      final empty = ClipboardSuggester(clipboard: _FakeClip(null), memory: MemorySuggestMemory(), readOnCheck: false);
      expect(await empty.check(), isNull);
    });

    test('가린 본문 해시는 공백이 달라도 같고, 20개까지만 남긴다', () async {
      expect(clipHash('가 나\n다'), clipHash('가  나 다'));
      final memory = MemorySuggestMemory();
      final s = ClipboardSuggester(clipboard: _FakeClip(null), memory: memory);
      for (var i = 0; i < 25; i++) {
        await s.remember('h$i');
      }
      final saved = await memory.read();
      expect(saved, hasLength(20));
      expect(saved.first, 'h5');
    });
  });

  group('홈', () {
    testWidgets('진입 카드에서 바로 캡처 고르기·붙여넣기를 열 수 있고, 샘플 자료에서는 없다', (tester) async {
      final repo = _ShareRepo();
      final picker = _FakePicker(null);
      await _pump(
        tester,
        Scaffold(
          body: HomeScreen(
            repository: repo,
            openUrl: (_) async => true,
            briefingStore: MemoryBriefingStore(alwaysShown: true),
            today: DateTime(2026, 11, 26),
            share: ShareServices(
              inbox: ShareInbox(),
              ocr: _FakeOcr(_notice),
              consent: MemoryShareConsentStore(shareConsentVersion),
              picker: picker,
              guide: MemoryShareGuideStore(),
            ),
          ),
        ),
        repo,
      );
      expect(findText('카톡 공고 넘기기'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('share-pick-image')));
      await tester.pumpAndSettle();
      expect(picker.calls, 1);
      await tester.tap(find.byKey(const ValueKey('share-paste')));
      await tester.pumpAndSettle();
      expect(findText('넘길 공고 확인'), findsOneWidget);

      final plain = SampleNoticeRepository(personalized: true);
      await tester.runAsync(plain.preload);
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: gwittimTheme(),
          home: Scaffold(
            body: HomeScreen(
              repository: plain,
              openUrl: (_) async => true,
              briefingStore: MemoryBriefingStore(alwaysShown: true),
              today: DateTime(2026, 11, 26),
              share: _services(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(findText('카톡 공고 넘기기'), findsNothing);
    });
  });

  group('홈 처음 안내와 머리줄 넘기기 (D-062 추가)', () {
    const closeGuide = ValueKey('share-guide-close');
    const header = ValueKey('home-share');

    Future<({_ShareRepo repo, _FakePicker picker, MemoryShareGuideStore guide, MemoryShareConsentStore consent})> pumpHome(
      WidgetTester tester, {
      String? clip,
      bool dismissed = false,
      String? consentVersion = shareConsentVersion,
      MemoryShareGuideStore? guide,
      _ShareRepo? repo,
      Size size = const Size(800, 2400),
      double textScale = 1,
      VoidCallback? onOpenProfile,
    }) async {
      repo ??= _ShareRepo();
      final picker = _FakePicker(null);
      final guideStore = guide ?? MemoryShareGuideStore(dismissed);
      final consent = MemoryShareConsentStore(consentVersion);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(repo.preload);
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: gwittimTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: HomeScreen(
              repository: repo,
              openUrl: (_) async => true,
              briefingStore: MemoryBriefingStore(alwaysShown: true),
              today: DateTime(2026, 11, 26),
              onOpenProfile: onOpenProfile,
              share: ShareServices(
                inbox: ShareInbox(),
                ocr: _FakeOcr(_notice),
                consent: consent,
                picker: picker,
                guide: guideStore,
                suggester: ClipboardSuggester(clipboard: _FakeClip(clip), memory: MemorySuggestMemory()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (repo: repo, picker: picker, guide: guideStore, consent: consent);
    }

    Future<void> backToHome(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    void expectGuideStays(WidgetTester tester, MemoryShareGuideStore guide) {
      expect(find.byType(ShareEntryCard), findsOneWidget);
      expect(find.byKey(closeGuide), findsOneWidget);
      expect(find.byKey(const ValueKey('share-paste')), findsOneWidget);
      expect(guide.value, isFalse); // 닫힘으로 기록하지 않는다
    }

    testWidgets('처음에는 안내 카드가 보이고, 닫으면 사라지며 스낵바가 한 번 뜨고, 다시 열어도 보이지 않는다', (tester) async {
      final guide = MemoryShareGuideStore();
      await pumpHome(tester, guide: guide);
      expect(find.byType(ShareEntryCard), findsOneWidget);
      expect(findText('카톡 공고 넘기기'), findsOneWidget);
      expect(find.byTooltip('안내 닫기'), findsOneWidget);

      await tester.tap(find.byKey(closeGuide));
      await tester.pumpAndSettle();
      expect(find.byType(ShareEntryCard), findsNothing);
      expect(findText("복사한 글이 있을 때만 홈에 표시합니다. 오른쪽 위 공유 아이콘으로 언제든 열 수 있습니다."), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(guide.value, isTrue);

      await pumpHome(tester, guide: guide); // 같은 기기 기록으로 다시 열기
      expect(find.byType(ShareEntryCard), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(header), findsOneWidget);
    });

    testWidgets('안내를 닫은 뒤 복사한 글이 있으면 제안 카드만 뜨고 캡처 고르기·붙여넣기 줄은 없다', (tester) async {
      await pumpHome(tester, clip: _notice, dismissed: true);
      final card = find.byType(ShareEntryCard);
      expect(card, findsOneWidget);
      expect(findText('복사한 알림톡'), findsOneWidget);
      expect(find.byKey(const ValueKey('clip-load')), findsOneWidget);
      expect(find.byKey(const ValueKey('clip-close')), findsOneWidget);
      expect(find.byKey(const ValueKey('share-pick-image')), findsNothing);
      expect(find.byKey(const ValueKey('share-paste')), findsNothing);
      expect(find.byKey(closeGuide), findsNothing);
      expect(findText('카톡 공고 넘기기'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('clip-load')));
      await tester.pumpAndSettle();
      expect(findText('넘길 공고 확인'), findsOneWidget);

      // 복사한 글이 없으면 카드 자리 자체가 없다
      await pumpHome(tester, dismissed: true);
      expect(find.byType(ShareEntryCard), findsNothing);
    });

    testWidgets('안내가 남아 있으면 제안이 같은 카드에 합쳐 보인다', (tester) async {
      await pumpHome(tester, clip: _notice);
      final card = find.byType(ShareEntryCard);
      expect(card, findsOneWidget);
      for (final key in ['clip-load', 'share-pick-image', 'share-paste']) {
        expect(find.descendant(of: card, matching: find.byKey(ValueKey(key))), findsOneWidget, reason: key);
      }
    });

    testWidgets('머리줄 넘기기 -> 바텀시트 -> 캡처 고르기·붙여넣기로 이어진다 (안내를 닫은 뒤에도)', (tester) async {
      final r = await pumpHome(tester, dismissed: true);
      expect(find.byTooltip('카톡 공고 넘기기'), findsOneWidget);
      await tester.tap(find.byKey(header));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(findText('카톡 공고 넘기기'), findsOneWidget);
      expect(findText(shareEntryGuide), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sheet-pick-image')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(r.picker.calls, 1);

      await tester.tap(find.byKey(header));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sheet-paste')));
      await tester.pumpAndSettle();
      expect(findText('넘길 공고 확인'), findsOneWidget);
      expect(r.guide.value, isTrue); // 처음부터 닫혀 있던 기록 그대로
    });

    testWidgets('전송에 성공해 결과 화면으로 넘어가면 안내 카드가 닫히고 기록된다', (tester) async {
      final r = await pumpHome(tester);
      await tester.tap(find.byKey(const ValueKey('share-paste')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('share-input')), _notice);
      await tester.pumpAndSettle();
      await tester.tap(find.text('보내기'));
      await tester.pumpAndSettle();
      expect(r.repo.sent, hasLength(1));
      expect(findText('카카오톡에서 넘긴 공고'), findsWidgets); // 결과 화면
      expect(r.guide.value, isTrue);
      await backToHome(tester);
      expect(find.byType(ShareEntryCard), findsNothing);
      expect(find.byType(SnackBar), findsNothing); // 직접 닫은 것이 아니라 알림 없음
    });

    testWidgets('머리줄 넘기기로 전송에 성공해도 안내 카드가 닫힌다', (tester) async {
      final r = await pumpHome(tester);
      await tester.tap(find.byKey(header));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sheet-paste')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('share-input')), _notice);
      await tester.pumpAndSettle();
      await tester.tap(find.text('보내기'));
      await tester.pumpAndSettle();
      expect(r.guide.value, isTrue);
    });

    testWidgets('사진 선택 취소 뒤에는 안내 카드가 남는다', (tester) async {
      final r = await pumpHome(tester);
      await tester.tap(find.byKey(const ValueKey('share-pick-image')));
      await tester.pumpAndSettle();
      expect(r.picker.calls, 1);
      expectGuideStays(tester, r.guide);
    });

    testWidgets('확인 화면에서 뒤로 가면 안내 카드가 남는다', (tester) async {
      final r = await pumpHome(tester);
      await tester.tap(find.byKey(const ValueKey('share-paste')));
      await tester.pumpAndSettle();
      expect(findText('넘길 공고 확인'), findsOneWidget);
      await backToHome(tester);
      expectGuideStays(tester, r.guide);
    });

    testWidgets('동의 화면에서 뒤로 가거나 [동의하지 않음]을 눌러도 안내 카드가 남는다', (tester) async {
      final r = await pumpHome(tester, consentVersion: null);
      Future<void> toConsent() async {
        await tester.tap(find.byKey(const ValueKey('share-paste')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const ValueKey('share-input')), _notice);
        await tester.pumpAndSettle();
        await tester.tap(find.text('보내기'));
        await tester.pumpAndSettle();
        expect(findText('카톡 공고 넘기기 안내'), findsOneWidget);
      }

      await toConsent();
      await tester.tap(find.text('동의하지 않음'));
      await tester.pumpAndSettle();
      await backToHome(tester); // 남은 확인 화면
      expectGuideStays(tester, r.guide);

      await toConsent();
      await backToHome(tester); // 동의 화면 뒤로 가기
      await backToHome(tester); // 확인 화면 뒤로 가기
      expectGuideStays(tester, r.guide);
      expect(r.repo.sent, isEmpty);
    });

    testWidgets('개인 알림이라 저장되지 않은 경우와 전송 실패 뒤에는 안내 카드가 남는다', (tester) async {
      final personal = _ShareRepo()..personal = true;
      final r = await pumpHome(tester, repo: personal);
      await tester.tap(find.byKey(const ValueKey('share-paste')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('share-input')), _notice);
      await tester.pumpAndSettle();
      await tester.tap(find.text('보내기'));
      await tester.pumpAndSettle();
      expect(findText('개인 알림이라 분류하지 않습니다.'), findsOneWidget);
      await backToHome(tester);
      expectGuideStays(tester, r.guide);

      final failing = _ShareRepo()..fail = true;
      final f = await pumpHome(tester, repo: failing);
      await tester.tap(find.byKey(const ValueKey('share-paste')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('share-input')), _notice);
      await tester.pumpAndSettle();
      await tester.tap(find.text('보내기'));
      await tester.pumpAndSettle();
      expect(findText('넘길 공고 확인'), findsOneWidget); // 확인 화면에 그대로
      await backToHome(tester);
      expectGuideStays(tester, f.guide);
    });

    testWidgets('샘플 자료 모드에서는 머리줄 버튼도 없다', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final plain = SampleNoticeRepository(personalized: true);
      await tester.runAsync(plain.preload);
      await tester.pumpWidget(
        MaterialApp(
          theme: gwittimTheme(),
          home: Scaffold(
            body: HomeScreen(
              repository: plain,
              openUrl: (_) async => true,
              briefingStore: MemoryBriefingStore(alwaysShown: true),
              today: DateTime(2026, 11, 26),
              share: _services(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(header), findsNothing);
      expect(findText('넘기기'), findsNothing);
      expect(find.byTooltip('카톡 공고 넘기기'), findsNothing);
    });

    testWidgets('머리줄 넘기기는 아이콘만이고(글자 없음), 좁은 화면·글자 키움에서도 넘치지 않는다', (tester) async {
      for (final (size, scale) in [
        (const Size(600, 900), 1.0),
        (const Size(360, 800), 1.3),
        (const Size(320, 640), 1.0),
        (const Size(320, 640), 2.0),
        (const Size(360, 800), 2.0),
      ]) {
        await pumpHome(tester, dismissed: true, size: size, textScale: scale);
        // 앱은 글자를 1.3배까지만 키운다(maxTextScale). 그 이상은 홈의 다른 줄이 원래 넘치므로 머리줄 위치만 본다.
        final ex = tester.takeException();
        if (scale <= 1.3) expect(ex, isNull, reason: '$size x$scale');
        expect(find.byKey(header), findsOneWidget);
        expect(findText('넘기기'), findsNothing, reason: '$size x$scale');
        expect(find.byTooltip('카톡 공고 넘기기'), findsOneWidget, reason: '$size x$scale');
        final r = tester.getRect(find.byKey(header));
        expect(r.right, lessThanOrEqualTo(size.width), reason: '$size x$scale');
        expect(r.size.shortestSide, greaterThanOrEqualTo(48), reason: '$size x$scale');
      }
    });

    testWidgets('머리줄 내 정보 아이콘은 오른쪽 끝에 붙고, 좁은 화면에서도 넘치지 않는다', (tester) async {
      for (final (size, scale) in [
        (const Size(411, 891), 1.0),
        (const Size(600, 900), 1.0),
        (const Size(360, 800), 1.3),
        (const Size(320, 640), 1.0),
      ]) {
        await pumpHome(tester, dismissed: true, size: size, textScale: scale, onOpenProfile: () {});
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        final share = tester.getRect(find.byKey(header));
        final profile = tester.getRect(find.ancestor(of: find.byTooltip('내 정보'), matching: find.byType(IconButton)));
        // 목록 좌우 여백 16 안쪽 끝에 붙는다. 날짜를 Flexible로 두면 남는 폭이 줄 끝 빈칸이 됐다.
        expect(profile.right, size.width - 16, reason: '$size x$scale');
        expect(share.right, profile.left, reason: '$size x$scale');
      }
    });

    testWidgets('태블릿 너비(600 안)에서도 바텀시트가 자연스럽게 열린다', (tester) async {
      await pumpHome(tester, dismissed: true, size: const Size(600, 1000));
      await tester.tap(find.byKey(header));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('저장 탭', () {
    testWidgets('진입은 머리줄 아이콘 하나, 넘긴 공고 묶음은 저장 목록 아래, 삭제할 수 있다 (ux-feedback-1201-spec §D)', (tester) async {
      final repo = _ShareRepo()..items = [_item()];
      await _pump(
        tester,
        Scaffold(
          body: SavedScreen(
            repository: repo,
            openUrl: (_) async => true,
            today: DateTime(2026, 11, 26),
            share: _services(),
          ),
        ),
        repo,
      );
      expect(find.byKey(const ValueKey('saved-share')), findsOneWidget);
      expect(find.byTooltip('카톡 공고 넘기기'), findsOneWidget);
      expect(findText('카톡 공고 넘기기'), findsNothing); // 큰 진입 카드는 없앰
      expect(find.byKey(const ValueKey('share-pick-image')), findsNothing);
      expect(findText('카톡에서 넘긴 공고'), findsOneWidget);
      final firstSaved = find.byType(InkWell).first; // 저장한 공고 줄(첫 카드)
      expect(
        tester.getTopLeft(firstSaved).dy,
        lessThan(tester.getTopLeft(findText('카톡에서 넘긴 공고')).dy),
      );
      await tester.tap(
        find.byKey(ValueKey('shared-delete-${repo.items.single.id}')),
      );
      await tester.pumpAndSettle();
      expect(repo.deleted, ['synthetic-share-0001']);
      expect(findText('카톡에서 넘긴 공고'), findsNothing);
      expect(find.byTooltip('카톡 공고 넘기기'), findsOneWidget); // 넘긴 공고가 없어도 진입은 그대로
    });

    testWidgets('캡처 이미지 고르기: 고른 이미지를 글자 인식해 확인 화면으로 열고 파일은 지운다', (tester) async {
      final repo = _ShareRepo();
      final ocr = _FakeOcr(_notice);
      final file = File('${Directory.systemTemp.path}/gwittim_pick_test.png')
        ..writeAsBytesSync([1, 2, 3]);
      addTearDown(() {
        if (file.existsSync()) file.deleteSync();
      });
      final picker = _FakePicker(file.path);
      await _pump(
        tester,
        Scaffold(
          body: SavedScreen(
            repository: repo,
            openUrl: (_) async => true,
            today: DateTime(2026, 11, 26),
            share: ShareServices(
              inbox: ShareInbox(),
              ocr: ocr,
              consent: MemoryShareConsentStore(shareConsentVersion),
              picker: picker,
            ),
          ),
        ),
        repo,
      );
      // 머리줄 아이콘 → 바텀시트 [캡처 고르기] (홈과 같은 시트)
      await tester.tap(find.byKey(const ValueKey('saved-share')));
      await tester.pumpAndSettle();
      expect(findText('카톡 공고 넘기기'), findsOneWidget); // 시트 제목
      await tester.tap(find.byKey(const ValueKey('sheet-pick-image')));
      await tester.pumpAndSettle();
      expect(picker.calls, 1);
      expect(ocr.paths, [file.path]);
      expect(findText('넘길 공고 확인'), findsOneWidget);
      expect(findText('인식한 글자가 틀릴 수 있습니다. 확인 뒤 보내십시오.'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('share-input')))
            .controller!
            .text,
        _notice,
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      ); // 실제 파일 삭제가 끝나길 기다림
      await tester.runAsync(() async {
        for (var i = 0; i < 5 && file.existsSync(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      expect(file.existsSync(), isFalse); // 인식 뒤 지운다
      expect(repo.sent, isEmpty); // 보내기 전에는 서버로 가지 않는다
      await tester.tap(find.text('보내기'));
      await tester.pumpAndSettle();
      expect(repo.sent.single.input, ShareInput.imageOcr);
      expect(repo.sent.single.ocrEdited, isFalse);
    });

    testWidgets('캡처 이미지 고르기: 선택을 취소하면 아무것도 하지 않는다', (tester) async {
      final repo = _ShareRepo();
      final ocr = _FakeOcr(_notice);
      final picker = _FakePicker(null);
      await _pump(
        tester,
        Scaffold(
          body: SavedScreen(
            repository: repo,
            openUrl: (_) async => true,
            today: DateTime(2026, 11, 26),
            share: ShareServices(
              inbox: ShareInbox(),
              ocr: ocr,
              consent: MemoryShareConsentStore(shareConsentVersion),
              picker: picker,
            ),
          ),
        ),
        repo,
      );
      await tester.tap(find.byKey(const ValueKey('saved-share')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sheet-pick-image')));
      await tester.pumpAndSettle();
      expect(picker.calls, 1);
      expect(ocr.paths, isEmpty);
      expect(findText('넘길 공고 확인'), findsNothing);
      expect(find.byType(SavedScreen), findsOneWidget); // 시트는 닫히고 저장함 그대로
      expect(find.byTooltip('카톡 공고 넘기기'), findsOneWidget);
    });

    testWidgets('넘기기를 지원하지 않는 저장소·공유 도구가 없으면 진입이 없다', (tester) async {
      final repo = _ShareRepo();
      await _pump(
        tester,
        Scaffold(
          body: SavedScreen(
            repository: repo,
            openUrl: (_) async => true,
            today: DateTime(2026, 11, 26),
          ),
        ),
        repo,
      );
      expect(findText('카톡 공고 넘기기'), findsNothing);
      expect(find.byTooltip('카톡 공고 넘기기'), findsNothing); // 머리줄 아이콘도 없다
    });

    testWidgets('저장한 공고가 없고 넘긴 공고만 있으면 빈 화면을 펴지 않고 안내 카드 다음 넘긴 공고', (tester) async {
      final repo = _NoSavedShareRepo()..items = [_item()];
      await _pump(
        tester,
        Scaffold(
          body: SavedScreen(
            repository: repo,
            openUrl: (_) async => true,
            today: DateTime(2026, 11, 26),
            share: _services(),
            onBrowse: () {},
          ),
        ),
        repo,
      );
      final card = find.byKey(const ValueKey('saved-empty-card'));
      expect(card, findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('저장된 공고가 없습니다')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('공고 둘러보기')), findsOneWidget);
      expect(tester.getTopLeft(card).dy, lessThan(tester.getTopLeft(findText('카톡에서 넘긴 공고')).dy));
      expect(findText('저장 0 · 넘긴 공고 1'), findsOneWidget);
    });

    testWidgets('360 폭·글자 1.3배: 머리줄 건수와 넘기기 아이콘, 넘긴 공고 묶음, 시트가 넘치지 않는다', (tester) async {
      final repo = _ShareRepo()..items = [_item()];
      await _pump(
        tester,
        Scaffold(
          body: SavedScreen(
            repository: repo,
            openUrl: (_) async => true,
            today: DateTime(2026, 11, 26),
            share: _services(),
          ),
        ),
        repo,
      );
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '머리줄');
      expect(find.byTooltip('카톡 공고 넘기기').hitTestable(), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '넘긴 공고 묶음');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('saved-share')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '시트');
      expect(find.byKey(const ValueKey('sheet-paste')).hitTestable(), findsOneWidget);
    });

    testWidgets('머리줄 아이콘 → 시트 [붙여넣기]는 붙여넣기 확인 화면을 연다', (tester) async {
      final repo = _ShareRepo();
      await _pump(
        tester,
        Scaffold(
          body: SavedScreen(
            repository: repo,
            openUrl: (_) async => true,
            today: DateTime(2026, 11, 26),
            share: _services(),
          ),
        ),
        repo,
      );
      await tester.tap(find.byKey(const ValueKey('saved-share')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sheet-paste')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('share-input')), findsOneWidget); // 확인 화면(붙여넣기)
    });
  });
}
