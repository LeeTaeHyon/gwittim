import 'package:shared_preferences/shared_preferences.dart';

// 홈 '카톡 공고 넘기기' 처음 안내 카드를 닫았는지. 기기에만 남기고 서버에 보내지 않는다 (D-062 추가 2026-11-29).

abstract class ShareGuideStore {
  /// 안내 카드를 닫았거나 넘기기를 한 번 해 본 기기면 true. 읽지 못하면 false(안내를 보인다).
  Future<bool> dismissed();
  Future<void> markDismissed();
}

class PrefsShareGuideStore implements ShareGuideStore {
  static const key = 'share_guide_dismissed';

  @override
  Future<bool> dismissed() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(key) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> markDismissed() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(key, true);
    } catch (_) {
      // 기기 저장소를 못 쓰면 다음에 안내가 한 번 더 보일 수 있다
    }
  }
}

class MemoryShareGuideStore implements ShareGuideStore {
  MemoryShareGuideStore([this.value = false]);

  bool value;

  @override
  Future<bool> dismissed() async => value;

  @override
  Future<void> markDismissed() async => value = true;
}
