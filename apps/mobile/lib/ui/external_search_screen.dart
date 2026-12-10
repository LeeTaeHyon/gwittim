import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/reminders.dart';
import '../data/repository.dart';
import '../data/shared_notices.dart';
import '../share/share_inbox.dart';
import '../share/share_prepare.dart';
import 'agent_data.dart';
import 'agent_flow.dart';
import 'common.dart';
import 'components.dart';
import 'credits_screen.dart';
import 'format.dart';
import 'share_flow.dart' show ShareConsentScreen;
import 'skeleton.dart';
import 'theme.dart';
import 'wait_steps.dart';

// 외부 공고 찾기 (D-047, docs/agent-privacy-spec.md §2.3·§12.1):
// 조건(모두 선택) → (처음만) 동의 화면 → 웹에서 찾는 중 → 결과 카드.
// 결과가 있을 때만 크레딧 2개가 차감된다. 결과는 서버에도 앱에도 저장하지 않고, 화면을 닫으면 사라진다.
// 학생이 카드의 '저장'을 누른 결과만 넘긴 공고(D-058, 입력 방법 paste)로 저장한다(11/30 팀장 A안).

/// 외부 공고 찾기에서 고를 수 있는 공고 분류 (사전 순서 그대로 보인다)
const _externalCategories = {
  'contest',
  'internship',
  'education_program',
  'extracurricular',
  'global',
  'startup',
  'volunteer',
  'job',
  'scholarship',
};

/// 같은 질문의 다른 칩과 함께 고를 수 없는 칩 ('상관없음')
const _anyRegion = 'any';

/// 관심 분야는 최대 5개 (external_search_request.schema.json)
const _maxInterests = 5;

enum _Phase { form, waiting, result, error }

/// 찾는 동안의 단계. 서버 흐름(웹 검색 → 출처 확인·원문 읽기 → 내 정보와 비교, backend/agent/external.py)을
/// 시간으로 어림한 것이라 실제 진행과 꼭 맞지는 않는다(AI 상세 분석 기다림 화면과 같은 방식)
const _searchSteps = ['웹에서 찾는 중', '원문 읽는 중', '내 정보와 비교 중'];
const _searchStepAt = [Duration(seconds: 4), Duration(seconds: 10)];

/// 진행 띠가 90%에 다가가는 속도(초). 채움 = 0.9 × (1 − e^(−t/7))
const _searchBarSeconds = 7.0;

/// '원문 읽는 중'에 보일 칸 이름: 원문 읽기 지침(harness/external_read.md)이 페이지에서 뽑는 칸
const _readFields = ['접수 마감', '응모 대상', '학년·학적', '학교 제한'];

/// 응답 뒤 체크 간격, 띠 채움, 완료 글자가 보이는 시간(상세 분석과 같음)
const _checkGap = Duration(milliseconds: 120);
const _fillTime = Duration(milliseconds: 300);
const _doneHold = Duration(milliseconds: 450);

class _Choices {
  const _Choices({required this.categories, required this.interests, required this.period, required this.regions});

  final List<DictionaryItem> categories;
  final List<DictionaryItem> interests;
  final List<DictionaryItem> period;
  final List<DictionaryItem> regions;
}

class ExternalSearchScreen extends StatefulWidget {
  const ExternalSearchScreen({
    super.key,
    required this.repository,
    required this.openUrl,
    this.shareConsent,
    this.today,
  });

  final NoticeRepository repository;
  final OpenUrl openUrl;

  /// 넘긴 공고 동의 기록(D-058). 이것과 넘긴 공고 API가 있어야 결과 카드에 '저장'이 보인다
  final ShareConsentStore? shareConsent;

  /// 졸업 예정 안내의 기준일. 없으면 오늘
  final DateTime? today;

  @override
  State<ExternalSearchScreen> createState() => _ExternalSearchScreenState();
}

class _ExternalSearchScreenState extends State<ExternalSearchScreen> {
  late Future<_Choices> _future = _load();

  /// 읽어 둔 선택지. 찾는 중 화면이 고른 조건 이름을 보일 때 쓴다
  _Choices? _choices;
  final _query = TextEditingController();

  String? _category;
  final Set<String> _interests = {};
  String? _period;
  final Set<String> _regions = {};
  bool _defaultsApplied = false;

