// 안드로이드 릴리스 빌드(AGP 9.0.1)를 막는 플러그인 설정 검사.
//
// - third_party/의 두 사본이 원본에서 정해진 한 줄만 고쳤는지.
// - `flutter pub get`이 만든 .flutter-plugins-dependencies의 안드로이드 플러그인 전부에 대해
//   compileSdk가 34 미만으로 박혀 있지 않은지(checkReleaseAarMetadata), namespace가 있는지,
//   AGP 9가 받지 않는 기본 proguard 파일('proguard-android.txt')·jcenter()를 쓰지 않는지.
//   패키지를 올리다 이런 플러그인이 끼어들면 여기서 먼저 걸린다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 플러그인 compileSdk의 하한 — Flutter 엔진이 가져오는 androidx가 요구하는 값.
const _minPluginCompileSdk = 34;

String _gradleOf(String androidDir) {
  final buffer = StringBuffer();
  for (final name in ['build.gradle', 'build.gradle.kts']) {
    final f = File('$androidDir/$name');
    if (f.existsSync()) buffer.writeln(f.readAsStringSync());
  }
  return buffer.toString();
}

/// 숫자로 박힌 compileSdk(없거나 변수면 null — 변수는 앱 값 36을 따른다).
int? _literalCompileSdk(String gradle) {
  final m = RegExp(r'^\s*compileSdk(?:Version)?\s*[=(]?\s*(\d+)', multiLine: true).firstMatch(gradle);
  return m == null ? null : int.parse(m.group(1)!);
}

void main() {
  test('pubspec: 사본 두 개를 dependency_overrides path로 쓰고 intl은 0.20.3', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('  flutter_inappwebview_android:\n    path: third_party/flutter_inappwebview_android'));
    expect(pubspec, contains('  tosspayments_webview_flutter:\n    path: third_party/tosspayments_webview_flutter'));
    expect(RegExp(r'^  intl: 0\.20\.3$', multiLine: true).hasMatch(pubspec), isTrue);

    final lock = File('pubspec.lock').readAsStringSync();
    expect(lock, contains('path: "third_party/tosspayments_webview_flutter"'));
    expect(lock, contains('path: "third_party/flutter_inappwebview_android"'));
  });

  test('tosspayments_webview_flutter 사본: compileSdk 36, minSdk·의존성은 원본 그대로, 라이선스·README', () {
    const dir = 'third_party/tosspayments_webview_flutter';
    final gradle = _gradleOf('$dir/android');
    expect(_literalCompileSdk(gradle), 36);
    expect(gradle, contains('minSdkVersion 16'));
    expect(gradle, isNot(contains('targetSdkVersion')));
    expect(gradle, contains("implementation 'androidx.annotation:annotation:1.2.0'"));
    expect(gradle, contains("implementation 'androidx.webkit:webkit:1.4.0'"));
    expect(gradle, contains('namespace "com.tosspayments.tosspayments_webview_flutter"'));
    expect(File('$dir/LICENSE').readAsStringSync(), contains('Permission is hereby granted, free of charge'));
    final readme = File('$dir/README.md').readAsStringSync();
    expect(readme, contains('## 지울 때'));
    expect(File('$dir/README.upstream.md').existsSync(), isTrue);
    expect(File('$dir/pubspec.yaml').readAsStringSync(), contains('version: 1.0.6'));
  });

  test('flutter_inappwebview_android 사본: proguard-android-optimize.txt', () {
    final gradle = _gradleOf('third_party/flutter_inappwebview_android/android');
    expect(gradle, isNot(contains("'proguard-android.txt'")));
    expect(gradle, contains("'proguard-android-optimize.txt'"));
  });

  test('모든 안드로이드 플러그인: compileSdk 34 이상·namespace 있음·옛 proguard·jcenter 없음', () {
    final deps = File('.flutter-plugins-dependencies');
    if (!deps.existsSync()) {
      markTestSkipped('.flutter-plugins-dependencies 없음 — flutter pub get 뒤에 검사한다');
      return;
    }
    final json = jsonDecode(deps.readAsStringSync()) as Map<String, dynamic>;
    final plugins = ((json['plugins'] as Map<String, dynamic>)['android'] as List).cast<Map<String, dynamic>>();
    expect(plugins.map((p) => p['name']), contains('tosspayments_webview_flutter'));

    final problems = <String>[];
    for (final plugin in plugins) {
      final name = plugin['name'] as String;
      final androidDir = '${plugin['path']}android';
      if (!Directory(androidDir).existsSync()) continue; // 네이티브 코드 없는 플러그인(path_provider_android 등)
      final gradle = _gradleOf(androidDir);
      if (gradle.isEmpty) continue;
      final sdk = _literalCompileSdk(gradle);
      if (sdk != null && sdk < _minPluginCompileSdk) problems.add('$name: compileSdk $sdk');
      if (!gradle.contains('namespace')) problems.add('$name: namespace 없음');
      if (gradle.contains("'proguard-android.txt'") || gradle.contains('"proguard-android.txt"')) {
        problems.add('$name: proguard-android.txt');
      }
      if (gradle.contains('jcenter()')) problems.add('$name: jcenter()');
    }
    expect(problems, isEmpty);
  });

  test('tosspayments 플러그인은 pub 캐시가 아니라 저장소 사본에서 온다', () {
    final deps = File('.flutter-plugins-dependencies');
    if (!deps.existsSync()) {
      markTestSkipped('.flutter-plugins-dependencies 없음');
      return;
    }
    final json = jsonDecode(deps.readAsStringSync()) as Map<String, dynamic>;
    final plugins = ((json['plugins'] as Map<String, dynamic>)['android'] as List).cast<Map<String, dynamic>>();
    final toss = plugins.firstWhere((p) => p['name'] == 'tosspayments_webview_flutter');
    expect(toss['path'] as String, contains('third_party/tosspayments_webview_flutter'));
  });
}
