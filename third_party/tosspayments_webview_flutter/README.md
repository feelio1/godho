# tosspayments_webview_flutter 1.0.6 — 펫클 저장소 사본 (한 줄 수정)

토스페이먼츠 결제위젯 SDK(`tosspayments_widget_sdk_flutter` 2.3.x)가 이 패키지(pub.dev
`tosspayments_webview_flutter` 1.0.6, MIT)를 가져온다. 원본 그대로 두고, 루트 `pubspec.yaml`의
`dependency_overrides: path:`로 이 사본을 쓴다(`flutter_inappwebview_android` 사본과 같은 방식).

## 바꾼 것 (이것만)

`android/build.gradle` 25번째 줄:

```diff
- compileSdkVersion 31
+ compileSdkVersion 36
```

`minSdkVersion 16`·자바 소스·의존성(`androidx.annotation` 1.2.0, `androidx.webkit` 1.4.0)·iOS·Dart 코드는
원본 그대로다. `targetSdkVersion`은 원본에도 없다(라이브러리라 앱의 targetSdk를 따른다). compileSdk는 어떤
안드로이드 API로 **컴파일**할지만 정하는 값이라 기기에서의 동작은 바뀌지 않는다. 36은 앱
(`android/app`의 `flutter.compileSdkVersion`)과 같은 값이라 새 SDK 플랫폼을 더 받을 필요도 없다.

원본 자바 소스가 쓰는 WebView API(`WebSettings`의 JavaScript·DOM storage·user agent·여러 창,
`CookieManager`, `WebViewClientCompat` 등)는 API 36에도 그대로 있다 — 31~36 사이에 삭제된 API
(예: API 33에서 빠진 `setAppCacheEnabled`)는 쓰지 않는다.

## 왜

릴리스 APK 빌드가 `:tosspayments_webview_flutter:checkReleaseAarMetadata`에서 멈췄다. 이 모듈은
android-31로 컴파일되는데, Flutter 엔진(embedding)이 함께 가져오는 androidx 라이브러리들이 AAR
메타데이터로 compileSdk 33~34 이상을 요구하기 때문이다. pub.dev의 최신판이 1.0.6(2025-02)이라 올려서
해결할 수 없어, 이 숫자 하나만 고친 사본을 쓴다.

루트 `android/build.gradle.kts`에서 모든 플러그인의 compileSdk를 강제로 올리는 방법도 있지만, 그
스크립트는 플러그인 30개 전부의 빌드 설정에 끼어들어 한 번 틀리면 디버그 빌드까지 모두 막는다. 문제가
된 모듈만 고치는 이쪽이 영향 범위가 작고, 무엇을 왜 바꿨는지 이 폴더에서 바로 보인다.

## 지울 때

pub.dev에 compileSdk 34 이상으로 빌드되는 `tosspayments_webview_flutter`가 나오고
`tosspayments_widget_sdk_flutter`가 그 버전을 허용하면, 루트 `pubspec.yaml`의 `dependency_overrides`에서
이 항목을 빼고 이 폴더를 지운다(`test/android_build_config_test.dart`의 사본 검사도 같이 정리).

## 원본에서 뺀 것

런타임에 쓰지 않는 `test/` 폴더와 원본에 들어 있던 빈 폴더(`tosspayments_flutter_inappwebview/android`)는
넣지 않았다. 원본 README는 `README.upstream.md`, 라이선스는 `LICENSE`(MIT) 그대로, 변경 기록은
`CHANGELOG.md` 그대로다.
