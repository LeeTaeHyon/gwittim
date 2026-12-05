import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/application_case.dart';
import '../data/models.dart';
import '../data/repository.dart';
import 'agent_data.dart';
import 'common.dart';
import 'components.dart';
import 'credits_screen.dart';
import 'format.dart';
import 'guest_scope.dart';
import 'report_marks.dart';
import 'intro_motion.dart';
import 'logo.dart';
import 'skeleton.dart';
import 'theme.dart';

// 상세 분석 흐름 (docs/agent-privacy-spec.md §5, §11):
// 버튼 → (처음만) 동의 화면 → 질문 화면 → 기다리는 화면 → 리포트.
// 질문 화면까지는 크레딧이 줄지 않는다. 서버가 분석에 성공했을 때만 차감한다.

/// 기다리는 화면의 결과. 나갔으면 null이다(분석은 서버에서 계속된다).
class AgentWaitResult {
  const AgentWaitResult.done(AnalysisResponse this.response) : needConsent = false;
  const AgentWaitResult.needConsent() : response = null, needConsent = true;

  final AnalysisResponse? response;

  /// 서버가 동의 기록이 없다고 해서 동의 화면부터 다시 해야 함
  final bool needConsent;
}

/// 동의 → 질문 → 기다림까지 이어서 연다. 분석을 받으면 응답과 보낸 칩을, 중간에 나가면 null.
Future<({AnalysisResponse response, AnalysisChips chips})?> runAnalysisFlow(
  BuildContext context, {
  required NoticeRepository repository,
  required AgentChipStore store,
  required String noticeId,
  required String? title,
  List<String> readingHints = const [],
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  var askConsent = false;
  while (true) {
    final UserProfile? profile;
    try {
      profile = await repository.getProfile();
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll(errorMessage(e)))));
      return null;
    }
    if (!context.mounted) return null;
    if (profile == null) {
      // 사용자 정보를 추정해 채우지 않는다. 내 정보를 입력한 뒤에 쓸 수 있다.
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll('내 정보를 먼저 입력해 주세요.'))));
      return null;
    }
    if (askConsent || !profile.hasAgentConsent) {
      final agreed = await navigator.push<bool>(gwRoute(context, (_) => AgentConsentScreen(repository: repository)));
      if (agreed != true || !context.mounted) return null;
    }
    final chips = await navigator.push<AnalysisChips>(
      gwRoute(context, (_) => AgentQuestionScreen(repository: repository, store: store)),
    );
    if (chips == null || !context.mounted) return null;
    final result = await navigator.push<AgentWaitResult>(
      gwRoute(
        context,
        (_) => AgentWaitScreen(
          repository: repository,
          noticeId: noticeId,
          title: title,
          chips: chips,
          requestId: newRequestId(),
          readingHints: readingHints,
        ),
      ),
    );
    if (result == null || !context.mounted) return null;
    if (result.needConsent) {
      askConsent = true;
      continue;
    }
    return (response: result.response!, chips: chips);
  }
}

/// 두 버튼은 같은 크기(폭 반반, 높이 56). 주 버튼은 cta, 둘째는 chip 면으로 색만 다르다.
class _PairButtons extends StatelessWidget {
  const _PairButtons({
    required this.primary,
    required this.secondary,
    required this.onPrimary,
    required this.onSecondary,
  });

  final String primary;
  final String secondary;
  final VoidCallback? onPrimary;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Row(
      children: [
        Expanded(
          child: FilledButton(onPressed: onPrimary, child: Text(primary)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(
            onPressed: onSecondary,
            style: FilledButton.styleFrom(backgroundColor: c.chip, foregroundColor: c.onChip),
            child: Text(secondary),
          ),
        ),
      ],
    );
  }
}

bool _still(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) == true;

// ───────────────────────── 동의 화면 ─────────────────────────

/// 'AI에 보내는 정보' (명세 §5.1). 처음 한 번, 문구가 바뀌어 버전이 오르면 다시 보인다.
/// 동의하면 프로필에 동의 기록을 저장하고 true, 동의하지 않으면 false를 돌려준다.
class AgentConsentScreen extends StatefulWidget {
  const AgentConsentScreen({super.key, required this.repository});

  final NoticeRepository repository;

  @override
  State<AgentConsentScreen> createState() => _AgentConsentScreenState();
}

class _AgentConsentScreenState extends State<AgentConsentScreen> {
  late Future<List<(String, String)>> _future = _load();
  bool _saving = false;

  /// 보낼 내 정보의 실제 값. 입력하지 않은 항목은 보내지 않으므로 줄도 없다.
  Future<List<(String, String)>> _load() async {
    final r = widget.repository;
    final p = await r.getProfile();
    if (p == null) return const [];
    Future<String?> name(String dictionary, String? id) async =>
        id == null ? null : (await r.dictionary(dictionary)).where((i) => i.id == id).firstOrNull?.name;
    Future<String?> names(String dictionary, List<String> ids) async {
      final items = await r.dictionary(dictionary);
      final out = [for (final id in ids) ?items.where((i) => i.id == id).firstOrNull?.name];
      return out.isEmpty ? null : out.join(', ');
    }

    const status = {'enrolled': '재학', 'on_leave': '휴학', 'graduated': '졸업'};
    final standing = [
      // 졸업이면 학년은 보이지 않는다 (내 정보 화면과 같음)
      if (p.grade case final g? when p.enrollmentStatus != 'graduated') '$g학년',
      ?status[p.enrollmentStatus],
    ].join(' · ');
    return [
      if (await name('universities', p.universityId) case final v?) ('학교', v),
      if (await name('majors', p.majorId) case final v?) ('학과', v),
      if (standing.isNotEmpty) ('학년·상태', standing),
      if (await names('interests', p.interestIds) case final v?) ('관심 분야', v),
      if (await names('roles', p.targetRoleIds) case final v?) ('희망 직무', v),
    ];
  }

