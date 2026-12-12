import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'auth/auth_gate.dart';
import 'auth/auth_service.dart';
import 'data/api_repository.dart';
import 'data/application_case.dart';
import 'data/cached_repository.dart';
import 'data/last_recommendations.dart';
import 'data/local_notifier.dart';
import 'data/reminders.dart';
import 'data/repository.dart';
import 'data/shared_notices.dart';
import 'ui/app_info.dart';
import 'ui/booth.dart';
import 'ui/briefing_data.dart';
import 'ui/calendar_screen.dart';
import 'ui/common.dart';
import 'ui/components.dart';
import 'ui/first_tips.dart';
import 'ui/guest_scope.dart';
import 'ui/home_screen.dart';
import 'ui/icons.dart';
import 'ui/intro.dart';
import 'ui/notices_screen.dart';
import 'ui/profile_screen.dart';
import 'ui/reminder_ask_dialog.dart';
import 'ui/report_screen.dart';
import 'share/share_inbox.dart';
import 'share/share_services.dart';
import 'ui/saved_screen.dart';
import 'ui/shell_nav.dart';
import 'ui/share_flow.dart';
import 'ui/theme.dart';

// 실행 설정 (--dart-define):
//   GWITTIM_API_BASE  서버 API 주소. 비우면 합성 샘플 자료로 동작한다.
//   GWITTIM_DEV_TOKEN 로컬 개발 서버(backend.api.local)용 토큰. 있으면 Firebase 로그인 없이 그 토큰을 쓴다.
//   GWITTIM_DEV_GUEST true면(GWITTIM_DEV_TOKEN=guest-token과 함께) 로그인 화면부터 게스트 흐름을 로컬에서 시험한다(D-054).
//   둘 다 없고 API 주소만 있으면 Firebase Google 로그인 후 ID 토큰으로 서버를 부른다 (D-004).
const _apiBase = String.fromEnvironment('GWITTIM_API_BASE');
const _devToken = String.fromEnvironment('GWITTIM_DEV_TOKEN');
const _devGuest = bool.fromEnvironment('GWITTIM_DEV_GUEST');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerAppLicenses();
  // 화면 설정을 먼저 읽어서 첫 화면부터 고른 테마로 그린다 (D-010).
  final theme = await ThemeController.load(PrefsThemeStore());
  // 카카오톡 공유 받기 (D-058). 콜드 스타트로 받은 공유를 로그인 뒤 이어 처리하려고 먼저 가져온다
  final inbox = ShareInbox();
  await inbox.start();
  final share = ShareServices(inbox: inbox, accountName: FirebaseAuthService.currentDisplayName);
  // 기기 마감 알림(D-061). 준비만 하고 권한은 처음 저장할 때 묻는다
  final notifier = LocalNotifier();
  await notifier.init();
  final reminders = ReminderService(notifier: notifier);
  // 기능 첫 1회 말풍선(D-085). 본 기록을 먼저 읽어 첫 화면부터 맞게 그린다
  _tips = await FirstTips.load(PrefsFirstTipStore());
  if (_apiBase.isEmpty) {
    _run(
      GwittimApp(
        repository: SampleNoticeRepository(today: DateTime.now()),
        openUrl: _openExternal,
        themeController: theme,
        share: share,
        reminders: reminders,
      ),
      source: '샘플 자료',
    );
    return;
  }
  final baseUrl = Uri.parse(_apiBase.endsWith('/') ? _apiBase : '$_apiBase/');
  if (_devToken.isNotEmpty && _devGuest) {
    _run(
      AuthGate(
        auth: LocalGuestAuthService(_devToken),
        repositoryFor: (tokenProvider) =>
            CachedNoticeRepository(ApiNoticeRepository(baseUrl: baseUrl, tokenProvider: tokenProvider)),
        openUrl: _openExternal,
        themeController: theme,
        share: share,
        reminders: reminders,
      ),
      source: '로컬 게스트',
    );
    return;
  }
  if (_devToken.isNotEmpty) {
    _run(
      GwittimApp(
        repository: CachedNoticeRepository(ApiNoticeRepository(baseUrl: baseUrl, tokenProvider: ({refresh = false}) async => _devToken)),
        openUrl: _openExternal,
        themeController: theme,
        share: share,
        reminders: reminders,
      ),
      source: '로컬 서버',
    );
    return;
  }
  await Firebase.initializeApp();
  await FirebaseAuthService.initializeGoogle();
  final signedOut = FirebaseAuthService.signedOut();
  final dictionaries = AssetDictionaries();
  SharedPreferences? prefs;
  var categories = const <String, String>{};
  try {
    prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(LastRecommendations.key)) categories = await dictionaries.categoryNames();
  } catch (_) {
    prefs = null; // 미리보기를 준비하지 못해도 서버에서 홈을 받는다.
  }
  // 부스 전시용 시연 설정(booth-kiosk-build-1218-spec). 시연용 빌드에서만 읽는다
  if (boothUi) {
    _booth = BoothSettings.instance = await BoothSettings.load();
    _booth!.signedOut = signedOut;
  }
  _run(
    toLogin: signedOut,
    AuthGate(
      auth: FirebaseAuthService(),
      repositoryFor: (tokenProvider) => CachedNoticeRepository(
        ApiNoticeRepository(
          baseUrl: baseUrl,
          tokenProvider: tokenProvider,
          dictionaries: dictionaries,
          lastRecommendations: prefs == null ? null : LastRecommendations(prefs, categories, FirebaseAuthService.currentUid),
        ),
      ),
      openUrl: _openExternal,
      themeController: theme,
      share: share,
      reminders: reminders,
    ),
  );
}

