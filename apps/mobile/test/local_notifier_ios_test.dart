// LocalNotifier를 iOS 플랫폼으로 돌려 본다(시연용 아이폰 빌드). 플러그인의 네이티브 쪽은 메서드 채널을 흉내 낸다.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwittim/data/local_notifier.dart';
import 'package:gwittim/data/reminders.dart';

const _channel = MethodChannel('dexterous.com/flutter/local_notifications');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls;
  late bool allowed;

  setUp(() {
    calls = [];
    allowed = false;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'initialize':
          return true;
        case 'checkPermissions':
          return <String, bool>{'isEnabled': allowed};
        case 'requestPermissions':
          allowed = true;
          return true;
        case 'getNotificationAppLaunchDetails':
          return null;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('iOS에서 시작 준비가 오류 없이 끝나고 권한은 묻지 않는다', () async {
    final notifier = LocalNotifier();
    await notifier.init();
    final init = calls.singleWhere((c) => c.method == 'initialize');
    final args = Map<String, Object?>.from(init.arguments as Map);
    expect(args['requestAlertPermission'], isFalse);
    expect(args['requestBadgePermission'], isFalse);
    expect(args['requestSoundPermission'], isFalse);
    expect(calls.where((c) => c.method == 'requestPermissions'), isEmpty);
  });

  test('iOS 권한 확인과 요청은 iOS 플러그인을 쓴다', () async {
    final notifier = LocalNotifier();
    expect(await notifier.notificationsAllowed(), isFalse);
    expect(await notifier.requestPermission(), isTrue);
    final req = calls.singleWhere((c) => c.method == 'requestPermissions');
    final args = Map<String, Object?>.from(req.arguments as Map);
    expect(args['alert'], isTrue);
    expect(args['badge'], isTrue);
    expect(args['sound'], isTrue);
    expect(await notifier.notificationsAllowed(), isTrue);
  });

  test('iOS에서 알림 예약이 iOS 알림 설정으로 나간다', () async {
    final notifier = LocalNotifier();
    final at = DateTime.now().add(const Duration(days: 1));
    await notifier.replaceAll([PlannedReminder(at: at, title: '합성 공고', body: '내일 마감', payload: 'n1')]);
    expect(calls.where((c) => c.method == 'cancelAllPendingNotifications'), hasLength(1)); // 이미 뜬 알림은 남긴다(D-084)
    final scheduled = calls.where((c) => c.method == 'zonedSchedule').toList();
    expect(scheduled, hasLength(1));
    final args = Map<String, Object?>.from(scheduled.single.arguments as Map);
    expect(args['title'], '합성 공고');
    expect(args['platformSpecifics'], isNotNull);
  });
}
