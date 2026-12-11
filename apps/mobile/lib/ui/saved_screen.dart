import 'dart:async';

import 'package:flutter/material.dart';

import '../data/application_case.dart';
import '../data/cached_repository.dart';
import '../data/models.dart';
import '../data/reminders.dart';
import '../data/repository.dart';
import '../data/shared_notices.dart';
import '../share/share_services.dart';
import 'briefing_data.dart';
import 'case_view.dart';
import 'common.dart';
import 'components.dart';
import 'first_tips.dart';
import 'format.dart';
import 'icons.dart';
import 'report_screen.dart';
import 'share_flow.dart';
import 'skeleton.dart';
import 'theme.dart';

/// 저장한 공고 (D-010). 마감 기준으로 묶고, 최신 공고 상태와 저장 이후 바뀐 마감을 함께 보인다 (SPEC §6).
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key, required this.repository, required this.openUrl, this.today, this.onBrowse, this.share});

  final NoticeRepository repository;
  final OpenUrl openUrl;
  final DateTime? today;

  /// 빈 화면의 '공고 둘러보기'
  final VoidCallback? onBrowse;

  /// 카톡 공고 넘기기(D-058). 없으면 진입·'카톡에서 넘긴 공고' 묶음이 보이지 않는다.
  final ShareServices? share;

  @override
  State<SavedScreen> createState() => SavedScreenState();
}

/// 저장 목록 아래 안내. 저장 목록 요약에는 출처가 없어 학교 공지·교외 공고 모두에 맞는 말을 쓴다.
const savedRefreshNote = '마감일과 모집 상태는 공고 원문을 다시 확인할 때마다 최신으로 갱신됩니다.';

/// 마감일 오름차순. 확정 마감이 없는 공고(선착순·미상)는 뒤로, 그 안에서는 저장 최신순.
List<SavedEntry> sortByDeadline(List<SavedEntry> entries) {
  final list = [...entries];
  list.sort((a, b) {
    final da = a.notice.applicationDeadline?.date;
    final db = b.notice.applicationDeadline?.date;
    if (da != null && db != null && da != db) return da.compareTo(db);
    if ((da == null) != (db == null)) return da == null ? 1 : -1;
    return b.saved.savedAt.compareTo(a.saved.savedAt);
  });
  return list;
}

/// 마감 기준 묶음. 순서대로 보인다. 끝난 지원 건(신청함·안 함·마감 지남·모집 끝남·삭제됨)은 맨 아래 [past].
enum SavedGroup {
  thisWeek('이번 주 마감'),
  nextWeek('다음 주 마감'),
  later('그 이후'),
  noDeadline('마감일 없음'),
  past('끝난 지원');

  const SavedGroup(this.title);

  final String title;
}

/// 저장한 공고의 지원 건 상태(D-052). 기록이 아직 없으면 '저장'으로 본다.
CaseState savedStateOf(SavedEntry e, ApplicationCase? kase, DateTime now) => effectiveState(
  kase ?? ApplicationCase(noticeId: e.notice.noticeId, state: CaseState.saved, changedAt: e.saved.savedAt),
  e.notice,
  now,
);

/// 끝난 지원 건은 '끝난 지원'. 나머지는 마감 기준으로 묶고, 주는 월요일에 시작한다.
SavedGroup savedGroupOf(SavedEntry e, DateTime today, {ApplicationCase? kase}) {
  final n = e.notice;
  if (isEnded(savedStateOf(e, kase, today))) return SavedGroup.past;
  final deadline = n.applicationDeadline;
  if (deadline == null) return SavedGroup.noDeadline;
  final day = DateTime(today.year, today.month, today.day);
  final weekStart = day.subtract(Duration(days: day.weekday - DateTime.monday));
  return switch (deadline.day.difference(weekStart).inDays ~/ 7) {
    0 => SavedGroup.thisWeek,
    1 => SavedGroup.nextWeek,
    _ => SavedGroup.later,
  };
}