/// 시작 인트로를 씌워 실행한다 (D-011).
/// [source]가 있으면 dev 서버가 아닌 자료로 도는 실행이라 왼쪽 위에 띠로 표시한다.
late final FirstTips _tips;
BoothSettings? _booth;

void _run(Widget app, {String? source, bool toLogin = false}) {
  // 첫 실행이면 로고 인트로가 시작 장면으로 이어진다(intro-scene-1205-spec). 본 기록은 말풍선 기록과 같은 곳에 둔다
  final child = Intro(
    scene: !_tips.seen(FirstTipId.introScene),
    onSceneSeen: () => _tips.markSeen(FirstTipId.introScene),
    toLogin: toLogin,
    booth: _booth,
    child: FirstTipScope(notifier: _tips, child: app),
  );
  runApp(source == null ? child : DataSourceBanner(label: source, child: child));
}

/// 합성 샘플·로컬 서버로 도는 실행을 dev 서버 실행과 헷갈리지 않게 왼쪽 위 모서리에 띠를 붙인다.
/// DEBUG 띠(오른쪽 위)와 겹치지 않고, 서버 주소를 넣은 빌드에는 붙지 않는다.
class DataSourceBanner extends StatelessWidget {
  const DataSourceBanner({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Banner(
      message: label,
      location: BannerLocation.topStart,
      textDirection: TextDirection.ltr,
      layoutDirection: TextDirection.ltr,
      color: const Color(0xE03446A8),
      child: child,
    );
  }
}

Future<bool> _openExternal(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

/// 기기 글자 크기는 이 배율까지만 따른다. 더 키우면 카드·버튼·막대가 넘치거나 잘린다.
/// 화면 배율(디스플레이 크기)은 막을 수 없어 좁은 폭에서도 넘치지 않게 만든다.
const maxTextScale = 1.3;

/// 화면이 [maxContentWidth]보다 넓으면(태블릿·가로 화면) 앱 전체를 가운데 정렬한 그 너비 안에 가둔다.
/// Navigator 안팎 모두(탭 바·팝업·바텀시트·스낵바 포함) 같은 너비가 되고, 바깥 띠는 앱 배경색으로 채운다.
/// 그보다 좁은 화면(폰)에서는 아무것도 감싸지 않아 지금과 같다.
class MaxWidthFrame extends StatelessWidget {
  const MaxWidthFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width <= maxContentWidth) return child;
    // 안쪽 화면이 바깥 너비·좌우 여백(노치 등)을 읽지 않도록 MediaQuery를 줄어든 너비로 맞춘다.
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: SizedBox(
          width: maxContentWidth,
          child: MediaQuery(
            data: media.copyWith(
              size: Size(maxContentWidth, media.size.height),
              padding: media.padding.copyWith(left: 0, right: 0),
              viewPadding: media.viewPadding.copyWith(left: 0, right: 0),
              viewInsets: media.viewInsets.copyWith(left: 0, right: 0),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// 라이트·다크 테마와 고른 화면 설정(themeMode)을 연결한 MaterialApp.
class GwMaterialApp extends StatelessWidget {
  const GwMaterialApp({super.key, required this.themeController, required this.home, this.navigatorKey});

  final ThemeController themeController;
  final Widget home;

  /// 화면 밖(저장소·알림 서비스)에서 창을 띄울 때 쓰는 Navigator 손잡이
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: themeController,
      builder: (context, mode, child) => MaterialApp(
        navigatorKey: navigatorKey,
        title: '귀띔',
        theme: gwittimTheme(),
        darkTheme: gwittimTheme(Brightness.dark),
        themeMode: mode,
        // 팝업·스낵바까지 모든 화면에 걸리도록 Navigator 바깥에서 막는다.
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          maxScaleFactor: maxTextScale,
          child: MaxWidthFrame(child: child!),
        ),
        home: child,
      ),
      child: home,
    );
  }
}

class GwittimApp extends StatefulWidget {
  const GwittimApp({
    super.key,
    required this.repository,
    required this.openUrl,
    this.today,
    this.onSignOut,
    this.onDeleteAccount,
    this.guest = false,
    this.displayName,
    this.briefingStore,
    this.themeController,
    this.caseStore,
    this.share,
    this.reminders,
  });

  final NoticeRepository repository;
  final OpenUrl openUrl;
  final DateTime? today;

  /// 기기 마감 알림 예약(D-061). 없으면(샘플·시험) 알림 기능이 없다.
  final ReminderService? reminders;

  /// 로그인 모드일 때만 있다.
  final Future<void> Function()? onSignOut;

  /// 탈퇴 (D-024). 로그인 모드일 때만 있다. 계정 확인을 취소하면 false.
  /// 게스트면 '게스트 끝내기'(D-054)로 쓰인다.
  final Future<bool> Function()? onDeleteAccount;

  /// 게스트(익명 계정, D-054)로 들어왔는지. 내 정보 계정 칸과 크레딧 안내가 달라진다.
  final bool guest;

  /// 로그인 표시 이름('OO님 기준'). 화면에서만 쓰고 서버로 보내지 않는다. 게스트·샘플이면 null.
  final String? displayName;

  /// 하루 첫 실행 기록. 기본은 기기 저장소 (D-009).
  final BriefingStore? briefingStore;

  /// 화면(테마) 설정. 없으면 시스템 설정을 따르고 이번 실행에만 기억한다.
  final ThemeController? themeController;

  /// 지원 건 기록(D-052). 기본은 기기 저장소. 테스트는 기억만 하는 저장소를 넣는다.
  final ApplicationCaseStore? caseStore;

  /// 카카오톡 공고 넘기기(D-058). 없으면 공유 받기·붙여넣기 진입이 없다.
  final ShareServices? share;

  @override
  State<GwittimApp> createState() => _GwittimAppState();
}

class _GwittimAppState extends State<GwittimApp> {
  ThemeController? _ownTheme;
  late final BriefingStore _briefingStore = widget.briefingStore ?? PrefsBriefingStore();
  ApplicationCaseStore? _ownCases;
  late final ApplicationCaseStore _cases = widget.caseStore ?? (_ownCases = ApplicationCaseStore());

  /// 저장·저장 취소·추천 목록·프로필 변경을 지원 건 기록에 한 곳에서 반영한다(care-loop-impl-spec §2).
  late final NoticeRepository _repository = CaseTrackingRepository(
    widget.repository,
    _cases,
    onSavedList: (saved) => widget.reminders?.onSavedList(saved),
    afterSave: (id) => widget.reminders?.afterSave(id),
  );

  /// 공고 상세에서 탭 화면(달력)으로 돌아가는 손잡이. 상세는 HomeShell의 형제 경로라 Navigator 위에 둔다.
  final _shellNav = ShellNav();

  /// 처음 저장할 때 알림 안내 창을 띄우는 데 쓴다(저장은 저장소에서 일어나 화면 context가 없음)
  final _navKey = GlobalKey<NavigatorState>();

  /// 시스템 권한 창 전에 묻는 앱 안 안내(11/30 팀장, 12/1 B안 모양). 창을 못 띄우면 묻지 않은 것으로 보고 권한 창으로 넘어간다.
  Future<bool> _confirmReminders() async {
    final context = _navKey.currentContext;
    if (context == null) return true;
    return showReminderAskDialog(context);
  }

  ThemeController get _theme => widget.themeController ?? (_ownTheme ??= ThemeController());

  @override
  void initState() {
    super.initState();
    _cases.load(prefs: lastRecommendationsOf(_repository)?.prefs);
    final reminders = widget.reminders;
    if (reminders != null) {
      reminders.attach(_cases);
      reminders.savedLoader = _repository.listSaved;
      reminders.sharedLoader = sharedApiOf(_repository)?.listShared; // 넘긴 공고도 마감 알림(D-084)
      reminders.confirmAsk = _confirmReminders;
      reminders.load().then((_) => reminders.refresh()); // 앱을 열 때 다시 맞춘다
    }
  }

  @override
  void dispose() {
    _ownTheme?.dispose();
    _ownCases?.dispose();
    super.dispose();
  }

  /// 로그아웃하면 이 기기의 지원 건 기록을 지운다(같은 기기의 다른 계정이 보지 않게).
  Future<void> _signOut() async {
    await lastRecommendationsOf(_repository)?.clear();
    await _cases.clearAll();
    await widget.share?.consent.clear(); // 같은 기기의 다른 계정이 동의 기록을 물려받지 않게
    await widget.onSignOut!();
  }

  @override
  Widget build(BuildContext context) {
    // 리포트 등 새로 여는 화면도 지원 건을 찾도록 앱 전체(MaterialApp) 위에 둔다
    final reminders = widget.reminders;
    Widget wrap(Widget child) => reminders == null ? child : ReminderScope(notifier: reminders, child: child);
    return ApplicationCaseScope(
      notifier: _cases,
      child: wrap(ShellNavScope(
        nav: _shellNav,
        child: GuestScope(
        guest: widget.guest,
        displayName: widget.displayName,
        child: GwMaterialApp(
          themeController: _theme,
          navigatorKey: _navKey,
          home: HomeShell(
            repository: _repository,
            openUrl: widget.openUrl,
            today: widget.today,
            onSignOut: widget.onSignOut == null ? null : _signOut,
            onDeleteAccount: widget.onDeleteAccount,
            briefingStore: _briefingStore,
            themeController: _theme,
            share: widget.share,
          ),
        ),
      ),
      )),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.repository,
    required this.openUrl,
    required this.briefingStore,
    required this.themeController,
    this.today,
    this.onSignOut,
    this.onDeleteAccount,
    this.clock = DateTime.now,
    this.share,
  });

  /// 카카오톡 공고 넘기기 (D-058)
  final ShareServices? share;

  final Future<void> Function()? onSignOut;
  final Future<bool> Function()? onDeleteAccount;
  final NoticeRepository repository;
  final OpenUrl openUrl;
  final BriefingStore briefingStore;
  final ThemeController themeController;
  final DateTime? today;

  /// 앱이 다시 앞으로 나왔을 때 새로 받을지 정하는 시계. 테스트용.
  final DateTime Function() clock;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

/// 뒤로 갔던 앱이 이만큼 지나 돌아오면 탭을 새로 받는다. 수집 배치가 하루 두 번이라 잠깐 다녀온 경우는 그대로 둔다.
const resumeRefreshAfter = Duration(minutes: 30);

class _HomeShellState extends State<HomeShell> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _homeKey = GlobalKey<HomeScreenState>();
  final _noticesKey = GlobalKey<NoticesScreenState>();
  final _calendarKey = GlobalKey<CalendarScreenState>();
  final _savedKey = GlobalKey<SavedScreenState>();
  int _tab = 0;
  StreamSubscription<String>? _notificationTaps;

  /// 알림을 누르면: 한 공고 알림은 그 공고 리포트, 묶음 알림은 저장함 (report-reminder-spec §5.2)
  void _openFromNotification(String payload) {
    if (!mounted) return;
    if (payload.isEmpty) {
      _select(3);
      return;
    }
    Navigator.of(context).push(
      gwRoute(
        context,
        (_) => ReportScreen(
          repository: widget.repository,
          noticeId: payload,
          openUrl: widget.openUrl,
          today: widget.today,
        ),
      ),
    );
  }

  /// 앱이 뒤로 간 시각. 돌아올 때 날짜가 바뀌었으면 D-day·달력 '오늘'이 어제에 머물지 않게 다시 받는다.
  DateTime? _leftAt;

  /// 화면을 켜 둔 채 자정을 넘길 때 탭을 새로 받는 타이머. 앱이 뒤로 가면 멈추고, 돌아오면 그때 시계로 다시 잡는다.
  Timer? _midnight;

  /// 탭을 바꾼 방향 (오른쪽 탭으로 가면 1)
  int _direction = 1;

  /// 탭을 바꾸면 지금 화면은 바로 감추고, 새 화면만 고른 쪽에서 밀려 들어온다.
  /// 두 화면을 겹쳐 흐리게 하면 GPU 그리기가 프레임당 30~50ms까지 늘어 끊긴다(S25 Ultra 측정).
  late final _switch = AnimationController(vsync: this, duration: const Duration(milliseconds: 320), value: 1);

  void _select(int i, {String? focusNoticeId}) {
    // 다른 탭으로 가면 달력의 새 마감 형광펜은 사라진다
    if (_tab == 2 && i != 2) _calendarKey.currentState?.clearFresh();
    _calendarKey.currentState?.setActive(i == 2);
    // 저장 상태가 다른 탭에서 바뀔 수 있어 다시 받는다. 탭이 바뀌면 전환(320ms)이 끝난 뒤 형광펜을 긋는다.
    if (i == 2) {
      _calendarKey.currentState?.reload(
        focusNoticeId: focusNoticeId,
        transition: i == _tab ? Duration.zero : const Duration(milliseconds: 320),
      );
    }
    if (i == 0 && i != _tab) _homeKey.currentState?.reload(); // 다른 탭에서 저장한 공고가 '지금 할 일'에 바로 보이게(1차 사용성 시험 5회)
    if (i == 3) _savedKey.currentState?.reload();
    if (i == _tab) return;
    final animate = MediaQuery.maybeDisableAnimationsOf(context) != true;
    setState(() {
      _direction = i > _tab ? 1 : -1;
      _tab = i;
    });
    if (animate) _switch.forward(from: 0);
  }

  ShellNav? _nav;

  /// '달력에서 보기': 쌓인 화면을 모두 닫고 달력 탭에서 그 공고의 마감일을 고른다.
  void _showCalendarFor(String noticeId) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    Navigator.of(context).popUntil((r) => r.isFirst);
    _select(2, focusNoticeId: noticeId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nav = ShellNavScope.maybeOf(context);
    if (nav == _nav) return;
    _nav?.detach(_showCalendarFor);
    _nav = nav?..attach(showCalendarFor: _showCalendarFor, isRoot: () => mounted && (ModalRoute.of(context)?.isFirst ?? false));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnight();
    final reminders = ReminderScope.read(context);
    if (reminders != null) {
      _notificationTaps = reminders.taps.listen(_openFromNotification);
      // 알림을 눌러 앱이 새로 열린 경우
      reminders.launchPayload().then((p) {
        if (p != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openFromNotification(p));
      }).catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _nav?.detach(_showCalendarFor);
    WidgetsBinding.instance.removeObserver(this);
    _notificationTaps?.cancel();
    _midnight?.cancel();
    _switch.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final now = widget.clock();
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _leftAt ??= now;
      _midnight?.cancel();
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    _scheduleMidnight();
    ReminderScope.read(context)?.refresh(); // 앞으로 나올 때 마감 알림 예약을 다시 맞춘다
    final left = _leftAt;
    _leftAt = null;
    if (left == null) return;
    final newDay = DateUtils.dateOnly(left) != DateUtils.dateOnly(now);
    if (newDay || now.difference(left) >= resumeRefreshAfter) _refreshTabs();
  }

  /// 다음 자정에 탭을 새로 받는다. 타이머가 조금 일찍 깨도 새 날짜로 계산되게 1초 뒤로 잡는다.
  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = widget.clock();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), () {
      _refreshTabs();
      _scheduleMidnight();
    });
  }

