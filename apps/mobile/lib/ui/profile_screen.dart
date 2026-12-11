import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/reminders.dart';
import '../data/repository.dart';
import 'app_info.dart';
import 'booth.dart';
import 'common.dart';
import 'components.dart';
import 'credits_screen.dart';
import 'first_tips.dart' show FirstTipScope;
import 'format.dart';
import 'guest_scope.dart';
import 'intro.dart' show IntroScope;
import 'legal.dart';
import 'logo.dart';
import 'skeleton.dart';
import 'theme.dart';

/// 내 정보 (D-010, 2026-10-25 팀장 결정 Q5 B·Q6 A): 요약 카드 → 안내 → 설정(화면·계정·앱 정보).
/// 고치기는 학적 → 관심 분야 → 희망 직무 세 단계 화면에서 하고, 마지막 단계의 '저장하기'로 저장한다.
/// 성적·소득·주민등록번호·학번·학생증은 받지 않는다 (SPEC §5).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.repository,
    required this.themeController,
    required this.onSaved,
    required this.openUrl,
    this.onSignOut,
    this.onDeleteAccount,
  });

  final NoticeRepository repository;
  final ThemeController themeController;

  /// 이용약관·개인정보 처리방침 문서를 연다 (D-030).
  final OpenUrl openUrl;

  /// 저장 후 추천을 다시 받도록 알린다.
  final VoidCallback onSaved;

  /// 로그인 모드일 때만 있다. 없으면 계정 칸을 보이지 않는다.
  final Future<void> Function()? onSignOut;

  /// 탈퇴 (D-024). 계정 확인을 취소하면 false. 없으면 '준비 중'으로 안내한다.
  final Future<bool> Function()? onDeleteAccount;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileData {
  const _ProfileData(this.profile, this.universities, this.majors, this.interests, this.roles, this.majorInterests);

  final UserProfile? profile;
  final List<DictionaryItem> universities;
  final List<DictionaryItem> majors;
  final List<DictionaryItem> interests;
  final List<DictionaryItem> roles;

  /// 학과 → 졸업생이 많이 가는 관심 분야 (D-020)
  final Map<String, List<String>> majorInterests;

  _ProfileData withProfile(UserProfile p) => _ProfileData(p, universities, majors, interests, roles, majorInterests);
}

/// 지원 학교(학교 팩) 밖의 학교를 고르는 사전 항목 (D-043). 학교 이름은 받지 않고 학과는 비운다.
const _unlistedUniversity = 'unlisted';

const _statusNames = {'enrolled': '재학', 'on_leave': '휴학', 'graduated': '졸업'};

class _ProfileScreenState extends State<ProfileScreen> {
  late Future<_ProfileData> _future = _load();

  /// 저장한 뒤 다시 받지 않고 바꿔 끼운 내용
  _ProfileData? _data;

  /// 크레딧 줄에 보일 잔액. 읽지 못하면 null이고 줄은 값 없이 보인다.
  late Future<Credits?> _credits = _loadCredits();

  Future<Credits?> _loadCredits() async {
    try {
      return await widget.repository.getCredits();
    } catch (_) {
      return null;
    }
  }

  Future<void> _openCredits() async {
    await Navigator.of(context).push(gwRoute(context, (_) => CreditsScreen(repository: widget.repository)));
    // 화살표 함수로 쓰면 setState가 Future를 돌려받아 디버그 단언에 걸린다.
    if (mounted) {
      setState(() {
        _credits = _loadCredits();
      });
    }
  }

