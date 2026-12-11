import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/application_case.dart';
import '../data/models.dart';
import '../data/reminders.dart';
import '../data/repository.dart';
import 'first_tips.dart';

/// 시연 설정을 쓰는가. 시연용 빌드(GWITTIM_DEMO)에서만 켜지고, 시험에서는 바꿔 끼운다.
bool boothUi = const bool.fromEnvironment('GWITTIM_DEMO');

/// 부스 전시용 시연 설정 (booth-kiosk-build-1218-spec). 시연용 빌드(GWITTIM_DEMO)에서만 내 정보에 보인다.
///
/// - [guestOnly]: 로그인 화면의 Google 버튼을 회색으로 막는다(§3)
/// - [loop]: 로그인 전에는 시작 장면을 계속 튼다(§6)
/// - [refillOff]: 게스트 자동 채우기를 서버가 받지 않음(시연 채우기 설정 꺼짐, §4). 기기에 저장하지 않는다
/// - [signedOut]: 지금 로그인 전인가. 앱 시작 때 main이, 그 뒤로는 로그인 문(AuthGate)이 넣는다
class BoothSettings extends ChangeNotifier {
  BoothSettings({this.store});

  /// 앱 전체에서 하나. main이 [load]로 기기 값을 읽는다
  static BoothSettings instance = BoothSettings();

  static const guestOnlyKey = 'demo_booth_guest_only';
  static const loopKey = 'demo_booth_loop';

  /// 없으면(시험) 이번 실행에만 기억한다
  final SharedPreferences? store;

  bool _guestOnly = false;
  bool _loop = false;
  bool _refillOff = false;
  bool? _signedOut;

  bool get guestOnly => _guestOnly;
  bool get loop => _loop;
  bool get refillOff => _refillOff;
  bool? get signedOut => _signedOut;

  /// 시작 장면을 반복할 때인가
  bool get loopActive => _loop && _signedOut == true;

  static Future<BoothSettings> load() async {
    try {
      // 앱의 다른 기기 기록과 같은 저장소(캐시를 같이 쓴다)
      final store = await SharedPreferences.getInstance();
      return BoothSettings(store: store)
        .._guestOnly = store.getBool(guestOnlyKey) ?? false
        .._loop = store.getBool(loopKey) ?? false;
    } catch (_) {
      return BoothSettings(); // 못 읽으면 둘 다 끔
    }
  }

  Future<void> setGuestOnly(bool value) async {
    if (_guestOnly == value) return;
    _guestOnly = value;
    notifyListeners();
    try {
      await store?.setBool(guestOnlyKey, value);
    } catch (_) {}
  }

  Future<void> setLoop(bool value) async {
    if (_loop == value) return;
    _loop = value;
    notifyListeners();
    try {
      await store?.setBool(loopKey, value);
    } catch (_) {}
  }

  set refillOff(bool value) {
    if (_refillOff == value) return;
    _refillOff = value;
    notifyListeners();
  }

  set signedOut(bool? value) {
    if (_signedOut == value) return;
    _signedOut = value;
    notifyListeners();
  }
}

/// 게스트로 들어온 직후 크레딧을 5까지 채운다(§4). 서버 시연 채우기가 꺼져 있으면(404) 조용히 넘어가고
/// 시연 설정 칸에 꺼짐을 보인다. 그 밖의 실패(통신 등)는 아무것도 바꾸지 않는다.
Future<void> boothRefill(NoticeRepository repository, BoothSettings booth) async {
  try {
    await repository.demoRefillCredits();
    booth.refillOff = false;
  } on RepositoryException catch (e) {
    if (e.kind == RepositoryErrorKind.notFound) booth.refillOff = true;
  } catch (_) {}
}

/// 시연 초기화 때 지우는 기기 저장값(§5). 방문객이 남긴 것은 지우고, 화면 설정·시연 설정은 남긴다.
const boothResetKeys = [
  PrefsCaseStorage.key,
  PrefsCaseStorage.todoKeyName,
  PrefsReminderPrefs.timingsKey,
  PrefsReminderPrefs.mutedSharedKey,
  PrefsReminderPrefs.askedKey,
  'share_clip_seen',
  'share_guide_dismissed',
  'share_consent_version',
  'agent_chips',
  'briefing_shown_on',
  'major_picks',
  PrefsFirstTipStore.key,
];

/// 기기 쪽 시연 초기화(§5 2~3): 알림 예약을 모두 거두고 [boothResetKeys]를 지운다. 마감 알림은 켬으로 되돌린다.
Future<void> resetBoothDevice({ReminderService? reminders, FirstTips? tips}) async {
  await reminders?.resetForDemo();
  try {
    final store = await SharedPreferences.getInstance();
    for (final key in boothResetKeys) {
      await store.remove(key);
    }
    await store.setBool(PrefsReminderPrefs.enabledKey, true);
  } catch (_) {
    // 기기 저장을 못 지워도 다음 단계로 간다
  }
  await tips?.resetAll();
}

/// 부스 시연용 프로필 3개(§10). 12/11 실제 공고로 상위 추천이 서로 겹치지 않고 관심 분야·직무가 함께 맞는 조합을 골랐다.
/// 고르면 일반 프로필 저장과 똑같이 서버에 저장한다. 이름은 화면에서 사전으로 붙인다.
const boothPresets = [
  UserProfile(
    universityId: 'mjc',
    majorId: 'mjc.computer_engineering',
    grade: 2,
    enrollmentStatus: 'enrolled',
    interestIds: ['ai_data', 'software', 'startup'],
    targetRoleIds: ['data_ai', 'software_developer'],
  ),
  UserProfile(
    universityId: 'sewu',
    majorId: 'sewu.visual_design',
    grade: 2,
    enrollmentStatus: 'enrolled',
    interestIds: ['culture_arts', 'design', 'media_content'],
    targetRoleIds: ['content_creator', 'designer'],
  ),
  UserProfile(
    universityId: 'mjc',
    majorId: 'mjc.japanese',
    grade: 1,
    enrollmentStatus: 'enrolled',
    interestIds: ['business_marketing', 'global_language', 'media_content'],
    targetRoleIds: ['marketer', 'service'],
  ),
];

/// 프리셋 버튼 글: '명지전문대학 컴퓨터공학과 2학년' / '관심: AI·데이터 · 소프트웨어 개발 · 창업'
({String title, String detail}) boothPresetLabel(UserProfile p, Map<String, String> names) => (
  title: [names[p.universityId], names[p.majorId], if (p.grade != null) '${p.grade}학년'].whereType<String>().join(' '),
  detail: p.interestIds.map((i) => names[i] ?? i).join(' · '),
);
