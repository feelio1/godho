# flutter_inappwebview_android 1.1.3 — 펫클 저장소 사본 (한 줄 수정)

토스페이먼츠 결제위젯 SDK(`tosspayments_widget_sdk_flutter` 2.3.1)가 `flutter_inappwebview` 6.1.5를 거쳐 이
패키지(pub.dev `flutter_inappwebview_android` 1.1.3, Apache-2.0)를 가져온다. 원본 그대로 두고, 루트
`pubspec.yaml`의 `dependency_overrides: path:`로 이 사본을 쓴다.

## 바꾼 것 (이것만)

`android/build.gradle` 44·48번째 줄(debug·release 빌드 타입):

```diff
- proguardFiles getDefaultProguardFile('proguard-android.txt'), 'proguard-rules.pro'
+ proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'
```

## 왜

앱은 AGP 9.0.1을 쓰는데, AGP 9는 `getDefaultProguardFile('proguard-android.txt')`를 더 이상 받지 않아
릴리스 APK 빌드가 실패한다("… is no longer supported … use proguard-android-optimize.txt"). 1.1.3이
pub.dev의 마지막 안정판이고(2024-10), 이 줄을 고친 건 1.2.0-beta.3(2026-02)뿐인데 그 베타는
`flutter_inappwebview_platform_interface` 베타(^1.4.0-beta.3)를 요구해 inappwebview 패키지 전체를 베타로
올려야 한다 — 토스 SDK가 쓰는 안정판 6.1.x 묶음을 그대로 두려고 이 한 줄만 고친 사본을 쓴다. AGP 버전은
내리지 않는다.

`proguard-android-optimize.txt`는 같은 기본 규칙에 최적화를 켠 것이다. 이 라이브러리의 자체 규칙
(`proguard-rules.pro`, 소비자 규칙 `consumerProguardFiles`)은 그대로라 앱 쪽 축소 결과에 필요한 keep 규칙은
바뀌지 않는다(라이브러리 모듈의 `minifyEnabled true`는 앱 빌드에 영향을 주지 않고, 앱은 소비자 규칙만 받는다).

## 지울 때

`flutter_inappwebview_android`의 안정판이 이 줄을 고쳐 나오면(그리고 `flutter_inappwebview` 안정판이 그 버전을
허용하면) 루트 `pubspec.yaml`의 `dependency_overrides`와 이 폴더를 지운다.

## 원본에서 뺀 것

런타임에 쓰지 않는 `example/`·`test/` 폴더는 넣지 않았다. 원본 README는 `README.upstream.md`, 라이선스는
`LICENSE`(Apache-2.0) 그대로, 변경 기록은 `CHANGELOG.md` 그대로다.
