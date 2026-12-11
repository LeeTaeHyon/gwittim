import 'dart:async';

import 'package:flutter/material.dart';

import '../data/cached_repository.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../share/share_inbox.dart';
import 'briefing_data.dart';
import 'common.dart';
import 'components.dart';
import 'external_search_screen.dart';
import 'format.dart';
import 'home_sections.dart' show detailedReasonParts;
import 'home_widgets.dart' show PosterFill;
import 'icons.dart';
import 'notice_filters.dart';
import 'report_screen.dart';
import 'skeleton.dart';
import 'theme.dart';

/// 공고 탭: 홈의 '나에게 맞는 공고' 전체 목록 (2026-10-25 팀장 결정 Q1 B). 순서는 서버가 정한 추천순 그대로다.
///
/// 제목 아래에 검색·분류 칩 줄을 늘 둔다 (D-026). 끌어내리면 새로 고침만 한다.
/// 검색어·분류를 고르면 서버가 추천 후보 전체에서 찾는다 (받아 둔 50건 안이 아니라).
/// '필터' 칩은 지원 조건·마감·출처 필터와 마감 임박순 정렬을 연다 (D-077). 서버가 보낸 목록 안에서만 거르고 늘어놓는다.
class NoticesScreen extends StatefulWidget {
  const NoticesScreen({super.key, required this.repository, required this.openUrl, this.today, this.shareConsent});

  final NoticeRepository repository;
  final OpenUrl openUrl;
  final DateTime? today;

  /// 넘긴 공고 동의 기록. 학교 밖 찾기 결과를 넘긴 공고로 저장할 때 쓴다(없으면 저장 버튼 없음)
  final ShareConsentStore? shareConsent;

  @override
  State<NoticesScreen> createState() => NoticesScreenState();
}

class NoticesScreenState extends State<NoticesScreen> {
  RecommendationList? _list;
  Map<String, String> _categories = const {};

  /// 학교를 고르지 않았으면 교외 공고만 온다 (rank-0.8). 안내 한 줄을 보인다
  bool _noSchool = false;
  Object? _error;

  /// 검색 결과. 검색어·분류가 없으면 null이고 [_list]를 보인다.
  RecommendationList? _results;
  String _query = '';
  String? _category;
  bool _searching = false;
  int _searchSeq = 0;
  Timer? _debounce;
  final _queryField = TextEditingController();
  final _queryFocus = FocusNode();

  /// 칩 줄 자리에 검색 칸을 연 상태
  bool _typing = false;

  /// 받은 목록 안에서 거르는 필터와 정렬 (서버 요청과 별개)
  NoticeFilters _filters = const NoticeFilters();

  /// 공고 상세에서 얻은 포스터 주소와 구체적인 추천 이유('공고id:버전' → 값). 카드가 화면에 만들어진 뒤 부탁한다(홈과 같은 방식).
  final _posters = <String, String>{};
  final _reasons = <String, ({String name, String spoken})>{};
  final _detailAsked = <String>{};
  UserProfile? _profile;
  Future<Map<String, Map<String, String>>>? _names;

  static String _detailKey(NoticeSummary n) => '${n.noticeId}:${n.noticeVersion}';

  Future<Map<String, Map<String, String>>> _loadNames() async => {
    for (final d in const ['interests', 'roles', 'majors'])
      d: {for (final i in await widget.repository.dictionary(d)) i.id: i.name},
  };

  /// 포스터와 실제로 겹친 추천 이유(카드에는 'AI·데이터', 화면 읽기에는 '관심 분야 AI·데이터').
  /// 이유를 못 만들면 카드 첫 줄은 분류만 (11/30 팀장: 모든 카드에 같은 '관심 분야 연관 공고'가 반복되면
  /// 데이터를 그대로 띄운 것처럼 보임).
  Future<void> _needDetail(RecommendationEntry e, {required bool personalized}) async {
    final n = e.notice;
    final key = _detailKey(n);
    if (!_detailAsked.add(key)) return;
    try {
      final (url, reason) = await (() async {
        final notice = await widget.repository.getNotice(n.noticeId);
        if (notice == null || notice.summary.noticeVersion != n.noticeVersion) return (null, null);
        ({String name, String spoken})? reason;
        if (personalized) {
          try {
            reason = detailedReasonParts(e.recommendation, notice, _profile, await (_names ??= _loadNames()));
          } catch (_) {
            _names = null; // 사전을 못 받았으면 이유 없이 포스터만
          }
        }
        return (notice.posterUrl, reason);
      })().timeout(const Duration(seconds: 5));
      if (!mounted || (url == null && reason == null)) return;
      setState(() {
        if (url != null) _posters[key] = url;
        if (reason != null) _reasons[key] = reason;
      });
    } catch (_) {
      // 못 받으면 글만. 당겨서 새로 고치면 다시 부탁한다
    }
  }

