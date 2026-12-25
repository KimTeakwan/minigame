// 검사 전 원본(uploads/)은 R2_UPLOAD_BUCKET(비공개)을 쓰고, 없으면 지금처럼 R2_BUCKET 하나를 써요.
import { GetObjectCommand } from "@aws-sdk/client-s3";

export const publicBucket = () => process.env.R2_BUCKET;
export const uploadBucket = () => process.env.R2_UPLOAD_BUCKET || process.env.R2_BUCKET;

// 원본 읽기. 버킷을 나누기 전에 올라온 파일은 공개 버킷에 남아 있어서 거기도 찾아봐요.
export async function downloadUpload(r2, key) {
  const buckets = [...new Set([uploadBucket(), publicBucket()])];
  for (const [i, Bucket] of buckets.entries()) {
    try {
      const res = await r2.send(new GetObjectCommand({ Bucket, Key: key }));
      return new Uint8Array(await res.Body.transformToByteArray());
    } catch (err) {
      if (err?.name !== "NoSuchKey" || i === buckets.length - 1) throw err;
    }
  }
}