  Future<void> _agree() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.grantAgentConsent();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(keepAll(errorMessage(e)))));
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Scaffold(
      appBar: GwTopBar(onClose: () => Navigator.of(context).pop(false)),
      body: FutureBuilder(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const SizedBox.shrink();
          if (snapshot.hasError) {
            return MessageView.error(snapshot.error!, onRetry: () => setState(() => _future = _load()));
          }
          final rows = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Semantics(
                header: true,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 14),
                  child: Text(
                    'AI에 보내는 정보',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: c.ink),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('내 정보 미리 보기', style: TextStyle(fontSize: 13, color: c.muted)),
                    const SizedBox(height: 10),
                    if (rows.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Text('입력한 정보 없음', style: TextStyle(fontSize: 15, color: c.muted)),
                      ),
                    for (final (i, row) in rows.indexed)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          border: i == rows.length - 1 ? null : Border(bottom: BorderSide(color: c.line)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(row.$1, style: TextStyle(fontSize: 15, color: c.muted)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                row.$2,
                                textAlign: TextAlign.end,
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 16, 2, 0),
                child: Text(
                  keepAll('이름·이메일·학번 등 직접 식별 정보는 보내지 않습니다.'),
                  style: TextStyle(fontSize: 15, height: 1.65, fontWeight: FontWeight.w700, color: c.ink),
                ),
              ),
              Container(
                margin: const EdgeInsets.only(top: 16),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                decoration: BoxDecoration(color: c.cardSoft, borderRadius: BorderRadius.circular(14)),
                child: Column(
                  children: [
                    const _InfoLine('받는 곳', 'DeepSeek(중국)'),
                    Divider(height: 1, color: c.line),
                    const _InfoLine('목적', '이 공고 맞춤 분석'),
                    Divider(height: 1, color: c.line),
                    const _InfoLine('보관', '보관 기간은 DeepSeek 기준을 따르며, 모델 학습에 쓰일 수 있습니다.'),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 16, 2, 0),
                child: Text(
                  keepAll('동의하지 않아도 기본 공고 분석은 그대로 무료입니다.'),
                  style: TextStyle(fontSize: 15, height: 1.65, color: c.body),
                ),
              ),
              const SizedBox(height: 22),
              _PairButtons(
                primary: '동의하고 계속',
                secondary: '동의하지 않음',
                onPrimary: _saving ? null : _agree,
                onSecondary: _saving ? null : () => Navigator.of(context).pop(false),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  keepAll('내 정보 > 설정에서 언제든 철회할 수 있습니다.'),
                  textAlign: TextAlign.center,
                  style: captionStyle(context),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(label, style: TextStyle(fontSize: 13, color: c.muted)),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(keepAll(value), style: TextStyle(fontSize: 15, height: 1.55, color: c.body)),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── 질문 화면 ─────────────────────────

class _Choices {
  const _Choices(this.experience, this.period, this.regions, this.saved);

  final List<DictionaryItem> experience;
  final List<DictionaryItem> period;
  final List<DictionaryItem> regions;
  final AnalysisChips? saved;
}

/// 질문 세 개 (명세 §2.2, §5.2). 모두 선택이고 건너뛸 수 있다. 나가도 크레딧은 줄지 않는다.
/// [분석하기]·[건너뛰고 분석]으로 닫으면 고른 칩(건너뛰면 빈 값)을 돌려준다.
class AgentQuestionScreen extends StatefulWidget {
  const AgentQuestionScreen({super.key, required this.repository, required this.store});

  final NoticeRepository repository;
  final AgentChipStore store;

  @override
  State<AgentQuestionScreen> createState() => _AgentQuestionScreenState();
}

/// 같은 질문의 다른 칩과 함께 고를 수 없는 칩 ('아직 없음', '상관없음')
const _noneYet = 'none_yet';
const _anyRegion = 'any';

class _AgentQuestionScreenState extends State<AgentQuestionScreen> {
  late Future<_Choices> _future = _load();
  final Set<String> _experience = {};
  String? _period;
  final Set<String> _regions = {};
  bool _remember = false;

  Future<_Choices> _load() async {
    final r = widget.repository;
    final experience = await r.dictionary('experience_chips');
    final period = await r.dictionary('period_chips');
    final regions = await r.dictionary('region_chips');
    AnalysisChips? saved;
    try {
      saved = await widget.store.read();
    } catch (_) {
      // 기기 저장소를 못 읽으면 저장하지 않은 것으로 본다.
    }
    if (saved != null && !_remember && _experience.isEmpty && _period == null && _regions.isEmpty) {
      // 사전에 없는 값은 버린다 (사전이 바뀐 뒤 남은 값)
      final e = {for (final i in experience) i.id};
      final p = {for (final i in period) i.id};
      final g = {for (final i in regions) i.id};
      _experience.addAll(saved.experience.where(e.contains));
      _period = saved.period != null && p.contains(saved.period) ? saved.period : null;
      _regions.addAll(saved.regions.where(g.contains));
      _remember = !saved.isEmpty;
    }
    return _Choices(experience, period, regions, saved);
  }

  /// 여러 개 고르기. [exclusive]는 단독 선택 칩: 고르면 나머지가 꺼지고, 다른 칩을 고르면 꺼진다.
  void _toggle(Set<String> set, String id, String exclusive) {
    setState(() {
      if (!set.remove(id)) {
        if (id == exclusive) {
          set.clear();
        } else {
          set.remove(exclusive);
        }
        set.add(id);
      }
    });
  }

  AnalysisChips get _chips =>
      AnalysisChips(experience: _experience.toList()..sort(), period: _period, regions: _regions.toList()..sort());

  Future<void> _analyze() async {
    final chips = _chips;
    try {
      await widget.store.write(_remember ? chips : null);
    } catch (_) {
      // 저장하지 못해도 이번 분석에는 쓴다.
    }
    if (mounted) Navigator.of(context).pop(chips);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Scaffold(
      appBar: const GwTopBar(),
      body: FutureBuilder(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const SizedBox.shrink();
          if (snapshot.hasError) {
            return MessageView.error(snapshot.error!, onRetry: () => setState(() => _future = _load()));
          }
          final choices = snapshot.data!;
          return Stack(
            children: [
              ListView(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 190),
                children: [
                  _Question(
                    title: '해 본 것',
                    hint: '여러 개 선택',
                    why: "해 본 것이 있으면 '맞는 점'에 반영합니다.",
                    items: choices.experience,
                    isSelected: _experience.contains,
                    onTap: (id) => _toggle(_experience, id, _noneYet),
                  ),
                  _Question(
                    title: '가능한 시기',
                    hint: '하나 선택',
                    why: '활동 기간이 맞는지 비교할 때 쓰입니다.',
                    items: choices.period,
                    isSelected: (id) => _period == id,
                    onTap: (id) => setState(() => _period = _period == id ? null : id),
                  ),
                  _Question(
                    title: '갈 수 있는 지역',
                    hint: '여러 개 선택',
                    why: '활동 장소가 맞는지 비교할 때 쓰입니다.',
                    items: choices.regions,
                    isSelected: _regions.contains,
                    onTap: (id) => _toggle(_regions, id, _anyRegion),
                  ),
                  const SizedBox(height: 24),
                  _RememberSwitch(value: _remember, onChanged: (v) => setState(() => _remember = v)),
                ],
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: const Alignment(0, -0.2),
                      colors: [c.bg.withValues(alpha: 0), c.bg],
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            keepAll('분석이 끝난 뒤에만 1크레딧이 차감됩니다.'),
                            textAlign: TextAlign.center,
                            style: captionStyle(context),
                          ),
                          const SizedBox(height: 10),
                          _PairButtons(
                            primary: '분석하기',
                            secondary: '건너뛰고 분석',
                            onPrimary: _analyze,
                            // 건너뛰면 칩을 보내지 않고, '다음에도 이대로' 저장값도 건드리지 않는다.
                            onSecondary: () => Navigator.of(context).pop(const AnalysisChips()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({
    required this.title,
    required this.hint,
    required this.why,
    required this.items,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final String hint;
  final String why;
  final List<DictionaryItem> items;
  final bool Function(String id) isSelected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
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
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text(keepAll(why), style: captionStyle(context)),
          ),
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

class _RememberSwitch extends StatelessWidget {
  const _RememberSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Material(
      color: c.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '다음에도 이대로',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(keepAll('선택한 값은 이 기기에만 저장됩니다.'), style: captionStyle(context)),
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

// ───────────────────────── 기다리는 화면 ─────────────────────────

/// 분석을 요청하고 기다린다 (명세 §11.3). 단계 표시는 실제 진행이 아니라 시간 기준이며 마지막 단계에서 멈춘다.
/// 성공하면 [AgentWaitResult.done]으로 닫힌다. 실패하면 이 화면에서 안내하고, 다시 시도는 같은 요청 id를 쓴다
/// (서버가 같은 id로 두 번 차감하지 않는다). 화면을 나가도 서버는 분석을 끝까지 처리해 저장한다.
///
/// 움직임(motion-polish-spec §3): 머리 말풍선·진행 띠·단계별 '읽는 것' 칩. 진행 띠는 시간 기준 추정이며 응답 전에는 90%를 넘지 않고,
/// 숫자·남은 시간은 보이지 않는다. 응답이 오면 단계 체크 → 띠 100% → '분석 완료' → 450ms 뒤 닫힌다(누르면 바로).
class AgentWaitScreen extends StatefulWidget {
  const AgentWaitScreen({
    super.key,
    required this.repository,
    required this.noticeId,
    required this.title,
    required this.chips,
    required this.requestId,
    this.readingHints = const [],
  });

  final NoticeRepository repository;
  final String noticeId;
  final String? title;
  final AnalysisChips chips;
  final String requestId;

  /// '공고 읽는 중' 단계에 보일 공고 조건 이름(체크리스트 이름표). 비면 칩 없이 단계 줄만 보인다.
  final List<String> readingHints;

  @override
  State<AgentWaitScreen> createState() => _AgentWaitScreenState();
}

/// 단계가 바뀌는 시각 (30초 안팎에 맞춤)
const _stepAt = [Duration(seconds: 9), Duration(seconds: 20)];
const _steps = ['공고 읽는 중', '내 정보와 비교 중', '정리 중'];

/// 진행 띠가 90%에 다가가는 속도(초). 채움 = 0.9 × (1 − e^(−t/14))
const _barSeconds = 14.0;

/// 응답 뒤 체크 간격, 띠 채움, 완료 글자가 보이는 시간
const _checkGap = Duration(milliseconds: 120);
const _fillTime = Duration(milliseconds: 300);
const _doneHold = Duration(milliseconds: 450);

/// 리포트 칸 이름. 상세 분석 카드의 칩과 기다리는 화면의 뼈대 제목, 리포트 화면이 같은 이름을 쓴다.
const analysisReportSections = ['나와 이 공고', '지원 자격', '지원 전 할 일', '필요한 역량'];

class _AgentWaitScreenState extends State<AgentWaitScreen> with TickerProviderStateMixin {
  int _step = 0;
  Object? _error;
  final List<Timer> _timers = [];
  bool _started = false;

  /// 화면을 연 뒤 지난 시간(진행 띠). 120초 동안 돌고 그 뒤로는 90%에 가까운 값에 머문다.
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 120));
  late final _fill = AnimationController(vsync: this, duration: _fillTime);
  late final _dots = AnimationController(vsync: this, duration: const Duration(seconds: 1));
  double _fillFrom = 0;

  /// 응답을 받으면 채워진다. 닫히기 전 마무리 장면이 도는 동안만 있다.
  AnalysisResponse? _response;
  bool _complete = false;
  bool _closed = false;

  /// 질문 화면에서 고른 답의 이름. 사전을 읽기 전·읽지 못했으면 null
  List<String>? _answerNames;

  @override
  void initState() {
    super.initState();
    _loadAnswerNames();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _run();
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _clock.dispose();
    _fill.dispose();
    _dots.dispose();
    super.dispose();
  }

  /// 고른 답의 id를 질문 화면과 같은 사전 이름으로 바꾼다. 읽지 못하면 칩을 만들지 않는다(새 문구를 지어내지 않음).
  Future<void> _loadAnswerNames() async {
    final chips = widget.chips;
    if (chips.isEmpty) return;
    try {
      final r = widget.repository;
      Future<List<String>> names(String dictionary, Iterable<String> ids) async {
        final items = await r.dictionary(dictionary);
        return [for (final id in ids) ?items.where((i) => i.id == id).firstOrNull?.name];
      }

      final out = [
        ...await names('experience_chips', chips.experience),
        ...await names('period_chips', [?chips.period]),
        ...await names('region_chips', chips.regions),
      ];
      if (mounted) setState(() => _answerNames = out);
    } catch (_) {
      // 이름을 못 읽으면 '내 정보와 비교 중' 단계에 칩이 없다.
    }
  }

  void _stopTimers() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  void _startSteps() {
    _stopTimers();
    _response = null;
    _complete = false;
    if (_still(context)) {
      // 애니메이션 줄이기: 움직이지 않고 마지막 단계로 고정
      _step = _steps.length - 1;
      return;
    }
    _step = 0;
    _clock.forward(from: 0);
    _dots.repeat();
    for (final (i, at) in _stepAt.indexed) {
      _timers.add(Timer(at, () => mounted ? setState(() => _step = i + 1) : null));
    }
  }

  /// 지금 진행 띠 값. 응답 전에는 시간 기준(최대 90%), 응답 뒤에는 그 값에서 100%로.
  double get _progress {
    if (_response != null) {
      if (_fill.value >= 1) return 1;
      return _fillFrom + (1 - _fillFrom) * Curves.easeOutCubic.transform(_fill.value);
    }
    return 0.9 * (1 - math.exp(-(_clock.value * 120) / _barSeconds));
  }

  /// [retry]이면 실패 안내를 걷고 같은 요청 id로 다시 보낸다.
  Future<void> _run({bool retry = false}) async {
    if (retry) {
      setState(() {
        _error = null;
        _startSteps();
      });
    } else {
      _startSteps();
    }
    try {
      final response = await widget.repository.requestAnalysis(
        noticeId: widget.noticeId,
        requestId: widget.requestId,
        chips: widget.chips,
      );
      if (mounted) _onResponse(response);
    } catch (e) {
      _stopTimers();
      _clock.stop();
      _dots.stop();
      if (mounted) setState(() => _error = e);
    }
  }

  /// 응답이 오면 남은 단계 체크(120ms 간격) → 띠 100%(300ms) → '분석 완료' → 450ms 뒤 닫힘.
  void _onResponse(AnalysisResponse response) {
    if (_still(context)) {
      _close(response);
      return;
    }
    _stopTimers();
    final from = _progress;
    _clock.stop();
    setState(() {
      _fillFrom = from;
      _response = response;
    });
    final remaining = _steps.length - _step;
    for (var i = 1; i <= remaining; i++) {
      _timers.add(Timer(_checkGap * i, () => mounted ? setState(() => _step++) : null));
    }
    final checksEnd = _checkGap * remaining;
    _timers.add(Timer(checksEnd, () => mounted ? _fill.forward(from: 0) : null));
    _timers.add(
      Timer(checksEnd + _fillTime, () {
        if (!mounted) return;
        _dots.stop();
        setState(() => _complete = true);
      }),
    );
    _timers.add(Timer(checksEnd + _fillTime + _doneHold, _close));
  }

  void _close([AnalysisResponse? response]) {
    final done = response ?? _response;
    if (_closed || done == null || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(AgentWaitResult.done(done));
  }

  Widget _failure(Object error) {
    final kind = error is RepositoryException ? error.kind : RepositoryErrorKind.unavailable;
    switch (kind) {
      case RepositoryErrorKind.insufficientCredits:
        return MessageView(
          title: '크레딧 부족',
          detail: GuestScope.of(context) ? '크레딧이 없습니다. $guestNoRefillText' : '크레딧이 없습니다. 내일 0시에 1개가 충전됩니다.',
          action: (
            label: '크레딧 보기',
            onPressed: () =>
                Navigator.of(context).push(gwRoute(context, (_) => CreditsScreen(repository: widget.repository))),
          ),
        );
      case RepositoryErrorKind.consentRequired:
        return MessageView(
          title: 'AI 전송 동의 필요',
          detail: '동의 기록을 확인하지 못했습니다. 동의 화면에서 다시 동의해 주세요.',
          action: (label: '동의 화면으로', onPressed: () => Navigator.of(context).pop(const AgentWaitResult.needConsent())),
        );
      case RepositoryErrorKind.requestInProgress:
        return MessageView(
          title: '분석 진행 중',
          detail: '같은 분석이 이미 진행 중입니다. 잠시 뒤 다시 확인해 주세요.',
          onRetry: () => _run(retry: true),
        );
      case RepositoryErrorKind.unavailable:
        final reached = error is RepositoryException && error.fromServer;
        return MessageView(
          title: reached ? '분석 실패' : '연결 실패',
          detail: reached
              ? '분석에 실패했습니다. 크레딧은 차감되지 않았습니다. 잠시 후 다시 시도해 주세요.'
              : '인터넷 연결을 확인해 주세요. 같은 요청으로 다시 시도하므로 크레딧이 두 번 차감되지 않습니다.',
          onRetry: () => _run(retry: true),
        );
      default:
        return MessageView.error(error, onRetry: () => _run(retry: true));
    }
  }

  /// '공고 읽는 중'에 보일 조건 이름: 중복을 뺀 앞 4개
  List<String> get _hints => widget.readingHints.toSet().take(4).toList();

  /// '내 정보와 비교 중'에 보일 칩. 고른 답이 모두 비었으면 '공고 요구 사항 기준' 하나
  List<String> get _answers => widget.chips.isEmpty ? const ['공고 요구 사항 기준'] : (_answerNames ?? const []);

  Widget _head(BuildContext context, bool still) {
    final c = context.gw;
    final text = _complete ? '분석 완료' : _steps[math.min(_step, _steps.length - 1)];
    final style = TextStyle(fontSize: 21, height: 1.4, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: c.ink);
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
      child: Row(
        children: [
          GwBubbleMark(height: 34, color: c.lime, dotColor: c.limeInk, dots: still ? null : _dots),
          const SizedBox(width: 14),
          Expanded(
            child: AnimatedSwitcher(
              duration: still ? Duration.zero : const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeOutCubic,
              layoutBuilder: (current, previous) =>
                  Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
              transitionBuilder: (child, animation) {
                final incoming = child.key == ValueKey(text);
                return AnimatedBuilder(
                  animation: animation,
                  builder: (_, child) => Opacity(
                    opacity: animation.value,
                    // 새 글자는 아래에서 올라오고, 앞 글자는 위로 올라가며 사라진다
                    child: Transform.translate(
                      offset: Offset(0, (incoming ? 8 : -8) * (1 - animation.value)),
                      child: child,
                    ),
                  ),
                  child: child,
                );
              },
              child: Text(text, key: ValueKey(text), style: style),
            ),
          ),
        ],
      ),
    );
    // 단계 줄과 같은 말을 두 번 읽지 않는다. 완료 때만 '분석 완료'를 한 번 읽는다.
    return _complete
        ? Semantics(liveRegion: true, container: true, label: '분석 완료', excludeSemantics: true, child: head)
        : ExcludeSemantics(child: head);
  }

  Widget _bar(BuildContext context) {
    final c = context.gw;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Container(
          key: const ValueKey('analysis-progress'),
          height: 4,
          color: c.neutral,
          alignment: Alignment.centerLeft,
          child: AnimatedBuilder(
            animation: Listenable.merge([_clock, _fill]),
            builder: (_, _) =>
                FractionallySizedBox(widthFactor: _progress.clamp(0.0, 1.0), child: ColoredBox(color: c.cta)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final still = _still(context);
    return Scaffold(
      appBar: GwTopBar(title: widget.title),
      body: switch (_error) {
        final error? => _failure(error),
        _ => GestureDetector(
          // 마무리 장면 중에 누르면 바로 넘어간다
          behavior: _response == null ? HitTestBehavior.deferToChild : HitTestBehavior.opaque,
          onTap: _response == null ? null : _close,
          // 아래 시스템 바(제스처 막대) 높이만큼 더 비운다. 11/30 팀장: 맨 아래 안내 문장이 반쯤 잘림
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 28 + MediaQuery.paddingOf(context).bottom),
            children: [
              // 애니메이션 줄이기: 머리 글자 없이 단계 줄만(같은 글자를 두 번 보이지 않음)
              if (!still) _head(context, still),
              if (!still) ...[_bar(context), const SizedBox(height: 16)],
              Semantics(
                liveRegion: true,
                container: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20)),
                  child: Column(
                    children: [
                      for (final (i, label) in _steps.indexed)
                        _StepLine(
                          index: i,
                          label: label,
                          step: _step,
                          last: i == _steps.length - 1,
                          // 애니메이션 줄이기에서는 칩을 보이지 않는다(움직임으로만 나타나는 정보)
                          chips: switch (i) {
                            0 when !still && _hints.isNotEmpty => _StepChips(
                              labels: _hints,
                              interval: const Duration(milliseconds: 1200),
                              marked: true,
                              passed: _step > 0,
                            ),
                            1 when !still && _step >= 1 && _answers.isNotEmpty => _StepChips(
                              labels: _answers,
                              interval: const Duration(milliseconds: 400),
                              marked: false,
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
              _ReportSkeletons(named: !still && _step >= _steps.length - 1),
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(child: Icon(Icons.info_rounded, size: 20, color: c.muted)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        keepAll('화면을 나가도 분석은 계속됩니다. 끝나면 이 공고에서 볼 수 있습니다.'),
                        style: TextStyle(fontSize: 14, height: 1.7, color: c.sub),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      },
    );
  }
}

class _StepLine extends StatelessWidget {
  const _StepLine({required this.index, required this.label, required this.step, required this.last, this.chips});

  final int index;
  final String label;
  final int step;
  final bool last;

  /// 이 단계에서 읽는 것(꾸밈). 줄 아래에 붙고, 줄 높이가 늘면 부드럽게 밀린다.
  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final done = index < step;
    final now = index == step;
    final still = _still(context);
    final change = still ? Duration.zero : const Duration(milliseconds: 320);
    return Container(
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.line)),
      ),
      child: AnimatedSize(
        duration: still ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: change,
                    curve: Curves.easeOutCubic,
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: now ? c.cta : (done ? c.chip : c.neutral)),
                    child: done
                        ? Icon(Icons.check_rounded, size: 17, color: c.onChip)
                        : Text(
                            '${index + 1}',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: now ? c.onCta : c.muted),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: now ? FontWeight.w700 : FontWeight.w400,
                        color: now ? c.ink : (done ? c.sub : c.muted),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (chips != null) Padding(padding: const EdgeInsets.only(left: 38, bottom: 12), child: chips),
          ],
        ),
      ),
    );
  }
}

/// 단계가 읽는 것을 칩으로 하나씩 보인다. 이 위젯이 만들어질 때(단계에 들어갈 때)부터 [interval] 간격으로 나타나고,
/// 지난 단계의 칩은 흐리게 남는다. 글자는 공고·사용자 자료에서 온 말이라 그대로 보이고, 화면 읽기에서는 뺀다(꾸밈).
class _StepChips extends StatefulWidget {
  const _StepChips({required this.labels, required this.interval, required this.marked, required this.passed});

  final List<String> labels;
  final Duration interval;

  /// 칩마다 형광펜이 그어지는지(공고 조건 이름)
  final bool marked;
  final bool passed;

  @override
  State<_StepChips> createState() => _StepChipsState();
}

class _StepChipsState extends State<_StepChips> {
  int _shown = 1;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (t) {
      if (!mounted) return;
      if (_shown >= widget.labels.length) {
        t.cancel();
        return;
      }
      setState(() => _shown++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final style = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: widget.passed ? c.muted : c.sub);
    return ExcludeSemantics(
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final label in widget.labels.take(_shown))
            TweenAnimationBuilder<double>(
              key: ValueKey(label),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              builder: (_, t, child) => Opacity(opacity: t, child: child),
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.neutral, borderRadius: BorderRadius.circular(14)),
                child: widget.marked ? Marker(label, style: style, animate: !widget.passed) : Text(label, style: style),
              ),
            ),
        ],
      ),
    );
  }
}

/// 리포트 칸 네 개 모양의 뼈대. 밝기만 은은하게 바뀌고, 애니메이션 줄이기이면 멈춘다.
/// [named]이면(3단계 '정리 중') 제목 막대가 진짜 칸 이름으로 120ms 간격으로 차례로 바뀐다(흐려졌다 나타남 240ms).
class _ReportSkeletons extends StatelessWidget {
  const _ReportSkeletons({this.named = false});

  final bool named;

  static const _shapes = [
    [0.92, 0.78, 0.6],
    [0.92, 0.78],
    [0.92, 0.6],
    [0.78, 0.92],
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return GwSkeleton(
      child: Column(
        children: [
          for (final (i, lines) in _shapes.indexed)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonTitle(name: analysisReportSections[i], named: named, delayMs: i * 120),
                  for (final w in lines) ...[
                    const SizedBox(height: 10),
                    FractionallySizedBox(widthFactor: w, child: const SkeletonBox(height: 14, radius: 8)),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 제목 막대 → 칸 이름. 막대가 흐려지고 이름이 나타난다.
class _SkeletonTitle extends StatelessWidget {
  const _SkeletonTitle({required this.name, required this.named, required this.delayMs});

  final String name;
  final bool named;
  final int delayMs;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    const bar = FractionallySizedBox(widthFactor: 0.46, child: SkeletonBox(height: 18, radius: 8));
    final label = Text(name, style: TextStyle(fontSize: 17, height: 1.4, fontWeight: FontWeight.w700, color: c.sub));
    return SizedBox(
      height: 24,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: named ? 1 : 0),
        duration: Duration(milliseconds: 240 + delayMs),
        curve: Interval(delayMs / (240 + delayMs), 1, curve: Curves.easeOutCubic),
        builder: (_, t, _) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            if (t < 1) Opacity(opacity: (1 - t * 2).clamp(0.0, 1.0), child: bar),
            if (t > 0) Opacity(opacity: (t * 2 - 1).clamp(0.0, 1.0), child: label),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 리포트 ─────────────────────────

/// 한 번 재생되는 움직임의 진행값(0~1). [started] 전에는 0, 애니메이션 줄이기면 바로 1(마지막 모습).
/// 곡선은 easeOutCubic. 투명도·이동·크기·색만 바꾸는 데 쓴다.
class _Timed extends StatelessWidget {
  const _Timed({
    required this.delay,
    required this.duration,
    required this.started,
    required this.builder,
    this.curve = Curves.easeOutCubic,
    this.child,
  });

  final int delay;
  final int duration;
  final bool started;
  final Curve curve;
  final Widget Function(BuildContext context, double t, Widget? child) builder;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    if (_still(context)) return builder(context, 1, child);
    if (!started) return builder(context, 0, child);
    final total = delay + duration;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: curve),
      builder: builder,
      child: child,
    );
  }
}

/// 상세 분석 리포트 (명세 §11.2): 나와 이 공고 → 지원 자격 → 지원 전 할 일 → 필요한 역량. 서버 판정이 미충족이면 지원 자격이 맨 위.
/// 서버가 준 글을 그대로 보이고, 지원 자격을 앱이 다시 판정하지 않는다.
/// 날짜·고른 '해 본 것'·작은따옴표 인용은 형광펜으로, '지원 전 할 일' 줄은 눌러서 체크한다(report-reminder-spec §4·§5.1).
///
/// [reveal]이면(방금 받은 분석) 화면 이동이 끝난 뒤 칸이 차례로 떠오른다(motion-polish-spec §4). 받은 분석 보기·애니메이션 줄이기는 바로 다 보인다.
class AnalysisReportScreen extends StatefulWidget {
  const AnalysisReportScreen({
    super.key,
    required this.response,
    this.title,
    this.receivedAt,
    this.skippedExperience = false,
    this.eligibilityStatus,
    this.caseLineOf,
    this.repository,
    this.experienceNames = const [],
    this.reveal = false,
    this.source,
  });

  final AnalysisResponse response;

  /// 맨 아래 원문 버튼('원문에서 확인하기' 등). 지원 전 할 일을 읽고 바로 원문을 열 수 있게(11/30 팀장). 없으면 버튼이 없다
  final ({String label, VoidCallback onTap})? source;

  /// 저장한 공고(지원 건)면 '내 지원 · 상태 · 다음 할 일 · 남은 날' 한 줄. 리포트 카드와 같은 문구(D-052).
  /// 체크로 상태가 바뀌면 다시 읽도록 함수로 받는다.
  final String? Function()? caseLineOf;

  /// 첫 체크에서 저장하는 데 쓴다. 없으면 이미 지원 건인 공고만 체크할 수 있다.
  final NoticeRepository? repository;

  /// 이번 요청에서 학생이 고른 '해 본 것' 이름(앱이 아는 칩 이름). 형광펜 대상. 받은 분석을 다시 열면 비어 있다.
  final List<String> experienceNames;

  /// 서버가 계산한 지원 자격 판정(met / not_met / needs_check). 추천 목록에서 들어온 공고만 있다.
  /// not_met일 때만 '지원 자격' 칸을 맨 위로 올린다. 리포트 글(LLM 문장)을 보고 순서를 정하지 않는다.
  final String? eligibilityStatus;

  /// 공고 제목. 모르면 null
  final String? title;

  /// 받은 시각(크레딧 내역에서 찾음). 저장본이면 보이고, 모르면 시각 없이 '받은 분석'만 보인다.
  final DateTime? receivedAt;

  /// '해 본 것'을 고르지 않고 분석했을 때만 맨 위에 안내한다 (명세 §5.2)
  final bool skippedExperience;

  /// 방금 받은 분석이라 칸이 차례로 떠오르게 할지
  final bool reveal;

  @override
  State<AnalysisReportScreen> createState() => _AnalysisReportScreenState();
}

class _AnalysisReportScreenState extends State<AnalysisReportScreen> {
  /// 화면 이동이 끝나 칸이 떠오르기 시작해도 되는지
  bool _started = false;
  Animation<double>? _routeAnimation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.reveal || _started || _routeAnimation != null) return;
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null || animation.isCompleted) {
      _started = true;
      return;
    }
    _routeAnimation = animation..addStatusListener(_onRouteStatus);
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    if (mounted) setState(() => _started = true);
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    super.dispose();
  }

  bool _busy = false;

  String get _noticeId => widget.response.noticeId;

  @override
  void initState() {
    super.initState();
    // 이미 지원 건인 공고면 할 일 줄을 기기에 적어 둬 저장함·달력·브리핑이 '남은 할 일'을 센다
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ApplicationCaseScope.read(context)?.recordTodoLines(_noticeId, reportLines(widget.response.report.todo));
    });
  }

  /// 할 일 줄을 눌렀을 때. 체크하는 첫 순간 지원 건이 아니면 저장하고, 저장 상태면 '준비 중'으로 올린다(§5.1).
  /// 신청함·이번엔 안 함이면 체크만 하고 상태는 그대로 둔다.
  Future<void> _toggle(String line) async {
    final cases = ApplicationCaseScope.read(context);
    if (cases == null || _busy) return;
    _busy = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = _noticeId;
      final checking = !cases.isTodoChecked(id, line);
      var started = false;
      if (checking && cases[id] == null) {
        final repo = widget.repository;
        if (repo == null) return;
        try {
          await repo.saveNotice(id);
        } catch (e) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(keepAll(errorMessage(e)))));
          return;
        }
        if (cases[id] == null) await cases.recordSaved(id); // 지원 건을 따로 기록하지 않는 저장소
        started = true;
      }
      await cases.recordTodoLines(id, reportLines(widget.response.report.todo));
      await cases.toggleTodo(id, line);
      if (checking && cases[id]?.state == CaseState.saved) {
        await cases.startPreparing(id);
        started = true;
      }
      if (started) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(keepAll('준비 중으로 표시했습니다.'))));
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final response = widget.response;
    final title = widget.title;
    final r = response.report;
    final cases = ApplicationCaseScope.maybeOf(context); // 체크할 때마다 다시 그린다
    final caseLine = widget.caseLineOf?.call();
    final names = widget.experienceNames;
    final cards = <(String, String, _BodyStyle)>[
      (analysisReportSections[0], r.fit, _BodyStyle.bullets),
      (analysisReportSections[1], r.eligibility, _BodyStyle.bullets),
      (analysisReportSections[2], r.todo, _BodyStyle.todo),
      (analysisReportSections[3], r.skills, _BodyStyle.chips),
    ];
    // 기본 순서: 나와 이 공고 → 지원 자격 → 지원 전 할 일 → 필요한 역량 (명세 §11.2). 미충족이면 지원 자격이 맨 위
    if (widget.eligibilityStatus == 'not_met') cards.insert(0, cards.removeAt(1));
    // 칸은 150ms부터 110ms 간격으로 떠오른다. 맨 아래 안내는 마지막 칸과 함께
    int delayOf(int i) => 150 + i * 110;
    final reveal = widget.reveal;
    return Scaffold(
      appBar: GwTopBar(title: title),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
              child: Text(
                keepTitle(title),
                style: TextStyle(fontSize: 17, height: 1.45, fontWeight: FontWeight.w600, color: c.ink),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
            child: Text(
              response.fromCache
                  ? (widget.receivedAt == null ? '받은 분석' : '받은 분석 · ${shortDateTime(widget.receivedAt!)}')
                  : '내 기준 상세 분석',
              style: captionStyle(context),
            ),
          ),
          if (caseLine != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(color: c.summary, borderRadius: BorderRadius.circular(16)),
              child: Text(
                keepAll(caseLine),
                style: TextStyle(fontSize: 14, height: 1.5, fontWeight: FontWeight.w600, color: c.body),
              ),
            ),
          if (widget.skippedExperience)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(
                color: c.summary,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(22),
                  topRight: Radius.circular(22),
                  bottomRight: Radius.circular(22),
                  bottomLeft: Radius.circular(6),
                ),
              ),
              child: Text(
                keepAll('해 본 것 정보가 없어 공고의 요구 사항만 정리했습니다.'),
                style: TextStyle(fontSize: 15, height: 1.6, color: c.body),
              ),
            ),
          for (final (i, card) in cards.indexed)
            _ReportCard(
              title: card.$1,
              text: card.$2,
              style: card.$3,
              names: card.$3 == _BodyStyle.chips ? const [] : names,
              isChecked: card.$3 == _BodyStyle.todo && cases != null ? (line) => cases.isTodoChecked(_noticeId, line) : null,
              onCheck: card.$3 == _BodyStyle.todo && cases != null ? _toggle : null,
              reveal: reveal ? (delay: delayOf(i), started: _started) : null,
            ),
          Builder(
            builder: (context) {
              final note = Padding(
                padding: const EdgeInsets.fromLTRB(2, 4, 2, 0),
                child: Text(keepAll('AI가 공고와 내 정보로 정리한 내용입니다. 합격 가능성과는 관계없습니다.'), style: captionStyle(context)),
              );
              return reveal ? GwRise(delay: delayOf(cards.length - 1), started: _started, child: note) : note;
            },
          ),
          if (widget.source case final s?)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: FilledButton.icon(
                onPressed: s.onTap,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(s.label),
              ),
            ),
        ],
      ),
    );
  }
}