  DateTime get _today => widget.today ?? DateTime.now();
  bool get _filtering => _query.trim().isNotEmpty || _category != null;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _queryField.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  /// 당겨서 새로 고침: 탭끼리 나눠 쓰는 응답도 버리고 서버에서 다시 받는다.
  Future<void> refresh() {
    forgetCached(widget.repository);
    _detailAsked.clear();
    return reload();
  }

  /// 프로필을 저장하거나 당겨서 새로고침할 때. 받는 동안 보이는 목록은 그대로 둔다.
  Future<void> reload() async {
    try {
      final list = await widget.repository.listRecommendations();
      var categories = _categories;
      try {
        categories = await widget.repository.categoryNames();
      } catch (_) {
        // 분류 이름만 코드로 보인다.
      }
      var noSchool = _noSchool;
      var profile = _profile;
      try {
        profile = await widget.repository.getProfile();
        noSchool = profile?.universityId == null;
      } catch (_) {
        // 안내 한 줄만 이전 상태로 둔다.
      }
      if (!mounted) return;
      setState(() {
        _list = list;
        _categories = categories;
        _noSchool = noSchool;
        _profile = profile;
        _error = null;
      });
      if (_filtering) await _search();
    } catch (e) {
      if (!mounted) return;
      if (_list != null) {
        showRefreshFailed(context, e);
      } else {
        setState(() => _error = e);
      }
    }
  }

