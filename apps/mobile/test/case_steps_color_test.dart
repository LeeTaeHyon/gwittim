import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/ui/components.dart';
import 'package:gwittim/ui/theme.dart';

void main() {
  // 11/30 팀장: 진행 막대가 한 색이면 단계가 구분되지 않음 → 저장 남색, 준비 중 주황, 신청함 초록
  testWidgets('진행 막대는 단계마다 제 색이고 지금 단계 이름도 그 색', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: gwittimTheme(), home: const Scaffold(body: CaseSteps(current: 1))));
    final c = GwColors.light;
    Color barColor(int i) {
      final bars = tester.widgetList<Container>(find.byWidgetPredicate((w) => w is Container && w.constraints?.maxHeight == 4));
      return (bars.elementAt(i).decoration! as BoxDecoration).color!;
    }

    expect(barColor(0), c.point);
    expect(barColor(1), c.check);
    expect(barColor(2), c.chip); // 아직 안 온 단계
    expect(tester.widget<Text>(find.text('준비 중')).style!.color, c.check);
    expect(tester.widget<Text>(find.text('저장')).style!.color, c.muted);
    expect(CaseSteps.colorOf(c, 2), c.category('scholarship'));
  });

  // 11/30: 저장함 상태 칩도 진행 막대와 같은 단계 색(신청함 초록)
  testWidgets('신청함 칩은 초록 글자', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: gwittimTheme(), home: const Scaffold(body: Pill('신청함', tone: PillTone.done))));
    expect(tester.widget<Text>(find.text('신청함')).style!.color, GwColors.light.category('scholarship'));
  });

  test('상태 칩 색: 저장 남색·준비 중 주황·신청함 초록, 그 밖 끝난 건은 회색', () {
    expect(caseStateTone('저장'), PillTone.chip);
    expect(caseStateTone('준비 중'), PillTone.check);
    expect(caseStateTone('신청함'), PillTone.done);
    expect(caseStateTone('이번엔 안 함'), PillTone.neutral);
    expect(caseStateTone('마감 지남'), PillTone.neutral);
  });
}