  _Phase _phase = _Phase.form;

  /// 단계가 바뀐 방향: 1이면 앞으로(조건 → 찾는 중 → 결과), -1이면 조건으로 돌아감
  int _direction = 1;
  ExternalSearchResult? _result;
  Object? _error;

  /// 지금 요청의 id. 재시도 때만 그대로 쓰고, 찾기를 새로 누르면 새로 만든다.
  String? _requestId;

  /// 넘긴 공고로 저장한 결과(원문 주소). 이 화면에서만 기억한다
  final Set<String> _saved = {};
  String? _saving;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<_Choices> _load() async {
    final r = widget.repository;
    // 학교 밖에서 학생이 직접 지원하는 기회만. 학사 안내·행사·행정 공지·기타는 교내 공지용 분류라 뺀다
    final categories = [for (final i in await r.dictionary('categories')) if (_externalCategories.contains(i.id)) i];
    final interests = await r.dictionary('interests');
    final period = await r.dictionary('period_chips');
    final regions = await r.dictionary('region_chips');
    if (!_defaultsApplied) {
      _defaultsApplied = true;
      try {
        // 관심 분야는 내 정보에 입력한 값을 처음 칩으로 보인다. 지우거나 바꿀 수 있고, 입력하지 않았으면 비어 있다.
        final profile = await r.getProfile();
        final known = {for (final i in interests) i.id};
        _interests.addAll([for (final id in profile?.interestIds ?? const <String>[]) if (known.contains(id)) id].take(_maxInterests));
      } catch (_) {
        // 프로필을 읽지 못하면 고른 것 없이 시작한다.
      }
    }
    return _choices = _Choices(categories: categories, interests: interests, period: period, regions: regions);
  }

