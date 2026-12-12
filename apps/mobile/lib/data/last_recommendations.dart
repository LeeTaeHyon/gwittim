import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'repository.dart';

abstract interface class HasLastRecommendations {
  LastRecommendations? get lastRecommendations;
}

LastRecommendations? lastRecommendationsOf(NoticeRepository repository) {
  if (repository case HasLastRecommendations(:final lastRecommendations)) {
    return lastRecommendations;
  }
  if (repository case WrappingRepository(:final inner)) {
    return lastRecommendationsOf(inner);
  }
  return null;
}

/// 로그인 한 번에 하나. 홈 첫 프레임에만 쓰고 서버 응답이나 지원 건 판정으로 돌려주지 않는다.
class LastRecommendations {
  LastRecommendations(
    this.prefs,
    this.categories,
    this.currentUid, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _uid = currentUid();

  static const key = 'last_recommendations';
  final SharedPreferences prefs;
  final Map<String, String> categories;
  final String? Function() currentUid;
  final String? _uid;
  final DateTime Function() _now;
  bool _closed = false;

  bool get _active =>
      !_closed && _uid != null && _uid.isNotEmpty && currentUid() == _uid;

  RecommendationList? read() {
    try {
      if (!_active) return null;
      final raw = prefs.getString(key);
      if (raw == null) return null;
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      if (saved['uid'] != _uid) return null;
      final age = _now().millisecondsSinceEpoch - (saved['savedAt'] as int);
      if (age < 0 || age > const Duration(days: 3).inMilliseconds) return null;
      return RecommendationList.fromJson(
        jsonDecode(saved['body'] as String) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String body) async {
    try {
      if (!_active) return;
      await prefs.setString(
        key,
        jsonEncode({
          'uid': _uid,
          'savedAt': _now().millisecondsSinceEpoch,
          'body': body,
        }),
      );
    } catch (_) {
      // 기기 쓰기 실패가 서버 응답에 영향을 주지 않는다.
    }
  }

  Future<void> clear() async {
    _closed = true; // 로그아웃 전에 보낸 요청이 늦게 끝나도 다시 저장하지 않는다.
    try {
      await prefs.remove(key);
    } catch (_) {
      // 기기 저장소를 못 써도 로그아웃·탈퇴는 진행한다.
    }
  }
}