  /// 확인 창 → 동의 기록 지우기. 서버가 받은 분석도 함께 지운다.
  Future<void> _withdrawConsent(_ProfileData data) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await _confirmWithdrawConsent() != true || !mounted) return;
    try {
      await widget.repository.withdrawAgentConsent();
      if (!mounted) return;
      setState(() {
        final p = data.profile;
        if (p != null) _data = data.withProfile(p.withAgentConsent(null));
      });
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('AI 상세 분석 동의가 철회되었습니다.')));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll(errorMessage(e)))));
    }
  }

  Future<bool?> _confirmWithdrawConsent() {
    final c = context.gw;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          'AI 상세 분석 동의를 철회하시겠습니까?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink),
        ),
        content: Text(
          keepAll(
            '철회하면 받은 분석이 모두 삭제되고 되돌릴 수 없습니다.\n\n'
            '다시 상세 분석을 받으려면 동의 화면에서 다시 동의해야 합니다.',
          ),
          style: TextStyle(fontSize: 15, height: 1.5, color: c.body),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('취소')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: c.urgent),
            child: const Text('철회'),
          ),
        ],
      ),
    );
  }

  Future<_ProfileData> _load() async {
    final r = widget.repository;
    final data = _ProfileData(
      await r.getProfile(),
      await r.dictionary('universities'),
      await r.dictionary('majors'),
      await r.dictionary('interests'),
      await r.dictionary('roles'),
      await r.majorInterests(),
    );
    _data = data;
    return data;
  }

  Future<void> _edit(_ProfileData data) async {
    final saved = await Navigator.of(context).push<UserProfile>(
      gwRoute(
        context,
        (_) => ProfileEditScreen._(
          repository: widget.repository,
          profile: data.profile,
          universities: data.universities,
          majors: data.majors,
          interests: data.interests,
          roles: data.roles,
          majorInterests: data.majorInterests,
        ),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() => _data = data.withProfile(saved));
    widget.onSaved();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('프로필이 저장되었습니다.')));
  }

  bool _withdrawing = false;

  /// 게스트 끝내기 (D-054): 확인 창 → 서버 정보 → 익명 계정 삭제. 다시 확인 단계는 없고 끝나면 로그인 화면으로 바뀐다.
  Future<void> _endGuest() async {
    final messenger = ScaffoldMessenger.of(context);
    final delete = widget.onDeleteAccount;
    if (delete == null || _withdrawing || await _confirmEndGuest() != true || !mounted) return;
    setState(() => _withdrawing = true);
    try {
      await delete();
    } catch (_) {
      // 상세 오류는 화면에 보여주지 않는다 (SPEC §10)
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll('게스트를 끝내지 못했습니다. 잠시 후 다시 시도해 주세요.'))));
    } finally {
      if (mounted) setState(() => _withdrawing = false);
    }
  }

  Future<bool?> _confirmEndGuest() {
    final c = context.gw;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          '게스트를 끝내시겠습니까?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink),
        ),
        content: Text(keepAll('저장한 공고와 내 정보가 삭제됩니다.'), style: TextStyle(fontSize: 15, height: 1.5, color: c.body)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('취소')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: c.urgent),
            child: const Text('끝내기'),
          ),
        ],
      ),
    );
  }

  /// 확인 창 → 계정 다시 확인 → 서버 데이터·계정 삭제 (D-024). 끝나면 로그인 화면으로 바뀐다.
  Future<void> _withdraw() async {
    final messenger = ScaffoldMessenger.of(context);
    final delete = widget.onDeleteAccount;
    if (delete == null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('탈퇴 기능은 준비 중입니다.')));
      return;
    }
    if (_withdrawing || await _confirmWithdraw() != true || !mounted) return;
    setState(() => _withdrawing = true);
    try {
      await delete();
    } catch (_) {
      // 상세 오류는 화면에 보여주지 않는다 (SPEC §10)
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll('탈퇴하지 못했습니다. 잠시 후 다시 시도해 주세요.'))));
    } finally {
      if (mounted) setState(() => _withdrawing = false);
    }
  }

  Future<bool?> _confirmWithdraw() {
    final c = context.gw;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          '탈퇴하시겠습니까?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink),
        ),
        content: Text(
          keepAll(
            '프로필과 저장한 공고가 삭제되고 되돌릴 수 없습니다. 공고 자체는 그대로 남습니다.\n\n'
            '계속하면 Google 계정을 한 번 더 확인합니다.',
          ),
          style: TextStyle(fontSize: 15, height: 1.5, color: c.body),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('취소')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: c.urgent),
            child: const Text('탈퇴'),
          ),
        ],
      ),
    );
  }

  /// Flutter 기본 라이선스 화면. 패키지 라이선스와 Pretendard(registerAppLicenses)가 나온다.
  void _openLicenses() {
    Navigator.of(context).push(
      gwRoute(
        context,
        (_) => const LicensePage(
          applicationName: '귀띔',
          applicationVersion: appVersion,
          applicationIcon: Padding(padding: EdgeInsets.all(12), child: GwLogo(height: 40)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GwTopBar(title: '내 정보'),
      body: FutureBuilder(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const ProfileSkeleton();
          }
          if (snapshot.hasError) {
            return MessageView.error(
              snapshot.error!,
              onRetry: () => setState(() {
                _future = _load();
              }),
            );
          }
          return _body(_data ?? snapshot.data!);
        },
      ),
    );
  }

  Widget _body(_ProfileData data) {
    final c = context.gw;
    final caption = captionStyle(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        const ScreenHeader('내 정보'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _SummaryCard(data: data, onEdit: () => _edit(data)),
        ),
        const SizedBox(height: 12),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: TipBubble(title: '입력한 정보는 추천에만 사용', detail: '지원 조건 비교와 추천 순서에만 사용하며, 성적·학번은 받지 않습니다.'),
        ),
        const SizedBox(height: 32),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: SectionTitle('이용')),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GwCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: _CreditRow(future: _credits, onTap: _openCredits),
          ),
        ),
        const SizedBox(height: 32),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: SectionTitle('설정')),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GwCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _FieldLabel('화면'),
                const SizedBox(height: 10),
                ValueListenableBuilder(
                  valueListenable: widget.themeController,
                  builder: (context, mode, _) => _Segments<ThemeMode>(
                    options: const [(ThemeMode.system, '시스템 설정'), (ThemeMode.light, '라이트'), (ThemeMode.dark, '다크')],
                    selected: mode,
                    // 테마가 바뀌면 앱 전체가 다시 그려지므로, 바탕이 다 미끄러진 뒤에 바꾼다.
                    changeAfterSlide: true,
                    onChanged: (m) => widget.themeController.select(m ?? ThemeMode.system),
                  ),
                ),
                const SizedBox(height: 8),
                GuideText('시스템 설정을 선택하면 기기 화면 모드를 따릅니다.', style: caption),
                if (ReminderScope.maybeOf(context) case final reminders?) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Divider(height: 1, color: c.line),
                  ),
                  _ReminderRow(service: reminders),
                  GwReveal(child: reminders.enabled ? _ReminderTimings(service: reminders) : null),
                ],
                if (widget.onSignOut != null && GuestScope.of(context)) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Divider(height: 1, color: c.line),
                  ),
                  const _FieldLabel('계정'),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(color: c.cardSoft, borderRadius: BorderRadius.circular(18)),
                    child: Row(
                      children: [
                        Icon(Icons.account_circle_rounded, size: 32, color: c.muted),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '게스트로 이용 중',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.body),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _RoundButton(label: '게스트 끝내기', background: c.urgentSoft, foreground: c.urgent, onPressed: _endGuest),
                ] else if (widget.onSignOut case final signOut?) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Divider(height: 1, color: c.line),
                  ),
                  const _FieldLabel('계정'),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(color: c.cardSoft, borderRadius: BorderRadius.circular(18)),
                    child: Row(
                      children: [
                        Icon(Icons.account_circle_rounded, size: 32, color: c.muted),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Google 계정으로 로그인됨',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.body),
                              ),
                              const SizedBox(height: 2),
                              Text('다른 사람은 내 프로필을 볼 수 없습니다', style: TextStyle(fontSize: 13, color: c.muted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _RoundButton(
                          label: '로그아웃',
                          background: c.chip,
                          foreground: c.onChip,
                          onPressed: signOut,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _RoundButton(
                          label: '탈퇴하기',
                          background: c.urgentSoft,
                          foreground: c.urgent,
                          onPressed: _withdraw,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  GuideText('탈퇴하면 프로필과 저장한 공고가 삭제됩니다. 공고 자체는 그대로 남습니다.', style: caption),
                ],
                Padding(
                  padding: const EdgeInsets.only(top: 20, bottom: 4),
                  child: Divider(height: 1, color: c.line),
                ),
                // 동의를 거두면 줄이 접히며 사라진다
                GwReveal(
                  child: data.profile?.agentConsent != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _InfoRow(label: 'AI 상세 분석 동의 철회', onTap: () => _withdrawConsent(data)),
                            Divider(height: 1, color: c.line),
                          ],
                        )
                      : null,
                ),
                const _InfoRow(label: '버전', value: appVersion),
                Divider(height: 1, color: c.line),
                // 시연 영상을 다시 찍을 때 앱을 지우지 않고 첫 실행 장면을 다시 본다(intro-scene-1205-spec §8-2).
                // 일반 사용자는 다시 볼 일이 없어 시연용 빌드(GWITTIM_DEMO)에만 둔다(12/5 팀장)
                if (demoBuild)
                  if (IntroScope.maybeReplayOf(context) case final replay?) ...[
                  _InfoRow(label: '시작 장면 다시 보기', onTap: replay),
                  Divider(height: 1, color: c.line),
                ],
                _InfoRow(label: '이용약관', onTap: () => openLegal(context, widget.openUrl, termsUrl)),
                Divider(height: 1, color: c.line),
                _InfoRow(label: '개인정보 처리방침', onTap: () => openLegal(context, widget.openUrl, privacyUrl)),
                Divider(height: 1, color: c.line),
                _InfoRow(label: '오픈소스 라이선스', onTap: _openLicenses),
              ],
            ),
          ),
        ),
        // 부스 전시용 시연 설정(booth-kiosk-build-1218-spec §2). 시연용 빌드에만
        if (boothUi) ...[
          const SizedBox(height: 32),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: SectionTitle('시연 설정')),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GwCard(
              child: ListenableBuilder(
                listenable: BoothSettings.instance,
                builder: (context, _) => _boothSection(BoothSettings.instance),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _boothSection(BoothSettings booth) {
    final c = context.gw;
    final caption = captionStyle(context);
    final guest = GuestScope.of(context);
    // 로그인 화면 없이 도는 실행(샘플 자료 등)은 계정이 없어 기기만 지운다
    final canReset = guest || widget.onSignOut == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SwitchRow(
          title: '게스트로만 시작',
          detail: '로그인 화면의 Google 버튼을 막습니다.',
          value: booth.guestOnly,
          onChanged: booth.setGuestOnly,
        ),
        _SwitchRow(
          title: '시작 장면 반복',
          detail: '로그인 전에는 시작 장면을 계속 틉니다.',
          value: booth.loop,
          onChanged: booth.setLoop,
        ),
        // 게스트만: 프리셋을 연달아 바꿔 추천이 달라지는 것을 보인다(§10). Google 계정 프로필은 덮어쓰지 않는다
        if (canReset && _data != null) ...[
          const SizedBox(height: 12),
          const _FieldLabel('시연용 프로필'),
          const SizedBox(height: 4),
          _BoothPresetList(
            names: {
              for (final i in [..._data!.universities, ..._data!.majors, ..._data!.interests]) i.id: i.name,
            },
            current: _data!.profile,
            onPick: _presetSaving ? null : _applyPreset,
          ),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Divider(height: 1, color: c.line),
        ),
        _RoundButton(
          label: '시연 초기화',
          background: canReset ? c.urgentSoft : c.chip,
          foreground: canReset ? c.urgent : c.muted,
          onPressed: canReset ? _boothReset : _boothResetBlocked,
        ),
        const SizedBox(height: 10),
        GuideText(
          canReset ? '게스트 기록과 이 기기의 저장·알림을 지웁니다.' : '게스트로 시작한 뒤 씁니다.',
          style: caption,
        ),
        if (booth.refillOff) ...[
          const SizedBox(height: 8),
          GuideText('서버 시연 채우기 꺼짐', style: caption.copyWith(color: c.urgent)),
        ],
      ],
    );
  }

  bool _presetSaving = false;

  /// 시연용 프로필로 바꾸기(§10). 일반 프로필 저장과 같이 서버에 저장하고 동의 기록은 이어 보낸다
  Future<void> _applyPreset(UserProfile preset) async {
    final data = _data;
    if (data == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final profile = UserProfile(
      universityId: preset.universityId,
      majorId: preset.majorId,
      grade: preset.grade,
      enrollmentStatus: preset.enrollmentStatus,
      interestIds: preset.interestIds,
      targetRoleIds: preset.targetRoleIds,
      agentConsent: data.profile?.agentConsent,
    );
    setState(() => _presetSaving = true);
    try {
      await widget.repository.updateProfile(profile);
      if (!mounted) return;
      setState(() => _data = data.withProfile(profile));
      widget.onSaved();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('시연용 프로필로 바꿨습니다.')));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(errorMessage(e))));
    } finally {
      if (mounted) setState(() => _presetSaving = false);
    }
  }

  void _boothResetBlocked() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('게스트로 시작한 뒤 씁니다.')));
  }

  /// 시연 초기화(§5): 확인 → 게스트 서버 기록·익명 계정 삭제 → 기기 알림·저장값 지우기.
  /// 서버 삭제가 실패해도 기기 쪽은 지운다. 계정이 지워지면 로그인 화면(반복이 켜져 있으면 시작 장면)으로 바뀐다.
  Future<void> _boothReset() async {
    final messenger = ScaffoldMessenger.of(context);
    final reminders = context.getInheritedWidgetOfExactType<ReminderScope>()?.notifier;
    final tips = FirstTipScope.read(context);
    final delete = widget.onDeleteAccount;
    if (_withdrawing || await _confirmBoothReset() != true || !mounted) return;
    setState(() => _withdrawing = true);
    var serverOk = true;
    try {
      if (delete != null) serverOk = await delete();
    } catch (_) {
      serverOk = false;
    }
    await resetBoothDevice(reminders: reminders, tips: tips);
    if (!serverOk) {
      // 상세 오류는 화면에 보여주지 않는다 (SPEC §10)
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll('게스트 기록을 지우지 못했습니다. 잠시 후 다시 시도해 주세요.'))));
    }
    if (mounted) setState(() => _withdrawing = false);
  }

  Future<bool?> _confirmBoothReset() {
    final c = context.gw;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          '처음 상태로 되돌리시겠습니까?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink),
        ),
        content: Text(
          keepAll('이 게스트의 저장·넘긴 공고·알림이 지워집니다.'),
          style: TextStyle(fontSize: 15, height: 1.5, color: c.body),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('취소')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: c.urgent),
            child: const Text('되돌리기'),
          ),
        ],
      ),
    );
  }
}

