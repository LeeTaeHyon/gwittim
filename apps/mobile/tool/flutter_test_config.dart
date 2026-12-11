import 'dart:async';

import 'package:gwittim/ui/home_idle_motion.dart';

/// tool/ 아래 화면 캡처 시험(ui_render·wrap_probe)도 홈 대기 움직임(D-097)을 끈다. 오래 머무는 캡처에 움직임이 섞이지 않게.
/// (test/flutter_test_config.dart와 같은 내용)
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // tool/은 분석기가 시험 폴더로 보지 않지만, 여기도 flutter test로만 도는 시험 설정이다
  // ignore: invalid_use_of_visible_for_testing_member
  homeIdleMotionEnabled = false;
  await testMain();
}
