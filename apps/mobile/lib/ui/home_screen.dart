import 'package:flutter/material.dart';

import '../data/application_case.dart';
import '../data/cached_repository.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/shared_notices.dart';
import '../share/clipboard_suggest.dart';
import '../share/share_prepare.dart';
import '../share/share_services.dart';
import 'briefing_data.dart';
import 'briefing_screen.dart';
import 'common.dart';
import 'components.dart';
import 'format.dart';
import 'home_sections.dart';
import 'icons.dart';
import 'logo.dart';
import 'notices_screen.dart';
import 'report_screen.dart';
import 'share_flow.dart';
import 'skeleton.dart';
import 'theme.dart';

/// 홈에 필요한 응답 묶음. 저장 목록·프로필을 못 읽어도 추천은 보여준다.
class HomeData {
  const HomeData({
    required this.list,
    required this.categories,
    required this.saved,
    required this.profile,
    required this.majors,
    this.picks = const MajorPickState(),
  });

  final RecommendationList list;
  final Map<String, String> categories;
  final List<SavedEntry> saved;
  final UserProfile? profile;
  final Map<String, String> majors;

  /// 학과 통계 추천에 대한 기기 기록 (D-021)
  final MajorPickState picks;
}

/// 홈 (D-009, D-050): 귀띔 말풍선(달라진 것의 건수) → 이번 주 마감 → 새 공고 → 마감이 먼 맞춤 공고 → 저장한 공고 마감 변경.
/// 마감순 한 목록이고 같은 공고는 홈에서 한 번만 나온다. 줄을 고르는 계산은 [buildHomeSections].
/// 추천 순서는 서버가 정한 그대로 쓰고, 전체 목록은 공고 탭에 있다 (2026-10-25 팀장 결정 Q1 B·Q3).
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.repository,
    required this.openUrl,
    required this.briefingStore,
    this.today,
    this.onOpenProfile,
    this.onSetupProfile,
    this.onShowAll,
    this.share,
    this.onShareDone,
  });

  final NoticeRepository repository;
  final OpenUrl openUrl;
  final BriefingStore briefingStore;

  /// 테스트용. 기본은 기기 날짜.
  final DateTime? today;
  final VoidCallback? onOpenProfile;

  /// 서버에 프로필이 없을 때 처음 한 번 부른다 (로그인 모드의 첫 안내). 끝나면 홈을 다시 받는다.
  final Future<void> Function()? onSetupProfile;

  /// '마감이 먼 맞춤 공고' 전체 보기 (공고 탭)
  final VoidCallback? onShowAll;

  /// 카톡 공고 넘기기 도구(D-058). 없거나 저장소가 지원하지 않으면(샘플 자료) 진입 카드가 없다.
  final ShareServices? share;

  /// 넘기기 화면을 모두 닫은 뒤 불린다(저장함이 넘긴 공고를 다시 받는다)
  final VoidCallback? onShareDone;

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  HomeData? _data;
  Object? _error;
  bool _briefingChecked = false;

  /// 프로필을 읽었고 없다고 확인된 경우만 true (읽지 못하면 미상으로 보고 안내하지 않는다)
  bool _profileMissing = false;
  bool _setupChecked = false;

  /// 이번 주 마감 카드를 펼쳤는지. 화면 상태로만 가진다(새로 고침·탭 이동에는 유지, 앱을 다시 켜면 접힘).
  bool _weekExpanded = false;

  DateTime get _today => widget.today ?? DateTime.now();

  /// 복사한 글 제안 (D-062). 앱을 열 때·다시 앞으로 올 때 한 번만 본다.
  ClipSuggestion? _clip;
  bool _clipBusy = false;
  // iOS: 내용을 읽지 않은 제안을 닫으면 같은 글인지 알 수 없어, 앱을 다시 시작할 때까지 묻지 않는다
  bool _unreadClosed = false;

  /// 처음 안내 카드를 닫았는지(기기 기록). 읽기 전(null)에는 카드를 그리지 않아 깜빡이지 않는다.
  bool? _guideDismissed;

  bool get _canShare => widget.share != null && sharedApiOf(widget.repository) != null;

  Future<void> _loadGuide() async {
    final share = widget.share;
    var dismissed = false;
    if (share != null) {
      try {
        dismissed = await share.guide.dismissed();
      } catch (_) {
        // 읽지 못하면 안내를 보인다
      }
    }
    if (mounted) setState(() => _guideDismissed = dismissed);
  }

  /// 안내 카드를 닫고 기기에 남긴다. [notify]면 다시 여는 길을 짧게 알린다(직접 닫은 경우만).
  Future<void> _dismissGuide({bool notify = false}) async {
    if (_guideDismissed == true) return;
    setState(() => _guideDismissed = true);
    if (notify) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(keepAll("복사한 글이 있을 때만 홈에 표시합니다. 위쪽 '넘기기'로 언제든 열 수 있습니다."))),
        );
    }
    try {
      await widget.share?.guide.markDismissed();
    } catch (_) {
      // 기기 저장소를 못 쓰면 다음에 안내가 한 번 더 보일 수 있다
    }
  }

  /// 넘기기 흐름이 끝난 뒤. 전송에 성공했을 때만 안내 카드를 닫은 것으로 본다.
  void _afterShare(bool sent) {
    if (sent && mounted) _dismissGuide();
    widget.onShareDone?.call();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    reload();
    _loadGuide();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkClip());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkClip(delay: true);
  }

  Future<void> _checkClip({bool delay = false}) async {
    if (!_canShare || _clipBusy || _clip != null || _unreadClosed) return;
    _clipBusy = true;
    try {
      // 다시 앞으로 온 직후에는 창 포커스가 없어 클립보드를 못 읽을 수 있다
      if (delay) await Future<void>.delayed(const Duration(milliseconds: 400));
      final s = await widget.share!.suggester.check();
      if (mounted && s != null) setState(() => _clip = s);
    } finally {
      _clipBusy = false;
    }
  }

  Future<void> _closeClip() async {
    final c = _clip;
    if (c == null) return;
    setState(() => _clip = null);
    final hash = c.hash;
    if (hash == null) {
      _unreadClosed = true;
      return;
    }
    await widget.share!.suggester.remember(hash);
  }

  Future<void> _loadClip() async {
    final c = _clip;
    if (c == null) return;
    setState(() => _clip = null);
    _clipBusy = true; // 확인 화면에서 돌아올 때 다시 읽지 않는다
    try {
      final suggester = widget.share!.suggester;
      final text = await suggester.readFor(c);
      if (text == null) return;
      await suggester.remember(c.hash ?? clipHash(prepareShare(text).masked));
      if (!mounted) return;
      final sent = await runShareFlow(
        context,
        repository: widget.repository,
        openUrl: widget.openUrl,
        share: widget.share!,
        initialPasteText: text,
        today: widget.today,
      );
      _afterShare(sent);
    } finally {
      _clipBusy = false;
    }
  }

  Future<HomeData> _load() async {
    final repo = widget.repository;
    final list = await repo.listRecommendations();
    final categories = await repo.categoryNames();
    List<SavedEntry> saved = const [];
    UserProfile? profile;
    var majors = const <String, String>{};
    try {
      saved = await repo.listSaved();
    } catch (_) {
      // 저장 목록을 못 읽어도 추천은 보여준다.
    }
    _profileMissing = false;
    try {
      profile = await repo.getProfile();
      _profileMissing = profile == null;
      majors = {for (final m in await repo.dictionary('majors')) m.id: m.name};
    } catch (_) {
      // 프로필 줄만 빠진다.
    }
    var picks = const MajorPickState();
    try {
      picks = await widget.briefingStore.majorPicks();
    } catch (_) {
      // 기기 저장소를 못 쓰면 답하지 않은 상태로 본다.
    }
    return HomeData(list: list, categories: categories, saved: saved, profile: profile, majors: majors, picks: picks);
  }

  /// 당겨서 새로 고침: 탭끼리 나눠 쓰는 응답도 버리고 서버에서 다시 받는다.
  Future<void> refresh() {
    forgetCached(widget.repository);
    return reload();
  }

  /// 프로필 저장·공고 저장 후 다시 받는다. 이미 보이는 내용은 받는 동안 그대로 둔다.
  Future<void> reload() async {
    try {
      final data = await _load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
      });
      if (_maybeSetupProfile()) return;
      _maybeShowBriefing(data);
    } catch (e) {
      if (!mounted) return;
      if (_data != null) {
        showRefreshFailed(context, e); // 보이던 내용은 그대로 둔다
      } else {
        setState(() => _error = e);
      }
    }
  }

  static bool _hasInterests(HomeData data) => data.profile?.interestIds.isNotEmpty ?? false;

  /// 지원 건 기록(D-052). 그리기 밖에서 읽을 때는 다시 그리기를 걸지 않는다.
  Map<String, ApplicationCase>? _caseMap(ApplicationCaseStore? store) =>
      store == null ? null : {for (final k in store.all) k.noticeId: k};

  Briefing _briefing(HomeData data) {
    final store = ApplicationCaseScope.read(context);
    return buildBriefing(
      data.list,
      data.saved,
      _today,
      hasInterests: _hasInterests(data),
      picks: data.picks,
      majorId: data.profile?.majorId,
      cases: _caseMap(store),
      emphasizedEarlier: store == null ? null : (id) => store.emphasizedEarlier(id, _today),
    );
  }

  /// 학과 통계 추천에 '관심 있어요/없어요'를 답한다 (D-021). 그만 보이게 됐으면 true.
  Future<bool> _answerMajorPick(RecommendationEntry e, bool interested) async {
    final data = _data;
    if (data == null) return false;
    final majorId = data.profile?.majorId;
    final next = data.picks.answer(e.notice.noticeId, interested, majorId, _today);
    try {
      await widget.briefingStore.saveMajorPicks(next);
    } catch (_) {
      // 기기에 못 남겨도 이번 화면에서는 답한 대로 보인다.
    }
    if (mounted) {
      setState(
        () => _data = HomeData(
          list: data.list,
          categories: data.categories,
          saved: data.saved,
          profile: data.profile,
          majors: data.majors,
          picks: next,
        ),
      );
    }
    return !next.allows(majorId, _today);
  }

  /// 프로필이 없으면 브리핑보다 먼저 프로필 입력을 띄운다. 띄웠으면 true.
  /// 브리핑은 입력을 마치거나 닫은 뒤 다시 받을 때 확인한다.
  bool _maybeSetupProfile() {
    final setup = widget.onSetupProfile;
    if (_setupChecked || !_profileMissing || setup == null) return false;
    _setupChecked = true;
    setup().whenComplete(() {
      if (mounted) reload();
    });
    return true;
  }

  Future<void> _maybeShowBriefing(HomeData data) async {
    if (_briefingChecked) return;
    _briefingChecked = true;
    final briefing = _briefing(data);
    try {
      if (briefing.isEmpty || await widget.briefingStore.shownOn(_today)) return;
      await widget.briefingStore.markShown(_today);
    } catch (_) {
      return; // 기기 저장소를 못 쓰면 자동으로 띄우지 않는다 (말풍선이 있으면 거기서 열 수 있음)
    }
    if (mounted) _openBriefing(briefing, arrival: true);
  }

  /// [arrival]: 하루 첫 접속 때 자동으로 여는 경우만 '귀띔 도착' 장면을 보인다. 홈 말풍선에서 여는 경우는 장면 없음.
  Future<void> _openBriefing(Briefing briefing, {bool arrival = false}) async {
    // 브리핑 카드에 들어간 지원 건은 오늘 강조한 것으로 기록한다(하루 1번, D-052)
    final store = ApplicationCaseScope.read(context);
    final shownCases = [
      for (final s in [...briefing.savedSoon, ...briefing.startToday])
        if (store?[s.notice.noticeId] != null) s.notice.noticeId,
    ];
    if (store != null && shownCases.isNotEmpty) store.markEmphasized(shownCases, _today);
    if (!arrival) {
      try {
        await widget.briefingStore.markShown(_today); // 말풍선으로 연 것도 연 것으로 센다
      } catch (_) {
        // 기록하지 못해도 브리핑은 연다.
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      gwRoute(
        context,
        (_) => BriefingScreen(
          briefing: briefing,
          today: _today,
          onOpenNotice: _openNotice,
          onAnswerMajorPick: _answerMajorPick,
          arrival: arrival,
        ),
        rise: true,
      ),
    );
  }

  Future<void> _openNotice(NoticeSummary notice, Recommendation? recommendation) async {
    await Navigator.of(context).push(
      gwRoute(
        context,
        (_) => ReportScreen(
          repository: widget.repository,
          noticeId: notice.noticeId,
          recommendation: recommendation,
          openUrl: widget.openUrl,
          today: widget.today,
        ),
      ),
    );
    reload();
  }

  Future<void> _paste() async {
    final sent = await runShareFlow(
      context,
      repository: widget.repository,
      openUrl: widget.openUrl,
      share: widget.share!,
      today: widget.today,
    );
    _afterShare(sent);
  }

  Future<void> _pickImage() async {
    final sent = await runShareImagePick(
      context,
      repository: widget.repository,
      openUrl: widget.openUrl,
      share: widget.share!,
      today: widget.today,
    );
    _afterShare(sent);
  }

  /// 머리줄 '넘기기': 클립보드와 상관없이 늘 열 수 있는 진입(바텀시트).
  Future<void> _openShareSheet() async {
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => ShareEntrySheet(
        onPickImage: () => Navigator.of(sheet).pop(_pickImage),
        onPaste: () => Navigator.of(sheet).pop(_paste),
      ),
    );
    if (action != null && mounted) action();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      if (_error != null) {
        return MessageView.error(
          _error!,
          onRetry: () {
            setState(() => _error = null);
            reload();
          },
        );
      }
      return const HomeSkeleton();
    }
    return RefreshIndicator(onRefresh: refresh, child: _body(data));
  }

  Widget _body(HomeData data) {
    final c = context.gw;
    final caption = captionStyle(context);
    final list = data.list;
    final store = ApplicationCaseScope.maybeOf(context);
    final built = buildHomeSections(
      list,
      data.saved,
      _today,
      picks: data.picks,
      majorId: data.profile?.majorId,
      cases: _caseMap(store),
      emphasizedEarlier: store == null ? null : (id) => store.emphasizedEarlier(id, _today),
    );
    // 말풍선 건수에 들어간 지원 건은 오늘 강조한 것으로 기록한다(하루 1번)
    final counted = built.nudge?.caseIds ?? const <String>{};
    if (store != null && counted.any((id) => !store.emphasizedOn(id, _today))) {
      WidgetsBinding.instance.addPostFrameCallback((_) => store.markEmphasized(counted, _today));
    }
    // 펼친 동안은 아래 구역에서 마감 카드와 겹치는 줄·마감 변경 카드를 숨긴다. 말풍선 건수는 그대로.
    final more = built.moreCount;
    final home = _weekExpanded ? built.expanded() : built;

    Widget line(HomeRow r, {required bool dated}) => _HomeLine(
      row: r,
      category: data.categories[r.notice.category] ?? r.notice.category,
      today: _today,
      personalized: list.personalized,
      dated: dated,
      onTap: () => _openNotice(r.notice, r.recommendation),
    );

    Widget rows(List<Widget> children) => GwCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );

    final deadlineTrailing = Text(home.isNext ? '앞으로 2주' : '앞으로 7일', style: caption);
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        _Header(
          profile: data.profile,
          majors: data.majors,
          today: _today,
          onOpenProfile: widget.onOpenProfile,
          onShare: _canShare ? _openShareSheet : null,
        ),
        const SizedBox(height: 16),
        // 처음에는 안내 카드(+복사한 글 제안), 닫은 뒤에는 복사한 글이 있을 때만 제안 카드
        if (_canShare && (_guideDismissed == false || (_guideDismissed == true && _clip != null))) ...[
          ShareEntryCard(
            onPaste: _paste,
            onPickImage: _pickImage,
            clipPreview: _clip == null ? null : (_clip!.firstLine ?? '복사한 글이 있습니다'),
            onLoadClip: _loadClip,
            onCloseClip: _closeClip,
            onCloseGuide: _guideDismissed == false ? () => _dismissGuide(notify: true) : null,
            suggestOnly: _guideDismissed == true,
          ),
          const SizedBox(height: 12),
        ],
        if (!list.personalized) ...[_ProfilePrompt(onOpenProfile: widget.onOpenProfile), const SizedBox(height: 12)],
        // 학교를 고르지 않으면 서버가 교외 공고만 준다 (rank-0.8, D-043)
        if (data.profile?.universityId == null) ...[const SchoolHint(), const SizedBox(height: 12)],
        if (home.nudge case final nudge?) ...[
          _Nudge(nudge: nudge, onOpen: () => _openBriefing(_briefing(data))),
          const SizedBox(height: 28),
        ],
        SectionTitle(home.isNext ? '다음 마감' : (list.personalized ? '이번 주 마감' : '곧 마감되는 공고'), trailing: deadlineTrailing),
        const SizedBox(height: 12),
        GwCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          // 펼치고 접을 때 카드 높이가 부드럽게 바뀐다(ui-style §4 '목록 높이 변화'). 애니메이션 줄이기면 바로.
          child: AnimatedSize(
            duration: still ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (home.deadlines.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      keepAll(list.personalized ? '맞춤 공고 중 앞으로 2주 안에 마감되는 공고가 없습니다.' : '앞으로 2주 안에 마감되는 공고가 없습니다.'),
                      style: TextStyle(fontSize: 15, color: c.sub),
                    ),
                  ),
                for (final r in home.deadlines) line(r, dated: true),
                if (more > 0)
                  _MoreToggle(
                    expanded: _weekExpanded,
                    more: more,
                    onTap: () => setState(() => _weekExpanded = !_weekExpanded),
                  ),
              ],
            ),
          ),
        ),
        if (home.fresh.isNotEmpty) ...[
          const SizedBox(height: 28),
          SectionTitle('새 공고', trailing: Text('최근 3일', style: caption)),
          const SizedBox(height: 12),
          rows([for (final r in home.fresh) line(r, dated: false)]),
        ],
        if (home.later.isNotEmpty) ...[
          const SizedBox(height: 28),
          SectionTitle(
            '마감이 먼 맞춤 공고',
            trailing: widget.onShowAll == null ? null : _ShowAll(label: '전체 보기', onTap: widget.onShowAll!),
          ),
          const SizedBox(height: 12),
          rows([for (final r in home.later) line(r, dated: false)]),
        ],
        for (final (i, s) in home.changed.indexed) ...[
          SizedBox(height: i == 0 ? 28 : 8),
          _ChangedCard(entry: s, onTap: () => _openNotice(s.notice, null)),
        ],
      ],
    );
  }
}

