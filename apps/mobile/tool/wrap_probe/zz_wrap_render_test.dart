// ignore_for_file: invalid_use_of_visible_for_testing_member
// 안내 글 줄바꿈 전후 그림. 실제 글꼴로 그려 PNG로 남긴다(UICHECK_OUT 폴더, 없으면 건너뜀).
//   UICHECK_OUT=<폴더> flutter test --update-goldens tool/wrap_probe/zz_wrap_render_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gwittim/data/reminders.dart';
import 'package:gwittim/data/repository.dart';
import 'package:gwittim/main.dart';
import 'package:gwittim/ui/briefing_data.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/first_tips.dart';
import 'package:gwittim/ui/format.dart';
import 'package:gwittim/ui/profile_screen.dart';
import 'package:gwittim/ui/theme.dart';

import '../../test/reminders_test.dart' show FakeNotifier;

final out = Platform.environment['UICHECK_OUT'] ?? '';

Future<void> loadFonts() async {
  final manifest = json.decode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in manifest) {
    final loader = FontLoader(f['family'] as String);
    for (final a in f['fonts'] as List) {
      loader.addFont(rootBundle.load(a['asset'] as String));
    }
    await loader.load();
  }
}

const _oldRow = '저장하거나 넘긴 공고의 신청 시작·마감 전에 알림이 옵니다. 알림 예약은 이 기기에만 저장됩니다.';
const _newRow = '저장하거나 넘긴 공고에 알림이 옵니다. 알림 예약은 이 기기에만 저장됩니다.';
const _oldWhen = '알림은 모두 오전 9시에 옵니다. 오전 10시 전에 마감하는 공고는 마감 당일 알림이 전날 저녁 8시에 옵니다. 준비 중인 공고는 할 일이 남아 있으면 7일·3일 전 알림이 더 있습니다.';
const _newWhen = "알림은 모두 오전 9시에 옵니다. 오전 10시 전 마감은 전날 저녁 8시에 옵니다. 할 일이 남은 '준비 중' 공고는 7·3일 전에도 옵니다.";

const _oldTips = {
  FirstTipId.homeNow: '저장한 공고는 신청할 때까지 여기에 남습니다. 준비 시작이나 신청 완료 표시를 누르면 단계가 바뀝니다.',
  FirstTipId.reportVerdict: '내 정보와 지원 조건을 비교한 결과입니다. 확인 필요는 자동으로 판단하지 못한 조건이라 원문 확인이 필요합니다.',
  FirstTipId.reportAnalysis: 'AI가 내 정보 기준으로 원문을 다시 읽어 할 일까지 정리합니다. 분석에 성공했을 때만 1크레딧이 차감됩니다.',
};

/// 내 정보 > 설정 카드의 마감 알림 부분을 같은 치수·글자 스타일로 그린다. [after]면 새 문구 + GuideText
class _Reminder extends StatelessWidget {
  const _Reminder({required this.after});

  final bool after;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    final style = TextStyle(fontSize: 13, height: 1.5, color: c.muted);
    Widget guide(String before, String now) => after ? GuideText(now, style: style) : Text(keepAll(before), style: style);
    return GwCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('마감 알림', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                    const SizedBox(height: 2),
                    guide(_oldRow, _newRow),
                  ],
                ),
              ),
              Switch(
                value: true,
                onChanged: (_) {},
                activeTrackColor: c.cta,
                activeThumbColor: c.onCta,
                trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text('알림 받을 때', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.sub)),
          const SizedBox(height: 4),
          AnswerChipWrap(
            children: [
              for (final (kind, label) in reminderChoices)
                AnswerChip(label: label, selected: defaultReminderTimings.contains(kind), onTap: () {}),
            ],
          ),
          const SizedBox(height: 6),
          guide(_oldWhen, _newWhen),
        ],
      ),
    );
  }
}

/// 첫 1회 말풍선 예전 모양(문단 하나)
class _OldBubble extends StatelessWidget {
  const _OldBubble(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.gw;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 10, 12),
      decoration: BoxDecoration(color: c.cta, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              keepAll(text),
              style: TextStyle(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: c.onCta),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.close_rounded, size: 18, color: c.onCta.withValues(alpha: 0.8)),
          ),
        ],
      ),
    );
  }
}

Widget _column(BuildContext context, double w, String title, List<Widget> children) => SizedBox(
  width: w,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 10),
          child: Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: context.gw.ink)),
        ),
        ...children,
        const SizedBox(height: 20),
      ],
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final w in [360.0, 412.0]) {
    for (final dark in [false, true]) {
      final tag = '${w.round()}_${dark ? 'dark' : 'light'}';

      testWidgets('전후 비교 $tag', skip: out.isEmpty, (tester) async {
        await tester.runAsync(loadFonts);
        tester.view.physicalSize = Size(w * 2 * 3, 1100 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final key = GlobalKey();
        await tester.pumpWidget(
          FirstTipScope(
            notifier: FirstTips(),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: gwittimTheme(dark ? Brightness.dark : Brightness.light),
              home: Builder(
                builder: (context) => Scaffold(
                  body: SingleChildScrollView(
                    child: RepaintBoundary(
                      key: key,
                      child: ColoredBox(
                        color: context.gw.bg,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _column(context, w, '전 (폭 ${w.round()})', [
                              const _Reminder(after: false),
                              for (final t in _oldTips.values) _OldBubble(t),
                            ]),
                            _column(context, w, '후 (폭 ${w.round()})', [
                              const _Reminder(after: true),
                              for (final id in _oldTips.keys) ...[
                                const SizedBox(height: 16),
                                // 꼬리 없이 몸통만 견준다(꼬리 높이 8은 그대로 둠)
                                FirstTip(id: id, pointsUp: false),
                              ],
                            ]),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(find.byKey(key), matchesGoldenFile('$out/compare_$tag.png'));
      });
    }

    testWidgets('실제 내 정보 설정 카드 ${w.round()}', skip: out.isEmpty, (tester) async {
      await tester.runAsync(loadFonts);
      tester.view.physicalSize = Size(w * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final reminders = ReminderService(notifier: FakeNotifier(), prefs: MemoryReminderPrefs(), clock: () => DateTime(2026, 10, 17));
      final repo = SampleNoticeRepository(personalized: false);
      await tester.runAsync(repo.preload);
      await tester.pumpWidget(
        GwittimApp(
          repository: repo,
          openUrl: (_) async => true,
          today: DateTime(2026, 10, 17),
          briefingStore: MemoryBriefingStore(alwaysShown: true),
          reminders: reminders,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('내 정보'));
      await tester.pumpAndSettle();
      final list = find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('마감 당일'), 300, scrollable: list);
      await tester.pumpAndSettle();
      await expectLater(find.byType(ProfileScreen), matchesGoldenFile('$out/real_profile_${w.round()}.png'));
    });
  }
}
