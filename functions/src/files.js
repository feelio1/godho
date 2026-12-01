'use strict';

const { getStorage } = require('firebase-admin/storage');

/** 그림일기 책 인쇄 파일 저장소(Cloud Storage 기본 버킷, 9차) — 테스트는 test/helpers/fake_files.js. */
function storageFiles(bucket = getStorage().bucket()) {
  return {
    async exists(path) {
      const [ok] = await bucket.file(path).exists();
      return ok;
    },
    async size(path) {
      const [meta] = await bucket.file(path).getMetadata();
      return Number(meta.size || 0);
    },
    async read(path) {
      const [buf] = await bucket.file(path).download();
      return buf;
    },
    async deletePrefix(prefix) {
      await bucket.deleteFiles({ prefix, force: true });
    },
  };
}

module.exports = { storageFiles };