class _ShowAll extends StatelessWidget {
  const _ShowAll({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: c.sub,
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.only(left: 10, right: 4),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 14, fontWeight: FontWeight.w600),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Text(label), const Icon(Icons.chevron_right_rounded, size: 18)],
      ),
    );
  }
}

/// 이번 주 마감 카드 맨 아래 펼침 줄: 'N건 더 보기 ∨' / '접기 ∧'. 리포트 체크리스트의 '○개 더 보기'와 같은 모양.
/// 공고 줄(오른쪽 화살표, 리포트 열기)과 달리 가운데 맞춘 글자와 아래·위 화살표로 '그 자리에서 펼침'을 보인다.
class _MoreToggle extends StatelessWidget {
  const _MoreToggle({required this.expanded, required this.more, required this.onTap});

  final bool expanded;
  final int more;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Semantics(
      button: true,
      expanded: expanded,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  expanded ? '접기' : '$more건 더 보기',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.sub),
                ),
              ),
              Icon(expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: c.sub),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.profile, required this.majors, required this.today, this.onOpenProfile, this.onShare});

  final UserProfile? profile;
  final Map<String, String> majors;
  final DateTime today;
  final VoidCallback? onOpenProfile;

  /// 카톡 공고 넘기기 진입(바텀시트). 없으면 버튼도 없다.
  final VoidCallback? onShare;

  static const _dateStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w500);
  static const _whoStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);
  static const _shareStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

  static double _width(BuildContext context, String text, TextStyle style) {
    final p = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(fontFamily: 'Pretendard'),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    return p.width;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final p = profile;
    final who = [
      if (p?.majorId case final m?) majors[m] ?? '',
      // 졸업이면 학년 대신 '졸업'
      if (p?.enrollmentStatus == 'graduated') '졸업' else if (p?.grade case final g?) '$g학년',
    ].where((s) => s.isNotEmpty).join(' ');
    return LayoutBuilder(
      builder: (context, box) {
        // 날짜·학과가 그대로 보이고도 '넘기기' 글자까지 들어갈 자리가 있을 때만 글자를 둔다. 아니면 아이콘만.
        final labelWidth = _width(context, '넘기기', _shareStyle);
        final fixed =
            GwLogo.widthFor(28) +
            8 +
            _width(context, shortDay(today), _dateStyle) +
            12 +
            (onOpenProfile != null ? 48 : 0);
        final whoWidth = who.isEmpty ? 0.0 : _width(context, who, _whoStyle) + 8;
        final showLabel = fixed + whoWidth + 8 + 20 + 4 + labelWidth + 8 <= box.maxWidth;
        return Row(
          children: [
            const GwBadge(),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                shortDay(today),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _dateStyle.copyWith(color: c.muted),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                who,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _whoStyle.copyWith(color: c.sub),
              ),
            ),
            if (onShare != null)
              showLabel
                  ? TextButton(
                      key: const ValueKey('home-share'),
                      onPressed: onShare,
                      style: TextButton.styleFrom(
                        foregroundColor: c.sub,
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: const StadiumBorder(),
                        textStyle: _shareStyle.copyWith(fontFamily: 'Pretendard'),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [Icon(Icons.ios_share_rounded, size: 20), SizedBox(width: 4), Text('넘기기')],
                      ),
                    )
                  : IconButton(
                      key: const ValueKey('home-share'),
                      tooltip: '카톡 공고 넘기기',
                      onPressed: onShare,
                      icon: Icon(Icons.ios_share_rounded, size: 22, color: c.sub),
                    ),
            if (onOpenProfile != null)
              IconButton(
                tooltip: '내 정보',
                onPressed: onOpenProfile,
                icon: GwIcon(GwGlyph.profile, color: c.ink),
              ),
          ],
        );
      },
    );
  }
}

