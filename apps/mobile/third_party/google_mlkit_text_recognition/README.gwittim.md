# google_mlkit_text_recognition 1.0.3 사본 (귀띔)

pub.dev `google_mlkit_text_recognition` 1.0.3 (MIT, `LICENSE`)을 그대로 옮기고 아래만 바꿨습니다.
`apps/mobile/pubspec.yaml`의 `dependency_overrides`로 씁니다.

## 바꾼 것

- `ios/google_mlkit_text_recognition/Package.swift`
  - `google-mlkit-swiftpm`의 `MLKitTextRecognitionKorean` 제품 추가. 원본은 라틴만 의존해 `canImport(MLKitTextRecognitionKorean)`이 거짓이 되고, 한국어 요청도 라틴 인식기로 처리합니다.
- 한국어 모델 묶음을 `Sources/…`에서 이 폴더 최상위 `KoreanOCRResources.bundle`로 옮김(Windows 경로 길이 제한, 앱 번들에는 Runner 쪽에서 넣음)
- 지운 것: `example/`, `analysis_options.yaml`(원본 저장소 설정을 가리켜 앱 분석에서 경고), 쓰지 않는 중국어·데바나가리·일본어·라틴 모델 묶음(한국어 묶음에 라틴 인식 파일도 들어 있음)

Android 코드(`android/`)와 Dart 코드(`lib/`)는 원본과 같습니다. Android 한국어 모델은 `android/app/build.gradle.kts`에서 따로 넣습니다(D-058).

## iOS 앱 쪽 설정 (맥, Runner 타깃)

`apps/mobile/ios/`는 커밋하지 않으므로 맥에서 한 번 해 둡니다.

1. Build Settings → Other Linker Flags에 `-ObjC`, `-all_load` 추가
2. Build Phases → Copy Bundle Resources에 이 폴더의 `KoreanOCRResources.bundle` 추가
   - 'Copy items if needed'는 끄고 참조로 넣습니다(사본을 갱신하면 같이 따라오도록)
   - 빠지면 인식기 초기화에서 네이티브 예외가 나서 앱이 종료됩니다(#224의 크래시). Dart `try/catch`로는 잡히지 않습니다

## 원본을 올릴 때

원본 새 버전이 iOS 한국어를 직접 지원하면 이 사본과 `dependency_overrides`를 지웁니다.
