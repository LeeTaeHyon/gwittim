import 'dart:async';

import 'package:flutter/material.dart';

import '../data/application_case.dart';
import '../data/cached_repository.dart';
import '../data/last_recommendations.dart';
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
import 'first_tips.dart';
import 'format.dart';
import 'home_idle_motion.dart';
import 'home_sections.dart';
import 'home_widgets.dart';
import 'icons.dart';
import 'report_screen.dart';
import 'share_flow.dart';
import 'shell_nav.dart';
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
    this.savedOk = true,
    this.profileMissing = false,
  });

  final RecommendationList list;
  final Map<String, String> categories;
  final List<SavedEntry> saved;
  final UserProfile? profile;
  final Map<String, String> majors;

  /// 학과 통계 추천에 대한 기기 기록 (D-021)
  final MajorPickState picks;

  /// 저장 목록을 받았는지. 못 받았으면 저장 건이 없다고 단정하지 않는다(첫 할 일 카드를 띄우지 않음, D-082)
  final bool savedOk;

  /// 서버에 프로필이 없다고 확인됨(조회 실패는 false)
  final bool profileMissing;
}

/// 홈 (D-009, D-050): 귀띔 말풍선(달라진 것의 건수) → 이번 주 마감 → 새 공고 → 그 밖의 맞춤 공고 → 저장한 공고 마감 변경.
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
    this.onShowSaved,
    this.share,
    this.onShareDone,
    this.active = true,
  });

  final NoticeRepository repository;
  final OpenUrl openUrl;
  final BriefingStore briefingStore;

  /// 테스트용. 기본은 기기 날짜.
  final DateTime? today;
  final VoidCallback? onOpenProfile;

  /// 서버에 프로필이 없을 때 처음 한 번 부른다 (로그인 모드의 첫 안내). 끝나면 홈을 다시 받는다.
  final Future<void> Function()? onSetupProfile;

  /// '그 밖의 맞춤 공고' 전체 보기 (공고 탭)
  final VoidCallback? onShowAll;

  /// '저장함에서 모두 보기' (저장함 탭)
  final VoidCallback? onShowSaved;

  /// 카톡 공고 넘기기 도구(D-058). 없거나 저장소가 지원하지 않으면(샘플 자료) 진입 카드가 없다.
  final ShareServices? share;

  /// 넘기기 화면을 모두 닫은 뒤 불린다(저장함이 넘긴 공고를 다시 받는다)
  final VoidCallback? onShareDone;

  /// 홈 탭이 보이는 탭인지. 탭은 Offstage로만 숨겨서, 숨은 동안 대기 움직임(D-097)을 멈추려고 받는다.
  final bool active;

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// 대기 움직임(D-097, idle-home-motion-1211-spec): 손을 뗀 뒤 5초가 지나면 주 카드 줄을 한 칸씩 넘기고,
  /// 머리줄 로고가 무언가 보내면 귀띔 배지가 받은 듯 튄다.
  late final HomeIdleMotion _idle = HomeIdleMotion(
    vsync: this,
    ready: _idleReady,
    stripCards: _idleStripCards,
    canCue: () => _briefingOpenable && _halfVisible(_capsuleKey) && _halfVisible(_logoKey),
  );
  final _stripKey = GlobalKey(debugLabel: 'home-week-strip');
  final _capsuleKey = GlobalKey(debugLabel: 'home-brief-capsule');
  final _logoKey = GlobalKey(debugLabel: 'home-header-logo');

  /// 그리기에서 적어 두는 값: 주 카드 줄의 공고 카드 수(줄이 없으면 0), 브리핑을 열 수 있는지
  int _stripCards = 0;
  bool _briefingOpenable = false;

  /// 의존 값에서 적어 두는 대기 조건
  bool _routeCurrent = true;
  bool _still = false;
  bool _a11yNav = false;
  bool _foreground = true;

  /// 끝난 가장 최근 [reload] 순번. [_loadId]와 다르면 받는 중이다(보이던 내용은 그대로라 [_data]만으로는 모른다).
  int _settledId = 0;

  bool _idleReady() =>
      mounted &&
      widget.active &&
      _foreground &&
      _routeCurrent &&
      !_still &&
      _data != null &&
      _settledId == _loadId;

  /// 넘길 수 있는 주 카드 줄의 공고 카드 수. 화면 읽기 중이거나 줄이 절반도 안 보이면 0.
  int _idleStripCards() {
    if (_a11yNav || _stripCards < 2 || !_halfVisible(_stripKey)) return 0;
    return _stripCards;
  }

  /// [key]가 붙은 것이 홈 화면 안에 세로로 절반 이상 보이는지
  bool _halfVisible(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    final home = context.findRenderObject();
    if (box is! RenderBox || home is! RenderBox || !box.attached || !box.hasSize || !home.hasSize) return false;
    final r = box.localToGlobal(Offset.zero) & box.size;
    final h = home.localToGlobal(Offset.zero) & home.size;
    if (!r.overlaps(h)) return false;
    return r.intersect(h).height >= r.height / 2;
  }

  bool _idleQueued = false;

  /// 그리기 중에 바뀐 조건은 그 프레임이 끝난 뒤 반영한다(멈출 때 스크롤·배지를 건드리므로).
  void _idleSoon() {
    if (_idleQueued) return;
    _idleQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _idleQueued = false;
      if (mounted) _idle.update();
    });
  }

  HomeData? _data;
  Object? _error;
  bool _briefingChecked = false;

  /// 프로필을 읽었고 없다고 확인된 경우만 true (읽지 못하면 미상으로 보고 안내하지 않는다)
  bool _profileMissing = false;
  bool _setupChecked = false;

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
          const SnackBar(content: GuideText('복사한 글이 있을 때만 홈에 표시합니다. 오른쪽 위 공유 아이콘으로 언제든 열 수 있습니다.')),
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
    final life = WidgetsBinding.instance.lifecycleState;
    _foreground = life == null || life == AppLifecycleState.resumed;
    reload();
    _loadGuide();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkClip());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    _still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    _a11yNav = MediaQuery.maybeAccessibleNavigationOf(context) == true;
    _idleSoon();
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _idleSoon();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idle.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _idle.releasePointers();
    }
    _idle.update();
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

  /// [reload] 순번. 끝났을 때 이 값과 다르면 더 나중에 시작한 다시 받기가 있다(먼저 끝난 옛 목록·'프로필 없음'·
  /// 다시 묻기(_reaskAfterLoad)를 쓰지 않게, D-082)
  int _loadId = 0;
  (RecommendationList, Map<String, String>)? _preview;

  Future<HomeData> _load(int id) async {
    final repo = widget.repository;
    late RecommendationList list;
    late Map<String, String> categories;
    List<SavedEntry> saved = const [];
    var savedOk = true;
    UserProfile? profile;
    var profileMissing = false; // 순번이 맞는 [reload]만 [_profileMissing]에 옮긴다
    var majors = const <String, String>{};
    var picks = const MajorPickState();

    Future<void> recommendations() async {
      list = await repo.listRecommendations();
      categories = await repo.categoryNames();
      if (mounted && id == _loadId && _data == null) {
        setState(() => _preview = (list, categories));
      }
    }

    Future<void> loadSaved() async {
      try {
        saved = await repo.listSaved();
      } catch (_) {
        // 저장 목록을 못 읽어도 추천은 보여준다. 저장 건이 없다고 단정하지 않는다(첫 할 일 카드 안 띄움)
        savedOk = false;
      }
    }

    Future<void> loadProfile() async {
      try {
        profile = await repo.getProfile();
        profileMissing = profile == null;
        majors = {for (final m in await repo.dictionary('majors')) m.id: m.name};
      } catch (_) {
        // 읽기 실패로 프로필 설정을 띄우지 않는다.
      }
    }

    Future<void> loadPicks() async {
      try {
        picks = await widget.briefingStore.majorPicks();
      } catch (_) {
        // 기기 저장소를 못 쓰면 답하지 않은 상태로 본다.
      }
    }

    await Future.wait([recommendations(), loadSaved(), loadProfile(), loadPicks()], eagerError: true);
    return HomeData(
      list: list,
      categories: categories,
      saved: saved,
      profile: profile,
      majors: majors,
      picks: picks,
      savedOk: savedOk,
      profileMissing: profileMissing,
    );
  }

  /// 당겨서 새로 고침: 탭끼리 나눠 쓰는 응답도 버리고 서버에서 다시 받는다.
  Future<void> refresh() {
    forgetCached(widget.repository);
    // 실패했던 추천 이유 조회도 다시 시도하고, 이미 받은 공고도 새 상세로 다시 묻는다(카드는 같은 공고·버전이면
    // 스스로 다시 묻지 않으므로 [reload]가 끝난 뒤 부른다, D-082). 앞 새로 고침이 실패해 남은 것도 합친다
    _reaskAfterLoad = {..._reaskAfterLoad, ..._reasonAsked};
    _reasonAsked.clear();
    _names = null;
    return reload();
  }

  /// 다음 [reload]가 끝난 뒤 다시 물을 공고 키
  var _reaskAfterLoad = const <String>{};

  /// 프로필 저장·공고 저장 후 다시 받는다. 이미 보이는 내용은 받는 동안 그대로 둔다.
  Future<void> reload() async {
    final id = ++_loadId;
    // 첫 요청을 보내기 전에 동기로 한 번만 읽는다. 서버 미리보기·최종 홈보다 늦게 적용될 수 없다.
    if (id == 1 && _data == null && _preview == null) {
      final last = lastRecommendationsOf(widget.repository);
      final list = last?.read();
      if (list != null) _preview = (list, last!.categories);
    }
    _idle.update(); // 받는 동안은 대기 움직임을 멈춘다
    try {
      final data = await _load(id);
      if (!mounted || id != _loadId) return;
      // 새로 고침했거나 프로필(관심 분야·희망 직무·학과)이 바뀌었으면, 물었던 공고(받는 동안 물은 것 포함)를 새 목록·
      // 프로필로 다시 묻는다(카드는 같은 공고·버전이면 스스로 다시 묻지 않음). 그 전에 시작한 조회 결과는 세대 번호로
      // 통째로 버린다(이유·포스터·출처, D-082). 프로필이 바뀌면 이전 프로필로 만든 이유는 바로 지운다
      final profileChanged = _data != null && _profileKey(_data!.profile) != _profileKey(data.profile);
      var again = const <String>{};
      final refreshed = _reaskAfterLoad.isNotEmpty;
      if (profileChanged || refreshed) {
        again = {..._reaskAfterLoad, ..._reasonAsked};
        _reaskAfterLoad = const {};
        _reasonAsked.clear();
        _detailGen++;
        if (profileChanged) _reasons.clear();
      }
      setState(() {
        _data = data;
        _preview = null;
        _profileMissing = data.profileMissing;
        _error = null;
      });
      _settledId = id;
      _idle.restart(); // 다 받은 때부터 5초
      // 같은 공고가 새 목록에서 판이 바뀌었을 수 있으므로 공고 id로 맞춘다
      final againIds = {for (final k in again) k.substring(0, k.lastIndexOf(':'))};
      for (final e in data.list.items) {
        if (!againIds.contains(e.notice.noticeId)) continue;
        // 새로 고침이면 받는 동안 시작해 캐시에 남은 상세 요청을 함께 쓰지 않고 새로 받는다
        if (refreshed) forgetCachedNotice(widget.repository, e.notice.noticeId);
        _needReason(HomeRow(notice: e.notice, recommendation: e.recommendation));
      }
      if (ModalRoute.of(context)?.isCurrent == false) return;
      if (_maybeSetupProfile()) return;
      _maybeShowBriefing(data);
    } catch (e) {
      if (!mounted || id != _loadId) return;
      _settledId = id;
      _idle.restart();
      if (_data != null) {
        showRefreshFailed(context, e); // 보이던 내용은 그대로 둔다
      } else {
        setState(() => _error = e);
      }
    }
  }

  /// 지원 건 기록(D-052). 그리기 밖에서 읽을 때는 다시 그리기를 걸지 않는다.
  Map<String, ApplicationCase>? _caseMap(ApplicationCaseStore? store) =>
      store == null ? null : {for (final k in store.all) k.noticeId: k};

  /// 홈 구성(D-067)과 오늘의 소식 네 목록. 그리기 안에서는 [ApplicationCaseScope.maybeOf], 밖에서는 read로 받은 기록을 넣는다.
  HomeSections _sections(HomeData data, ApplicationCaseStore? store) => buildHomeSections(
    data.list,
    data.saved,
    _today,
    picks: data.picks,
    majorId: data.profile?.majorId,
    cases: _caseMap(store),
  );

  /// 브리핑은 [home]의 소식 목록을 그대로 쓴다(D-051): 홈 한 줄의 수와 브리핑 머리·본문이 늘 같다.
  Briefing _briefing(HomeData data, HomeSections home) =>
      buildBriefing(home, data.list, _today, picks: data.picks, majorId: data.profile?.majorId);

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
          savedOk: data.savedOk,
          profileMissing: data.profileMissing,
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
    final briefing = _briefing(data, _sections(data, ApplicationCaseScope.read(context)));
    try {
      // 하루 1번: 자동으로 여는 것은 하루 첫 실행 때만(소식이 있을 때). 그 뒤에는 홈 한 줄을 눌러 연다
      if (briefing.isEmpty || await widget.briefingStore.shownOn(_today)) return;
      await widget.briefingStore.markShown(_today);
    } catch (_) {
      return; // 기기 저장소를 못 쓰면 자동으로 띄우지 않는다 (말풍선이 있으면 거기서 열 수 있음)
    }
    if (mounted) _openBriefing(briefing, arrival: true);
  }

  /// [arrival]: 하루 첫 접속 때 자동으로 여는 경우만 '귀띔 도착' 장면을 보인다. 홈 말풍선에서 여는 경우는 장면 없음.
  Future<void> _openBriefing(Briefing briefing, {bool arrival = false}) async {
    // 지원 건을 '오늘 강조함'으로 기록해 다시 열 때 빼던 규칙(D-052)은 쓰지 않는다. 브리핑 목록이 홈 한 줄의 수와
    // 같아야 해서(D-051) 다시 열어도 같은 소식이 보인다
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
    if (mounted) reload();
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

  /// 머리줄 '넘기기': 클립보드와 상관없이 늘 열 수 있는 진입(바텀시트, 저장함과 같은 것).
  Future<void> _openShareSheet() {
    FirstTipScope.read(context)?.markSeen(FirstTipId.homeShare); // 아이콘을 직접 눌렀으면 말풍선은 다시 띄우지 않는다
    return showShareEntrySheet(context, onPickImage: _pickImage, onPaste: _paste);
  }

  /// 홈 처음 안내 카드를 닫은 뒤에만 넘기기 아이콘 말풍선이 뜬다(D-085). 그 전에는 지금 할 일 말풍선이 기다리지 않는다
  List<String> get _afterShareTip => _canShare && _guideDismissed == true ? const [FirstTipId.homeShare] : const [];

  // ── 커버 카드 추천 이유 (§6.2) ──
  // 처음에는 homeReason, 홈이 그려진 뒤 공고 상세를 받아 실제로 맞은 프로필 정보로 바꾼다.
  // 조회는 홈 불러오기를 기다리게 하지 않고, 실패·null·5초 넘김이면 처음 문구를 그대로 둔다(오류 표시·반복 시도 없음).
  final _reasons = <String, String>{};
  final _posters = <String, String>{};
  final _sources = <String, String>{};
  final _reasonAsked = <String>{};

  /// 새로 고침·프로필 변경으로 다시 물을 때마다 올린다. 조회를 시작할 때의 값과 다르면 그 결과는 쓰지 않는다
  var _detailGen = 0;
  Future<Map<String, Map<String, String>>>? _names;
  final _saving = <String>{};

  /// 지금 할 일 자리를 한 번이라도 그렸는지·지난번 자리 내용(첫 막대 채움을 정함)
  bool _slotBuilt = false;
  String? _lastSlotId;

  static String _reasonKey(NoticeSummary n) => '${n.noticeId}:${n.noticeVersion}';

  static String _profileKey(UserProfile? p) =>
      p == null ? '' : '${p.universityId}|${p.majorId}|${p.interestIds.join(',')}|${p.targetRoleIds.join(',')}';

  Future<Map<String, Map<String, String>>> _loadNames() async => {
    for (final d in const ['interests', 'roles', 'majors']) d: {for (final i in await widget.repository.dictionary(d)) i.id: i.name},
  };

  /// 공고 상세를 받아 추천 이유와 포스터 주소를 얻는다(커버 카드·썸네일 줄이 만들어진 뒤).
  Future<void> _needReason(HomeRow r) async {
    final data = _data;
    if (data == null || !_reasonAsked.add(_reasonKey(r.notice))) return;
    final key = _reasonKey(r.notice);
    final gen = _detailGen;
    try {
      final (ok, text, poster, source) = await (() async {
        final notice = await widget.repository.getNotice(r.id);
        if (notice == null || notice.summary.noticeVersion != r.notice.noticeVersion) return (false, null, null, null);
        String? reason;
        if (data.list.personalized) {
          try {
            reason = detailedReason(r.recommendation, notice, data.profile, await (_names ??= _loadNames()));
          } catch (_) {
            _names = null; // 사전을 못 받았으면 이유만 처음 문구로 두고, 포스터는 쓴다
          }
        }
        return (true, reason, notice.posterUrl, notice.sourceId);
      })().timeout(const Duration(seconds: 5));
      // 상세를 못 받았거나, 그 사이 다시 묻기 시작했으면(새 조회가 따로 돈다) 버린다
      if (!mounted || !ok || gen != _detailGen) return;
      // 그 사이 공고가 바뀌었거나 목록에서 사라졌으면 버린다
      final now = _data;
      if (now == null || !now.list.items.any((e) => _reasonKey(e.notice) == key)) return;
      setState(() {
        // 받은 상세가 최신이다: 겹친 정보·포스터·출처가 없어졌으면 예전 값도 지운다(이유는 맞춤 추천일 때만 계산)
        if (text != null) {
          _reasons[key] = text;
        } else if (data.list.personalized) {
          _reasons.remove(key);
        }
        if (poster != null) {
          _posters[key] = poster;
        } else {
          _posters.remove(key);
        }
        if (source != null) {
          _sources[key] = source;
        } else {
          _sources.remove(key);
        }
      });
    } catch (_) {
      _names = null; // 사전을 못 받았으면 다음 새로 고침에서 다시
    }
  }

  Future<void> _openLink(String url) async {
    final ok = await widget.openUrl(Uri.parse(url));
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('원문을 열지 못했습니다.')));
    }
  }

  /// 커버 카드의 저장 버튼. 저장하면 그 공고는 '지금 할 일'로 옮겨 간다. 저장에 실패하면 false
  Future<bool> _saveFromCover(HomeRow r) async {
    if (!_saving.add(r.id)) return true; // 이미 저장 중
    final messenger = ScaffoldMessenger.of(context);
    final shellNav = ShellNavScope.maybeOf(context);
    try {
      await widget.repository.saveNotice(r.id);
      if (!mounted) return true;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('공고가 저장되었습니다.'),
            persist: false,
            action: r.notice.applicationDeadline != null && shellNav != null && shellNav.attached
                ? SnackBarAction(
                    label: '달력에서 보기',
                    onPressed: () {
                      messenger.hideCurrentSnackBar();
                      shellNav.showCalendarFor(r.id);
                    },
                  )
                : null,
          ),
        );
      await reload();
      return true;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
      return false;
    } finally {
      _saving.remove(r.id);
    }
  }

  /// 손댐(누름·뗌·휠)을 대기 움직임에 알린다. 누름을 가로채지 않는다.
  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (e) => _idle.pointerDown(e.pointer),
    onPointerUp: (e) => _idle.pointerUp(e.pointer),
    onPointerCancel: (e) => _idle.pointerUp(e.pointer),
    onPointerSignal: (_) => _idle.touched(),
    onPointerPanZoomStart: (e) => _idle.pointerDown(e.pointer),
    onPointerPanZoomEnd: (e) => _idle.pointerUp(e.pointer),
    child: _content(context),
  );

  Widget _content(BuildContext context) {
    final data = _data;
    if (data == null) {
      // 오류 → '다시 시도' 뒤 불러오는 화면으로 바뀔 때 새 화면만 흐려지며 나타난다
      return GwFade(id: _error != null ? 'error' : 'loading', child: _loadingOrError());
    }
    return RefreshIndicator(onRefresh: refresh, child: _body(data));
  }

  Widget _loadingOrError() {
    if (_error != null) {
      return MessageView.error(
        _error!,
        onRetry: () {
          setState(() => _error = null);
          reload();
        },
      );
    }
    final preview = _preview;
    // 최종 홈과 어긋나지 않게 끝난 지원 건(기기 기록)과 마감이 지난 공고는 미리보기에서도 뺀다
    final cases = _caseMap(ApplicationCaseScope.maybeOf(context)) ?? const <String, ApplicationCase>{};
    final rows = preview == null
        ? const <RecommendationEntry>[]
        : deadlineCandidates(preview.$1)
              .where((e) {
                final d = e.notice.applicationDeadline?.day;
                if (d != null && d.isBefore(DateUtils.dateOnly(_today))) return false;
                final kase = cases[e.notice.noticeId];
                return kase == null || !isEnded(effectiveState(kase, e.notice, _today));
              })
              .take(homeWeekMax)
              .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: _Header(
            profile: null,
            majors: const {},
            onOpenProfile: widget.onOpenProfile,
            onShare: _canShare ? _openShareSheet : null,
            // 불러오는 동안 연 시트·화면 때문에 첫 프로필 안내·브리핑을 건너뛰지 않게 버튼 자리만 보이고 막아 둔다
            loading: true,
          ),
        ),
        if (preview == null || rows.isEmpty)
          const Expanded(child: HomeSkeleton())
        else
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SectionTitle(preview.$1.personalized ? '추천 공고' : '최신 공고'),
                const SizedBox(height: 10),
                HomeThumbCard(children: [
                  for (final entry in rows)
                    HomeThumbRow(
                      key: ValueKey('thumb-${entry.notice.noticeId}'),
                      row: HomeRow(notice: entry.notice, recommendation: entry.recommendation),
                      categories: preview.$2,
                      today: _today,
                      personalized: preview.$1.personalized,
                      onTap: () => _openNotice(entry.notice, entry.recommendation),
                    ),
                ]),
              ],
            ),
          ),
      ],
    );
  }

  Widget _body(HomeData data) {
    final c = context.gw;
    final caption = captionStyle(context);
    final list = data.list;
    final personalized = list.personalized;
    final store = ApplicationCaseScope.maybeOf(context);
    final home = _sections(data, store);
    final briefing = _briefing(data, home);

    Widget pad(Widget w) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: w);
    // 아래 목록 줄의 구체 이유(D-082 B안): 두 줄 이상이 같은 이유면 구역 제목 아래 한 번만 쓰고, 다른 이유만 줄에 남긴다.
    // 프로필이 좁으면 거의 모든 줄이 같은 이유라 줄마다 쓰면 같은 말이 되풀이된다(전자공학과 2학년 추천 50건: 23건 같은 이유, 25건 없음)
    String? reasonOf(HomeRow r) => personalized ? _reasons[_reasonKey(r.notice)] : null;
    String? commonReason(List<HomeRow> rows) {
      final counts = <String, int>{};
      for (final r in rows) {
        final t = reasonOf(r);
        if (t != null) counts[t] = (counts[t] ?? 0) + 1;
      }
      final top = counts.entries.fold<MapEntry<String, int>?>(null, (a, e) => a == null || e.value > a.value ? e : a);
      return top != null && top.value >= 2 ? top.key : null;
    }

    Widget thumbs(List<HomeRow> rows, {Set<HomeRow> fresh = const {}, String? common}) => pad(
      HomeThumbCard(
        children: [
          for (final r in rows)
            HomeThumbRow(
              key: ValueKey('thumb-${r.id}'),
              row: r,
              categories: data.categories,
              today: _today,
              personalized: personalized,
              fresh: fresh.contains(r),
              poster: _posters[_reasonKey(r.notice)],
              reason: reasonOf(r) == common ? null : reasonOf(r),
              onNeedDetail: _needReason,
              onTap: () => _openNotice(r.notice, r.recommendation),
            ),
        ],
      ),
    );
    Widget strip(List<HomeRow> rows, {VoidCallback? onMore, ScrollController? controller}) => CoverStrip(
      rows: rows,
      today: _today,
      categories: data.categories,
      personalized: personalized,
      reasonOf: (r) => _reasons[_reasonKey(r.notice)],
      posterOf: (r) => _posters[_reasonKey(r.notice)],
      sourceOf: (r) => _sources[_reasonKey(r.notice)],
      onNeedReason: _needReason,
      onOpen: (r) => _openNotice(r.notice, r.recommendation),
      onSave: _saveFromCover,
      onMore: onMore,
      controller: controller,
    );
    // 구역: 위 구역과 24 간격, 제목과 내용 사이 10
    final weekTitle = personalized ? '이번 주 맞춤 기회' : '곧 마감되는 공고';
    // 저장한 공고가 없으면 지금 할 일 자리를 비우지 않고 첫 할 일 카드(D-082): 이번 주 맞춤 기회 가로 목록 중
    // 추천 순서가 가장 앞선 1건(12/11 마감 순에서 바꿈), 없으면 다음 마감 1건. 그 공고는 아래 가로 목록에서 뺀다(같은 공고는 홈에 한 번, D-050)
    // 저장 목록을 못 받았으면(savedOk false) 저장 건이 없다고 단정하지 않는다
    final firstStep = personalized && store != null && data.savedOk && home.nowFirst == null
        ? (home.weekTop ?? home.next)
        : null;
    final week = [
      for (final r in home.week)
        if (r.id != firstStep?.id) r,
    ];
    // 가로 목록은 buildHomeSections가 '이미 보인 것'으로 센 앞 [homeWeekMax]건 안에서만 고른다. 첫 할 일을 빼고
    // 11번째를 끌어올리면 그 공고가 아래 '그 밖의 맞춤 공고'에도 나올 수 있다(같은 공고는 홈에 한 번, D-050)
    final weekShown = [
      for (final r in home.weekShown)
        if (r.id != firstStep?.id) r,
    ];
    final next = home.next?.id == firstStep?.id ? null : home.next;
    // 지금 할 일 자리: 늘 있는 한 칸이 안의 카드(지금 할 일 / 첫 할 일 / 없음)가 바뀌는 것을 맡는다(now-card-motion-1205-spec §2.3)
    final now = home.nowFirst != null && store != null ? home.nowFirst! : null;
    final slotId = now != null ? 'now:${now.id}' : (firstStep != null ? 'first:${firstStep.id}' : null);
    // 이 화면이 떠 있는 동안 카드가 없거나 첫 할 일이던 자리에 지금 할 일이 생기면 첫 막대가 찬다
    final fill = _slotBuilt && now != null && !(_lastSlotId?.startsWith('now:') ?? false);
    _slotBuilt = true;
    _lastSlotId = slotId;
    final Widget? slotCard = now != null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pad(
                NowCard(
                  row: now,
                  others: home.now.skip(1).toList(),
                  today: _today,
                  categories: data.categories,
                  personalized: personalized,
                  onOpen: (r) => _openNotice(r.notice, r.recommendation),
                  onOpenLink: _openLink,
                  posterOf: (r) => _posters[_reasonKey(r.notice)],
                  onNeedDetail: _needReason,
                  onShowSaved: widget.onShowSaved,
                  fillOnStart: fill,
                ),
              ),
              pad(FirstTip(id: FirstTipId.homeNow, after: _afterShareTip, padding: const EdgeInsets.only(top: 4))),
            ],
          )
        : firstStep != null
        ? pad(
            FirstStepCard(
              row: firstStep,
              today: _today,
              reason: _reasons[_reasonKey(firstStep.notice)],
              onNeedDetail: _needReason,
              onOpen: () => _openNotice(firstStep.notice, firstStep.recommendation),
              onSave: () => _saveFromCover(firstStep),
            ),
          )
        : null;
    // 대기 움직임(D-097)이 박자마다 읽는 값
    _stripCards = week.isNotEmpty ? weekShown.length : 0;
    _briefingOpenable = !briefing.isEmpty;
    // 구역 안 덩어리마다 따로 화면 읽기 칸으로 둔다(예전에는 ListView 자식이라 제목과 줄이 한 칸으로 합쳐지지 않았다)
    Widget block(Widget w) => Semantics(container: true, child: w);
    // 구역은 위 구역과 24 간격(구역 안에 둔다: 구역이 없어지면 간격도 같이 접힌다)
    Widget gap24(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const SizedBox(height: 24), ...children],
    );
    // 첫 구역: 이번 주 → 다음 마감 → 없음으로 바뀌면(마지막 1건을 저장) 구역 전체가 흐려지며 바뀌고 높이가 따라 바뀐다
    final weekSection = <Widget>[
      if (week.isNotEmpty)
        block(
          pad(
            SectionTitle(
              weekTitle,
              count: week.length,
              trailing: widget.onShowAll == null
                  ? Text('앞으로 7일 · ${week.length}건', style: caption)
                  : _ShowAll(label: '전체 보기', onTap: widget.onShowAll!),
            ),
          ),
        )
      else if (next != null)
        block(pad(SectionTitle('다음 마감', trailing: Text('앞으로 2주', style: caption))))
      // 첫 할 일 카드가 마감 공고를 이미 보이면 '2주 안 마감 없음' 문구를 내지 않는다
      else if (firstStep == null)
        block(pad(SectionTitle(weekTitle, trailing: Text('앞으로 2주', style: caption)))),
      if (week.isNotEmpty) ...[
        const SizedBox(height: 10),
        // 대기 중 자동 넘김(D-097)은 이 주 카드 줄에만. '다음 마감' 한 장 줄에는 컨트롤러를 붙이지 않는다
        KeyedSubtree(
          key: _stripKey,
          child: strip(
            weekShown,
            onMore: week.length > weekShown.length ? widget.onShowAll : null,
            controller: _idle.strip,
          ),
        ),
      ] else if (next != null) ...[
        const SizedBox(height: 10),
        strip([next]),
      ] else if (firstStep == null) ...[
        const SizedBox(height: 10),
        block(
          pad(
            GwCard(
              child: Text(
                keepAll(personalized ? '맞춤 공고 중 앞으로 2주 안에 마감되는 공고가 없습니다.' : '앞으로 2주 안에 마감되는 공고가 없습니다.'),
                style: TextStyle(fontSize: 15, color: c.sub),
              ),
            ),
          ),
        ),
      ],
    ];
    final weekKind = week.isNotEmpty ? 'week' : (next != null ? 'next' : (firstStep == null ? 'none' : 'hidden'));
    // 프로필을 미룬 사용자(최신 모드): 곧 마감되는 공고를 먼저 보이고, 프로필 안내는 그 바로 아래 한 줄 (ux-feedback-1201-spec §C.4)
    final showPrompt = !personalized && widget.onOpenProfile != null;
    // 새 맞춤 공고와 마감이 먼 맞춤 공고를 한 구역으로(D-082): 1줄짜리 구역이 제목·카드를 따로 갖지 않게.
    // 새 공고가 먼저, 줄 꼬리에 '새 공고'
    List<Widget>? laterSection;
    if (home.fresh.isNotEmpty || home.later.isNotEmpty) {
      // 새 공고 표시는 줄의 fresh로 정한다: 새 공고가 3건을 넘으면 넷째부터 later에 들어갈 수 있다
      final rows = [
        for (final r in [...home.fresh, ...home.later])
          if (r.fresh) r,
        for (final r in [...home.fresh, ...home.later])
          if (!r.fresh) r,
      ];
      final common = commonReason(rows);
      final n = common == null ? 0 : rows.where((r) => reasonOf(r) == common).length;
      laterSection = [
        block(
          pad(
            SectionTitle(
              '그 밖의 맞춤 공고',
              trailing: widget.onShowAll == null ? null : _ShowAll(label: '전체 보기', onTap: widget.onShowAll!),
            ),
          ),
        ),
        // '…관련 N건' 줄: 상세를 받은 뒤에 생긴다(줄이 펼쳐지고 글은 서로 흐려짐)
        GwReveal(
          child: common != null
              ? block(pad(
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: GwSwap(
                      id: (common, n, rows.length),
                      child: Text(
                        keepAll(n == rows.length ? '$common 관련' : '$common 관련 $n건'),
                        style: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w500, color: c.accent),
                      ),
                    ),
                  ),
                ))
              : null,
        ),
        const SizedBox(height: 10),
        block(thumbs(rows, fresh: {for (final r in rows) if (r.fresh) r}, common: common)),
      ];
    }
    final sections = <Widget>[
      GwSize(
        child: GwFade(
          id: '$weekKind:$personalized',
          child: weekSection.isEmpty ? const SizedBox(width: double.infinity) : gap24(weekSection),
        ),
      ),
      GwReveal(child: showPrompt ? gap24([pad(_ProfilePromptLine(onOpenProfile: widget.onOpenProfile!))]) : null),
      GwReveal(child: laterSection == null ? null : gap24(laterSection)),
    ];

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
      children: [
        pad(
          _Header(
            profile: data.profile,
            majors: data.majors,
            onOpenProfile: widget.onOpenProfile,
            onShare: _canShare ? _openShareSheet : null,
            logoKey: _logoKey,
            send: _idle.send,
          ),
        ),
        // 넘기기 아이콘을 가리키는 첫 1회 말풍선(D-085). 아이콘은 머리줄 끝에서 둘째(내 정보가 없으면 끝)
        pad(
          FirstTip(
            id: FirstTipId.homeShare,
            enabled: _canShare && _guideDismissed == true,
            arrowEnd: widget.onOpenProfile != null ? 72 : 24,
            padding: const EdgeInsets.only(top: 2),
          ),
        ),
        const SizedBox(height: 16),
        // 처음에는 안내 카드(+복사한 글 제안), 닫은 뒤에는 복사한 글이 있을 때만 제안 카드
        // 카드와 아래 간격 12는 함께 펼쳐지고 접힌다(안내를 닫음, 복사한 글을 불러오거나 닫음, 글을 복사하고 돌아옴)
        GwReveal(
          child: _canShare && (_guideDismissed == false || (_guideDismissed == true && _clip != null))
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      container: true,
                      child: pad(
                        ShareEntryCard(
                          onPaste: _paste,
                          onPickImage: _pickImage,
                          clipPreview: _clip == null ? null : (_clip!.firstLine ?? '복사한 글이 있습니다'),
                          onLoadClip: _loadClip,
                          onCloseClip: _closeClip,
                          onCloseGuide: _guideDismissed == false ? () => _dismissGuide(notify: true) : null,
                          suggestOnly: _guideDismissed == true,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                )
              : null,
        ),
        // 학교를 고르지 않으면 서버가 교외 공고만 준다 (rank-0.8, D-043). 최신 모드는 아래 프로필 안내 한 줄에 학교 고르기도 들어 있다
        if (personalized && data.profile?.universityId == null) ...[pad(const SchoolHint()), const SizedBox(height: 12)],
        // 브리핑 한 줄: 오늘 마감(전체 현황)과 새 소식(새로 안내할 것)
        pad(
          KeyedSubtree(
            key: _capsuleKey,
            child: HomeBriefCapsule(
              nudge: home.nudge,
              onOpen: briefing.isEmpty ? null : () => _openBriefing(briefing),
              bounce: _idle.bounce,
            ),
          ),
        ),
        NowSlot(
          id: slotId,
          holdWhile: (id) => store?[id]?.state == CaseState.applied,
          child: slotCard,
        ),
        ...sections,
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
        textStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 14, fontWeight: FontWeight.w500),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Text(label), const Icon(Icons.chevron_right_rounded, size: 18)],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.profile,
    required this.majors,
    this.onOpenProfile,
    this.onShare,
    this.loading = false,
    this.logoKey,
    this.send,
  });

  final UserProfile? profile;
  final Map<String, String> majors;
  final VoidCallback? onOpenProfile;

  /// 대기 움직임에서 로고가 보이는지 재려고 로고에 붙이는 키
  final Key? logoKey;

  /// 대기 움직임의 로고 보내기(웅크렸다 내뱉기, D-097). 없으면 로고는 움직이지 않는다(불러오는 동안의 머리줄).
  final Animation<double>? send;

  /// 카톡 공고 넘기기 진입(바텀시트). 없으면 버튼도 없다.
  final VoidCallback? onShare;

  /// 첫 불러오기 중이면 버튼을 보이되 누를 수 없다. 끝난 뒤 첫 프로필 안내·브리핑을 띄우는 자리라서
  final bool loading;

  static const _whoStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final p = profile;
    final who = [
      if (p?.majorId case final m?) majors[m] ?? '',
      // 졸업이면 학년 대신 '졸업'
      if (p?.enrollmentStatus == 'graduated') '졸업' else if (p?.grade case final g?) '$g학년',
    ].where((s) => s.isNotEmpty).join(' ');
    final send = this.send;
    return Row(
          children: [
            KeyedSubtree(
              key: logoKey,
              child: send == null
                  ? const GwBadge()
                  : AnimatedBuilder(
                      animation: send,
                      builder: (context, child) {
                        final (scale, angle) = homeLogoSend(send.value);
                        // 기준점은 말풍선 꼬리 끝(왼쪽 아래)
                        return Transform.rotate(
                          key: const ValueKey('home-logo-send'),
                          angle: angle,
                          alignment: Alignment.bottomLeft,
                          child: Transform.scale(scale: scale, alignment: Alignment.bottomLeft, child: child),
                        );
                      },
                      child: const GwBadge(),
                    ),
            ),
            const SizedBox(width: 10),
            // 날짜는 뺐다(11/30 팀장: 머리줄 요소가 많아 첫인상이 빡빡함). 학과·학년만 로고 옆에
            Expanded(
              child: Text(
                who,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _whoStyle.copyWith(color: c.sub),
              ),
            ),
            // 카톡 공고 넘기기: 아이콘만(2026-11-29 팀장). 접근성 라벨은 tooltip
            if (onShare != null)
              IconButton(
                key: const ValueKey('home-share'),
                tooltip: '카톡 공고 넘기기',
                onPressed: loading ? null : onShare,
                icon: Icon(Icons.ios_share_rounded, size: 22, color: c.sub),
              ),
            if (onOpenProfile != null)
              IconButton(
                tooltip: '내 정보',
                onPressed: loading ? null : onOpenProfile,
                icon: GwIcon(GwGlyph.profile, color: c.ink),
              ),
          ],
        );
  }
}