enum _BodyStyle { bullets, todo, chips }

final _bulletMark = RegExp(r'^[-•·*]\s+');

/// 문장 끝(…다. / …음. / …함.). 한 문단으로 온 예전 리포트를 줄로 나눌 때 쓴다
final _sentenceEnd = RegExp(r'(?<=[다음함임됨]\.)\s+(?=\S)');

/// 이보다 긴 줄은 문장 끝에서 나눈다 (서버 split_long_lines와 같은 기준)
const _longLine = 90;

/// 리포트 글 한 칸을 줄 단위로 나눈다. 앞의 글머리 기호는 떼고, 빈 줄은 버린다.
/// 서버가 나누기 전에 받은 저장본처럼 한 문단이 길면 문장 끝에서 나눈다.
List<String> reportLines(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty)
      for (final part in (line.trim().length > _longLine ? line.trim().split(_sentenceEnd) : [line.trim()]))
        if (part.trim().isNotEmpty) part.trim().replaceFirst(_bulletMark, ''),
];

/// 줄 앞 꼬리표('맞음:', '안 맞음:', '확인 필요:', '판정: …'). 서버 지시문(prompt.py)과 같은 낱말
final _lineTag = RegExp(r'^(맞음|안 맞음|확인 필요|미충족|불충족|충족|판정)\s*[:：]\s*');

