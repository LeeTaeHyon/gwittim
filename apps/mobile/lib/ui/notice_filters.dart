import 'package:flutter/material.dart';

import '../data/models.dart';
import 'briefing_data.dart' show urgentDays;
import 'components.dart';
import 'format.dart';
import 'home_widgets.dart' show schoolOf;
import 'theme.dart';

/// 공고 탭 정렬. 추천순(또는 최신순)은 서버가 보낸 순서 그대로, 마감 임박순은 그 목록을 마감일로만 다시 늘어놓는다.
/// 점수를 앱에서 계산하지 않는다(README: 추천은 서버가 계산하고 앱은 결과만 표시).
enum NoticeSort { server, deadline }

/// 지원 조건 필터. 서버 판정(eligibility_status) 그대로 거른다.
enum EligibilityFilter { all, met, needsCheck }

/// 마감 필터. 마감일 null은 '미상'이므로 '마감일 없음'으로만 묶고 날짜를 짐작하지 않는다.
enum DeadlineFilter { all, soon, dated, undated }

/// 출처 필터. 공고 요약에는 출처 id가 없어 원문 주소로 가린다([schoolOf]와 같은 규칙).
enum SourceFilter { all, school, kakao, external }

/// 공고 탭 필터·정렬 (D-077). 서버가 보낸 목록(추천 50건 또는 검색 결과) 안에서만 거르고 늘어놓는다.
@immutable
class NoticeFilters {
  const NoticeFilters({
    this.sort = NoticeSort.server,
    this.eligibility = EligibilityFilter.all,
    this.deadline = DeadlineFilter.all,
    this.source = SourceFilter.all,
  });

  final NoticeSort sort;
  final EligibilityFilter eligibility;
  final DeadlineFilter deadline;
  final SourceFilter source;

  /// 고른 필터 수 (정렬은 세지 않는다). 칩에 '필터 2'처럼 보인다.
  int get count => [
    eligibility != EligibilityFilter.all,
    deadline != DeadlineFilter.all,
    source != SourceFilter.all,
  ].where((on) => on).length;

  /// 목록을 줄이는가 (정렬만 바꾸면 줄지 않는다)
  bool get narrows => count > 0;

  bool get isDefault => !narrows && sort == NoticeSort.server;

  NoticeFilters copyWith({
    NoticeSort? sort,
    EligibilityFilter? eligibility,
    DeadlineFilter? deadline,
    SourceFilter? source,
  }) => NoticeFilters(
    sort: sort ?? this.sort,
    eligibility: eligibility ?? this.eligibility,
    deadline: deadline ?? this.deadline,
    source: source ?? this.source,
  );

  bool matches(RecommendationEntry e, DateTime today) {
    final n = e.notice;
    final status = e.recommendation.eligibilityStatus;
    final eligible = switch (eligibility) {
      EligibilityFilter.all => true,
      EligibilityFilter.met => status == 'met',
      // 카드와 같이 충족·미충족이 아니면 확인 필요로 본다
      EligibilityFilter.needsCheck => status != 'met' && status != 'not_met',
    };
    if (!eligible) return false;
    final dated = switch (deadline) {
      DeadlineFilter.all => true,
      DeadlineFilter.soon => (daysLeft(n, today) ?? urgentDays + 1) <= urgentDays,
      DeadlineFilter.dated => n.applicationDeadline != null,
      DeadlineFilter.undated => n.applicationDeadline == null,
    };
    if (!dated) return false;
    return switch (source) {
      SourceFilter.all => true,
      SourceFilter.kakao => n.isKakao,
      SourceFilter.school => !n.isKakao && schoolOf(n) != null,
      SourceFilter.external => schoolOf(n) == null,
    };
  }

  /// 거르고 늘어놓은 목록. 마감 임박순은 마감 날짜가 이른 것부터, 날짜가 같거나 마감일이 없으면 서버 순서 그대로다.
  /// 마감일 없는 공고는 뒤에 둔다. 시각은 비교하지 않는다(시각을 모르는 공고와 섞여 순서를 짐작하게 되므로).
  List<RecommendationEntry> apply(List<RecommendationEntry> items, DateTime today) {
    final kept = [for (final e in items) if (matches(e, today)) e];
    if (sort == NoticeSort.server) return kept;
    final indexed = kept.indexed.toList();
    indexed.sort((a, b) {
      final da = a.$2.notice.applicationDeadline?.day;
      final db = b.$2.notice.applicationDeadline?.day;
      final byDay = switch ((da, db)) {
        (null, null) => 0,
        (null, _) => 1,
        (_, null) => -1,
        (final x?, final y?) => x.compareTo(y),
      };
      return byDay != 0 ? byDay : a.$1.compareTo(b.$1);
    });
    return [for (final (_, e) in indexed) e];
  }