  void _onQueryChanged(String value) {
    _query = value;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _search);
    setState(() {});
  }

  void _openSearch() {
    setState(() => _typing = true);
    _queryFocus.requestFocus();
  }

  void _closeSearch() {
    _queryField.clear();
    _queryFocus.unfocus();
    setState(() {
      _typing = false;
      _query = '';
    });
    _search();
  }

  void _onCategory(String? code) {
    if (code == _category) return;
    setState(() => _category = code);
    _search();
  }

  Future<void> _search() async {
    _debounce?.cancel();
    final seq = ++_searchSeq;
    if (!_filtering) {
      setState(() {
        _results = null;
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    try {
      final results = await widget.repository.searchNotices(query: _query, category: _category);
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = results;
        _searching = false;
      });
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() => _searching = false);
      showRefreshFailed(context, e);
    }
  }

  Future<void> _openFilters(bool personalized) async {
    final picked = await showNoticeFilterDialog(context, current: _filters, personalized: personalized);
    if (picked != null && mounted) setState(() => _filters = picked);
  }

  void _resetFilters() => setState(() => _filters = const NoticeFilters());

  Future<void> _open(RecommendationEntry e) async {
    await Navigator.of(context).push(
      gwRoute(
        context,
        (_) => ReportScreen(
          repository: widget.repository,
          noticeId: e.notice.noticeId,
          recommendation: e.recommendation,
          openUrl: widget.openUrl,
          today: widget.today,
        ),
      ),
    );
    reload();
  }

  Future<void> _openExternalSearch() async {
    await Navigator.of(context).push(
      gwRoute(
        context,
        (_) => ExternalSearchScreen(
          repository: widget.repository,
          openUrl: widget.openUrl,
          shareConsent: widget.shareConsent,
          today: widget.today,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    if (list == null) {
      if (_error != null) {
        return MessageView.error(
          _error!,
          onRetry: () {
            setState(() => _error = null);
            reload();
          },
        );
      }
      return const ListSkeleton(header: true);
    }
    // 검색 결과를 받기 전에는 예전 목록을 그대로 두지 않고 비운다 (다른 조건의 공고가 섞여 보이지 않게).
    final received = !_filtering ? list.items : (_results?.items ?? const <RecommendationEntry>[]);
    final items = _filters.apply(received, _today);
    final narrowed = _filtering || _filters.narrows;
    // 받은 공고를 필터가 다 걸렀는가 (서버 검색 결과가 빈 것과 안내가 다르다)
    final filteredOut = _filters.narrows && received.isNotEmpty;
    return RefreshIndicator(
      onRefresh: refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: ScreenHeader(
              list.personalized ? '나에게 맞는 공고' : '최신 공고',
              trailing: _filtering && _searching
                  ? '찾는 중'
                  : (narrowed ? '${items.length}건' : sortName(_filters.sort, personalized: list.personalized)),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              // 칩 줄 ↔ 검색 칸: 새것만 흐려지며 나타난다
              child: GwFade(
                id: _typing,
                child: _typing
                    ? _SearchRow(
                        controller: _queryField,
                        focus: _queryFocus,
                        onChanged: _onQueryChanged,
                        onSubmitted: (_) => _search(),
                        onClose: _closeSearch,
                      )
                    : _ChipRow(
                        // 행정 공지는 추천에 나오지 않는다
                        categories: {
                          for (final MapEntry(:key, :value) in _categories.entries)
                            if (key != 'admin_notice') key: value,
                        },
                        selected: _category,
                        query: _query,
                        filters: _filters,
                        onSearch: _openSearch,
                        onFilters: () => _openFilters(list.personalized),
                        onSelect: _onCategory,
                      ),
              ),
            ),
          ),
          if (_noSchool)
            const SliverToBoxAdapter(
              child: Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: SchoolHint()),
            ),
          // 공고를 찾는 곳이라 학교 밖 찾기 입구를 칩 줄 바로 아래에 둔다 (D-049).
          // 검색 결과가 없을 때는 빈 화면 버튼으로 같은 곳에 간다.
          // 검색 칸을 열고 닫거나 결과가 비면 띠가 접히고 펼쳐지며 목록이 따라 움직인다
          SliverToBoxAdapter(
            child: GwReveal(
              child: !_typing && !(items.isEmpty && _filtering && !_searching && !filteredOut)
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: _ExternalSearchEntry(onTap: _openExternalSearch),
                    )
                  : null,
            ),
          ),
          // 검색 조건·필터가 바뀌어 새 결과가 오면 새 목록만 흐려지며 나타난다(나가는 목록은 바로 감춘다)
          _SliverFade(id: (_filtering, identityHashCode(_results), _filters), sliver: _body(list, items, filteredOut)),
        ],
      ),
    );
  }

  Widget _body(RecommendationList list, List<RecommendationEntry> items, bool filteredOut) {
    return SliverMainAxisGroup(
      slivers: [
        if (items.isEmpty && !_searching)
          SliverFillRemaining(
            hasScrollBody: false,
            // 받은 공고가 있는데 필터로 다 걸렀으면 필터 안내, 서버 검색 결과가 비었으면 검색 안내
            child: filteredOut
                ? MessageView(
                    title: '조건에 맞는 공고가 없습니다',
                    detail: '다른 필터를 고르거나 필터를 초기화해 주세요.',
                    action: (label: '필터 초기화', onPressed: _resetFilters),
                  )
                : _filtering
                ? MessageView(
                    title: '찾는 공고가 없습니다',
                    detail: '다른 검색어나 분류로 찾거나, 학교 밖 공모전·대외활동을 찾아 보세요.',
                    action: (label: '학교 밖 기회 찾기', onPressed: _openExternalSearch),
                  )
                : const MessageView(title: '표시할 공고가 없습니다', detail: '학교 공지를 다시 확인하면 여기에 표시됩니다.'),
          )
        else
          // 카드 상자 대신 흰 바탕 위 줄 + 1px 구분선(D-082, SEED list-item·divider): 상자 테두리가 같은 무게로
          // 늘어서지 않아 제목·마감이 먼저 읽힌다
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 32),
            sliver: SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (context, _) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ColoredBox(color: context.gw.line, child: const SizedBox(height: 1)),
              ),
              itemBuilder: (context, i) {
                final e = items[i];
                return NoticeCard(
                  entry: e,
                  category: _categories[e.notice.category] ?? e.notice.category,
                  today: _today,
                  onTap: () => _open(e),
                  poster: _posters[_detailKey(e.notice)],
                  reason: _reasons[_detailKey(e.notice)]?.name,
                  reasonSpoken: _reasons[_detailKey(e.notice)]?.spoken,
                  onNeedPoster: () => _needDetail(e, personalized: list.personalized),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// 새 [id]가 오면 [sliver]를 바로 바꾸고 220ms 동안 흐려진 데서 나타나게 하는 슬리버. 처음 그릴 때와
/// 애니메이션 줄이기 설정에서는 움직이지 않는다.
class _SliverFade extends StatefulWidget {
  const _SliverFade({required this.id, required this.sliver});

  final Object id;
  final Widget sliver;

  @override
  State<_SliverFade> createState() => _SliverFadeState();
}

class _SliverFadeState extends State<_SliverFade> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: GwMotion.swap, value: 1);
  late final CurvedAnimation _opacity = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void didUpdateWidget(_SliverFade old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _c.value = 1;
    } else {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SliverFadeTransition(opacity: _opacity, sliver: widget.sliver);
}

/// 공고 탭 칩 줄 아래 한 줄 입구: 학교 밖 공모전·대외활동을 AI 웹 검색으로 찾는다 (D-047, D-049).
class _ExternalSearchEntry extends StatelessWidget {
  const _ExternalSearchEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    // 얇은 띠(D-082, SEED page-banner neutral weak): 카드 높이 60 → 48, 공고가 그만큼 위로 온다
    return Material(
      color: c.cardSoft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
            child: Row(
              children: [
                // 라임 원 + 남색 아이콘(11/30 팀장: 공고 탭에 브랜드 색 한 곳)
                ExcludeSemantics(
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(color: c.lime, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Icon(Icons.travel_explore_rounded, size: 16, color: c.limeInk),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '학교 밖 기회 찾기',
                          style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
                        ),
                        TextSpan(
                          text: '  ${keepTogether('AI 웹 검색')}',
                          style: TextStyle(fontSize: 13, color: c.muted),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 18, color: c.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 카드 모양 칩 (D-026): 둥근 사각형(반지름 12, 높이 40). 고르면 `cta` 면 + `onCta` 글자.
/// [tool]이면 누르면 창이 열리는 도구(검색·필터): 면 없이 테두리만, 켜지면 `cta` 테두리·글자(D-082, SEED chip
/// solid/outline 구분). 채워진 칩은 늘 하나 = 지금 보는 분류. [label]이 없으면 아이콘만(정사각, [semantic]을 읽음)
class _CardChip extends StatelessWidget {
  const _CardChip({this.label, required this.on, required this.onTap, this.icon, this.tool = false, this.semantic});

  final String? label;
  final bool on;
  final VoidCallback onTap;
  final IconData? icon;
  final bool tool;
  final String? semantic;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final text = label;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: on,
        label: text == null ? semantic : null,
        // 켜고 끌 때 면·테두리·글자 색이 220ms에 바뀐다(처음 그릴 때는 그대로)
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: on ? 1 : 0),
          duration: GwMotion.of(context, GwMotion.color),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) {
            final color = Color.lerp(c.body, tool ? c.cta : c.onCta, t)!;
            final shape = RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: tool ? BorderSide(color: Color.lerp(c.line, c.cta, t)!, width: 1 + 0.5 * t) : BorderSide.none,
            );
            return Material(
              // 흰 바탕 위라 고르지 않은 분류 칩은 `chip` 면, 도구 칩은 면 없음
              color: tool ? Colors.transparent : Color.lerp(c.chip, c.cta, t),
              shape: shape,
              animationDuration: Duration.zero,
              child: InkWell(
                customBorder: shape,
                onTap: onTap,
                child: text == null
                    ? SizedBox(width: 40, child: Icon(icon, size: 20, color: color))
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (icon != null) ...[Icon(icon, size: 18, color: color), const SizedBox(width: 6)],
                            // 글이 바뀌면('필터' → '필터 2', 검색어) 서로 흐려지며 칩 폭이 따라 바뀐다
                            GwSwap(
                              id: text,
                              alignment: Alignment.center,
                              child: Text(
                                text,
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 제목 아래 칩 줄: 검색 + 필터 + 전체 + 분류. 옆으로 넘긴다.
class _ChipRow extends StatelessWidget {
  const _ChipRow({
    required this.categories,
    required this.selected,
    required this.query,
    required this.filters,
    required this.onSearch,
    required this.onFilters,
    required this.onSelect,
  });

  final Map<String, String> categories;
  final String? selected;
  final String query;
  final NoticeFilters filters;
  final VoidCallback onSearch;
  final VoidCallback onFilters;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          // 도구(검색·필터)는 테두리 칩, 고르기(전체·분류)는 면 칩, 사이에 세로 구분선(D-082)
          // 검색은 검색어가 없으면 돋보기만: 분류 칩이 한 개쯤 더 보인다
          _CardChip(
            label: query.trim().isEmpty ? null : query.trim(),
            semantic: '검색',
            icon: Icons.search_rounded,
            on: query.trim().isNotEmpty,
            tool: true,
            onTap: onSearch,
          ),
          // 필터를 고르면 '필터 2'처럼 고른 수, 정렬만 바꾸면 정렬 이름을 보인다
          _CardChip(
            label: filters.narrows ? '필터 ${filters.count}' : (filters.sort == NoticeSort.deadline ? '마감 임박순' : '필터'),
            icon: Icons.tune_rounded,
            on: !filters.isDefault,
            tool: true,
            onTap: onFilters,
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: ColoredBox(color: context.gw.line, child: const SizedBox(width: 1, height: 20)),
            ),
          ),
          _CardChip(label: '전체', on: selected == null, onTap: () => onSelect(null)),
          for (final MapEntry(:key, :value) in categories.entries)
            _CardChip(label: value, on: selected == key, onTap: () => onSelect(key)),
        ],
      ),
    );
  }
}

/// 검색 칩을 누르면 칩 줄 자리에 뜨는 검색 칸. 닫으면 검색어를 지우고 칩 줄로 돌아간다.
class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 15, color: c.ink),
              decoration: InputDecoration(
                hintText: '공고 제목·내용 검색',
                hintStyle: TextStyle(fontSize: 15, color: c.muted),
                prefixIcon: Icon(Icons.search_rounded, size: 20, color: c.muted),
                filled: true,
                fillColor: c.card,
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
          TextButton(onPressed: onClose, child: const Text('닫기')),
        ],
      ),
    );
  }
}

/// 추천 공고 카드 (2026-11-01 단순화, 11/30 포스터 썸네일). 자세한 내용은 눌러서 리포트로 본다.
/// - 첫 줄: 분류(13 `muted`). 카카오톡 알림톡 공고는 말풍선 카드에 첫 줄 앞 말풍선 아이콘 (2026-11-03 팀장 요청)
/// - 제목 17/600
/// - 마감·조건 한 줄: 마감('오늘 마감'·'D-3'·'12월 28일 마감'·'마감일 없음', 7일 안이면 `urgent`) · 조건 상태
///   (충족 `onChip`, 확인 필요 `check`, 미충족 `urgent`. 리포트 체크리스트 배지와 같은 색 계열)
/// - 마지막 줄: 추천 이유(`accent`)만
/// - 포스터가 있으면 오른쪽에 80 썸네일(포스터 윗부분). 없거나 못 받으면 비우고 글이 폭 전체를 쓴다.
///   분류 아이콘·학교 로고로 채우지 않는다. 썸네일은 알아보는 용도이고 전체는 리포트에서 본다 (11/30 팀장)
class NoticeCard extends StatefulWidget {
  const NoticeCard({
    super.key,
    required this.entry,
    required this.category,
    required this.today,
    required this.onTap,
    this.poster,
    this.reason,
    this.reasonSpoken,
    this.onNeedPoster,
    this.showMeta = true,
  });

  final RecommendationEntry entry;
  final String category;
  final DateTime today;
  final VoidCallback onTap;

  /// 포스터 주소. 있으면 오른쪽 썸네일을 포스터 윗부분으로 채운다.
  final String? poster;

  /// 'AI·데이터'·'전자공학과 전공'처럼 실제로 겹친 추천 이유의 이름(공고 상세로 만듦). 있으면 첫 줄을 '분류 · 이름'으로,
  /// 없으면 분류만 쓴다(12/2, A.1: 이유 칸이 관심 분야 하나인 프로필에서 모든 카드에 반복됨).
  final String? reason;

  /// 화면 읽기용 이유('관심 분야 AI·데이터'). 없으면 [reason]을 그대로 읽는다.
  final String? reasonSpoken;

  /// 카드가 화면에 만들어진 뒤 공고 상세(포스터·이유)를 부탁한다.
  final VoidCallback? onNeedPoster;

  /// 셋째 줄(마감·조건)을 보인다. 시작 장면은 분류·제목 두 줄만 쓴다(intro-scene-1205-spec §2.2)
  final bool showMeta;

  @override
  State<NoticeCard> createState() => _NoticeCardState();
}

class _NoticeCardState extends State<NoticeCard> {
  /// 불러오지 못한 포스터 주소. 이 주소면 썸네일 자리를 없애고 글만 둔다.
  String? _failed;

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(NoticeCard old) {
    super.didUpdateWidget(old);
    // 새로 고침 뒤에도 다시 부탁한다(화면 쪽이 같은 공고를 두 번 받지 않게 거른다)
    if (widget.poster == null) _request();
  }

  void _request() {
    final ask = widget.onNeedPoster;
    if (ask == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.poster == null) ask();
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final today = widget.today;
    final n = entry.notice;
    final r = entry.recommendation;
    final c = context.gw;
    final left = daysLeft(n, today);
    final soon = left != null && left <= urgentDays;
    final status = r.eligibilityStatus;
    final reason = widget.reason ?? '';
    final deadline = n.applicationDeadline;
    final String when;
    if (deadline == null) {
      when = n.deadlineNote ?? '마감일 없음';
    } else if (left != null && left <= 14) {
      // 2주 안은 남은 날, 시각이 있으면 붙인다(요일은 리포트에 있음)
      final day = left == 0 ? '오늘' : 'D-$left';
      when = deadline.hasTime ? '$day ${deadline.time} 마감' : (left == 0 ? '오늘 마감' : day);
    } else {
      when = '${deadline.day.month}월 ${deadline.day.day}일 마감';
    }
    final (statusText, statusColor) = switch (status) {
      'met' => ('조건 충족', c.onChip),
      'not_met' => ('조건 미충족', c.urgent),
      _ => ('확인 필요', c.check),
    };
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              if (n.isKakao)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: GwIcon(GwGlyph.today, size: 16, color: c.muted, semanticLabel: '카카오톡 알림톡'),
                  ),
                ),
              TextSpan(text: widget.category),
              if (reason.isNotEmpty) ...[
                const TextSpan(text: ' · ', semanticsLabel: ', '),
                TextSpan(
                  text: reason,
                  semanticsLabel: widget.reasonSpoken ?? reason,
                  style: TextStyle(fontWeight: FontWeight.w500, color: c.sub),
                ),
              ],
            ],
          ),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.muted),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        // 제목은 2줄에서 자른다(11/30 팀장: 4줄까지 늘어나면 목록이 느슨해 보임). 전체는 리포트에서
        Text(
          keepTitle(n.title),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: c.ink, height: 1.4),
        ),
        if (widget.showMeta) ...[
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: when,
                  style: soon ? TextStyle(fontWeight: FontWeight.w700, color: c.urgent) : TextStyle(color: c.sub),
                ),
                const TextSpan(text: ' · '),
                TextSpan(
                  text: statusText,
                  style: TextStyle(fontWeight: FontWeight.w600, color: statusColor),
                ),
              ],
            ),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.muted),
          ),
        ],
      ],
    );
    final poster = widget.poster;
    final showThumb = poster != null && poster != _failed;
    // 상자 없는 줄(D-082, SEED list-item: 위아래 14·좌우 16, 누를 때만 면). 알림톡은 첫 줄 말풍선 아이콘으로 구분
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: body),
              if (showThumb) ...[
                const SizedBox(width: 12),
                Container(
                  width: 80,
                  height: 80,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: c.chip,
                    borderRadius: BorderRadius.circular(12),
                    // 흰 바탕에서 흰 포스터 가장자리가 녹지 않게 1px 테두리(SEED image-frame stroke)
                    border: Border.all(color: c.line),
                  ),
                  child: PosterFill(
                    url: poster,
                    width: 80,
                    onError: () {
                      if (mounted) setState(() => _failed = poster);
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 홈 목록 줄의 분류 아이콘 (채운 모양, `_rounded`). 색은 [GwColors.category]. 모르는 분류는 '기타'.
IconData categoryIcon(String id) => switch (id) {
  'contest' => Icons.emoji_events_rounded,
  'scholarship' => Icons.savings_rounded,
  'job' => Icons.work_rounded,
  'internship' => Icons.badge_rounded,
  'education_program' => Icons.menu_book_rounded,
  'extracurricular' => Icons.trending_up_rounded,
  'global' => Icons.flight_takeoff_rounded,
  'startup' => Icons.rocket_launch_rounded,
  'volunteer' => Icons.volunteer_activism_rounded,
  'event' => Icons.celebration_rounded,
  'academic' => Icons.school_rounded,
  'admin_notice' => Icons.campaign_rounded,
  _ => Icons.more_horiz_rounded,
};
