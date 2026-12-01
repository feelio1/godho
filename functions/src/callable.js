'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const logger = require('firebase-functions/logger');
const { ShopError } = require('./errors');

/** 새 쇼핑·결제 함수는 전부 Firestore와 같은 서울 리전. */
const REGION = 'asia-northeast3';

/**
 * callable 공통 포장 — ShopError는 { reason } 을 담은 HttpsError로, 그 밖의
 * 오류는 'internal'로 바꾼다. 로그에는 함수 이름·이유·주문 id만 남긴다
 * (시크릿·카드 정보·주소·이름을 남기지 않는다).
 */
function shopCallable(name, handler, options = {}) {
  return onCall({ region: REGION, ...options }, async (request) => {
    try {
      return await handler(request);
    } catch (e) {
      const orderId = request.data && typeof request.data.orderId === 'string' ? request.data.orderId : undefined;
      if (e instanceof ShopError) {
        logger.warn(`${name} 거부`, { reason: e.reason, orderId });
        throw new HttpsError(e.code, e.reason, { reason: e.reason, ...e.details });
      }
      logger.error(`${name} 실패`, { error: e && e.name, orderId });
      throw new HttpsError('internal', 'internal', { reason: 'internal' });
    }
  });
}

module.exports = { REGION, shopCallable };