/// 시연 설정의 켬끔 줄. 마감 알림 줄과 같은 모양
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.title, required this.detail, required this.value, required this.onChanged});

  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Semantics(
      container: true,
      toggled: value,
      label: title,
      onTap: () => onChanged(!value),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onChanged(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                    const SizedBox(height: 2),
                    GuideText(detail, style: TextStyle(fontSize: 13, height: 1.5, color: c.muted)),
                  ],
                ),
              ),
              ExcludeSemantics(
                child: Switch(
                  value: value,
                  onChanged: onChanged,
                  activeTrackColor: c.cta,
                  activeThumbColor: c.onCta,
                  inactiveTrackColor: c.line,
                  inactiveThumbColor: c.card,
                  trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 이용 > 크레딧 줄. 남은 개수 '3 / 5'를 보이고 누르면 크레딧 페이지로 간다.
class _CreditRow extends StatelessWidget {
  const _CreditRow({required this.future, required this.onTap});

  final Future<Credits?> future;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            Icon(Icons.toll_rounded, size: 22, color: c.sub),
            const SizedBox(width: 12),
            Expanded(
              child: Text('크레딧', style: TextStyle(fontSize: 16, color: c.body)),
            ),
            FutureBuilder(
              future: future,
              builder: (context, snapshot) {
                final credits = snapshot.data;
                // 숫자가 오거나 바뀌면 흐려지며 나타난다
                return GwSwap(
                  id: credits?.balance,
                  alignment: AlignmentDirectional.centerEnd,
                  child: credits == null
                      ? const SizedBox.shrink()
                      : Text(
                          '${credits.balance} / ${Credits.max}',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.sub),
                        ),
                );
              },
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 20, color: c.muted),
          ],
        ),
      ),
    );
  }
}

