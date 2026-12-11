import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/reminders.dart';
import '../data/repository.dart';
import '../data/shared_notices.dart';
import '../share/share_inbox.dart';
import '../share/share_prepare.dart';
import '../share/share_services.dart';
import 'common.dart';
import 'components.dart';
import 'format.dart';
import 'report_screen.dart';
import 'skeleton.dart';
import 'theme.dart';

// 카카오톡 공고 넘기기 (D-058, docs/kakao-manual-share-spec.md §6):
// 받기(공유·붙여넣기) → (이미지면 글자 인식) → 확인 화면(수정·가림 미리보기) → (처음만) 동의 → 보내기 → 결과 화면.
// 원본 이미지는 기기 안에서 글자 인식만 하고 버린다. 서버에는 가린 글만 보낸다.

/// 공유로 받은 것(없으면 붙여넣기)을 확인 화면으로 연다. 저장소가 넘기기를 지원하지 않으면 안내만 한다.
/// 전송에 성공해 결과 화면으로 넘어갔을 때만 true. 뒤로 가기·동의 거부·개인 알림·전송 실패는 false.
Future<bool> runShareFlow(
  BuildContext context, {
  required NoticeRepository repository,
  required OpenUrl openUrl,
  required ShareServices share,
  SharedPayload? payload,
  String initialPasteText = '',
  DateTime? today,
}) async {
  if (sharedApiOf(repository) == null) {
    final messenger = ScaffoldMessenger.of(context);
    if (payload is SharedImage) await deleteShareFile(payload.path);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(keepAll('이 실행에서는 카카오톡 공고 넘기기를 쓸 수 없습니다.'))),
      );
    return false;
  }
  final sent = await Navigator.of(context).push<bool>(
    gwRoute(
      context,
      (_) => ShareConfirmScreen(
        repository: repository,
        openUrl: openUrl,
        share: share,
        initialText: payload is SharedText ? payload.text : initialPasteText,
        imagePath: payload is SharedImage ? payload.path : null,
        input: switch (payload) {
          SharedText() => ShareInput.text,
          SharedImage() => ShareInput.imageOcr,
          null => ShareInput.paste,
        },
        today: today,
      ),
    ),
  );
  return sent == true;
}

/// 캡처 이미지를 앱 안에서 골라 확인 화면으로 연다. 선택을 취소하면 아무것도 하지 않는다.
/// 전송에 성공해 결과 화면으로 넘어갔을 때만 true.
Future<bool> runShareImagePick(
  BuildContext context, {
  required NoticeRepository repository,
  required OpenUrl openUrl,
  required ShareServices share,
  DateTime? today,
}) async {
  if (sharedApiOf(repository) == null) {
    return runShareFlow(
      context,
      repository: repository,
      openUrl: openUrl,
      share: share,
    );
  }
  String? path;
  try {
    path = await share.picker.pick();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(keepAll('이미지를 가져오지 못했습니다.'))),
        );
    }
    return false;
  }
  if (path == null || !context.mounted) {
    if (path != null) await deleteShareFile(path);
    return false;
  }
  return runShareFlow(
    context,
    repository: repository,
    openUrl: openUrl,
    share: share,
    payload: SharedImage(path),
    today: today,
  );
}

/// 확인 화면: 입력칸(수정 가능) + 보낼 때 가려지는 부분 미리 표시 + 보내기.
class ShareConfirmScreen extends StatefulWidget {
  const ShareConfirmScreen({
    super.key,
    required this.repository,
    required this.openUrl,
    required this.share,
    required this.input,
    this.initialText = '',
    this.imagePath,
    this.today,
    this.editing,
  });

  final NoticeRepository repository;
  final OpenUrl openUrl;
  final ShareServices share;
  final ShareInput input;
  final String initialText;

  /// 캡처 이미지 경로. 있으면 글자 인식 뒤 파일을 지운다.
  final String? imagePath;
  final DateTime? today;

  /// 본문 고치기(D-091): 고칠 넘긴 공고. 있으면 제목·버튼이 고치기용이고, 보내면 결과 화면을 새로 열지 않고
  /// 새 항목으로 닫는다(예전 항목은 지움). 서버가 같은 글로 보고 같은 id를 주면 지우지 않고 null로 닫는다.
  final SharedNoticeItem? editing;

