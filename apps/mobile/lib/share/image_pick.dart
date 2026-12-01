import 'package:image_picker/image_picker.dart';

/// 앱 안에서 캡처 이미지를 고르는 창구 (D-062). 취소하면 null.
/// 시스템 사진 선택기를 쓰므로 저장소 권한이 필요 없다. 돌려주는 경로는 앱 캐시 사본이다.
/// 사진 부가 정보(위치·촬영 정보)는 받지 않는다: 글자 인식에 필요 없고, iOS에서 받으려 하면 사진 보관함 권한을 묻는다.
abstract class ShareImagePicker {
  Future<String?> pick();
}

class GalleryShareImagePicker implements ShareImagePicker {
  @override
  Future<String?> pick() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    return file?.path;
  }
}