/// 맨 위 요약 카드: 학적 한 줄, 관심 분야 2개·희망 직무 1개(넘으면 +N), 고치기 버튼.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.data, required this.onEdit});

  final _ProfileData data;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final p = data.profile;
    String? name(List<DictionaryItem> items, String? id) => items.where((i) => i.id == id).firstOrNull?.name;
    final empty =
        p == null ||
        (p.universityId == null &&
            p.majorId == null &&
            p.grade == null &&
            p.enrollmentStatus == null &&
            p.interestIds.isEmpty &&
            p.targetRoleIds.isEmpty);
    final school = [
      ?name(data.universities, p?.universityId),
      ?name(data.majors, p?.majorId),
      // 졸업이면 학년은 보이지 않는다(저장된 값은 그대로 둔다).
      if (p?.grade case final g? when p?.enrollmentStatus != 'graduated') '$g학년',
    ].join(' ');
    final line = [if (school.isNotEmpty) school, ?_statusNames[p?.enrollmentStatus]].join(' · ');
    return GwCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            empty ? '입력한 정보 없음' : line,
            style: TextStyle(fontSize: 17, height: 1.45, fontWeight: FontWeight.w700, color: c.ink),
          ),
          const SizedBox(height: 4),
          GuideText(
            empty ? '학적과 관심 분야를 입력하면 맞춤 추천을 받을 수 있습니다.' : '추천과 지원 조건 비교에 쓰는 정보입니다.',
            style: TextStyle(fontSize: 14, height: 1.5, color: c.sub),
          ),
          if (!empty) ...[
            const SizedBox(height: 14),
            _SummaryRow(label: '관심 분야', names: [for (final id in p.interestIds) ?name(data.interests, id)], show: 2),
            const SizedBox(height: 8),
            _SummaryRow(label: '희망 직무', names: [for (final id in p.targetRoleIds) ?name(data.roles, id)], show: 1),
          ],
          const SizedBox(height: 16),
          SoftButton(label: empty ? '입력하기' : '고치기', onPressed: onEdit),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.names, required this.show});

  final String label;
  final List<String> names;

  /// 칩으로 보일 개수. 나머지는 +N
  final int show;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(label, style: TextStyle(fontSize: 13, color: c.muted)),
          ),
        ),
        Expanded(
          child: names.isEmpty
              ? Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text('선택 안 함', style: TextStyle(fontSize: 14, color: c.muted)),
                )
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final n in names.take(show)) Pill(n),
                    if (names.length > show) Pill('+${names.length - show}', tone: PillTone.neutral),
                  ],
                ),
        ),
      ],
    );
  }
}

/// 프로필이 없는 사용자의 첫 입력 (첫 로그인 안내). 무엇을 왜 묻는지 안내한 뒤 고치기와 같은 세 단계로 넘어간다.
/// 저장하면 저장한 프로필, 닫거나 선택지를 못 읽으면 null. 닫아도 홈의 '프로필 입력' 카드로 다시 열 수 있다.
Future<UserProfile?> openProfileSetup(BuildContext context, NoticeRepository repository) async {
  final List<DictionaryItem> universities, majors, interests, roles;
  final Map<String, List<String>> majorInterests;
  try {
    universities = await repository.dictionary('universities');
    majors = await repository.dictionary('majors');
    interests = await repository.dictionary('interests');
    roles = await repository.dictionary('roles');
    majorInterests = await repository.majorInterests();
  } catch (_) {
    return null;
  }
  if (!context.mounted) return null;
  return Navigator.of(context).push<UserProfile>(
    gwRoute(
      context,
      (_) => ProfileEditScreen._(
        repository: repository,
        profile: null,
        universities: universities,
        majors: majors,
        interests: interests,
        roles: roles,
        majorInterests: majorInterests,
        intro: true,
      ),
    ),
  );
}

/// 프로필 고치기: 학적 → 관심 분야 → 희망 직무. 위에 진행 점, 아래에 '다음'·'저장하기' 고정 버튼.
/// 저장에 성공하면 저장한 프로필을 돌려주며 닫히고, 실패하면 알리고 입력은 남긴다.
class ProfileEditScreen extends StatefulWidget {
  const ProfileEditScreen._({
    required this.repository,
    required this.profile,
    required this.universities,
    required this.majors,
    required this.interests,
    required this.roles,
    required this.majorInterests,
    this.intro = false,
  });

  final NoticeRepository repository;
  final UserProfile? profile;

  /// 첫 입력이면 세 단계 앞에 안내 화면을 둔다 (D-024).
  final bool intro;
  final List<DictionaryItem> universities;
  final List<DictionaryItem> majors;
  final List<DictionaryItem> interests;
  final List<DictionaryItem> roles;
  final Map<String, List<String>> majorInterests;

  @override
  State<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

const _steps = ['학적', '관심 분야', '희망 직무'];

/// 관심 분야·희망 직무는 각각 최대 5개, 3개 넘으면 안내 (D-031).
/// 점수는 하나라도 겹치면 1이라 많이 고를수록 덜 원하는 분야 공고가 섞인다.
const _maxPicks = 5;
const _suggestedPicks = 3;

class _ProfileEditScreenState extends State<ProfileEditScreen> {
  late String? _universityId = widget.profile?.universityId;
  late String? _majorId = widget.profile?.majorId;

  /// 학교를 바꿔 학과 선택을 지웠을 때 학과 칸 아래 안내를 보인다
  bool _majorCleared = false;
  late int? _grade = widget.profile?.grade;
  late String? _status = widget.profile?.enrollmentStatus;
  late Set<String> _interests = {...?widget.profile?.interestIds};
  late Set<String> _roles = {...?widget.profile?.targetRoleIds};

  /// -1은 첫 입력 안내 화면
  late int _step = widget.intro ? -1 : 0;

  /// 단계가 바뀐 방향 (다음이면 1)
  int _direction = 1;
  bool _saving = false;

