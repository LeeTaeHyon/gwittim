import 'package:flutter/widgets.dart';

/// 탭 화면(HomeShell)을 밖에서 조종하는 작은 손잡이 (motion-polish-spec §7).
/// 공고 상세는 HomeShell과 같은 Navigator에 형제 경로로 열려 HomeShell 안의 스코프를 볼 수 없으므로,
/// Navigator 위에 두고(`ShellNavScope`) HomeShell이 처리 함수를 붙인다.
class ShellNav {
  void Function(String noticeId)? _showCalendarFor;
  bool Function()? _isRoot;

  /// 탭 화면이 붙어 있고 Navigator의 첫 화면일 때만 true. 아니면 '달력에서 보기'를 보이지 않는다.
  bool get attached => _showCalendarFor != null && (_isRoot?.call() ?? false);

  /// 탭 화면이 붙인다. [isRoot]는 탭 화면이 첫 경로인지 알려 준다(쌓인 화면을 닫으면 탭 화면이 남는지).
  void attach({required void Function(String noticeId) showCalendarFor, required bool Function() isRoot}) {
    _showCalendarFor = showCalendarFor;
    _isRoot = isRoot;
  }

  /// 탭 화면이 사라질 때 뗀다. 다른 탭 화면이 이미 붙었으면 건드리지 않는다.
  void detach(void Function(String noticeId) showCalendarFor) {
    if (_showCalendarFor != showCalendarFor) return;
    _showCalendarFor = null;
    _isRoot = null;
  }

  /// 쌓인 화면을 모두 닫고 달력 탭으로 가서 그 공고의 마감일을 고른다.
  void showCalendarFor(String noticeId) => _showCalendarFor?.call(noticeId);
}

class ShellNavScope extends InheritedWidget {
  const ShellNavScope({super.key, required this.nav, required super.child});

  final ShellNav nav;

  /// 없으면 null (테스트·단독 화면)
  static ShellNav? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ShellNavScope>()?.nav;

  @override
  bool updateShouldNotify(ShellNavScope old) => nav != old.nav;
}
