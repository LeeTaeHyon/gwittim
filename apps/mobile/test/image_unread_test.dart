import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/models.dart';
import 'package:gwittim/ui/report_screen.dart';

import 'report_verdict_test.dart' show reportNotice, rec;

const _title = '이미지 미확인';
const _note = '포스터 이미지 속 내용은 읽지 못했습니다. 원문에서 한 번 확인해 주세요.';

Notice _notice({required bool imageUnread}) => Notice(
  summary: reportNotice().summary,
  description: null,
  applicationStart: null,
  activityPeriod: null,
  eligibility: Eligibility(
    conditions: const [],
    unresolved: const [],
    extractionComplete: true,
    explicitlyUnrestricted: true,
    unrestrictedEvidence: '누구나 무료로 신청할 수 있습니다',
    imageUnread: imageUnread,
  ),
  lastVerifiedAt: null,
);

List<CheckRow> _rows(Notice n, String status) => checklistRows(n, rec(status), (_) => null);

void main() {
  test('충족 판정 + 이미지 미확인이면 안내 줄이 맨 뒤에 있다', () {
    final rows = _rows(_notice(imageUnread: true), 'met');
    final hit = rows.where((r) => r.label == _title).toList();
    expect(hit, hasLength(1));
    expect(hit.single.state, CheckState.info);
    expect(hit.single.note, _note);
    expect(rows.last.label, _title);
    expect(rows.any((r) => r.label == '누구나 지원 가능'), isTrue);
  });

  test('확인 필요·미충족 판정에는 안내 줄이 없다', () {
    expect(_rows(_notice(imageUnread: true), 'needs_check').where((r) => r.label == _title), isEmpty);
    expect(_rows(_notice(imageUnread: true), 'not_met').where((r) => r.label == _title), isEmpty);
  });

  test('충족이어도 imageUnread가 false면 안내 줄이 없다', () {
    expect(_rows(_notice(imageUnread: false), 'met').where((r) => r.label == _title), isEmpty);
  });

  test('JSON에 image_unread가 없으면 false, 있으면 그대로 읽는다', () {
    final base = {
      'conditions': <dynamic>[],
      'unresolved_conditions': <dynamic>[],
      'extraction_complete': true,
      'explicitly_unrestricted': true,
      'unrestricted_evidence': '누구나',
    };
    expect(Eligibility.fromJson(base).imageUnread, isFalse);
    expect(Eligibility.fromJson({...base, 'image_unread': true}).imageUnread, isTrue);
    expect(Eligibility.fromJson({...base, 'image_unread': false}).imageUnread, isFalse);
  });
}
