import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 이벤트 로깅 — Firebase가 없거나(초기화 실패·테스트) 로깅이 실패해도 예외를
/// 던지지 않는다(로그만). 테스트는 [appAnalyticsProvider]를 바꿔 기록을 본다.
class AppAnalytics {
  const AppAnalytics();

  Future<void> logEvent(String name, Map<String, Object> parameters) async {
    try {
      if (Firebase.apps.isEmpty) return;
      await FirebaseAnalytics.instance.logEvent(name: name, parameters: parameters);
    } catch (e) {
      debugPrint('[Analytics] $name 기록 실패: $e');
    }
  }
}

final appAnalyticsProvider = Provider<AppAnalytics>((ref) => const AppAnalytics());
