'use strict';

/**
 * 토스페이먼츠 코어 API 클라이언트 — 시크릿 키는 Secret Manager
 * (TOSS_SECRET_KEY)에서만 받는다. 요청·응답 본문을 로그에 남기지 않는다.
 * fetchImpl을 바꿔 끼워 테스트한다.
 */
class TossApiError extends Error {
  constructor(status, code, message) {
    super(message || code || `HTTP ${status}`);
    this.status = status;
    this.code = code || `HTTP_${status}`;
  }
}

/** 응답을 못 받은 경우(연결 끊김·시간 초과) — 결과를 모른다. */
class TossNetworkError extends Error {}

function tossClient({ secretKey, fetchImpl = fetch, baseUrl = 'https://api.tosspayments.com', timeoutMs = 15000 }) {
  if (!secretKey) throw new Error('TOSS_SECRET_KEY가 설정되지 않았어요.');
  const authorization = 'Basic ' + Buffer.from(`${secretKey}:`).toString('base64');

  async function call(method, path, body, idempotencyKey) {
    const headers = { Authorization: authorization, 'Content-Type': 'application/json' };
    if (idempotencyKey) headers['Idempotency-Key'] = idempotencyKey;
    let res;
    try {
      res = await fetchImpl(baseUrl + path, {
        method,
        headers,
        body: body ? JSON.stringify(body) : undefined,
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch (e) {
      throw new TossNetworkError(e && e.name);
    }
    let json = {};
    try {
      json = await res.json();
    } catch (_) {
      json = {};
    }
    if (!res.ok) throw new TossApiError(res.status, json.code, json.message);
    return json;
  }

  const enc = encodeURIComponent;
  return {
    confirm: ({ paymentKey, orderId, amount }, idempotencyKey = `confirm-${orderId}`) =>
      call('POST', '/v1/payments/confirm', { paymentKey, orderId, amount }, idempotencyKey),
    getPayment: (paymentKey) => call('GET', `/v1/payments/${enc(paymentKey)}`),
    getPaymentByOrderId: (orderId) => call('GET', `/v1/payments/orders/${enc(orderId)}`),
    cancel: (paymentKey, { cancelReason, cancelAmount }, idempotencyKey) =>
      call(
        'POST',
        `/v1/payments/${enc(paymentKey)}/cancel`,
        cancelAmount != null ? { cancelReason, cancelAmount } : { cancelReason },
        idempotencyKey,
      ),
  };
}

module.exports = { tossClient, TossApiError, TossNetworkError };