  void _toggleInterest(String id) {
    setState(() {
      if (_interests.remove(id)) return;
      if (_interests.length >= _maxInterests) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(keepAll('관심 분야는 최대 $_maxInterests개까지 고를 수 있습니다.'))));
        return;
      }
      _interests.add(id);
    });
  }

  void _toggleRegion(String id) {
    setState(() {
      if (!_regions.remove(id)) {
        if (id == _anyRegion) {
          _regions.clear();
        } else {
          _regions.remove(_anyRegion);
        }
        _regions.add(id);
      }
    });
  }

  /// 찾기 버튼: 동의를 확인하고, 새 요청 id로 보낸다.
  Future<void> _start() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final UserProfile? profile;
    try {
      profile = await widget.repository.getProfile();
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll(errorMessage(e)))));
      return;
    }
    if (!mounted) return;
    if (profile == null) {
      // 사용자 정보를 추정해 채우지 않는다. 내 정보를 입력한 뒤에 쓸 수 있다.
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll('내 정보를 먼저 입력해 주세요.'))));
      return;
    }
    if (!profile.hasAgentConsent) {
      final agreed = await navigator.push<bool>(
        gwRoute(context, (_) => AgentConsentScreen(repository: widget.repository)),
      );
      if (agreed != true || !mounted) return;
    }
    _requestId = newRequestId();
    await _run();
  }

  Future<void> _run() async {
    final id = _requestId!;
    setState(() {
      _direction = 1;
      _phase = _Phase.waiting;
      _error = null;
      _result = null;
    });
    try {
      final result = await widget.repository.requestExternalSearch(
        requestId: id,
        category: _category,
        interests: _interests.toList()..sort(),
        period: _period,
        regions: _regions.toList()..sort(),
        query: _query.text.trim(),
      );
      if (!mounted) return;
      // 결과가 오면 찾는 중 화면이 남은 단계 체크 → 띠 100% → '찾기 완료'를 보인 뒤 넘긴다(_finishWaiting).
      // 애니메이션 줄이기면 바로 결과
      final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
      setState(() {
        _result = result;
        if (still) _phase = _Phase.result;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _phase = _Phase.error;
      });
    }
  }

  void _finishWaiting() {
    if (!mounted || _phase != _Phase.waiting || _result == null) return;
    setState(() => _phase = _Phase.result);
  }

  /// 찾는 중 화면에 보일 고른 조건 이름: 분류 → 관심 분야 → 기간 → 지역 순, 중복 없이 앞 4개
  List<String> _conditionNames() {
    final choices = _choices;
    if (choices == null) return const [];
    String? name(List<DictionaryItem> items, String id) => items.where((i) => i.id == id).firstOrNull?.name;
    return {
      if (_category case final id?) ?name(choices.categories, id),
      for (final i in choices.interests)
        if (_interests.contains(i.id)) i.name,
      if (_period case final id?) ?name(choices.period, id),
      for (final i in choices.regions)
        if (_regions.contains(i.id)) i.name,
    }.take(4).toList();
  }

  void _backToForm() => setState(() {
    _direction = -1;
    _phase = _Phase.form;
    _result = null;
    _error = null;
  });

  Future<void> _open(ExternalSearchItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri.tryParse(item.url);
    var opened = false;
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      try {
        opened = await widget.openUrl(uri);
      } catch (_) {
        opened = false;
      }
    }
    if (opened) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(keepAll('원문을 열지 못했습니다.'))));
  }

  /// 넘긴 공고로 저장할 수 있는지(넘긴 공고 API와 동의 기록이 있을 때만)
  bool get _canSave => widget.shareConsent != null && sharedApiOf(widget.repository) != null;

  /// 결과 한 건을 넘긴 공고로 저장한다(11/30 팀장 A안). 처음이면 넘긴 공고 동의부터 받는다.
  /// 같은 글을 다시 보내면 서버가 기존 항목을 돌려준다(새로 저장하지 않음).
  Future<void> _save(ExternalSearchItem item) async {
    final api = sharedApiOf(widget.repository);
    final consent = widget.shareConsent;
    if (api == null || consent == null || _saving != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final reminders = ReminderScope.read(context);
    setState(() => _saving = item.url);
    try {
      if (await consent.readVersion() != shareConsentVersion) {
        if (!mounted) return;
        final agreed = await navigator.push<bool>(gwRoute(context, (_) => const ShareConsentScreen()));
        if (agreed != true) return;
        await consent.writeVersion(shareConsentVersion);
      }
      final result = await api.submitShared(
        text: prepareShare(externalShareText(item)).masked,
        input: ShareInput.paste,
      );
      if (!mounted) return;
      if (result.item == null) {
        _toast(messenger, '이 결과는 저장하지 못했습니다.');
        return;
      }
      setState(() => _saved.add(item.url));
      _toast(messenger, "저장함의 '넘긴 공고'에 담겼습니다.");
      final shared = result.item!;
      if (!shared.isInfo) reminders?.afterShare(shared.notice.summary.noticeId); // 마감이 있으면 알림 예약(D-084)
    } catch (e) {
      if (e is RepositoryException && e.kind == RepositoryErrorKind.consentRequired) {
        await consent.clear(); // 동의 문구 버전이 달라졌다. 다음에 다시 묻는다
      }
      if (mounted) _toast(messenger, errorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  Future<void> _copyLink(ExternalSearchItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: item.url));
    if (mounted) _toast(messenger, '링크를 복사했습니다.');
  }

  void _toast(ScaffoldMessengerState messenger, String text) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(keepAll(text)), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GwTopBar(title: '학교 밖 기회 찾기'),
      // 단계가 바뀌면 새 본문만 48 옆에서 밀려 들어오고 앞 본문은 바로 감춘다(프로필 고치기 단계 전환과 같은 모양).
      // 두 장을 겹쳐 흐리면 프레임이 끊긴다(ui-style §4)
      body: AnimatedSwitcher(
        duration: GwMotion.of(context, const Duration(milliseconds: 320)),
        switchInCurve: Curves.easeOutCubic,
        layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
        transitionBuilder: (child, animation) => AnimatedBuilder(
          animation: animation,
          builder: (_, c) => Transform.translate(offset: Offset(_direction * 48 * (1 - animation.value), 0), child: c),
          child: child,
        ),
        child: KeyedSubtree(
          key: ValueKey(_phase),
          child: switch (_phase) {
            _Phase.form => _form(),
            _Phase.waiting => _waiting(),
            _Phase.result => _resultView(_result!),
            _Phase.error => _failure(_error!),
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final c = context.gw;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              '학교 밖 기회 찾기',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: c.ink),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            // 조건·찾는 중·결과 화면 모두 같은 문장(11/30 팀장)
            keepAll('AI가 웹에서 내 조건에 맞는 공고를 찾습니다.'),
            style: TextStyle(fontSize: 15, height: 1.6, color: c.sub),
          ),
        ],
      ),
    );
  }

  // ───────────── 조건 ─────────────

  Widget _form() {
    return FutureBuilder(
      future: _future,
      builder: (context, snapshot) {
        // 조건 화면이 빈칸에서 바로 뜨지 않고 흐려지며 나타난다
        if (snapshot.connectionState != ConnectionState.done) {
          return const GwFade(id: 'loading', child: SizedBox.shrink());
        }
        if (snapshot.hasError) {
          return GwFade(
            id: 'error',
            child: MessageView.error(snapshot.error!, onRetry: () => setState(() => _future = _load())),
          );
        }
        final choices = snapshot.data!;
        // 찾기 버튼은 목록 아래 따로 둔다. 목록 위에 겹쳐 두면 큰 글자·키보드에서 '한 줄로 직접 적기' 입력 칸을
        // 가린다(11/30 팀장). 키보드가 뜨면 화면이 줄어 버튼이 키보드 위로 올라가고, 목록만 스크롤된다
        return GwFade(id: 'form', child: _formBody(choices));
      },
    );
  }

  Widget _formBody(_Choices choices) {
    final c = context.gw;
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  _header(context),
                  _Group(
                    title: '공고 분류',
                    hint: '하나 선택',
                    items: choices.categories,
                    isSelected: (id) => _category == id,
                    onTap: (id) => setState(() => _category = _category == id ? null : id),
                  ),
                  _Group(
                    title: '관심 분야',
                    hint: '최대 $_maxInterests개',
                    items: choices.interests,
                    isSelected: _interests.contains,
                    onTap: _toggleInterest,
                  ),
                  _Group(
                    title: '가능한 시기',
                    hint: '하나 선택',
                    items: choices.period,
                    isSelected: (id) => _period == id,
                    onTap: (id) => setState(() => _period = _period == id ? null : id),
                  ),
                  _Group(
                    title: '갈 수 있는 지역',
                    hint: '여러 개 선택',
                    items: choices.regions,
                    isSelected: _regions.contains,
                    onTap: _toggleRegion,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 26, 4, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            '한 줄로 직접 적기',
                            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: c.ink),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('선택', style: TextStyle(fontSize: 13, color: c.muted)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _query,
                    maxLength: externalQueryMax,
                    textInputAction: TextInputAction.done,
                    style: TextStyle(fontSize: 15, color: c.ink),
                    decoration: InputDecoration(
                      hintText: '예: 데이터 분석 공모전',
                      hintStyle: TextStyle(fontSize: 15, color: c.muted),
                      counterStyle: TextStyle(fontSize: 13, color: c.muted),
                      filled: true,
                      fillColor: c.card,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
                    child: GuideText(
                      '적은 문장은 AI(DeepSeek)에 보내집니다. 이름·연락처 같은 개인정보는 적지 마십시오.',
                      style: captionStyle(context),
                    ),
                  ),
                ],
              ),
              // 목록 끝이 아래 버튼 칸으로 부드럽게 사라지게(누르기는 막지 않는다)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 20,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [c.bg.withValues(alpha: 0), c.bg],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        ColoredBox(
          color: c.bg,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    keepAll('결과가 있을 때만 크레딧이 차감됩니다.'),
                    textAlign: TextAlign.center,
                    style: captionStyle(context),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(onPressed: _start, child: const Text('찾기 · 크레딧 2개')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ───────────── 기다림 ─────────────

  Widget _waiting() => _SearchWait(
    header: _header(context),
    conditions: _conditionNames(),
    arrived: _result != null,
    onFinished: _finishWaiting,
  );

  // ───────────── 결과 ─────────────

  Widget _resultView(ExternalSearchResult result) {
    if (result.items.isEmpty) {
      final excluded = result.excludedNotMet > 0 ? ' 원문을 읽어 보니 지원 자격이 맞지 않는 ${result.excludedNotMet}건은 뺐습니다.' : '';
      return _withBack(
        MessageView(title: '결과 없음', detail: '조건에 맞는 공고를 찾지 못했습니다.$excluded 크레딧은 차감되지 않았습니다.'),
      );
    }
    final c = context.gw;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _header(context),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 14),
          child: Text(
            keepAll(
              'AI가 웹에서 찾고 원문을 읽어, 응모 대상을 귀띔 규칙으로 판정했습니다. 지원 전에 원문을 확인하십시오.'
              '${result.excludedNotMet > 0 ? ' 지원 자격이 맞지 않는 ${result.excludedNotMet}건은 뺐습니다.' : ''}',
            ),
            style: TextStyle(fontSize: 14, height: 1.6, color: c.sub),
          ),
        ),
        for (final item in result.items) ...[
          _ResultCard(
            item: item,
            today: widget.today ?? DateTime.now(),
            onTap: () => _open(item),
            saved: _saved.contains(item.url),
            saving: _saving == item.url,
            onSave: _canSave ? () => _save(item) : null,
            onCopy: () => _copyLink(item),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 10),
        Center(child: SoftButton(label: '조건 바꿔 다시 찾기', icon: null, onPressed: _backToForm)),
      ],
    );
  }

  /// 빈 결과·오류 화면 아래에 조건으로 돌아가는 버튼을 붙인다.
  Widget _withBack(Widget view) {
    return Column(
      children: [
        Expanded(child: view),
        Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: TextButton(onPressed: _backToForm, child: const Text('조건 바꾸기')),
        ),
      ],
    );
  }

  Widget _failure(Object error) {
    final kind = error is RepositoryException ? error.kind : RepositoryErrorKind.unavailable;
    switch (kind) {
      case RepositoryErrorKind.insufficientCredits:
        return _withBack(
          MessageView(
            title: '크레딧 부족',
            detail: '크레딧이 부족합니다. 외부 공고 찾기는 2개가 필요합니다.',
            action: (
              label: '크레딧 보기',
              onPressed: () =>
                  Navigator.of(context).push(gwRoute(context, (_) => CreditsScreen(repository: widget.repository))),
            ),
          ),
        );
      case RepositoryErrorKind.consentRequired:
        return _withBack(
          const MessageView(title: 'AI 전송 동의 필요', detail: '동의 기록을 확인하지 못했습니다. 다시 찾으면 동의 화면이 열립니다.'),
        );
      case RepositoryErrorKind.requestInProgress:
        return _withBack(
          MessageView(
            title: '검색 진행 중',
            detail: '같은 검색이 이미 진행 중입니다. 잠시 뒤 다시 확인해 주세요.',
            onRetry: _run,
          ),
        );
      default:
        final reached = error is RepositoryException && error.fromServer;
        // 서버에 닿았는지 모르면 차감 여부를 단정하지 않는다. 같은 요청 id로 다시 보내므로 두 번 차감되지 않는다.
        return _withBack(
          MessageView(
            title: '찾지 못함',
            detail: reached
                ? '지금은 찾을 수 없습니다. 크레딧은 차감되지 않았습니다.'
                : '지금은 찾을 수 없습니다. 인터넷 연결을 확인해 주세요. 같은 요청으로 다시 시도하므로 크레딧이 두 번 차감되지 않습니다.',
            onRetry: _run,
          ),
        );
    }
  }
}

