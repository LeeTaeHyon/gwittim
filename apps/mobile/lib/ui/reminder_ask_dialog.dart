import 'package:flutter/material.dart';

import 'format.dart' show keepAll;
import 'icons.dart';
import 'theme.dart';

/// 마감 알림 권한을 묻기 전 앱 안 안내 창 (D-061, ui-style §6 예외, 2026-12-01 팀장 결정 B안).
///
/// 처음 공고를 저장한 직후에만 뜨므로 제목은 저장 완료('공고가 저장되었습니다')이고, 그 아래에서 알림을 묻는다
/// ('나중에'를 골라도 저장이 끝난 것을 같은 창에서 알 수 있게, ux-feedback-1201-spec §B).
/// 확인 팝업(글자 버튼 둘)과 달리 알림 시점을 세 줄로 보이고 아래에 꽉 찬 '알림 받기'를 둔다.
/// '알림 받기'면 true, '나중에'나 바깥을 누르면 false. 시점 문구는 `reminders.dart`의 예약 규칙과 같아야 한다.
Future<bool> showReminderAskDialog(BuildContext context) async {
  final yes = await showDialog<bool>(context: context, builder: (_) => const ReminderAskDialog());
  return yes ?? false;
}

/// 시점 세 줄: (언제, 시각·조건). 처음 고른 때(reminders.dart의 defaultReminderTimings) 기준
const reminderAskTimings = [
  ('신청 시작일', '오전 9시'),
  ('마감 7일 전 · 3일 전', '오전 9시, 준비 중이고 할 일이 남은 공고만'),
  ('마감 2일 전 · 마감 당일', '오전 9시, 10시 전 마감이면 전날 저녁 8시'),
];

class ReminderAskDialog extends StatelessWidget {
  const ReminderAskDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Dialog(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: c.lime, shape: BoxShape.circle),
                  child: GwIcon(GwGlyph.saved, filled: true, size: 28, color: c.limeInk),
                ),
              ),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                child: Text(
                  '공고가 저장되었습니다',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, height: 1.35, color: c.ink),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '마감 알림을 받으시겠습니까?',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(color: c.cardSoft, borderRadius: BorderRadius.circular(16)),
                child: Column(
                  children: [
                    for (final (i, (label, detail)) in reminderAskTimings.indexed)
                      _TimingRow(label: label, detail: detail, divider: i > 0),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 14, 6, 16),
                child: Text(
                  keepAll('앱을 열지 않아도 알림으로 받습니다.\n내 정보에서 언제든 바꿀 수 있습니다.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, height: 1.5, color: c.muted),
                ),
              ),
              FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('알림 받기')),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                style: TextButton.styleFrom(
                  foregroundColor: c.muted,
                  minimumSize: const Size(0, 44),
                  textStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 15, fontWeight: FontWeight.w600),
                ),
                child: const Text('나중에'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimingRow extends StatelessWidget {
  const _TimingRow({required this.label, required this.detail, required this.divider});

  final String label;
  final String detail;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: divider ? Border(top: BorderSide(color: c.line)) : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: c.cta, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.4, color: c.ink)),
                const SizedBox(height: 1),
                Text(keepAll(detail), style: TextStyle(fontSize: 13, height: 1.4, color: c.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