/// 홈 머리줄 '넘기기'를 누르면 열리는 바텀시트: 제목, 안내 한 줄, [캡처 고르기] [붙여넣기].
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

class _ProfilePrompt extends StatelessWidget {
  const _ProfilePrompt({required this.onOpenProfile});

  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return GwCard(
      bubble: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            keepAll('프로필을 입력하면 맞춤 추천을 받을 수 있습니다'),
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink),
          ),
          const SizedBox(height: 4),
          Text('현재 마감이 가까운 순으로 표시합니다', style: TextStyle(fontSize: 14, color: c.sub)),
          if (onOpenProfile != null) ...[
            const SizedBox(height: 12),
            SoftButton(label: '프로필 입력', onPressed: onOpenProfile!),
          ],
        ],
      ),
    );
  }
}

/// 오늘의 귀띔 말풍선 (D-050): `hero` 면 한 줄에 달라진 것의 건수만. '오늘 마감 2건 · 새 공고 1건 >'.
/// 공고 제목·라임·버튼·움직임은 두지 않는다. 누르면 브리핑이 도착 장면 없이 열린다.
class _Nudge extends StatelessWidget {
  const _Nudge({required this.nudge, required this.onOpen});

  final HomeNudge nudge;
  final VoidCallback onOpen;