/// 조건 한 묶음: 제목 + 힌트 + 고르는 칩
class _Group extends StatelessWidget {
  const _Group({
    required this.title,
    required this.hint,
    required this.items,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final String hint;
  final List<DictionaryItem> items;
  final bool Function(String id) isSelected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 26, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 좁은 폭·큰 글자에서 한 줄에 안 들어가면 안내('여러 개 선택')가 통째로 아랫줄로 간다.
          Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: keepAll(title),
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: c.ink),
                  ),
                  TextSpan(
                    text: '  ${keepTogether(hint)}',
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          AnswerChipWrap(
            children: [
              for (final item in items)
                AnswerChip(label: item.name, selected: isSelected(item.id), onTap: () => onTap(item.id)),
            ],
          ),
        ],
      ),
    );
  }
}

/// 응모 대상 원문 인용 앞의 글머리 기호. 떼서 '응모 대상 · ·'가 되지 않게(서버도 떼지만 예전 응답 대비)
final _leadMark = RegExp(r'^[\s·•∙ㆍ\-*–—]+');

/// 응모 대상에서 글머리 기호를 뗀 문장. 남는 글이 없으면 null
String? externalTarget(ExternalSearchItem item) {
  final t = item.target?.replaceFirst(_leadMark, '').trim();
  return t == null || t.isEmpty ? null : t;
}