  void _go(int step) => setState(() {
    _direction = step > _step ? 1 : -1;
    _step = step;
  });

  /// 예전에 5개보다 많이 저장한 프로필은 줄여야 다음 단계·저장으로 넘어간다.
  bool get _overLimit => switch (_step) {
    1 => _interests.length > _maxPicks,
    2 => _interests.length > _maxPicks || _roles.length > _maxPicks,
    _ => false,
  };

  void _showLimit() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('최대 $_maxPicks개까지 선택할 수 있습니다.')));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final profile = UserProfile(
      universityId: _universityId,
      majorId: _majorId,
      grade: _grade,
      enrollmentStatus: _status,
      interestIds: _interests.toList()..sort(),
      targetRoleIds: _roles.toList()..sort(),
      // 프로필 PUT은 통째로 바꾼다. 동의 기록을 빼면 철회가 되므로 그대로 이어 보낸다.
      agentConsent: widget.profile?.agentConsent,
    );
    try {
      await widget.repository.updateProfile(profile);
      if (mounted) Navigator.of(context).pop(profile);
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(errorMessage(e))));
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 시연용 프로필(§10): 세 단계를 건너뛰고 그 값으로 바로 저장한다
  void _savePreset(UserProfile p) {
    setState(() {
      _universityId = p.universityId;
      _majorId = p.majorId;
      _grade = p.grade;
      _status = p.enrollmentStatus;
      _interests = {...p.interestIds};
      _roles = {...p.targetRoleIds};
    });
    _save();
  }

  Map<String, String> get _names => {
    for (final i in [...widget.universities, ...widget.majors, ...widget.interests]) i.id: i.name,
  };

  Future<void> _pick({
    required String title,
    required List<DictionaryItem> items,
    required String? selected,
    required bool allowNone,
    required ValueChanged<String?> onPicked,
  }) async {
    // 화면 가운데 팝업. 살짝 작은 크기에서 커지며 나타난다.
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final picked = await showGeneralDialog<({String? id})>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '닫기',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: still ? Duration.zero : const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => _PickerDialog(title: title, items: items, selected: selected, allowNone: allowNone),
      transitionBuilder: (_, animation, _, child) {
        final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(scale: curved.drive(Tween(begin: 0.94, end: 1.0)), child: child),
        );
      },
    );
    if (picked != null && mounted) setState(() => onPicked(picked.id));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final last = _step == _steps.length - 1;
    final intro = _step < 0;
    // 뒤로 가기는 앞 단계로, 첫 단계(첫 입력이면 안내 화면)에서는 저장하지 않고 닫는다.
    return PopScope(
      canPop: _step == (widget.intro ? -1 : 0),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(_step - 1);
      },
      // 학년·재학 칸의 neutral 바탕이 보이도록 카드 바탕 위에 둔다.
      child: Scaffold(
        backgroundColor: c.card,
        appBar: GwTopBar(title: intro ? '프로필 입력' : _steps[_step]),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // '시작하기'를 누르면 단계 점 줄이 펼쳐진다
            GwReveal(
              child: intro
                  ? null
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                      child: _StepDots(step: _step, count: _steps.length),
                    ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: still ? Duration.zero : const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                // 앞 단계는 바로 감추고 새 단계만 밀려 들어온다.
                // 화면 전체를 흐리게 겹치면 GPU 그리기가 프레임당 20~40ms까지 늘어 끊긴다(S25 Ultra 측정).
                layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
                transitionBuilder: (child, animation) => SlideTransition(
                  position: animation.drive(Tween(begin: Offset(_direction * 0.12, 0), end: Offset.zero)),
                  child: child,
                ),
                child: KeyedSubtree(
                  key: ValueKey(_step),
                  child: intro
                      ? _SetupIntro(
                          names: _names,
                          onPreset: boothUi ? (_saving ? null : _savePreset) : null,
                        )
                      : _page(c),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: GwSwap(
              id: intro,
              alignment: Alignment.bottomCenter,
              child: intro
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton(onPressed: () => _go(0), child: const Text('시작하기')),
                        const SizedBox(height: 4),
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: TextButton.styleFrom(foregroundColor: c.sub),
                          child: const Text('나중에 입력'),
                        ),
                      ],
                    )
                  : FilledButton(
                      onPressed: _saving || _overLimit ? null : (last ? _save : () => _go(_step + 1)),
                      child: GwSwap(id: last, alignment: Alignment.center, child: Text(last ? '저장하기' : '다음')),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _page(GwColors c) {
    final caption = captionStyle(context);
    final names = {
      for (final i in [...widget.universities, ...widget.majors]) i.id: i.name,
    };
    final unlisted = _universityId == _unlistedUniversity;
    // 지원 학교(사전 순) → 목록에 없는 학교. '선택 안 함'은 팝업이 맨 위에 붙인다.
    final schools = [
      for (final u in widget.universities)
        if (u.id != _unlistedUniversity) u,
      ...widget.universities.where((u) => u.id == _unlistedUniversity),
    ];
    // 고른 학교의 학과만. 학교를 고르지 않았으면 모든 학교의 학과(기존 동작).
    final majors = [
      for (final m in widget.majors)
        if (_universityId == null || m.universityId == _universityId) m,
    ];
    final (title, detail, body) = switch (_step) {
      0 => (
        '학적',
        '미입력 항목은 지원 조건에 "확인 필요"로 표시됩니다.\n선택한 칸을 다시 누르면 선택이 해제됩니다.',
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PickRow(
              label: '학교',
              value: names[_universityId],
              onTap: () => _pick(
                title: '학교',
                items: schools,
                selected: _universityId,
                allowNone: true,
                onPicked: (id) {
                  // 고른 학과가 새 학교 학과면 그대로 둔다. 아니면 지우고 학과 칸 아래에 알린다(1차 사용성 시험 3회)
                  final keep = id == null || widget.majors.any((m) => m.id == _majorId && m.universityId == id);
                  _majorCleared = _majorId != null && !keep;
                  if (!keep) _majorId = null;
                  _universityId = id;
                },
              ),
            ),
            GwSwap(
              id: unlisted,
              child: unlisted
                  ? Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('학교 공지는 지원 학교 학생에게만 보입니다. 교외 공모전은 그대로 추천됩니다.', style: caption),
                    )
                  : _PickRow(
                      label: '학과',
                      value: names[_majorId],
                      onTap: () => _pick(
                        title: '학과',
                        items: majors,
                        selected: _majorId,
                        allowNone: true,
                        onPicked: (id) {
                          _majorId = id;
                          _majorCleared = false;
                        },
                      ),
                    ),
            ),
            GwReveal(
              child: !unlisted && _majorCleared
                  ? Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('학교가 바뀌어 학과 선택을 지웠습니다. 학과를 다시 골라 주세요.', style: caption),
                    )
                  : null,
            ),
            const SizedBox(height: 18),
            const _FieldLabel('학년'),
            const SizedBox(height: 8),
            _Segments<int>(
              options: const [(1, '1학년'), (2, '2학년'), (3, '3학년'), (4, '4학년')],
              selected: _grade,
              allowEmpty: true,
              onChanged: (g) => setState(() => _grade = g),
            ),
            const SizedBox(height: 18),
            const _FieldLabel('재학 상태'),
            const SizedBox(height: 8),
            _Segments<String>(
              options: const [('enrolled', '재학'), ('on_leave', '휴학'), ('graduated', '졸업')],
              selected: _status,
              allowEmpty: true,
              onChanged: (s) => setState(() => _status = s),
            ),
          ],
        ),
      ),
      1 => ('관심 분야', '선택한 분야와 관련된 공고가 먼저 표시됩니다.', _interestBody(names[_majorId])),
      _ => (
        '희망 직무',
        '선택한 직무와 관련된 공고가 먼저 표시됩니다.',
        _ChoiceChips(
          items: widget.roles,
          selected: _roles,
          onChanged: (s) => setState(() => _roles = s),
          onLimit: _showLimit,
        ),
      ),
    };
    final count = switch (_step) {
      1 => _interests.length,
      2 => _roles.length,
      _ => null,
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: c.ink),
                ),
              ),
            ),
            if (count != null)
              Semantics(
                label: '$_maxPicks개 중 $count개 선택',
                child: ExcludeSemantics(
                  child: GwSwap(
                    id: count,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text('$count/$_maxPicks개 선택', style: caption),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(keepAll(detail), style: caption),
        GwReveal(child: count != null && count > _suggestedPicks ? _PickLimitNote(count: count) : null),
        const SizedBox(height: 16),
        body,
      ],
    );
  }

  /// 관심 분야 단계. 학과를 골랐으면 졸업생이 많이 가는 분야를 먼저 보여 준다 (D-020).
  /// 미리 고르지 않는다. 학생이 눌러야 프로필에 들어간다.
  /// 추천 분야는 아래 목록에서 빼서 같은 칩이 두 번 나오지 않게 한다(1차 사용성 시험 3회).
  Widget _interestBody(String? majorName) {
    void onChanged(Set<String> s) => setState(() => _interests = s);
    final ids = widget.majorInterests[_majorId] ?? const <String>[];
    final suggested = [for (final id in ids) ...widget.interests.where((i) => i.id == id)];
    if (majorName == null || suggested.isEmpty) {
      return _ChoiceChips(items: widget.interests, selected: _interests, onChanged: onChanged, onLimit: _showLimit);
    }
    final shown = {for (final i in suggested) i.id};
    final rest = [for (final i in widget.interests) if (!shown.contains(i.id)) i];
    final all = _ChoiceChips(items: rest, selected: _interests, onChanged: onChanged, onLimit: _showLimit);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TipBubble(title: '$majorName 졸업생이 많이 가는 분야', detail: '커리어넷 학과정보의 졸업생 진로 통계(2020 조사) 기준입니다. 누른 분야만 저장됩니다.'),
        const SizedBox(height: 12),
        _ChoiceChips(items: suggested, selected: _interests, onChanged: onChanged, onLimit: _showLimit),
        const SizedBox(height: 28),
        const _FieldLabel('그 밖의 분야'),
        const SizedBox(height: 8),
        all,
      ],
    );
  }
}