/// 프로필을 미룬 사용자(최신 모드)의 프로필 안내 한 줄 (ux-feedback-1201-spec §C.4).
/// 홈 브리핑 한 줄과 같은 `card` 면 캡슐, 높이 48 이상, 누르면 프로필 입력. 학교 고르기도 프로필 입력에 들어 있다.
class _ProfilePromptLine extends StatelessWidget {
  const _ProfilePromptLine({required this.onOpenProfile});

  static const label = '프로필 입력하고 맞춤 추천 받기';

  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      onTap: onOpenProfile,
      child: Material(
        color: c.card,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onOpenProfile,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.only(left: 18, right: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    keepAll(label),
                    style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: c.body),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right_rounded, size: 18, color: c.sub),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// 홈 '지금 할 일' 자리(now-card-motion-1205-spec §2.3). 늘 있는 한 칸이고 안의 카드가 바뀌는 것을 맡는다.
/// - 카드가 없다가 생김: 칸 높이가 0에서 늘고(320ms) 카드가 아래 16에서 떠오름
/// - 같은 자리에서 카드가 바뀜(첫 할 일 → 지금 할 일, 다른 공고): 서로 흐려짐 220ms, 높이 220ms
/// - 카드가 사라짐: 흐려지며 칸 높이가 0으로(220ms)
/// - 보이던 공고가 [holdWhile]이 참인 채로(신청 완료) 빠지면 700ms 더 보인 뒤 바뀐다. 그 사이 [holdWhile]이 거짓이 되면(되돌리기) 바로 지금 상태
/// 처음 그릴 때와 같은 [id]로 다시 그릴 때(새로 고침)는 움직이지 않는다. 칸 위 간격 24도 칸 안에 있어 비면 간격도 없다.
class NowSlot extends StatefulWidget {
  const NowSlot({super.key, required this.id, required this.child, required this.holdWhile});