  static const _noBreak = '\u00A0';

  /// 안내 말풍선(`TipBubble`)과 같은 모양. 꼬리는 왼쪽 아래.
  static const _radius = BorderRadius.only(
    topLeft: Radius.circular(22),
    topRight: Radius.circular(22),
    bottomRight: Radius.circular(22),
    bottomLeft: Radius.circular(6),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final parts = [
      if (nudge.dueToday > 0) (name: '오늘 마감', count: nudge.dueToday, color: c.heroUrgent),
      if (nudge.startToday > 0) (name: '신청 시작', count: nudge.startToday, color: c.loginInk),
      if (nudge.changed > 0) (name: '마감 변경', count: nudge.changed, color: c.loginInk),
      if (nudge.fresh > 0) (name: '새 공고', count: nudge.fresh, color: c.loginInk),
    ];
    return Semantics(
      label: ['오늘의 귀띔', for (final p in parts) '${p.name} ${p.count}건', '브리핑 열기'].join(', '),
      button: true,
      onTap: onOpen,
      excludeSemantics: true,
      child: Material(
        color: c.hero,
        borderRadius: _radius,
        child: InkWell(
          borderRadius: _radius,
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          for (final (i, p) in parts.indexed) ...[
                            // '오늘 마감 2건'은 한 덩어리로: 이름과 건수 사이는 줄바꿈 없는 공백이라 덩어리 앞에서만 줄이 바뀐다.
                            TextSpan(text: '${keepTogether(p.name)}$_noBreak'),
                            TextSpan(
                              text: keepTogether('${p.count}건'),
                              style: TextStyle(fontWeight: FontWeight.w700, color: p.color),
                            ),
                            // 가운뎃점은 앞 덩어리 뒤에 붙인다: 줄이 바뀌어도 다음 줄 맨 앞에 오지 않는다.
                            if (i < parts.length - 1) const TextSpan(text: '$_noBreak· '),
                          ],
                        ],
                      ),
                      style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: c.loginInk),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, size: 20, color: c.loginSub),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 홈 목록 줄 (D-050). 누르면 공고 리포트가 열린다.
/// [dated]면 마감 줄(이번 주 마감·다음 마감): 왼쪽 날짜 블록, 제목 위 표시, 메타 'D-N · 분류 · 변경 문구 또는 추천 이유'.
/// 아니면 아이콘 줄(새 공고·마감이 먼 맞춤 공고): 왼쪽 분류 아이콘, 메타 '마감 표기 · 변경 문구 또는 추천 이유'.
class _HomeLine extends StatelessWidget {
  const _HomeLine({
    required this.row,
    required this.category,
    required this.today,
    required this.personalized,
    required this.dated,
    required this.onTap,
  });