/// 묶음별 목록. 빈 묶음은 넣지 않는다. 묶음 안은 마감일 순.
List<(SavedGroup, List<SavedEntry>)> groupSaved(
  List<SavedEntry> entries,
  DateTime today, {
  Map<String, ApplicationCase> cases = const {},
}) {
  final sorted = sortByDeadline(entries);
  return [
    for (final g in SavedGroup.values)
      if (sorted.where((e) => savedGroupOf(e, today, kase: cases[e.notice.noticeId]) == g).toList()
          case final list when list.isNotEmpty)
        (g, list),
  ];
}

/// 저장한 뒤 마감일이 바뀐 모집 중 공고 (브리핑과 같은 기준). 리포트를 열어 이미 본 변경은 빼다(D-052).
List<SavedEntry> deadlineChangedEntries(List<SavedEntry> entries, {Map<String, ApplicationCase> cases = const {}}) => [
  for (final e in sortByDeadline(entries))
    if (e.deadlineChanged && e.notice.lifecycleStatus == 'open' && !changeSeen(e, cases[e.notice.noticeId])) e,
];

/// 리포트를 열어 지금 마감을 이미 본 변경인가.
bool changeSeen(SavedEntry e, ApplicationCase? kase) =>
    kase != null && kase.seenDeadline == deadlineKey(e.notice.applicationDeadline);

class SavedScreenState extends State<SavedScreen> {
  List<SavedEntry>? _entries;
  Map<String, String> _categories = const {};
  Object? _error;

  /// 카톡에서 넘긴 공고 (D-058). 불러오지 못해도 저장 목록은 보인다.
  List<SharedNoticeItem> _shared = const [];

  /// 이 화면에서 저장을 끈 공고. 다시 켤 수 있게 다음 새로고침까지 목록에 남긴다.
  final Set<String> _unsaved = {};
  final Set<String> _busy = {};