/// 공고 자료로 역량을 알 수 없을 때 지침이 쓰는 문장(backend/agent/harness/detail_analysis.md)
const skillsUnknown = '요구 역량을 확인하기 어렵습니다';

/// (꼬리표, 나머지 글). 꼬리표가 없으면 (null, 줄 그대로)
(String?, String) splitLineTag(String line) {
  final m = _lineTag.firstMatch(line);
  if (m == null) return (null, line);
  return (m.group(1), line.substring(m.end));
}

/// 리포트 한 칸. [reveal]이 있으면 그 시각(ms)부터 떠오르고, 칸이 나온 뒤 할 일 네모가 차례로 반짝이고 역량 칩이 하나씩 커진다.
class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.title,
    required this.text,
    required this.style,
    this.names = const [],
    this.isChecked,
    this.onCheck,
    this.reveal,
  });

  final String title;
  final String text;
  final _BodyStyle style;
  final ({int delay, bool started})? reveal;

  /// 형광펜으로 칠할 '해 본 것' 이름. 역량 칩 칸은 칠하지 않는다.
  final List<String> names;

  /// 할 일 줄을 눌러 체크하는 카드에서만. 없으면 체크 칸은 구분 표시일 뿐이다.
  final bool Function(String line)? isChecked;
  final void Function(String line)? onCheck;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final lines = reportLines(text);
    final body = TextStyle(fontSize: 15, height: 1.7, color: c.body);
    final reveal = this.reveal;
    // 칸이 다 떠오른 뒤(600ms)부터 안쪽 움직임
    final inner = reveal == null ? 0 : reveal.delay + 600;
    final Widget content;
    // 역량은 한 줄이어도 칩. '확인하기 어렵습니다' 안내 문장은 일반 문장으로
    if (style == _BodyStyle.chips &&
        lines.isNotEmpty &&
        lines.every((l) => l.length <= 20 && !l.contains(skillsUnknown))) {
      content = Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, l) in lines.indexed)
            _revealed(
              reveal,
              delay: inner + i * 50,
              duration: 240,
              builder: (t, child) => Opacity(
                opacity: t,
                child: Transform.scale(scale: 0.9 + 0.1 * t, child: child),
              ),
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.chip, borderRadius: BorderRadius.circular(17)),
                child: Text(
                  l,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.onChip),
                ),
              ),
            ),
        ],
      );
    } else if (style == _BodyStyle.todo && onCheck != null && lines.isNotEmpty && !lines.every((l) => todoKey(l) == todoNone)) {
      // 눌러서 체크하는 할 일 줄. 고정 문장('할 일이 없습니다')에는 체크 칸이 없다
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in lines)
            _TodoLine(
              line: l,
              style: body,
              names: names,
              checked: isChecked?.call(l) ?? false,
              onTap: todoKey(l) == todoNone ? null : () => onCheck!(l),
            ),
        ],
      );
    } else if (lines.length <= 1) {
      content = _TaggedLine(line: lines.firstOrNull ?? '', style: body, names: names);
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, l) in lines.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (style == _BodyStyle.todo)
                    // 눌러서 체크하는 칸이 아니라 할 일을 구분하는 표시다. 떠오른 뒤 줄마다 테두리가 한 번 반짝인다(체크 표시는 그리지 않음).
                    ExcludeSemantics(
                      child: _revealed(
                        reveal,
                        delay: inner + i * 70,
                        duration: 500,
                        curve: Curves.linear,
                        builder: (t, _) => Container(
                          width: 22,
                          height: 22,
                          margin: const EdgeInsets.only(top: 3, right: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: Color.lerp(c.faint, c.accent, math.sin(math.pi * t))!,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    ExcludeSemantics(
                      child: Container(
                        width: 4,
                        height: 4,
                        margin: const EdgeInsets.only(top: 12, left: 4, right: 10),
                        decoration: BoxDecoration(color: c.muted, shape: BoxShape.circle),
                      ),
                    ),
                  Expanded(child: _TaggedLine(line: l, style: body, names: names)),
                ],
              ),
            ),
        ],
      );
    }
    final card = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: c.ink),
            ),
          ),
          const SizedBox(height: 12),
          content,
        ],
      ),
    );
    return reveal == null ? card : GwRise(delay: reveal.delay, started: reveal.started, child: card);
  }

  /// [reveal]이 없으면(받은 분석 보기) 움직임 없이 마지막 모습
  Widget _revealed(
    ({int delay, bool started})? reveal, {
    required int delay,
    required int duration,
    required Widget Function(double t, Widget? child) builder,
    Curve curve = Curves.easeOutCubic,
    Widget? child,
  }) {
    if (reveal == null) return builder(1, child);
    return _Timed(
      delay: delay,
      duration: duration,
      started: reveal.started,
      curve: curve,
      builder: (_, t, c) => builder(t, c),
      child: child,
    );
  }
}