final _graduatingRe = RegExp(r'졸업\s*예정');
final _graduatingWhenRe = RegExp(r'(20\d{2})\s*년\s*(\d{1,2})\s*월\s*졸업\s*예정');

/// 응모 대상이 졸업 예정자인 '확인 필요' 결과에 붙이는 안내(11/30 팀장). 판정은 확인 필요 그대로 둔다(D-046).
/// 원문에 'YYYY년 M월 졸업 예정'이 있으면 그 날짜, 없으면 다가오는 2월 졸업. 해당이 없으면 null
String? graduatingNote(ExternalSearchItem item, DateTime today) {
  final target = externalTarget(item);
  if (item.verdict != 'needs_check' || target == null || !_graduatingRe.hasMatch(target)) return null;
  final m = _graduatingWhenRe.firstMatch(target);
  final year = m?.group(1) ?? '${today.month >= 3 ? today.year + 1 : today.year}';
  final month = m == null ? '2' : '${int.parse(m.group(2)!)}';
  return '졸업 예정자 대상: $year년 $month월 졸업 예정이면 지원할 수 있습니다.';
}

/// 넘긴 공고로 저장할 글. 서버가 이 글을 넘긴 공고처럼 분석해 제목·마감·지원 조건 판정을 붙인다.
/// 첫 줄이 제목, 원문 주소는 마지막 줄. AI가 쓴 이유 문장(reason)은 넣지 않는다: 학생 프로필('컴퓨터공학과
/// 2학년 학생이')이 들어 있어 서버 분석이 이를 공고 조건(2학년만)으로 잘못 뽑고, 프로필이 넘긴 글로 저장된다(12/1 폰 확인)
String externalShareText(ExternalSearchItem item) {
  final target = externalTarget(item);
  final deadline = item.deadline == null ? null : DateTime.tryParse(item.deadline!);
  return [
    item.title,
    if (item.organizer != null) '주최: ${item.organizer}',
    if (target != null) '응모 대상: $target',
    if (deadline != null) '신청 마감: ${deadline.year}년 ${deadline.month}월 ${deadline.day}일까지',
    '원문: ${item.url}',
  ].join('\n');
}