/// 단계 진행 표시. 지금 단계는 길쭉한 점으로 보인다.
/// 첫 입력 앞 안내: 무엇을, 왜 묻는지와 나중에 고칠 수 있다는 것만 짧게 (D-024).
class _SetupIntro extends StatelessWidget {
  const _SetupIntro({this.names = const {}, this.onPreset});

  /// 사전 id → 이름 (시연용 프로필 버튼 글)
  final Map<String, String> names;

  /// 있으면(시연용 빌드) 아래에 시연용 프로필 버튼 3개를 둔다. 누르면 바로 저장한다(§10)
  final ValueChanged<UserProfile>? onPreset;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final onPreset = this.onPreset;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      children: [
        Semantics(
          header: true,
          child: Text(
            '맞춤 공고를 위한\n몇 가지 질문',
            style: TextStyle(fontSize: 24, height: 1.4, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: c.ink),
          ),
        ),
        const SizedBox(height: 10),
        GuideText(
          '입력한 정보에 맞는 공고가 먼저 나오고, 공고마다 지원$nbsp조건을 내 정보와 비교한 결과를 확인할 수 있습니다.',
          style: TextStyle(fontSize: 15, height: 1.6, color: c.sub),
        ),
        const SizedBox(height: 28),
        const _IntroRow(
          icon: Icons.format_list_numbered_rounded,
          title: '학적 · 관심 분야 · 희망 직무',
          detail: '세 단계입니다. 모르는 항목은 비워 둘 수 있습니다.',
        ),
        const _IntroRow(
          icon: Icons.lock_outline_rounded,
          title: '성적·학번은 묻지 않습니다',
          detail: '입력한 정보는 추천과 지원 조건 비교에만 쓰입니다.',
        ),
        const _IntroRow(icon: Icons.edit_outlined, title: '언제든 고칠 수 있습니다', detail: '홈 오른쪽 위 내 정보에서 바꿀 수 있습니다.'),
        if (onPreset != null) ...[
          const SizedBox(height: 8),
          const _FieldLabel('시연용 프로필로 바로 시작'),
          const SizedBox(height: 8),
          _BoothPresetList(names: names, onPick: onPreset),
        ],
      ],
    );
  }
}

/// 시연용 프로필 버튼 목록(§10). 학교·학과·학년과 관심 분야를 두 줄로 보인다.
class _BoothPresetList extends StatelessWidget {
  const _BoothPresetList({required this.names, required this.onPick, this.current});

  final Map<String, String> names;
  final ValueChanged<UserProfile>? onPick;

  /// 지금 프로필과 같은 프리셋은 체크로 표시한다
  final UserProfile? current;