/// 리포트 한 줄. '맞음:' 같은 꼬리표가 있으면 작은 색 꼬리표 + 나머지 글로 보인다.
/// 지원 자격 첫 줄은 '미충족: …'처럼 판정 낱말이 꼬리표가 된다. 예전 저장본의 '판정: …'과 '불충족'도 같은 꼬리표로 보인다(ui-style: 충족·미충족·확인 필요).
class _TaggedLine extends StatelessWidget {
  const _TaggedLine({required this.line, required this.style, this.names = const []});

  final String line;
  final TextStyle style;

  /// 형광펜으로 칠할 '해 본 것' 이름
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    var (tag, rest) = splitLineTag(line);
    if (tag == null) return _marked(line);
    if (tag == '판정') {
      // '판정: 확인 필요' → 꼬리표 '확인 필요', 뒤 글은 남은 말만
      final verdict = rest.trim();
      tag = verdict.startsWith('불충족') || verdict.startsWith('미충족')
          ? '미충족'
          : verdict.startsWith('충족')
          ? '충족'
          : '확인 필요';
      rest = verdict.replaceFirst(RegExp(r'^(불충족|미충족|충족|확인 필요)[.\s]*'), '');
    }
    if (tag == '불충족') tag = '미충족';
    final (bg, fg) = switch (tag) {
      '맞음' || '충족' => (c.chip, c.onChip),
      '안 맞음' || '미충족' => (c.urgentSoft, c.urgent),
      _ => (c.checkSoft, c.check),
    };
    final pill = Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(tag, style: TextStyle(fontSize: 13, height: 1.5, fontWeight: FontWeight.w700, color: fg)),
    );
    if (rest.trim().isEmpty) return Align(alignment: Alignment.centerLeft, child: pill);
    // 꼬리표는 칠하지 않고, 나머지 글에서만 찾는다
    final text = rest.trim();
    return Text.rich(
      TextSpan(children: [
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: pill),
        ...(markedSpans(text, style, names: names) ?? [TextSpan(text: keepAll(text))]),
      ]),
      style: style,
    );
  }

  Widget _marked(String text) {
    final spans = markedSpans(text, style, names: names);
    if (spans == null) return Text(keepAll(text), style: style);
    return Text.rich(TextSpan(children: spans), style: style);
  }
}