/// 결과 한 건. 누르면 원문을 연다. 아래에 저장·링크 복사
class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.item,
    required this.today,
    required this.onTap,
    required this.onCopy,
    this.onSave,
    this.saved = false,
    this.saving = false,
  });

  final ExternalSearchItem item;
  final DateTime today;
  final VoidCallback onTap;
  final VoidCallback onCopy;

  /// 넘긴 공고로 저장. null이면(넘긴 공고를 못 쓰는 저장소) 버튼이 없다
  final VoidCallback? onSave;
  final bool saved;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final target = externalTarget(item);
    final graduating = graduatingNote(item, today);
    return GwCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  keepTitle(item.title),
                  style: TextStyle(fontSize: 17, height: 1.45, fontWeight: FontWeight.w700, color: c.ink),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Icon(Icons.open_in_new_rounded, size: 18, color: c.muted, semanticLabel: '원문 열기'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 판정 꼬리표: 원문을 읽었으면 충족·확인 필요, 못 읽었으면 '원문 미확인', 검색 출처에도 없으면 '출처 확인 안 됨'
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (item.verdict == 'met') const Pill('충족', tone: PillTone.chip),
              if (item.verdict == 'needs_check') const Pill('확인 필요', tone: PillTone.check),
              if (!item.read && item.verified) const Pill('원문 미확인', tone: PillTone.neutral),
              if (!item.verified) const Pill('출처 확인 안 됨', tone: PillTone.check),
              Pill(item.deadline == null ? '마감 원문 확인' : '마감 ${item.deadline}', tone: PillTone.neutral),
            ],
          ),
          if (target != null) ...[
            const SizedBox(height: 10),
            Text(
              keepAll('응모 대상 · $target'),
              style: TextStyle(fontSize: 14, height: 1.55, fontWeight: FontWeight.w600, color: c.sub),
            ),
          ],
          if (graduating != null) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.info_outline_rounded, size: 16, color: c.check),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    keepAll(graduating),
                    style: TextStyle(fontSize: 14, height: 1.55, color: c.check),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Text(
            [if (item.organizer != null) '주최 · ${item.organizer}', '출처 · ${item.sourceName}'].join('   '),
            style: TextStyle(fontSize: 13, color: c.muted),
          ),
          const SizedBox(height: 10),
          Text(keepAll(item.reason), style: TextStyle(fontSize: 15, height: 1.65, color: c.body)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onSave != null)
                _CardAction(
                  icon: saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                  label: saved ? '저장됨' : '저장',
                  onPressed: saved || saving ? null : onSave,
                ),
              _CardAction(icon: Icons.link_rounded, label: '링크 복사', onPressed: onCopy),
            ],
          ),
        ],
      ),
    );
  }
}