  DateTime get _today => widget.today ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    reload();
  }

  /// 당겨서 새로 고침: 탭끼리 나눠 쓰는 응답도 버리고 서버에서 다시 받는다.
  Future<void> refresh() {
    forgetCached(widget.repository);
    return reload();
  }

  /// 탭을 다시 열거나 당겨서 새로고침할 때. 받는 동안 보이는 목록은 그대로 둔다.
  Future<void> reload() async {
    try {
      final entries = await widget.repository.listSaved();
      var categories = _categories;
      try {
        categories = await widget.repository.categoryNames();
      } catch (_) {
        // 분류 이름만 코드로 보인다.
      }
      var shared = _shared;
      // 웹에서 찾은 공고(D-095)는 카톡 넘기기 기능과 상관없이 불러온다
      final api = sharedApiOf(widget.repository);
      if (api != null) {
        try {
          shared = await api.listShared();
        } catch (_) {
          // 넘긴 공고만 못 받아도 저장 목록은 그대로 보인다
        }
      }
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _categories = categories;
        _shared = shared;
        _error = null;
        _unsaved.clear();
      });
    } catch (e) {
      if (!mounted) return;
      if (_entries != null) {
        showRefreshFailed(context, e); // 보이던 목록은 그대로 둔다
      } else {
        setState(() => _error = e);
      }
    }
  }

  void _say(ScaffoldMessengerState messenger, String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _toggle(SavedEntry e) async {
    final id = e.notice.noticeId;
    if (!_busy.add(id)) return;
    final messenger = ScaffoldMessenger.of(context);
    final wasSaved = !_unsaved.contains(id);
    setState(() => wasSaved ? _unsaved.add(id) : _unsaved.remove(id));
    try {
      if (wasSaved) {
        await widget.repository.deleteSaved(id);
      } else {
        await widget.repository.saveNotice(id);
      }
      _say(messenger, wasSaved ? '저장이 취소되었습니다.' : '공고가 저장되었습니다.');
    } catch (err) {
      if (mounted) setState(() => wasSaved ? _unsaved.remove(id) : _unsaved.add(id));
      _say(messenger, errorMessage(err));
    } finally {
      _busy.remove(id);
    }
  }

  /// 원문에서 삭제된 공고를 저장 목록에서 지운다 (delete_saved_notice).
  Future<void> _dismiss(SavedEntry e) async {
    final id = e.notice.noticeId;
    if (!_busy.add(id)) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.deleteSaved(id);
      if (mounted) setState(() => _entries = [...?_entries]..remove(e));
      _say(messenger, '목록에서 삭제되었습니다.');
    } catch (err) {
      _say(messenger, errorMessage(err));
    } finally {
      _busy.remove(id);
    }
  }

  Future<void> _open(SavedEntry e) async {
    await Navigator.of(context).push(
      gwRoute(
        context,
        (_) => ReportScreen(
          repository: widget.repository,
          noticeId: e.notice.noticeId,
          openUrl: widget.openUrl,
          today: widget.today,
        ),
      ),
    );
    reload();
  }

  Future<void> _paste() async {
    await runShareFlow(
      context,
      repository: widget.repository,
      openUrl: widget.openUrl,
      share: widget.share!,
      today: widget.today,
    );
    if (mounted) reload();
  }

  Future<void> _pickImage() async {
    await runShareImagePick(
      context,
      repository: widget.repository,
      openUrl: widget.openUrl,
      share: widget.share!,
      today: widget.today,
    );
    if (mounted) reload();
  }

  /// 머리줄 '카톡 공고 넘기기' 아이콘: 홈과 같은 바텀시트([캡처 고르기] [붙여넣기])
  Future<void> _openShareSheet() => showShareEntrySheet(context, onPickImage: _pickImage, onPaste: _paste);

  Future<void> _openShared(SharedNoticeItem item) async {
    await Navigator.of(context).push(
      gwRoute(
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
    // 본문 고치기로 항목이 바뀌었을 수 있다(D-091). 돌아오면 넘긴 공고 목록을 다시 읽는다
    if (mounted) unawaited(reload());
  }

  Future<void> _deleteShared(SharedNoticeItem item) async {
    final api = sharedApiOf(widget.repository);
    if (api == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final reminders = ReminderScope.read(context);
    try {
      await api.deleteShared(item.id);
      reminders?.refresh(); // 지운 공고의 마감 알림을 거둔다(D-084)
      if (mounted) setState(() => _shared = [..._shared]..removeWhere((e) => e.id == item.id));
      _say(messenger, item.fromWebSearch ? '저장한 공고가 삭제되었습니다.' : '넘긴 공고가 삭제되었습니다.');
    } catch (err) {
      _say(messenger, errorMessage(err));
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    if (entries == null) {
      if (_error != null) {
        return MessageView.error(
          _error!,
          onRetry: () {
            setState(() => _error = null);
            reload();
          },
        );
      }
      return const SavedSkeleton();
    }
    final c = context.gw;
    final store = ApplicationCaseScope.maybeOf(context);
    final cases = {for (final k in store?.all ?? const <ApplicationCase>[]) k.noticeId: k};
    final changed = deadlineChangedEntries(entries, cases: cases);
    final count = entries.where((e) => !_unsaved.contains(e.notice.noticeId)).length;
    final hasApi = sharedApiOf(widget.repository) != null;
    final canShare = widget.share != null && hasApi;
    // 웹에서 찾은 공고는 넘기기 기능과 상관없이, 카톡에서 넘긴 공고는 넘기기 기능이 있을 때만 보인다(D-095)
    final web = [for (final s in _shared) if (s.fromWebSearch) s]; // 목록은 넘긴 공고 API가 있을 때만 채워진다
    final kakao = canShare ? [for (final s in _shared) if (!s.fromWebSearch) s] : const <SharedNoticeItem>[];
    final shared = [...web, ...kakao];
    // 순서(ux-feedback-1201-spec §D, D-095): 머리(넘기기 아이콘) → 마감 바뀐 공고 → 저장한 공고 → 웹에서 찾은 공고 → 카톡에서 넘긴 공고
    return RefreshIndicator(
      onRefresh: refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // 저장 공고와 카톡에서 넘긴 공고를 따로 센다(11/30 팀장: '3개'가 화면의 5건과 어긋나 보임)
          SliverToBoxAdapter(
            child: ScreenHeader(
              '저장한 공고',
              trailing: shared.isEmpty
                  ? (entries.isEmpty ? null : '$count건')
                  : _countText(count, web.length, kakao.length),
              // 카톡 공고 넘기기는 홈처럼 머리줄 아이콘 하나(보조 동작, 2026-11-29 홈 팀장 결정을 저장함에도)
              action: canShare
                  ? IconButton(
                      key: const ValueKey('saved-share'),
                      tooltip: '카톡 공고 넘기기',
                      onPressed: _openShareSheet,
                      icon: Icon(Icons.ios_share_rounded, size: 22, color: c.sub),
                    )
                  : null,
            ),
          ),
          SliverToBoxAdapter(
            child: GwReveal(
              child: changed.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TipBubble(
                        title: '마감일이 바뀐 공고 ${changed.length}개',
                        detail: _changeDetail(changed),
                        onTap: () => _open(changed.first),
                      ),
                    ),
            ),
          ),
          if (entries.isEmpty && shared.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: MessageView(
                title: _emptyTitle,
                detail: _emptyDetail,
                action: widget.onBrowse == null ? null : (label: '공고 둘러보기', onPressed: widget.onBrowse!),
              ),
            )
          else
            // 저장 카드 자리: 넘긴 공고만 있으면(저장 목록이 비면) 같은 안내를 담은 흰 카드로 바뀐다. 바뀔 때 서로 흐려진다
            SliverToBoxAdapter(
              child: GwSwap(
                id: entries.isEmpty,
                child: entries.isEmpty
                    ? Container(
                        key: const ValueKey('saved-empty-card'),
                        margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                        decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _emptyTitle,
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink),
                            ),
                            const SizedBox(height: 6),
                            Text(keepAll(_emptyDetail), style: TextStyle(fontSize: 14, height: 1.5, color: c.sub)),
                            if (widget.onBrowse != null) ...[
                              const SizedBox(height: 14),
                              SoftButton(label: '공고 둘러보기', onPressed: widget.onBrowse!),
                            ],
                          ],
                        ),
                      )
                    // 위 '카톡에서 넘긴 공고' 묶음과 같은 흰 카드(11/30 팀장: 바닥까지 붙은 시트는 위아래 무게가 달라 보임)
                    : Container(
                        margin: EdgeInsets.fromLTRB(12, 12, 12, shared.isEmpty ? 32 : 0),
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                        decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GwKeyedFlex(
                              children: [
                                for (final (i, (group, list)) in groupSaved(entries, _today, cases: cases).indexed) ...[
                                  Padding(
                                    key: ValueKey('saved-group-${group.name}'),
                                    padding: EdgeInsets.only(top: i == 0 ? 0 : 18),
                                    child: Semantics(
                                      header: true,
                                      child: Text(
                                        group.title,
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.muted),
                                      ),
                                    ),
                                  ),
                                  for (final e in list)
                                    KeyedSubtree(
                                      key: ValueKey('saved-row-${e.notice.noticeId}'),
                                      child: _SavedRow(
                                        key: ValueKey(e.notice.noticeId),
                                        entry: e,
                                        group: group,
                                        view: caseView(
                                          e.notice,
                                          store == null ? null : cases[e.notice.noticeId],
                                          now: _today,
                                        ),
                                        todoLeft: todoLeftText(
                                          store,
                                          e.notice.noticeId,
                                          caseView(
                                            e.notice,
                                            store == null ? null : cases[e.notice.noticeId],
                                            now: _today,
                                          ),
                                        ),
                                        changeSeen: changeSeen(e, cases[e.notice.noticeId]),
                                        category: _categories[e.notice.category] ?? e.notice.category,
                                        today: _today,
                                        saved: !_unsaved.contains(e.notice.noticeId),
                                        onTap: e.notice.lifecycleStatus == 'removed' ? null : () => _open(e),
                                        onToggle: () => _toggle(e),
                                        onDismiss: () => _dismiss(e),
                                      ),
                                    ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 20),
                            // 저장 목록 요약에는 출처가 없어 학교·교외를 가르지 않고 둘 다 맞는 말로 (ux-feedback-1201-spec §D)
                            Text(keepAll(savedRefreshNote), style: captionStyle(context)),
                          ],
                        ),
                      ),
              ),
            ),
          SliverToBoxAdapter(
            child: GwReveal(
              child: shared.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 32),
                      child: Column(
                        children: [
                          SharedNoticesSection(
                            title: '웹에서 찾은 공고',
                            items: web,
                            onOpen: _openShared,
                            onDelete: _deleteShared,
                          ),
                          GwReveal(
                            child: kakao.isEmpty
                                ? null
                                : Column(
                                    children: [
                                      // '카톡에서 넘긴 공고' 묶음을 가리키는 첫 1회 말풍선(D-085). 웹 묶음 위에는 두지 않는다
                                      FirstTip(
                                        id: FirstTipId.savedShared,
                                        pointsUp: false,
                                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                                      ),
                                      SharedNoticesSection(items: kakao, onOpen: _openShared, onDelete: _deleteShared),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// 머리줄 건수(D-095). 0인 칸은 빼고 짧은 형('저장 N · 웹 K · 카톡 M')으로 통일한다
  static String _countText(int saved, int web, int kakao) {
    return [if (saved > 0) '저장 $saved', if (web > 0) '웹 $web', if (kakao > 0) '카톡 $kakao'].join(' · ');
  }

  static const _emptyTitle = '저장된 공고가 없습니다';
  static const _emptyDetail = '공고를 저장하면 여기에 모입니다.';

  String _changeDetail(List<SavedEntry> changed) {
    final first = changed.first;
    if (changed.length > 1) return '${first.notice.title} 외 ${changed.length - 1}개';
    final before = first.saved.savedDeadlineSnapshot;
    final now = first.notice.applicationDeadline;
    return '${first.notice.title} · ${before == null ? '마감일 없음' : shortDate(before)} → '
        '${now == null ? '마감일 없음' : shortDate(now)}';
  }
}

class _SavedRow extends StatelessWidget {
  const _SavedRow({
    super.key,
    required this.entry,
    required this.group,
    required this.view,
    required this.todoLeft,
    required this.changeSeen,
    required this.category,
    required this.today,
    required this.saved,
    required this.onTap,
    required this.onToggle,
    required this.onDismiss,
  });

  final SavedEntry entry;
  final SavedGroup group;

  /// 지원 건 문구(상태 이름·다음 할 일·남은 날). 모든 화면이 같은 문자열을 쓴다(D-052).
  final CaseView view;

  /// '남은 할 일 N개'. 없으면 null
  final String? todoLeft;

  /// 리포트를 열어 이미 본 마감 변경이면 '마감일 바뀜'을 그리지 않는다.
  final bool changeSeen;
  final String category;
  final DateTime today;
  final bool saved;
  final VoidCallback? onTap;
  final VoidCallback onToggle;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final n = entry.notice;
    final removed = n.lifecycleStatus == 'removed';
    final past = group == SavedGroup.past;
    final changed = entry.deadlineChanged && n.lifecycleStatus == 'open' && !changeSeen;
    final before = entry.saved.savedDeadlineSnapshot;
    final meta = TextStyle(fontSize: 13, height: 1.5, color: c.muted);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 34,
              child: _DateColumn(notice: n, group: group, today: today),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    keepTitle(n.title),
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      color: past ? c.muted : c.body,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (removed)
                    Text(
                      stateLabels[CaseState.removed]!, // 지원 건 문구와 같은 말(D-052)
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.urgent),
                    )
                  else
                    Text.rich(_meta(n, c), style: meta),
                  if (view.stateLabel != null && !removed) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Pill(
                          view.stateLabel!,
                          tone: caseStateTone(view.stateLabel!),
                        ),
                        if (view.next != null)
                          Text(keepAll(view.next!.text), style: TextStyle(fontSize: 13, height: 1.5, color: c.body)),
                        if (todoLeft != null)
                          Text(
                            todoLeft!,
                            style: TextStyle(fontSize: 13, height: 1.5, fontWeight: FontWeight.w600, color: c.accent),
                          ),
                      ],
                    ),
                  ],
                  if (changed) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Pill('마감일 바뀜'),
                        Text(before == null ? '저장 당시 마감일 없음' : '저장 당시 ${shortDate(before)}', style: meta),
                      ],
                    ),
                  ],
                  if (removed) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: onDismiss,
                      style: TextButton.styleFrom(
                        backgroundColor: c.neutral,
                        foregroundColor: c.sub,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      child: const Text('목록에서 지우기'),
                    ),
                  ],
                ],
              ),
            ),
            if (!removed)
              IconButton(
                tooltip: saved ? '저장 취소' : '저장',
                isSelected: saved,
                onPressed: onToggle,
                icon: GwIconSwap(
                  id: saved,
                  child: saved
                      ? GwIcon(GwGlyph.saved, filled: true, color: c.point)
                      : GwIcon(GwGlyph.saved, color: c.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 남은 날(지원 건 문구, 모든 화면 같음)을 앞에 굵게, 분류는 뒤에 흐리게.
  TextSpan _meta(NoticeSummary n, GwColors c) {
    final left = view.ended ? null : daysLeft(n, today);
    return TextSpan(
      children: [
        TextSpan(
          text: view.remaining,
          style: left == null
              ? null
              : TextStyle(fontWeight: FontWeight.w600, color: left <= urgentDays ? c.urgent : c.sub),
        ),
        // 분류 이름은 단어 중간에서 끊지 않는다(홈 메타 줄과 같은 방식)
        TextSpan(text: ' · ${keepTogether(category)}'),
      ],
    );
  }

}

/// 왼쪽 마감 날짜. 이번 주·다음 주는 요일, 그 밖은 달을 함께 보인다.
class _DateColumn extends StatelessWidget {
  const _DateColumn({required this.notice, required this.group, required this.today});

  final NoticeSummary notice;
  final SavedGroup group;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    if (notice.lifecycleStatus == 'removed') {
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(Icons.delete_outline_rounded, size: 20, color: c.faint),
      );
    }
    final deadline = notice.applicationDeadline;
    if (deadline == null) {
      return ExcludeSemantics(
        child: Text(
          '—',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19, height: 1.25, fontWeight: FontWeight.w700, color: c.faint),
        ),
      );
    }
    final left = daysLeft(notice, today);
    final color = group == SavedGroup.past ? c.muted : (left != null && left <= urgentDays ? c.urgent : c.accent);
    final week = group == SavedGroup.thisWeek || group == SavedGroup.nextWeek;
    return Column(
      children: [
        Text(
          '${deadline.day.day}',
          style: TextStyle(fontSize: 19, height: 1.25, fontWeight: FontWeight.w700, color: color),
        ),
        Text(
          week ? weekdayName(deadline.day) : '${deadline.day.month}월',
          style: TextStyle(fontSize: 12, color: c.muted),
        ),
      ],
    );
  }
}