/// 눌러서 체크하는 '지원 전 할 일' 한 줄 (report-reminder-spec §5.1). 줄 전체가 누르는 영역(높이 48 이상)이다.
class _TodoLine extends StatelessWidget {
  const _TodoLine({
    required this.line,
    required this.style,
    required this.names,
    required this.checked,
    required this.onTap,
  });

  final String line;
  final TextStyle style;
  final List<String> names;
  final bool checked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final text = checked ? style.copyWith(color: c.muted) : style;
    return Semantics(
      container: true,
      checked: checked,
      onTap: onTap,
      label: splitLineTag(line).$2,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(top: 3, right: 10),
                  decoration: BoxDecoration(
                    color: checked ? c.point : null,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: checked ? c.point : c.faint, width: 1.5),
                  ),
                  child: checked ? Icon(Icons.check_rounded, size: 16, color: c.onPoint) : null,
                ),
                Expanded(child: _TaggedLine(line: line, style: text, names: names)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── 공고 상세의 버튼 ─────────────────────────

/// 공고 상세의 상세 분석 버튼 (명세 §11.1, §11.4). 세 상태:
/// 크레딧 있음 '내 기준으로 자세히 보기'(카드로 감쌈, motion-polish-spec §2) / 받은 분석 있음 '받은 분석 보기'(무료) / 크레딧 없음(흐리게).
/// 받은 분석은 크레딧과 상관없이 볼 수 있어 받은 분석이 먼저다.
///
/// 카드가 화면 세로 60% 이상 보이는 첫 순간에 한 번: 형광펜 → 칩 4개 떠오름 → 버튼 위로 빛 띠.
/// 보임 판정은 가까운 스크롤 영역의 위치를 보고 한다(새 패키지 없음). 애니메이션 줄이기면 처음부터 다 보이고 빛 띠는 없다.
class AnalysisAction extends StatefulWidget {
  const AnalysisAction({
    super.key,
    required this.loaded,
    required this.credits,
    required this.analysis,
    required this.receivedAt,
    required this.onStart,
    required this.onOpenResult,
    required this.onOpenCredits,
    this.wasPlayed,
    this.onPlayed,
  });

  /// 이 화면에서 카드 등장을 이미 재생했는지 묻는다(목록에서 멀리 스크롤해 위젯이 다시 만들어져도 반복하지 않는다)
  final bool Function()? wasPlayed;
  final VoidCallback? onPlayed;

  /// 크레딧·받은 분석을 처음 읽는 중이면 false
  final bool loaded;

  /// 읽지 못했으면 null (버튼은 쓸 수 있고, 잔액은 서버가 확인한다)
  final Credits? credits;
  final AnalysisResponse? analysis;
  final DateTime? receivedAt;
  final VoidCallback onStart;
  final VoidCallback onOpenResult;
  final VoidCallback onOpenCredits;

  @override
  State<AnalysisAction> createState() => _AnalysisActionState();
}

/// 카드 등장 시간표(ms, 장면 시간. 실제로는 [analysisSceneSpeed]배 빠르게 재생): 카드 올라옴 0~500 → '…' 500~1100 →
/// 제목 톡 1100~1550 → 형광펜 1800~2500 → 칩 4개 2400부터 600 간격(300씩, 체크 찍힘) → 마지막 칩 뒤 400 쉬고
/// 리포트 미리보기 2500 → 장면 끝(장면 시간 7400, 실제 3.7초) → 실제 150ms 쉬고 빛 띠 600ms.
const _riseAt = 0.0;
const _riseTime = 500.0;
const _typingAt = 500.0;
const _titleAt = 1100.0;
const _titleTime = 450.0;
const _markAt = 1800.0;
const _markTime = 700.0;
const _chipAt = 2400.0;
const _chipGap = 600.0;
const _chipTime = 300.0;

/// 칩이 다 나온 시각(마지막 칩 시작 + 300) 0.4초 뒤에 리포트 미리보기가 시작해 약 2.5초 동안 이어진다(장면 시간).
/// 장면은 미리보기가 끝나는 때 끝나고, 실제 0.15초 뒤 첫 빛 띠가 지나간다(합계 약 4.45초, 12/3 팀장: 약 8.8초는 느림).
const _previewAt = _chipAt + 3 * _chipGap + _chipTime + 400; // 4900
const _previewTime = 2500.0; // 할 일 두 번째 체크(2200 + 300)까지 끝나야 한다
const _sceneEnd = _previewAt + _previewTime; // 7400

/// 장면 재생 배율. 위 시간표(장면 시간)를 이 배만큼 빠르게 재생한다. 순서·간격 비율은 그대로다
const analysisSceneSpeed = 2.0;

/// 실제 재생 시간(ms). 장면 시간 7400 → 3700
final analysisScenePlayMs = (_sceneEnd / analysisSceneSpeed).round();
const _beamDelay = 150;

/// 빛 띠 한 번(ms). 배율과 따로 정한다(1100 → 600)
const analysisBeamMs = 600;

/// 빛 띠는 보이는 동안 7초마다 최대 3번 더
const _beamEvery = Duration(seconds: 7);
const _beamRepeats = 3;

class _AnalysisActionState extends State<AnalysisAction> with TickerProviderStateMixin {
  final _cardKey = GlobalKey();
  late final _play = AnimationController(vsync: this, duration: Duration(milliseconds: analysisScenePlayMs));
  late final _beam = AnimationController(vsync: this, duration: const Duration(milliseconds: analysisBeamMs));
  late bool _played = widget.wasPlayed?.call() ?? false;
  bool _checkQueued = false;
  bool _visible = false;
  bool _stopped = false;
  int _repeats = 0;
  Timer? _beamTimer;
  ScrollPosition? _position;

  /// 크레딧 있음 상태(카드가 보이는 상태)인가
  bool get _showsCard =>
      widget.loaded && widget.analysis == null && !(widget.credits != null && widget.credits!.balance < 1);

  @override
  void initState() {
    super.initState();
    if (_played) _play.value = 1; // 이미 보인 카드는 다 나온 모습으로(빛 띠는 되풀이하지 않음)
    _play.addStatusListener(_onPlayStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_queueCheck);
      _position = position?..addListener(_queueCheck);
    }
    _queueCheck();
  }

  @override
  void didUpdateWidget(AnalysisAction old) {
    super.didUpdateWidget(old);
    _queueCheck();
  }

  @override
  void dispose() {
    _beamTimer?.cancel();
    _position?.removeListener(_queueCheck);
    _play.dispose();
    _beam.dispose();
    super.dispose();
  }

  /// 레이아웃이 끝난 뒤 카드가 보이는지 본다. 처음 장면은 한 번만 재생하고, 그 뒤에는 빛 띠 되풀이를 위해서만 본다.
  void _queueCheck() {
    if (_checkQueued || !_showsCard || (_played && (_stopped || _repeats >= _beamRepeats))) return;
    _checkQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkQueued = false;
      _check();
    });
  }

  /// 카드가 화면 세로 60% 이상 보이는가
  bool _measureVisible() {
    final box = _cardKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return true;
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    final height = box.size.height;
    final visible = math.min(top + height, viewport.size.height) - math.max(top, 0);
    // 화면이 카드보다 낮으면 화면의 대부분이 카드로 차는 것으로 본다
    return visible >= math.min(height * 0.6, viewport.size.height * 0.9);
  }

  void _check() {
    if (!mounted || !_showsCard) return;
    _visible = _measureVisible();
    if (_played || !_visible) return;
    _played = true;
    widget.onPlayed?.call();
    if (!_still(context)) _play.forward(from: 0);
    setState(() {});
  }

  /// 칩까지 끝나면 0.4초 뒤 첫 빛 띠, 그 뒤 7초마다(보이는 동안만) 최대 3번 더
  void _onPlayStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_played || _still(context)) return;
    _beamTimer?.cancel();
    _beamTimer = Timer(const Duration(milliseconds: _beamDelay), () {
      if (!mounted || _stopped) return;
      _beam.forward(from: 0);
      _beamTimer = Timer.periodic(_beamEvery, (t) {
        if (!mounted || _stopped || _repeats >= _beamRepeats) {
          t.cancel();
          return;
        }
        _visible = _measureVisible(); // 화면 밖이면 이번 띠는 건너뛴다(카드가 보이는 동안만)
        if (!_visible) return;
        _repeats++;
        _beam.forward(from: 0);
      });
    });
  }

  /// 버튼을 누르면 빛 띠는 멈춘다.
  void _start() {
    _stopped = true;
    _beamTimer?.cancel();
    _beam.stop();
    widget.onStart();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final Widget child;
    var padding = const EdgeInsets.fromLTRB(24, 32, 24, 0);
    if (!widget.loaded) {
      child = const GwSkeleton(child: SkeletonBox(height: 56, radius: 28));
    } else if (widget.analysis != null) {
      child = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: widget.onOpenResult,
            style: FilledButton.styleFrom(backgroundColor: c.chip, foregroundColor: c.onChip),
            icon: const Icon(Icons.description_rounded, size: 22),
            label: const Text('받은 분석 보기'),
          ),
          const SizedBox(height: 8),
          Text(
            widget.receivedAt == null ? '무료' : '무료 · ${shortDateTime(widget.receivedAt!)}에 받음',
            textAlign: TextAlign.center,
            style: captionStyle(context),
          ),
        ],
      );
    } else if (widget.credits != null && widget.credits!.balance < 1) {
      child = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 눌러도 화면을 넘기지 않는다. 크레딧 페이지로 가는 작은 링크만 둔다.
          Opacity(
            opacity: 0.4,
            child: FilledButton.icon(
              onPressed: null,
              style: FilledButton.styleFrom(disabledBackgroundColor: c.cta, disabledForegroundColor: c.onCta),
              icon: const Icon(Icons.auto_awesome_rounded, size: 22),
              label: const Text('내 기준으로 자세히 보기'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            keepAll(GuestScope.of(context) ? '크레딧 없음 · 게스트는 충전 없음' : '크레딧 없음 · 내일 0시 1개 충전'),
            textAlign: TextAlign.center,
            style: captionStyle(context),
          ),
          Center(
            child: _LinkButton(label: '크레딧 보기', onPressed: widget.onOpenCredits),
          ),
        ],
      );
    } else {
      padding = const EdgeInsets.fromLTRB(16, 24, 16, 0);
      child = _card(context);
    }
    return Padding(padding: padding, child: child);
  }

  /// 크레딧 있음: 무엇을 받는지 안내와 함께 버튼을 카드로 감싼다. 카드 전체는 눌리지 않고 버튼만 눌린다.
  /// 시작 전에는 투명한 채 자리를 차지해 아래 내용이 밀리지 않는다.
  Widget _card(BuildContext context) {
    final c = context.gw;
    final credits = widget.credits;
    final still = _still(context);
    final titleStyle = TextStyle(
      fontSize: 19,
      height: 1.45,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
      color: c.ink,
    );
    // 카드 바탕은 리포트 화면 바탕(card)과 겹쳐 보이지 않아 cardSoft를 쓴다
    return AnimatedBuilder(
      animation: _play,
      builder: (context, _) {
        // still이면 처음부터 끝 모습, 시작 전이면 0
        final ms = still ? 1e9 : (_played ? _play.value * _sceneEnd : 0.0);
        final typing = gwTypingOpacity(ms - _typingAt);
        return gwRiseIn(
          gwSpan(ms, _riseAt, _riseTime),
          Container(
            key: _cardKey,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: c.cardSoft, borderRadius: BorderRadius.circular(22)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const GwBadge(small: true),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '내 정보로 다시 읽는 AI 분석',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.sub),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // 제목 자리: 먼저 '…' 입력 중 표시가 보이고, 이어서 제목이 꼬리 쪽에서 톡 튀어나온다
                Stack(
                  alignment: Alignment.bottomLeft,
                  children: [
                    gwPopIn(
                      gwSpan(ms, _titleAt, _titleTime),
                      Text.rich(
                        TextSpan(
                          style: titleStyle,
                          children: [
                            const TextSpan(text: '이 공고, '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              child: Marker(
                                '나에게 맞는지',
                                style: titleStyle,
                                progress: Curves.easeOutCubic.transform(gwSpan(ms, _markAt, _markTime)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (typing > 0)
                      Opacity(
                        opacity: typing,
                        child: GwTypingBubble(t: ms - _typingAt, color: c.neutral),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                // 칩 이름은 리포트 칸 이름과 같다(analysisReportSections). 0.6초 간격으로 하나씩, 나타나며 체크가 찍힌다
                // 아래 미리보기가 같은 칸 이름을 한 번에 읽어 주므로 칩은 화면 읽기에서 뺀다
                ExcludeSemantics(
                  child: Wrap(
                    key: const ValueKey('analysis-chips'),
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (i, name) in analysisReportSections.indexed)
                        _chip(c, name, gwSpan(ms, _chipAt + i * _chipGap, _chipTime)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _preview(c, still ? 1e9 : ms - _previewAt),
                const SizedBox(height: 16),
                Stack(
                  fit: StackFit.passthrough,
                  children: [
                    FilledButton.icon(
                      onPressed: _start,
                      icon: const Icon(Icons.auto_awesome_rounded, size: 22),
                      label: const Text('내 기준으로 자세히 보기'),
                    ),
                    if (!still) Positioned.fill(child: _beamLayer()),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(credits == null ? '1크레딧' : '1크레딧 ·', style: captionStyle(context)),
                    if (credits != null)
                      _LinkButton(label: '남은 ${credits.balance}개', onPressed: widget.onOpenCredits, chevron: false),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 받게 될 리포트 모양 미리보기. 글자·꼬리표 없이 막대·네모·알약 모양만 둔다(이 공고의 실제 결과로 오해되지 않게).
  /// [ms]는 미리보기가 시작된 뒤 지난 시간. 카드가 올라온 뒤(400) 줄마다 450 간격으로 칸 이름 → 막대 긋기,
  /// 할 일 줄은 막대 뒤 네모에 체크가 0.3초 간격으로 찍히고, 역량 줄은 알약이 80 간격으로 커진다.
  Widget _preview(GwColors c, double ms) {
    const nameW = 92.0;
    double rowAt(int i) => 400.0 + 450 * i;
    Widget name(int i) => Opacity(
      opacity: Curves.easeOut.transform(gwSpan(ms, rowAt(i), 200)),
      child: SizedBox(
        width: nameW,
        child: Text(
          analysisReportSections[i],
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.sub),
        ),
      ),
    );
    // 라이트는 흰 카드 위에서 neutral이 거의 안 보여 faint(테마의 한두 단계 진한 회색)를 쓰고, 다크는 neutral 그대로
    final barColor = Theme.of(context).brightness == Brightness.dark ? c.neutral : c.faint;
    // 막대 하나: 왼쪽에서 오른쪽으로 그어진다(400ms)
    Widget bar(double factor, double start) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: factor * Curves.easeOutCubic.transform(gwSpan(ms, start, 400)),
          child: Container(
            height: 8,
            decoration: BoxDecoration(color: barColor, borderRadius: BorderRadius.circular(4)),
          ),
        ),
      ),
    );
    // 할 일 네모: 테두리 네모에 체크가 찍힌다(로그인 소개 장면의 체크와 같음)
    Widget todo(double factor, double barStart, double checkAt) {
      final p = gwSpan(ms, checkAt, 300);
      return Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: Stack(
              fit: StackFit.expand, // 체크 네모가 빈 네모와 같은 자리·같은 크기로 겹친다
              children: [
                Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: c.faint, width: 1.5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                if (p > 0)
                  Opacity(
                    opacity: Curves.easeOut.transform(p),
                    child: Transform.scale(
                      scale: 0.4 + 0.6 * gwPop.transform(p),
                      child: Container(
                        decoration: BoxDecoration(color: c.point, borderRadius: BorderRadius.circular(4)),
                        child: Icon(Icons.check_rounded, size: 10, color: c.pointTick),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: bar(factor, barStart)),
        ],
      );
    }

    Widget pill(double w, int k) {
      final p = gwSpan(ms, rowAt(3) + 200 + 80.0 * k, 240);
      return Opacity(
        opacity: Curves.easeOut.transform(p),
        child: Transform.scale(
          scale: 0.9 + 0.1 * p,
          child: Container(
            width: w,
            height: 16,
            decoration: BoxDecoration(color: c.chip, borderRadius: BorderRadius.circular(8)),
          ),
        ),
      );
    }

    final rows = <Widget>[
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          name(0),
          Expanded(
            child: Column(children: [bar(0.7, rowAt(0) + 200), bar(0.5, rowAt(0) + 200)]),
          ),
        ],
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          name(1),
          Expanded(child: bar(0.6, rowAt(1) + 200)),
        ],
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          name(2),
          Expanded(
            child: Column(
              children: [
                todo(0.55, rowAt(2) + 200, rowAt(2) + 600),
                const SizedBox(height: 2),
                todo(0.4, rowAt(2) + 200, rowAt(2) + 900),
              ],
            ),
          ),
        ],
      ),
      Row(
        children: [
          name(3),
          Expanded(
            child: Wrap(spacing: 6, children: [pill(36, 0), pill(28, 1), pill(44, 2)]),
          ),
        ],
      ),
    ];
    final card = Container(
      key: const ValueKey('analysis-preview'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('받게 될 리포트 모양', style: TextStyle(fontSize: 12, color: c.muted)),
          const SizedBox(height: 10),
          for (final (i, row) in rows.indexed) ...[if (i > 0) const SizedBox(height: 10), row],
        ],
      ),
    );
    final p = gwSpan(ms, 0, 400);
    return Semantics(
      label: '받게 될 리포트 모양: ${analysisReportSections.join(', ')}',
      excludeSemantics: true,
      child: Opacity(
        opacity: Curves.easeOut.transform(p),
        child: Transform.translate(offset: Offset(0, 16 * (1 - Curves.easeOutCubic.transform(p))), child: card),
      ),
    );
  }

  /// 칩 하나. [p]는 나타남 진행도(0이면 투명). 왼쪽에 작은 체크가 로그인 소개 장면의 체크처럼 찍힌다.
  Widget _chip(GwColors c, String name, double p) {
    final check = Transform.scale(
      scale: 0.4 + 0.6 * gwPop.transform(p),
      child: Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(color: c.point, borderRadius: BorderRadius.circular(5)),
        child: Icon(Icons.check_rounded, size: 11, color: c.pointTick),
      ),
    );
    return Opacity(
      opacity: Curves.easeOut.transform(p),
      child: Transform.translate(
        offset: Offset(0, 8 * (1 - Curves.easeOutCubic.transform(p))),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: c.neutral, borderRadius: BorderRadius.circular(15)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 16, height: 16, child: p > 0 ? check : null),
              const SizedBox(width: 6),
              Text(name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.sub)),
            ],
          ),
        ),
      ),
    );
  }

  /// 버튼 위를 왼쪽에서 오른쪽으로 한 번 지나가는 빛 띠(폭 35%, 흰색 0→22%→0). 버튼 모양으로 자른다.
  Widget _beamLayer() {
    return AnimatedBuilder(
      animation: _beam,
      builder: (_, _) {
        if (!_beam.isAnimating) return const SizedBox.shrink();
        final p = Curves.easeOutCubic.transform(_beam.value);
        return IgnorePointer(
          child: ExcludeSemantics(
            child: ClipRRect(
              key: const ValueKey('analysis-beam'),
              borderRadius: BorderRadius.circular(28),
              child: LayoutBuilder(
                builder: (_, cons) {
                  final w = cons.maxWidth;
                  final band = w * 0.35;
                  return Stack(
                    children: [
                      Positioned(
                        left: -band + (w + band) * p,
                        width: band,
                        top: 0,
                        bottom: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.white.withValues(alpha: 0),
                                Colors.white.withValues(alpha: 0.22),
                                Colors.white.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 글자 링크 (accent). 누르는 영역은 48 이상
class _LinkButton extends StatelessWidget {
  const _LinkButton({required this.label, required this.onPressed, this.chevron = true});

  final String label;
  final VoidCallback onPressed;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: c.accent,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        textStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 14, fontWeight: FontWeight.w600),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: chevron ? null : const TextStyle(decoration: TextDecoration.underline)),
          if (chevron) const Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
    );
  }
}