  static bool _same(UserProfile a, UserProfile? b) =>
      b != null &&
      a.universityId == b.universityId &&
      a.majorId == b.majorId &&
      a.grade == b.grade &&
      a.enrollmentStatus == b.enrollmentStatus &&
      listEquals([...a.interestIds]..sort(), [...b.interestIds]..sort()) &&
      listEquals([...a.targetRoleIds]..sort(), [...b.targetRoleIds]..sort());

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final onPick = this.onPick;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in boothPresets)
          Builder(
            builder: (context) {
              final label = boothPresetLabel(p, names);
              final on = _same(p, current);
              return InkWell(
                onTap: onPick == null ? null : () => onPick(p),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 60),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label.title,
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.body),
                            ),
                            const SizedBox(height: 2),
                            Text(label.detail, style: captionStyle(context)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        on ? Icons.check_rounded : Icons.chevron_right_rounded,
                        size: 20,
                        color: on ? c.ink : c.muted,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _IntroRow extends StatelessWidget {
  const _IntroRow({required this.icon, required this.title, required this.detail});

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: c.chip, shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: c.onChip),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 2),
                Text(
                  title,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.ink),
                ),
                const SizedBox(height: 3),
                Text(keepAll(detail), style: TextStyle(fontSize: 14, height: 1.5, color: c.sub)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepDots extends StatelessWidget {
  const _StepDots({required this.step, required this.count});

  final int step;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    return Semantics(
      label: '${step + 1}/$count단계',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              AnimatedContainer(
                duration: still ? Duration.zero : const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                width: i == step ? 20 : 8,
                height: 8,
                decoration: BoxDecoration(color: i <= step ? c.cta : c.line, borderRadius: BorderRadius.circular(4)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: context.gw.sub),
    );
  }
}

/// 설정 > 마감 알림 켬·끔 한 줄 (report-reminder-spec §5.2). 이 기기 안에서만 예약하며 서버로 보내지 않는다.
class _ReminderRow extends StatelessWidget {
  const _ReminderRow({required this.service});

  final ReminderService service;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final denied = service.enabled && service.permissionDenied;
    return Semantics(
      container: true,
      toggled: service.enabled,
      label: '마감 알림',
      onTap: () => service.setEnabled(!service.enabled),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => service.setEnabled(!service.enabled),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('마감 알림', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                    const SizedBox(height: 2),
                    GwSwap(
                      id: denied,
                      child: GuideText(
                        denied
                            ? '기기 설정에서 귀띔 알림을 허용해야 알림이 옵니다.'
                            : '저장하거나 넘긴 공고에 알림이 옵니다. 알림 예약은 이 기기에만 저장됩니다.',
                        style: TextStyle(fontSize: 13, height: 1.5, color: denied ? c.urgent : c.muted),
                      ),
                    ),
                  ],
                ),
              ),
              ExcludeSemantics(
                child: Switch(
                  value: service.enabled,
                  onChanged: service.setEnabled,
                  activeTrackColor: c.cta,
                  activeThumbColor: c.onCta,
                  inactiveTrackColor: c.line,
                  inactiveThumbColor: c.card,
                  trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 설정 > 마감 알림 > 알림 받을 때 (D-084). 날짜 단위로 여러 개 고른다. 마지막 하나는 끄지 못한다.
class _ReminderTimings extends StatelessWidget {
  const _ReminderTimings({required this.service});

  final ReminderService service;

  void _toggle(ReminderKind kind) {
    final now = service.timings;
    if (now.contains(kind)) {
      if (now.length == 1) return; // 알림을 아예 받지 않으려면 위 스위치를 끈다
      service.setTimings({...now}..remove(kind));
    } else {
      service.setTimings({...now, kind});
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final timings = service.timings;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '알림 받을 때',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.sub),
          ),
          const SizedBox(height: 4),
          AnswerChipWrap(
            children: [
              for (final (kind, label) in reminderChoices)
                AnswerChip(label: label, selected: timings.contains(kind), onTap: () => _toggle(kind)),
            ],
          ),
          const SizedBox(height: 6),
          GuideText(
            "알림은 모두 오전 9시에 옵니다. 오전 10시 전 마감은 전날 저녁 8시에 옵니다. 할 일이 남은 '준비 중' 공고는 7·3일 전에도 옵니다.",
            style: TextStyle(fontSize: 13, height: 1.5, color: c.muted),
          ),
        ],
      ),
    );
  }
}

/// 설정 > 앱 정보 줄. 값만 보이거나(버전), 누르면 다른 화면을 연다(라이선스).
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, this.value, this.onTap});

  final String label;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.body),
            ),
          ),
          if (value case final v?) Text(v, style: TextStyle(fontSize: 15, color: c.muted)),
          if (onTap != null) Icon(Icons.chevron_right_rounded, size: 20, color: c.muted),
        ],
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(12), child: row);
  }
}

/// 학교·학과 줄. 누르면 가운데 선택 팝업이 열린다.
class _PickRow extends StatelessWidget {
  const _PickRow({required this.label, required this.value, required this.onTap});

  final String label;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 54,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          children: [
            Text(label, style: TextStyle(fontSize: 15, color: c.muted)),
            const SizedBox(width: 16),
            Expanded(
              // 고르면 '선택 안 함'과 이름이 서로 흐려지며 바뀐다
              child: GwSwap(
                id: value,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  value ?? '선택 안 함',
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: value == null ? FontWeight.w400 : FontWeight.w600,
                    color: value == null ? c.muted : c.body,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 20, color: c.muted),
          ],
        ),
      ),
    );
  }
}

/// 학교·학과를 고르는 가운데 팝업. 고른 줄은 칩 색 면과 체크로 보이고, 항목이 많으면 이름으로 찾을 수 있다.
class _PickerDialog extends StatefulWidget {
  const _PickerDialog({required this.title, required this.items, required this.selected, required this.allowNone});

  final String title;
  final List<DictionaryItem> items;
  final String? selected;
  final bool allowNone;

  @override
  State<_PickerDialog> createState() => _PickerDialogState();
}