  @override
  bool operator ==(Object other) =>
      other is NoticeFilters &&
      other.sort == sort &&
      other.eligibility == eligibility &&
      other.deadline == deadline &&
      other.source == source;

  @override
  int get hashCode => Object.hash(sort, eligibility, deadline, source);
}

/// 서버 순서의 이름. 개인화 추천이면 '추천순', 최신 공고 탐색이면 '최신순'.
String serverSortName({required bool personalized}) => personalized ? '추천순' : '최신순';

String sortName(NoticeSort sort, {required bool personalized}) =>
    sort == NoticeSort.deadline ? '마감 임박순' : serverSortName(personalized: personalized);

/// 필터·정렬 팝업 (ui-style §6: 아래 창 대신 화면 가운데). 바꾼 값은 '적용'을 눌러야 반영된다.
/// 바깥·닫기는 바꾸지 않고 닫는다(null).
Future<NoticeFilters?> showNoticeFilterDialog(
  BuildContext context, {
  required NoticeFilters current,
  required bool personalized,
}) {
  final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
  return showGeneralDialog<NoticeFilters>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '닫기',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: still ? Duration.zero : const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => NoticeFilterDialog(current: current, personalized: personalized),
    transitionBuilder: (_, animation, _, child) {
      final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(scale: curved.drive(Tween(begin: 0.94, end: 1.0)), child: child),
      );
    },
  );
}

class NoticeFilterDialog extends StatefulWidget {
  const NoticeFilterDialog({super.key, required this.current, required this.personalized});

  final NoticeFilters current;
  final bool personalized;

  @override
  State<NoticeFilterDialog> createState() => _NoticeFilterDialogState();
}

class _NoticeFilterDialogState extends State<NoticeFilterDialog> {
  late NoticeFilters _f = widget.current;

  Widget _group<T>(String title, List<(T, String)> options, T selected, NoticeFilters Function(T) pick) {
    final c = context.gw;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.sub),
            ),
          ),
          const SizedBox(height: 6),
          AnswerChipWrap(
            children: [
              for (final (value, label) in options)
                AnswerChip(label: label, selected: value == selected, onTap: () => setState(() => _f = pick(value))),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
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
                      '필터·정렬',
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
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _group('정렬', [
                      (NoticeSort.server, serverSortName(personalized: widget.personalized)),
                      (NoticeSort.deadline, '마감 임박순'),
                    ], _f.sort, (v) => _f.copyWith(sort: v)),
                    _group('지원 조건', const [
                      (EligibilityFilter.all, '전체'),
                      (EligibilityFilter.met, '조건 충족'),
                      (EligibilityFilter.needsCheck, '확인 필요'),
                    ], _f.eligibility, (v) => _f.copyWith(eligibility: v)),
                    _group('마감', const [
                      (DeadlineFilter.all, '전체'),
                      (DeadlineFilter.soon, '7일 안 마감'),
                      (DeadlineFilter.dated, '마감일 있음'),
                      (DeadlineFilter.undated, '마감일 없음'),
                    ], _f.deadline, (v) => _f.copyWith(deadline: v)),
                    _group('출처', const [
                      (SourceFilter.all, '전체'),
                      (SourceFilter.school, '학교 공지'),
                      (SourceFilter.kakao, '카카오톡 알림톡'),
                      (SourceFilter.external, '학교 밖'),
                    ], _f.source, (v) => _f.copyWith(source: v)),
                    const SizedBox(height: 12),
                    Text(
                      keepAll('지금 목록 안에서만 거르고 순서를 바꿀 수 있습니다. 추천 점수는 바뀌지 않습니다.'),
                      style: TextStyle(fontSize: 13, height: 1.4, color: c.muted),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 20, 16),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _f.isDefault ? null : () => setState(() => _f = const NoticeFilters()),
                    style: TextButton.styleFrom(foregroundColor: c.sub),
                    child: const Text('초기화'),
                  ),
                  const Spacer(),
                  FilledButton(onPressed: () => Navigator.of(context).pop(_f), child: const Text('적용')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
