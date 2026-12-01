'use strict';

/**
 * 쇼핑 함수가 앱에 돌려주는 오류 — code는 Firebase callable 오류 코드,
 * reason은 앱이 담담한 문구를 고르는 기계용 이유(토스 오류 코드 등).
 * message는 로그·개발용이고 앱 화면에 그대로 쓰지 않는다.
 */
class ShopError extends Error {
  constructor(code, reason, message, details = {}) {
    super(message || reason);
    this.code = code;
    this.reason = reason;
    this.details = details;
  }
}

module.exports = { ShopError };