  /// 탭끼리 나눠 쓰는 응답을 버리고 네 탭을 다시 받는다. 받는 동안 보이던 화면은 그대로 둔다.
  void _refreshTabs() {
    forgetCached(widget.repository);
    _homeKey.currentState?.reload();
    _noticesKey.currentState?.reload();
    _calendarKey.currentState?.reload();
    _savedKey.currentState?.reload();
  }

  /// 내 정보는 탭이 아니라 홈 머리 오른쪽 버튼으로 연다 (2026-10-25 팀장 결정 Q1 B).
  void _openProfile() {
    Navigator.of(context).push(
      gwRoute(
        context,
        (_) => ProfileScreen(
          repository: widget.repository,
          themeController: widget.themeController,
          openUrl: widget.openUrl,
          onSaved: () {
            _homeKey.currentState?.reload();
            _noticesKey.currentState?.reload();
            _calendarKey.currentState?.reload();
          },
          onSignOut: widget.onSignOut,
          onDeleteAccount: widget.onDeleteAccount == null ? null : _deleteAccount,
        ),
      ),
    );
  }

  /// 탈퇴하면 기기에 남은 학과 통계 추천 답(D-021)도 지운다.
  Future<bool> _deleteAccount() async {
    final store = widget.briefingStore;
    final cases = ApplicationCaseScope.read(context);
    final last = lastRecommendationsOf(widget.repository);
    final done = await widget.onDeleteAccount!();
    if (done) {
      await last?.clear();
      await widget.share?.consent.clear();
      await cases?.clearAll(); // 지원 건 기록(D-052)도 지운다. 기기 저장소를 못 써도 멈추지 않는다
      try {
        await store.saveMajorPicks(const MajorPickState());
      } catch (_) {
        // 기기 저장소를 못 쓰면 남는다. 서버 데이터·계정 삭제는 이미 끝났다.
      }
    }
    return done;
  }