/// 결과 카드 아래 작은 버튼(저장·링크 복사)
class _CardAction extends StatelessWidget {
  const _CardAction({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return TextButton.icon(
      onPressed: onPressed,
      // 저장 → 저장됨: 아이콘은 작아졌다 커지고 글은 서로 흐려지며 폭이 따라 바뀐다
      icon: GwIconSwap(id: icon, child: Icon(icon, size: 18)),
      label: GwSwap(id: label, alignment: Alignment.center, child: Text(label)),
      style: TextButton.styleFrom(
        backgroundColor: c.cardSoft,
        foregroundColor: c.ink,
        disabledForegroundColor: c.sub,
        disabledBackgroundColor: c.cardSoft,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// 찾는 동안 보이는 화면 (D-094). AI 상세 분석 기다림 화면과 같은 조각(말풍선·띠·단계 줄·칩, wait_steps.dart)을 쓴다.
/// 띠는 시간 기준이고 응답 전에는 90%를 넘지 않는다. 숫자·남은 시간은 보이지 않는다.
/// [arrived]가 되면 남은 단계 체크(120ms 간격) → 띠 100%(300ms) → '찾기 완료' → 450ms 뒤 [onFinished](누르면 바로).
/// 마무리는 컨트롤러 하나로 돌려 끝날 때까지 프레임이 끊기지 않는다.
class _SearchWait extends StatefulWidget {
  const _SearchWait({required this.header, required this.conditions, required this.arrived, required this.onFinished});

  final Widget header;

  /// '웹에서 찾는 중'에 보일 고른 조건 이름. 비면 칩 없이 단계 줄만 보인다
  final List<String> conditions;
  final bool arrived;
  final VoidCallback onFinished;

  @override
  State<_SearchWait> createState() => _SearchWaitState();
}

class _SearchWaitState extends State<_SearchWait> with TickerProviderStateMixin {
  int _step = 0;
  bool _complete = false;
  final List<Timer> _timers = [];
  bool _started = false;

  /// 화면을 연 뒤 지난 시간(진행 띠). 120초 동안 돌고 그 뒤로는 90%에 가까운 값에 머문다.
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 120));
  late final _dots = AnimationController(vsync: this, duration: const Duration(seconds: 1));

  /// 응답 뒤 마무리 전체(체크 → 띠 채움 → 완료 글자 머묾)
  late final _finish = AnimationController(vsync: this);
  bool _ending = false;
  bool _done = false;
  double _fillFrom = 0;
  int _stepAtEnd = 0;
  Duration _checksEnd = Duration.zero;

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) == true;

  @override
  void initState() {
    super.initState();
    _finish
      ..addListener(_onFinishTick)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _close();
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_still) {
      // 애니메이션 줄이기: 움직이지 않고 마지막 단계로 고정(상세 분석과 같음)
      _step = _searchSteps.length - 1;
    } else {
      _clock.forward();
      _dots.repeat();
      for (final (i, at) in _searchStepAt.indexed) {
        _timers.add(Timer(at, () => mounted ? setState(() => _step = i + 1) : null));
      }
    }
    if (widget.arrived) _end();
  }

  @override
  void didUpdateWidget(_SearchWait old) {
    super.didUpdateWidget(old);
    if (widget.arrived && !old.arrived) _end();
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _clock.dispose();
    _dots.dispose();
    _finish.dispose();
    super.dispose();
  }

  Duration get _elapsed => (_finish.duration ?? Duration.zero) * _finish.value;

  /// 지금 띠 값. 응답 전에는 시간 기준(최대 90%), 응답 뒤에는 그 값에서 100%로.
  double get _progress {
    if (_ending) {
      final t = ((_elapsed - _checksEnd).inMicroseconds / _fillTime.inMicroseconds).clamp(0.0, 1.0);
      return _fillFrom + (1 - _fillFrom) * Curves.easeOutCubic.transform(t);
    }
    return 0.9 * (1 - math.exp(-(_clock.value * 120) / _searchBarSeconds));
  }

  /// 응답이 왔다. 빌드 중(didUpdateWidget)에도 불리므로 setState 없이 값만 바꾸고 마무리를 시작한다.
  void _end() {
    if (_ending) return;
    final from = _progress;
    _ending = true;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    if (_still) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
      return;
    }
    _fillFrom = from;
    _clock.stop();
    _stepAtEnd = _step;
    _checksEnd = _checkGap * (_searchSteps.length - _step);
    _finish.duration = _checksEnd + _fillTime + _doneHold;
    _finish.forward();
  }