class _PickerDialogState extends State<_PickerDialog> {
  late String? _current = widget.selected;
  var _query = '';
  final _selectedKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // 고른 항목이 목록 아래로 가려져 있을 때만 보이는 곳까지 내려 둔다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _selectedKey.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(target, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      }
    });
  }

  /// 고른 표시를 바꾼 채로 닫아서, 닫히는 동안 새로 고른 줄이 보인다.
  void _choose(String? id) {
    setState(() => _current = id);
    Navigator.of(context).pop((id: id));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final query = _query.trim();
    final shown = [
      if (widget.allowNone && query.isEmpty) const DictionaryItem('', '선택 안 함'),
      for (final item in widget.items)
        if (query.isEmpty || item.name.contains(query)) item,
    ];
    // Dialog가 키보드만큼 위로 올려 준다.
    return Dialog(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 10, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${widget.title} 선택',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: c.ink),
                    ),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: c.muted),
                  ),
                ],
              ),
            ),
            if (widget.items.length > 8)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: TextField(
                  onChanged: (text) => setState(() => _query = text),
                  style: TextStyle(fontSize: 15, color: c.ink),
                  decoration: InputDecoration(
                    hintText: '${widget.title} 이름으로 찾기',
                    hintStyle: TextStyle(fontSize: 15, color: c.muted),
                    prefixIcon: Icon(Icons.search_rounded, size: 20, color: c.muted),
                    filled: true,
                    fillColor: c.neutral,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
              ),
            Flexible(
              // 찾는 동안 목록 길이가 바뀌면 창 높이도 부드럽게 따라간다.
              child: AnimatedSize(
                duration: MediaQuery.maybeDisableAnimationsOf(context) == true
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: shown.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Text(
                          '일치하는 ${widget.title}가 없습니다',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 15, color: c.muted),
                        ),
                      )
                    : ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                        children: [for (final item in shown) _option(c, item)],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _option(GwColors c, DictionaryItem item) {
    final id = item.id.isEmpty ? null : item.id;
    final on = id == _current;
    final radius = BorderRadius.circular(14);
    return Padding(
      key: on ? _selectedKey : null,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: on ? c.chip : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => _choose(id),
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on ? c.onChip : (id == null ? c.muted : c.body),
                    ),
                  ),
                ),
                if (on)
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(color: c.point, shape: BoxShape.circle),
                    child: Icon(Icons.check_rounded, size: 15, color: c.pointTick),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 하나만 고르는 칸. allowEmpty면 고른 칸을 다시 눌러 비울 수 있다.
/// 고른 칸의 바탕은 하나뿐이고, 다른 칸을 고르면 그쪽으로 양옆으로 미끄러진다. 비우면 그 자리에서 흐려진다
/// (애니메이션 줄이기 설정이면 바로 바뀜).
class _Segments<T> extends StatefulWidget {
  const _Segments({
    required this.options,
    required this.selected,
    required this.onChanged,
    this.allowEmpty = false,
    this.changeAfterSlide = false,
  });

  final List<(T, String)> options;
  final T? selected;
  final bool allowEmpty;
  final ValueChanged<T?> onChanged;

  /// 바탕이 다 미끄러진 뒤에 onChanged를 부른다 (테마처럼 바꾸는 데 무거운 값)
  final bool changeAfterSlide;

  @override
  State<_Segments<T>> createState() => _SegmentsState<T>();
}

class _SegmentsState<T> extends State<_Segments<T>> {
  /// 비웠을 때 바탕이 흐려지며 머무는 자리
  late int _last = _index.clamp(0, widget.options.length - 1);

  /// changeAfterSlide일 때 미끄러지는 동안 먼저 보이는 값
  ({T? value})? _pending;

  T? get _shown => _pending == null ? widget.selected : _pending!.value;

  int get _index => widget.options.indexWhere((o) => o.$1 == _shown);

  @override
  void didUpdateWidget(_Segments<T> old) {
    super.didUpdateWidget(old);
    if (_pending != null && widget.selected == _pending!.value) _pending = null;
    if (_index >= 0) _last = _index;
  }

  void _tap(T value, bool still) {
    final next = value == _shown && widget.allowEmpty ? null : value;
    if (!widget.changeAfterSlide || still || next == _shown) {
      widget.onChanged(next);
      return;
    }
    setState(() {
      _pending = (value: next);
      if (_index >= 0) _last = _index;
    });
  }

  void _slid() {
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    widget.onChanged(pending.value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final move = still ? Duration.zero : const Duration(milliseconds: 320);
    const gap = 4.0;
    final on = _index >= 0;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.neutral, borderRadius: BorderRadius.circular(16)),
      child: LayoutBuilder(
        builder: (context, box) {
          final n = widget.options.length;
          final width = (box.maxWidth - gap * (n - 1)) / n;
          return Stack(
            children: [
              AnimatedPositioned(
                key: const ValueKey('segment-thumb'),
                duration: move,
                curve: Curves.easeOutCubic,
                left: _last * (width + gap),
                onEnd: _slid,
                top: 0,
                bottom: 0,
                width: width,
                child: AnimatedOpacity(
                  opacity: on ? 1 : 0,
                  duration: move,
                  curve: Curves.easeOutCubic,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: c.cta, borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              Row(
                children: [
                  // 칸 너비를 바탕과 똑같이 둬야 바탕이 칸에 딱 맞는다.
                  for (final (i, (value, label)) in widget.options.indexed) ...[
                    if (i > 0) const SizedBox(width: gap),
                    SizedBox(
                      width: width,
                      child: Semantics(
                        button: true,
                        selected: value == _shown,
                        inMutuallyExclusiveGroup: true,
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _tap(value, still),
                            child: SizedBox(
                              height: 44,
                              child: Center(
                                child: AnimatedDefaultTextStyle(
                                  duration: move,
                                  curve: Curves.easeOutCubic,
                                  style: TextStyle(
                                    fontFamily: 'Pretendard',
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: value == _shown ? c.onCta : c.sub,
                                  ),
                                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 공통 사전의 칩 여러 개 고르기
/// 3개를 넘겨 고르면 칩 위에 남는 안내 (D-031). 스낵바처럼 사라지지 않아 고르는 동안 계속 보인다.
class _PickLimitNote extends StatelessWidget {
  const _PickLimitNote({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final text = count > _maxPicks
        ? '최대 $_maxPicks개까지 저장됩니다. ${count - _maxPicks}개를 해제해 주세요.'
        : '$_suggestedPicks개 이하일 때 추천이 더 정확합니다.';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(Icons.info_outline_rounded, size: 16, color: c.check),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                keepAll(text),
                style: TextStyle(fontSize: 13, height: 1.5, fontWeight: FontWeight.w600, color: c.check),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceChips extends StatelessWidget {
  const _ChoiceChips({required this.items, required this.selected, required this.onChanged, required this.onLimit});

  final List<DictionaryItem> items;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  /// 이미 최대 개수를 골랐는데 새 칩을 누를 때
  final VoidCallback onLimit;

  @override
  Widget build(BuildContext context) {
    return AnswerChipWrap(
      children: [
        for (final item in items)
          AnswerChip(
            label: item.name,
            selected: selected.contains(item.id),
            onTap: () {
              if (selected.contains(item.id)) return onChanged({...selected}..remove(item.id));
              if (selected.length >= _maxPicks) return onLimit();
              onChanged({...selected, item.id});
            },
          ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        minimumSize: const Size(0, 48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 15, fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    );
  }
}
