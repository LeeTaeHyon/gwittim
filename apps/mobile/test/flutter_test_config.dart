import 'dart:async';

import 'package:gwittim/ui/home_idle_motion.dart';

/// 모든 테스트에 앞서 홈 대기 움직임(D-097)을 끈다. 오래 기다리는 기존 테스트에 끼어 화면이 달라지지 않게 하려는 것이고,
/// 대기 움직임 테스트(home_idle_motion_test.dart)만 켠다.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  homeIdleMotionEnabled = false;
  await testMain();
}