  /// 첫 로그인 등으로 프로필이 없으면 홈이 한 번 부른다. 홈은 끝난 뒤 스스로 다시 받는다.
  Future<void> _setupProfile() async {
    final saved = await openProfileSetup(context, widget.repository);
    if (saved == null || !mounted) return;
    _noticesKey.currentState?.reload();
    _calendarKey.currentState?.reload();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('프로필이 저장되었습니다.')));
  }

  /// 탭 화면 하나. 위젯 구조는 늘 같게 두어 화면 상태가 유지된다.
  Widget _page(int i, Widget screen) {
    return Offstage(
      offstage: i != _tab,
      child: AnimatedBuilder(
        animation: _switch,
        child: screen,
        builder: (context, child) {
          final t = Curves.easeOutCubic.transform(_switch.value);
          final dx = i == _tab ? _direction * 48 * (1 - t) : 0.0;
          return Transform.translate(offset: Offset(dx, 0), child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 탭 화면에는 앱 바가 없어서 상태 표시줄 아이콘 색을 직접 맞춘다.
    return ShareReceiver(
      share: widget.share,
      repository: widget.repository,
      openUrl: widget.openUrl,
      today: widget.today,
      onReceive: () => _select(3),
      onDone: () => _savedKey.currentState?.reload(),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: statusBarStyle(Theme.of(context).brightness),
      child: Scaffold(
        // 공고 탭은 흰 바탕 한 장 위에 구분선 목록(D-082, SEED list-item): 상태 표시줄 띠까지 같은 바탕
        backgroundColor: _tab == 1 ? context.gw.card : null,
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              _page(
                0,
                HomeScreen(
                  key: _homeKey,
                  repository: widget.repository,
                  openUrl: widget.openUrl,
                  briefingStore: widget.briefingStore,
                  today: widget.today,
                  onOpenProfile: _openProfile,
                  // 샘플·개발 토큰 모드에서는 자동으로 띄우지 않는다.
                  onSetupProfile: widget.onSignOut == null ? null : _setupProfile,
                  onShowAll: () => _select(1),
                  onShowSaved: () => _select(3),
                  share: widget.share,
                  onShareDone: () => _savedKey.currentState?.reload(),
                  active: _tab == 0,
                ),
              ),
              _page(
                1,
                NoticesScreen(
                  key: _noticesKey,
                  repository: widget.repository,
                  openUrl: widget.openUrl,
                  today: widget.today,
                ),
              ),
              _page(
                2,
                CalendarScreen(
                  key: _calendarKey,
                  repository: widget.repository,
                  openUrl: widget.openUrl,
                  today: widget.today,
                  active: _tab == 2,
                ),
              ),
              _page(
                3,
                SavedScreen(
                  key: _savedKey,
                  repository: widget.repository,
                  openUrl: widget.openUrl,
                  today: widget.today,
                  onBrowse: () => _select(1),
                  share: widget.share,
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: GwTabBar(
          selected: _tab,
          onSelect: _select,
          tabs: const [
            (glyph: GwGlyph.today, label: '오늘'),
            (glyph: GwGlyph.notices, label: '공고'),
            (glyph: GwGlyph.calendar, label: '달력'),
            (glyph: GwGlyph.saved, label: '저장함'),
          ],
        ),
      ),
    ),
    );
  }
}