  void _onFinishTick() {
    final step = math.min(_searchSteps.length, _stepAtEnd + _elapsed.inMicroseconds ~/ _checkGap.inMicroseconds);
    final complete = _elapsed >= _checksEnd + _fillTime;
    if (step == _step && complete == _complete) return;
    if (complete) _dots.stop();
    setState(() {
      _step = step;
      _complete = complete;
    });
  }

  void _close() {
    if (_done || !mounted) return;
    _done = true;
    widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final still = _still;
    return GestureDetector(
      // 마무리 장면 중에 누르면 바로 결과로 넘어간다
      behavior: _ending ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
      onTap: _ending ? _close : null,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 28 + MediaQuery.paddingOf(context).bottom),
        children: [
          widget.header,
          const SizedBox(height: 10),
          // 애니메이션 줄이기: 머리 글자·띠 없이 단계 줄만(같은 글자를 두 번 보이지 않음)
          if (!still) ...[
            WaitHead(
              text: _complete ? '찾기 완료' : _searchSteps[math.min(_step, _searchSteps.length - 1)],
              complete: _complete,
              dots: _dots,
            ),
            WaitBar(
              key: const ValueKey('external-search-progress'),
              animation: Listenable.merge([_clock, _finish]),
              progress: () => _progress,
            ),
            const SizedBox(height: 16),
          ],
          Semantics(
            liveRegion: true,
            container: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20)),
              child: Column(
                children: [
                  for (final (i, label) in _searchSteps.indexed)
                    WaitStepLine(
                      index: i,
                      label: label,
                      step: _step,
                      last: i == _searchSteps.length - 1,
                      // 애니메이션 줄이기에서는 칩을 보이지 않는다(움직임으로만 나타나는 정보)
                      chips: switch (i) {
                        0 when !still && widget.conditions.isNotEmpty => WaitStepChips(
                          labels: widget.conditions,
                          interval: const Duration(milliseconds: 600),
                          marked: false,
                          passed: _step > 0,
                        ),
                        1 when !still && _step >= 1 => WaitStepChips(
                          labels: _readFields,
                          interval: const Duration(milliseconds: 1200),
                          marked: true,
                          passed: _step > 1,
                        ),
                        _ => null,
                      },
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          GwSkeleton(
            child: Column(
              children: [
                for (var i = 0; i < 3; i++)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20)),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FractionallySizedBox(widthFactor: 0.7, child: SkeletonBox(height: 18, radius: 8)),
                        SizedBox(height: 10),
                        FractionallySizedBox(widthFactor: 0.4, child: SkeletonBox(height: 14, radius: 8)),
                        SizedBox(height: 10),
                        FractionallySizedBox(widthFactor: 0.9, child: SkeletonBox(height: 14, radius: 8)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(keepAll('보통 몇 초에서 10초 정도 걸립니다.'), style: captionStyle(context)),
          ),
        ],
      ),
    );
  }
}