  @override
  State<ShareConfirmScreen> createState() => _ShareConfirmScreenState();
}

/// 확인 화면 글 속 주소(캡처 입력 주소 안내용)
final _urlPattern = RegExp(r'https?://|www\.', caseSensitive: false);

class _ShareConfirmScreenState extends State<ShareConfirmScreen> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );
  bool _recognizing = false;
  bool _recognizeFailed = false;
  bool _sending = false;

  /// 글자 인식이 처음 낸 글. 사용자가 고쳤는지 비교한다.
  String? _recognized;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() => _notice = null));
    final path = widget.imagePath;
    if (path != null) {
      _recognizing = true;
      _recognize(path);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _recognize(String path) async {
    try {
      final text = await widget.share.ocr.recognize(path);
      if (!mounted) return;
      setState(() {
        _recognized = text.trim();
        _controller.value = TextEditingValue(text: _recognized!);
        _recognizing = false;
        _notice = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _recognizing = false;
          _recognizeFailed = true;
        });
      }
    } finally {
      await deleteShareFile(path); // 이미지는 인식이 끝나면 버린다
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.trim().isEmpty) {
      if (mounted) setState(() => _notice = '복사한 글이 없습니다.');
      return;
    }
    _controller.text = text;
  }

  bool get _ocrEdited =>
      _recognized != null && _controller.text.trim() != _recognized;

  Future<void> _send(SharePrep prep) async {
    if (_sending) return;
    final api = sharedApiOf(widget.repository);
    if (api == null) return;
    final navigator = Navigator.of(context);
    final reminders = ReminderScope.read(context);
    setState(() => _sending = true);
    try {
      // 처음 한 번 동의. 거부하면 보내지 않는다
      if (await widget.share.consent.readVersion() != shareConsentVersion) {
        if (!mounted) return;
        final agreed = await navigator.push<bool>(
          gwRoute(context, (_) => const ShareConsentScreen()),
        );
        if (agreed != true) return;
        await widget.share.consent.writeVersion(shareConsentVersion);
      }
      final edit = widget.editing;
      final ocr = widget.input == ShareInput.imageOcr;
      final result = await api.submitShared(
        text: prep.masked,
        input: widget.input,
        // 고치기는 사람이 글을 다시 본 것이므로 캡처 글이면 고친 것으로 기록한다
        ocrEdited: ocr ? (edit != null || _ocrEdited) : null,
      );
      if (!mounted) return;
      final item = result.item;
      if (item == null) {
        setState(() => _notice = '개인 알림이라 분류하지 않습니다.');
        return;
      }
      if (edit != null) {
        // 같은 글(공백만 바뀜 등)이면 서버가 기존 항목을 돌려준다. 지우지 않고 닫는다
        if (item.id == edit.id) {
          navigator.pop();
          return;
        }
        await _deleteOld(api, edit.id);
        // 결과 화면에서 끈 알림은 새 항목으로 옮긴다(shared-reminder-line-1206-spec §3.1)
        await reminders?.moveSharedMute(edit.notice.summary.noticeId, item.notice.summary.noticeId);
        // 예전 공고 알림은 목록을 다시 받으며 거두고, 새 공고 알림을 맞춘다(D-084)
        unawaited(item.isInfo ? reminders?.refresh() : reminders?.afterShare(item.notice.summary.noticeId));
        navigator.pop(item);
        return;
      }
      // 확인 화면을 부른 쪽에는 '전송 성공'(true)이 돌아간다
      final shown = navigator.pushReplacement<bool, bool>(
        result: true,
        gwRoute<bool>(
          context,
          (_) => ReportScreen(
            repository: widget.repository,
            noticeId: item.notice.summary.noticeId,
            openUrl: widget.openUrl,
            today: widget.today,
            shared: item,
            share: widget.share,
          ),
        ),
      );
      // 리포트를 띄운 뒤 마감 알림을 맞추고 예약 확인 알림(D-084). 처음이면 리포트 위에 알림 안내 창이 뜬다
      if (!item.isInfo) unawaited(reminders?.afterShare(item.notice.summary.noticeId));
      await shown;
    } catch (e) {
      if (e is RepositoryException &&
          e.kind == RepositoryErrorKind.consentRequired) {
        await widget.share.consent.clear(); // 문구 버전이 달라졌다. 다음에 다시 묻는다
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(keepAll(errorMessage(e)))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// 새 항목을 저장한 뒤 예전 항목 지우기. 한 번 다시 시도하고, 그래도 안 되면 둘 다 남긴다(알려진 한계, 저장함에서 지울 수 있음)
  Future<void> _deleteOld(SharedNoticeApi api, String id) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await api.deleteShared(id);
        return;
      } catch (_) {
        // 다시 시도
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final prep = prepareShare(_controller.text, accountName: widget.share.accountName?.call());
    final empty = _controller.text.trim().isEmpty;
    final ocr = widget.input == ShareInput.imageOcr;
    final String? problem = empty || _recognizing
        ? null
        : prep.isPersonal
        ? '개인 알림이라 분류하지 않습니다.'
        : prep.tooShort
        ? '글이 너무 짧습니다. $shareTextMin자 이상이어야 합니다.'
        : prep.tooLong
        ? '글이 너무 깁니다. $shareTextMax자 이하로 줄여 주세요.'
        : _notice;
    return Scaffold(
      appBar: GwTopBar(onClose: () => Navigator.of(context).pop()),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 14),
              child: Text(
                widget.editing != null ? '넘긴 글 고치기' : '넘길 공고 확인',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                  color: c.ink,
                ),
              ),
            ),
          ),
          if (ocr)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: c.checkSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                keepAll('인식한 글자가 틀릴 수 있습니다. 확인 뒤 보내십시오.'),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.55,
                  fontWeight: FontWeight.w600,
                  color: c.check,
                ),
              ),
            ),
          GwFade(
            id: _recognizing,
            child: _recognizing
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Column(
                      children: [
                        const GwLoadingLogo(),
                        const SizedBox(height: 14),
                        Text('글자 인식 중', style: TextStyle(fontSize: 15, color: c.sub)),
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_recognizeFailed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            keepAll('글자를 인식하지 못했습니다. 글을 직접 입력하거나 붙여넣어 주세요.'),
                            style: TextStyle(fontSize: 14, height: 1.55, color: c.urgent),
                          ),
                        ),
                      TextField(
                        key: const ValueKey('share-input'),
                        controller: _controller,
                        minLines: 6,
                        maxLines: 14,
                        keyboardType: TextInputType.multiline,
                        style: TextStyle(fontSize: 15, height: 1.6, color: c.body),
                        decoration: InputDecoration(
                          hintText: widget.input == ShareInput.paste
                              ? '카카오톡에서 복사한 공고 글을 붙여넣어 주세요.'
                              : null,
                          filled: true,
                          fillColor: c.card,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(color: c.line),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(color: c.line),
                          ),
                        ),
                      ),
                      // 캡처에서 읽은 주소는 l/I/1 등이 섞여 틀리기 쉽다. 캡처 입력에서 글에 주소가 있을 때만 보인다 (D-068)
                      GwReveal(
                        child: ocr && _urlPattern.hasMatch(_controller.text)
                            ? Padding(
                                padding: const EdgeInsets.only(top: 8, left: 4, right: 4),
                                child: Text(
                                  keepAll('캡처에서 읽은 주소는 틀릴 수 있습니다. 원문에서 확인하십시오.'),
                                  key: const ValueKey('share-ocr-url-note'),
                                  style: captionStyle(context).copyWith(color: c.check),
                                ),
                              )
                            : null,
                      ),
                      if (widget.input == ShareInput.paste)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SoftButton(
                              label: '복사한 글 붙여넣기',
                              icon: null,
                              onPressed: _paste,
                            ),
                          ),
                        ),
                      GwReveal(
                        child: empty
                            ? null
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SizedBox(height: 18),
                                  Semantics(
                                    header: true,
                                    child: Text(
                                      '보낼 글 미리 보기',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: c.ink,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    prep.maskedSummaryText,
                                    key: const ValueKey('share-mask-count'),
                                    style: captionStyle(context),
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    key: const ValueKey('share-preview'),
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: c.cardSoft,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Text.rich(
                                      _previewSpan(prep.masked, c),
                                      style: TextStyle(fontSize: 14, height: 1.6, color: c.body),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                      GwReveal(
                        child: problem == null
                            ? null
                            : Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: GwSwap(
                                  id: problem,
                                  child: Text(
                                    keepAll(problem),
                                    key: const ValueKey('share-problem'),
                                    style: TextStyle(
                                      fontSize: 14,
                                      height: 1.55,
                                      fontWeight: FontWeight.w600,
                                      color: c.urgent,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(height: 22),
                      FilledButton(
                        onPressed: _sending || empty || !prep.sendable
                            ? null
                            : () => _send(prep),
                        child: GwSwap(
                          id: _sending,
                          alignment: Alignment.center,
                          child: Text(_sending ? '분석 중' : widget.editing != null ? '고쳐서 다시 분석' : '보내기'),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          keepAll('가린 글만 서버로 보내며, 원본 이미지는 보내지 않습니다.'),
                          textAlign: TextAlign.center,
                          style: captionStyle(context),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// 가린 자리(<학번> 등)를 형광펜으로 보인다.
  TextSpan _previewSpan(String masked, GwColors c) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in maskTokens.allMatches(masked)) {
      if (m.start > last) {
        spans.add(TextSpan(text: masked.substring(last, m.start)));
      }
      spans.add(
        TextSpan(
          text: m.group(0),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: c.ink,
            backgroundColor: c.marker,
          ),
        ),
      );
      last = m.end;
    }
    if (last < masked.length) spans.add(TextSpan(text: masked.substring(last)));
    return TextSpan(children: spans);
  }
}

/// 첫 전달 때 한 번 보이는 동의 화면. 동의하면 true, 아니면 false (보내지 않음).
class ShareConsentScreen extends StatelessWidget {
  const ShareConsentScreen({super.key});

  static const lines = [
    ('저장', '가린 글이 내 계정에 저장됩니다. 다른 사용자에게는 보이지 않습니다.'),
    ('쓰임', '분류 모델을 개선하는 데 쓰입니다.'),
    ('이미지', '원본 이미지는 보내지 않습니다. 기기 안에서 글자만 읽은 뒤 이미지는 바로 지워집니다.'),
    ('삭제', '저장함의 카톡 공고에서 언제든 지울 수 있고, 탈퇴하면 모두 지워집니다.'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Scaffold(
      appBar: GwTopBar(onClose: () => Navigator.of(context).pop(false)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 14),
              child: Text(
                '카톡 공고 넘기기 안내',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                  color: c.ink,
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: c.cardSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                for (final (i, l) in lines.indexed) ...[
                  if (i > 0) Divider(height: 1, color: c.line),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 52,
                          child: Text(
                            l.$1,
                            style: TextStyle(fontSize: 13, color: c.muted),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            keepAll(l.$2),
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.55,
                              color: c.body,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 16, 2, 0),
            child: Text(
              keepAll('동의하지 않으면 카톡 공고를 넘길 수 없습니다. 다른 기능에는 영향이 없습니다.'),
              style: TextStyle(fontSize: 15, height: 1.65, color: c.body),
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('동의하고 보내기'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.chip,
                    foregroundColor: c.onChip,
                  ),
                  child: const Text('동의하지 않음'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// '카톡 공고 넘기기' 진입 카드(홈 처음 안내·복사한 글 제안): [캡처 고르기] [붙여넣기]. 저장함은 머리줄 아이콘의 바텀시트를 쓴다.
/// [clipPreview]가 있으면(홈, 복사한 글 제안) 위쪽에 '복사한 알림톡' 한 줄과 [불러오기] [닫기]가 같은 카드 안에 붙는다.
/// [onCloseGuide]가 있으면(홈 처음 안내) 오른쪽 위에 [안내 닫기]가 붙는다.
/// [suggestOnly]면(안내를 닫은 뒤의 홈) 제안 줄만 보이고 안내 문구·[캡처 고르기]·[붙여넣기]는 없다.
class ShareEntryCard extends StatelessWidget {
  const ShareEntryCard({
    super.key,
    required this.onPaste,
    required this.onPickImage,
    this.clipPreview,
    this.onLoadClip,
    this.onCloseClip,
    this.onCloseGuide,
    this.suggestOnly = false,
  });

  final VoidCallback onPaste;
  final VoidCallback onPickImage;
  final String? clipPreview;
  final VoidCallback? onLoadClip;
  final VoidCallback? onCloseClip;
  final VoidCallback? onCloseGuide;
  final bool suggestOnly;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final clip = clipPreview;
    final showGuide = !suggestOnly;
    return GwCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: EdgeInsets.only(right: onCloseGuide == null ? 0 : 36),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GwReveal(
                    child: !showGuide
                        ? null
                        : Padding(
                            // 닫기 버튼(높이 48)과 제목 줄 높이를 맞춘다
                            padding: EdgeInsets.symmetric(vertical: onCloseGuide == null ? 0 : 9),
                            child: SizedBox(
                              width: double.infinity,
                              child: Text(
                                '카톡 공고 넘기기',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink),
                              ),
                            ),
                          ),
                  ),
                  GwReveal(
                    child: clip == null
                        ? null
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (showGuide) const SizedBox(height: 10),
                              Text(
                                '복사한 알림톡',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.muted),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                clip,
                                key: const ValueKey('clip-preview'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 15, height: 1.5, color: c.body),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  SoftButton(
                                    key: const ValueKey('clip-load'),
                                    label: '불러오기',
                                    icon: null,
                                    onPressed: onLoadClip ?? () {},
                                  ),
                                  SoftButton(
                                    key: const ValueKey('clip-close'),
                                    label: '닫기',
                                    icon: null,
                                    onPressed: onCloseClip ?? () {},
                                  ),
                                ],
                              ),
                              if (showGuide) ...[
                                const SizedBox(height: 12),
                                Divider(height: 1, color: c.line),
                              ],
                            ],
                          ),
                  ),
                  GwReveal(
                    child: !showGuide
                        ? null
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 8),
                              Text(keepAll(shareEntryGuide), style: captionStyle(context)),
                              const SizedBox(height: 10),
                              ShareEntryButtons(onPickImage: onPickImage, onPaste: onPaste),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
          if (onCloseGuide != null)
            Positioned(
              top: -14,
              right: -12,
              child: IconButton(
                key: const ValueKey('share-guide-close'),
                tooltip: '안내 닫기',
                onPressed: onCloseGuide,
                icon: Icon(Icons.close_rounded, size: 20, color: c.muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// 진입 카드·홈 바텀시트가 같이 쓰는 안내 한 줄
const shareEntryGuide = "알림톡은 화면을 캡처한 뒤 '캡처 고르기'로, 일반 메시지는 복사해 '붙여넣기'로 넘깁니다.";

/// [캡처 고르기] [붙여넣기] 버튼 줄. 키는 자리마다 달라야 해서 [keyPrefix]를 받는다.
class ShareEntryButtons extends StatelessWidget {
  const ShareEntryButtons({super.key, required this.onPickImage, required this.onPaste, this.keyPrefix = 'share'});

  final VoidCallback onPickImage;
  final VoidCallback onPaste;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        SoftButton(
          key: ValueKey('$keyPrefix-pick-image'),
          label: '캡처 고르기',
          icon: Icons.image_outlined,
          onPressed: onPickImage,
        ),
        SoftButton(
          key: ValueKey('$keyPrefix-paste'),
          label: '붙여넣기',
          icon: Icons.content_paste_rounded,
          onPressed: onPaste,
        ),
      ],
    );
  }
}

/// 머리줄 '카톡 공고 넘기기' 아이콘(홈·저장함)이 여는 바텀시트: 제목, 안내 한 줄, [캡처 고르기] [붙여넣기].
/// 고른 동작은 시트가 닫힌 뒤에 실행한다(시트 위에 확인 화면이 겹치지 않게).
Future<void> showShareEntrySheet(
  BuildContext context, {
  required VoidCallback onPickImage,
  required VoidCallback onPaste,
}) async {
  final action = await showModalBottomSheet<VoidCallback>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => ShareEntrySheet(
      onPickImage: () => Navigator.of(sheet).pop(onPickImage),
      onPaste: () => Navigator.of(sheet).pop(onPaste),
    ),
  );
  if (action != null && context.mounted) action();
}

/// [showShareEntrySheet]의 내용. 홈 첫 안내 카드([ShareEntryCard])와 같은 안내 문구·버튼을 쓴다.
class ShareEntrySheet extends StatelessWidget {
  const ShareEntrySheet({super.key, required this.onPickImage, required this.onPaste});

  final VoidCallback onPickImage;
  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                '카톡 공고 넘기기',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: c.ink),
              ),
            ),
            const SizedBox(height: 8),
            Text(keepAll(shareEntryGuide), style: captionStyle(context)),
            const SizedBox(height: 16),
            ShareEntryButtons(keyPrefix: 'sheet', onPickImage: onPickImage, onPaste: onPaste),
          ],
        ),
      ),
    );
  }
}

/// 저장 탭의 넘긴 공고 묶음(열기·삭제). 제목을 받는 공용 묶음이다: 기본 '카톡에서 넘긴 공고', 웹 묶음은 '웹에서 찾은 공고'(D-095).
/// 항목이 없으면 그리지 않는다.
/// 넘기기 진입은 저장 탭 머리줄 아이콘의 바텀시트([showShareEntrySheet])로 옮겼다(ux-feedback-1201-spec §D).
class SharedNoticesSection extends StatelessWidget {
  const SharedNoticesSection({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onDelete,
    this.title = '카톡에서 넘긴 공고',
  });

  /// 묶음 제목. 웹에서 찾은 공고 묶음은 '웹에서 찾은 공고'(D-095)
  final String title;
  final List<SharedNoticeItem> items;
  final void Function(SharedNoticeItem) onOpen;
  final void Function(SharedNoticeItem) onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GwReveal(
          child: items.isEmpty
              ? null
              : Container(
                  margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
                  decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: c.muted,
                          ),
                        ),
                      ),
                      GwKeyedFlex(
                        children: [
                          for (final item in items)
                            KeyedSubtree(
                              key: ValueKey('shared-row-${item.id}'),
                              child: InkWell(
                                key: ValueKey('shared-${item.id}'),
                                onTap: () => onOpen(item),
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              keepTitle(item.notice.summary.title),
                                              maxLines: 2, // 긴 메시지·캡처 글자도 2줄에서 자름(11/30 팀장)
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 16,
                                                height: 1.45,
                                                fontWeight: FontWeight.w600,
                                                color: c.body,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              _meta(item),
                                              style: TextStyle(
                                                fontSize: 13,
                                                height: 1.5,
                                                color: c.muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        key: ValueKey('shared-delete-${item.id}'),
                                        tooltip: '삭제',
                                        onPressed: () => onDelete(item),
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 22,
                                          color: c.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  String _meta(SharedNoticeItem item) {
    final d = item.notice.summary.applicationDeadline;
    final event = sharedEventDay(item.notice);
    final at = item.createdAt.toLocal();
    final head = d != null
        ? '${shortDate(d)} 마감'
        : isPastSharedEvent(item.notice)
        ? '지난 행사'
        : event != null
        ? eventDayText(event)
        : item.isInfo
        ? '안내 글'
        : '마감일 없음';
    return '$head · ${at.month}월 ${at.day}일 ${item.fromWebSearch ? '저장' : '넘김'}';
  }
}

/// 공유로 받은 것이 있으면 저장 탭으로 보내고 확인 화면을 연다. 앱이 켜진 동안 계속 듣는다.
class ShareReceiver extends StatefulWidget {
  const ShareReceiver({
    super.key,
    required this.share,
    required this.repository,
    required this.openUrl,
    required this.onReceive,
    this.onDone,
    required this.child,
    this.today,
  });

  final ShareServices? share;
  final NoticeRepository repository;
  final OpenUrl openUrl;

  /// 확인 화면을 열기 전에 불린다(저장 탭으로 이동)
  final VoidCallback onReceive;

  /// 확인·결과 화면을 모두 닫은 뒤 불린다(저장 탭이 넘긴 공고를 다시 받는다)
  final VoidCallback? onDone;
  final DateTime? today;
  final Widget child;

  @override
  State<ShareReceiver> createState() => _ShareReceiverState();
}

class _ShareReceiverState extends State<ShareReceiver> {
  @override
  void initState() {
    super.initState();
    widget.share?.inbox.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    widget.share?.inbox.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final share = widget.share;
    if (share == null || !mounted) return;
    final payload = share.inbox.consume();
    if (payload == null) return;
    widget.onReceive();
    unawaited(
      runShareFlow(
        context,
        repository: widget.repository,
        openUrl: widget.openUrl,
        share: share,
        payload: payload,
        today: widget.today,
      ).whenComplete(() => widget.onDone?.call()),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