  final HomeRow row;
  final String category;
  final DateTime today;
  final bool personalized;
  final bool dated;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final n = row.notice;
    // 조건 상태 원. 최신 모드(비교할 프로필 없음)와 추천 정보가 없는 저장 공고에는 두지 않는다.
    final status = personalized ? row.recommendation?.eligibilityStatus : null;
    final marks = [
      if (dated) ...[
        if (row.majorPick) const MajorPickLabel(),
        if (row.view?.stateLabel case final label?)
          Pill(label, tone: row.view!.ended ? PillTone.neutral : PillTone.chip)
        else if (row.saved != null)
          const Pill('저장한 공고', tone: PillTone.neutral),
        if (row.fresh) const Pill('새 공고', tone: PillTone.neutral),
      ],
      // 추천 이유는 메타 끝의 작은 글자 대신 제목 위 칩으로 (2026-11-25 실기기 확인 후 팀장 요청)
      if (_reason case final reason when reason.isNotEmpty) _ReasonChip(reason),
    ];
    // 줄 전체가 리포트를 여는 버튼이다. 오른쪽 끝 화살표로 누를 곳을 보이고, 화살표는 화면 읽기에서 뺀다.
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              dated ? _dateBlock(c, n) : _categoryIcon(c, n),
              const SizedBox(width: 12),
              // 위에서부터 표시(이유 칩 포함) → 제목 → 메타. 상태 원은 오른쪽 끝 화살표 옆에 세로 가운데로 둔다.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (marks.isNotEmpty) ...[
                      Wrap(spacing: 6, runSpacing: 4, children: marks),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      keepTitle(n.title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.body, height: 1.4),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(children: dated ? _datedMeta(c, n) : _iconMeta(c, n)),
                      style: TextStyle(fontSize: 13, color: c.muted),
                    ),
                  ],
                ),
              ),
              if (status != null) ...[const SizedBox(width: 8), EligibilityDot(status)],
              const SizedBox(width: 4),
              ExcludeSemantics(child: Icon(Icons.chevron_right_rounded, size: 20, color: c.faint)),
            ],
          ),
        ),
      ),
    );
  }

  /// 날짜 블록 (D-049): 큰 날짜와 요일(2주 안이라 월은 두지 않는다). 7일 안이면 빨강.
  /// 줄 글자에 D-day가 있어 화면 읽기에서는 뺀다.
  Widget _dateBlock(GwColors c, NoticeSummary n) {
    final day = n.applicationDeadline!.day;
    final urgent = daysLeft(n, today)! <= urgentDays;
    return ExcludeSemantics(
      child: Container(
        width: 44,
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(color: urgent ? c.urgentSoft : c.neutral, borderRadius: BorderRadius.circular(12)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${day.day}',
              style: TextStyle(
                fontSize: 19,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: urgent ? c.urgent : c.ink,
              ),
            ),
            Text(
              weekdayName(day),
              style: TextStyle(
                fontSize: 11,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: urgent ? c.urgent : c.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 분류 아이콘(가이드 §3). 알림톡 공고는 공고 카드와 같은 말풍선 아이콘.
  Widget _categoryIcon(GwColors c, NoticeSummary n) => SizedBox(
    width: 44,
    child: Center(
      child: n.isKakao
          ? GwIcon(GwGlyph.today, size: 26, color: c.muted, semanticLabel: '카카오톡 알림톡')
          : Icon(categoryIcon(n.category), size: 26, color: c.category(n.category), semanticLabel: category),
    ),
  );

  String get _reason => homeReason(row.recommendation, personalized: personalized);

  /// 메타의 라벨 앞 가운뎃점. 가운뎃점을 라벨에 붙여 줄이 바뀌면 가운뎃점 앞에서 바뀐다(줄 끝에 홀로 남지 않음).
  static String _then(String label) => ' ·\u00A0${keepTogether(label)}';

  /// 메타 마지막: 저장 후 마감 변경 문구, 아니면 지원 건의 다음 할 일(마감 줄·아이콘 줄 공통). 추천 이유는 제목 위 칩.
  List<InlineSpan> _last(GwColors c) {
    if (row.deadlineChanged) {
      return [
        TextSpan(
          text: _then(deadlineChangeText(row.saved!)),
          style: TextStyle(fontWeight: FontWeight.w600, color: c.sub),
        ),
      ];
    }
    // 지원 건이면 다음 할 일 (D-052)
    if (row.view?.next case final next?) {
      return [
        TextSpan(
          text: _then(next.text),
          style: TextStyle(fontWeight: FontWeight.w500, color: c.accent),
        ),
      ];
    }
    return const [];
  }

  /// 'D-3 · 17:00 마감 · 공모전 · 관심 분야'. 마지막은 저장 후 마감 변경 문구가 이유보다 앞선다.
  /// 큰 글자에서 줄이 넘어가도 '마감 3일 연/장'처럼 라벨 중간에서 끊기지 않게 한다.
  List<InlineSpan> _datedMeta(GwColors c, NoticeSummary n) {
    final deadline = n.applicationDeadline!;
    final left = daysLeft(n, today)!;
    return [
      TextSpan(
        // 지원 건이면 남은 날은 모든 화면과 같은 문구 (D-052)
        text: row.view != null
            ? keepAll(row.view!.remaining)
            : keepTogether(left == 0 ? '오늘 마감' : 'D-$left') + (deadline.hasTime ? _then('${deadline.time} 마감') : ''),
        style: TextStyle(fontWeight: FontWeight.w600, color: left <= urgentDays ? c.urgent : c.sub),
      ),
      TextSpan(text: _then(category)),
      ..._last(c),
    ];
  }

  /// 공고 카드 첫 줄과 같은 마감 표기('12월 20일 마감 · D-27', 마감일이 없으면 '마감일 없음' 또는 원문 설명)
  /// · 변경 문구 또는 추천 이유(마감 줄과 같은 규칙).
  List<InlineSpan> _iconMeta(GwColors c, NoticeSummary n) {
    final deadline = n.applicationDeadline;
    final left = daysLeft(n, today);
    final soon = left != null && left <= urgentDays;
    if (row.view != null) {
      return [
        TextSpan(
          text: keepAll(row.view!.remaining),
          style: TextStyle(fontWeight: FontWeight.w600, color: soon ? c.urgent : c.sub),
        ),
        ..._last(c),
      ];
    }
    return [
      if (deadline != null) ...[
        TextSpan(
          text: '${deadline.day.month}월 ${deadline.day.day}일${deadline.hasTime ? ' ${deadline.time}' : ''} 마감',
          style: TextStyle(fontWeight: FontWeight.w600, color: soon ? c.urgent : c.sub),
        ),
        if (left != null) TextSpan(text: _then(left == 0 ? '오늘' : 'D-$left')),
      ] else
        TextSpan(text: keepAll(n.deadlineNote ?? '마감일 없음')),
      ..._last(c),
    ];
  }
}

/// 홈 줄 제목 위 추천 이유 칩: 별 아이콘 + '관심 분야'·'관심·전공'. 리포트 결론 카드의 '추천' 줄과 같은 별 아이콘.
/// 지원 건 상태 칩(네이비 글자)과 구분되게 글자는 accent.
class _ReasonChip extends StatelessWidget {
  const _ReasonChip(this.reason);

  final String reason;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Container(
      height: 26,
      padding: const EdgeInsets.only(left: 8, right: 10),
      decoration: BoxDecoration(color: c.chip, borderRadius: BorderRadius.circular(13)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(Icons.star_rounded, size: MediaQuery.textScalerOf(context).scale(14), color: c.accent),
          ),
          const SizedBox(width: 4),
          Text(
            reason,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.accent),
          ),
        ],
      ),
    );
  }
}

class _ChangedCard extends StatelessWidget {
  const _ChangedCard({required this.entry, required this.onTap});

  final SavedEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final now = entry.notice.applicationDeadline;
    final c = context.gw;
    return Material(
      color: c.chip,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.alarm_rounded, color: c.urgent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '저장한 공고의 ${deadlineChangeText(entry)}',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.body),
                    ),
                    Text(
                      keepTitle('${entry.notice.title}${now == null ? '' : ' · 이제 ${shortDate(now)}까지'}'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.sub),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
