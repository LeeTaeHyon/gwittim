import 'clipboard_suggest.dart';
import 'image_pick.dart';
import 'share_guide.dart';
import 'share_inbox.dart';
import 'text_ocr.dart';

/// 카카오톡 공고 넘기기에 필요한 것들 (D-058). 없으면(샘플 자료 등) 공유 받기·붙여넣기 진입이 보이지 않는다.
class ShareServices {
  ShareServices({
    required this.inbox,
    TextOcr? ocr,
    ShareConsentStore? consent,
    ShareImagePicker? picker,
    ClipboardSuggester? suggester,
    ShareGuideStore? guide,
    this.accountName,
  }) : ocr = ocr ?? MlkitTextOcr(),
       consent = consent ?? PrefsShareConsentStore(),
       picker = picker ?? GalleryShareImagePicker(),
       suggester = suggester ?? ClipboardSuggester(),
       guide = guide ?? PrefsShareGuideStore();

  final ShareInbox inbox;
  final TextOcr ocr;
  final ShareConsentStore consent;
  final ShareImagePicker picker;
  final ClipboardSuggester suggester;

  /// 홈 처음 안내 카드를 닫았는지(기기에만)
  final ShareGuideStore guide;

  /// 로그인 계정 표시 이름. 확인 화면에서 글 속 같은 이름을 가리는 데만 쓰고 서버로 보내지 않는다(D-068). 없으면 null
  final String? Function()? accountName;
}