  /// 안의 카드를 가르는 값('now:공고 id', 'first:공고 id'). 없으면 null
  final String? id;
  final Widget? child;

  /// 'now:' 공고 id를 받아, 빠진 뒤에도 잠깐 더 보여 줄지
  final bool Function(String noticeId) holdWhile;

  @override
  State<NowSlot> createState() => _NowSlotState();
}

class _NowSlotState extends State<NowSlot> {
  /// 빠진 뒤 잠깐 더 보여 주는 카드
  String? _heldId;
  Widget? _heldChild;
  Timer? _holdTimer;

  /// 지금 바뀜이 '없다가 생김'인지(떠오름·320ms) 아닌지(서로 흐려짐·220ms)
  bool _entering = false;

  static String? _noticeOf(String? id) => id != null && id.startsWith('now:') ? id.substring(4) : null;

  @override
  void didUpdateWidget(NowSlot old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    final gone = _noticeOf(old.id);
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (!still && _heldId == null && gone != null && widget.holdWhile(gone)) {
      _heldId = old.id;
      _heldChild = old.child;
      _holdTimer?.cancel();
      _holdTimer = Timer(CaseMotion.hold, () {
        if (!mounted) return;
        setState(() {
          _entering = false;
          _heldId = null;
          _heldChild = null;
        });
      });
      return;
    }
    _entering = old.id == null && _heldId == null;
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    // 되돌리기로 그 공고가 다시 돌아왔거나 더는 신청함이 아니면 머묾을 그만둔다(기록대로 바로)
    final held = _heldId;
    final holding = held != null && held != widget.id && widget.holdWhile(_noticeOf(held)!);
    final id = holding ? held : widget.id;
    final child = holding ? _heldChild : widget.child;
    final slot = child == null
        ? const SizedBox(key: ValueKey('now-slot-empty'), width: double.infinity)
        : Padding(key: ValueKey(id), padding: const EdgeInsets.only(top: 24), child: child);
    // 애니메이션 줄이기: 바로 바꾼다(시간 0인 AnimatedSize는 그리는 중에 다시 그리기를 불러 쓰지 않음)
    if (still) return slot;
    final time = _entering ? CaseMotion.enter : CaseMotion.swap;
    return AnimatedSize(
      duration: time,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: time,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeOutCubic,
        layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: _entering
              ? AnimatedBuilder(
                  animation: animation,
                  builder: (_, c) => Transform.translate(offset: Offset(0, 16 * (1 - animation.value)), child: c),
                  child: child,
                )
              : child,
        ),
        child: slot,
      ),
    );
  }
}
