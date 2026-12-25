// 업로드 파일을 풀어요. 검수 워커가 써요.
import { unzipSync } from "fflate";

export const MAX_UNZIPPED_BYTES = 150 * 1024 * 1024;
export const MAX_FILES = 1000;

// 업로드한 파일 자체에 문제가 있을 때만 던져요 (다시 해도 똑같이 실패하니 '검수 탈락').
// 저장소·DB 통신 오류 같은 일시적인 문제는 보통 Error로 둬서 다음 실행 때 다시 시도해요.
export class ReviewError extends Error {}

const skip = (p) => p.endsWith("/") || p.startsWith("__MACOSX/") || p.endsWith(".DS_Store");

// 업로드 파일 → { "index.html": bytes, "assets/a.png": bytes, ... }
export function extract(key, bytes, { maxBytes = MAX_UNZIPPED_BYTES, maxFiles = MAX_FILES } = {}) {
  if (/\.html?$/i.test(key)) return { "index.html": bytes };

  let files;
  let count = 0;
  let total = 0;
  try {
    // 압축을 풀기 '전에' 개수와 크기를 확인해요. 다 푼 뒤에 재면 압축 폭탄에 워커가 먼저 죽어요.
    files = unzipSync(bytes, {
      filter: (f) => {
        if (skip(f.name)) return false;
        if (++count > maxFiles) throw new ReviewError(`파일이 너무 많아요 (최대 ${maxFiles}개)`);
        // 압축 없이 담은 파일은 적힌 원래 크기와 상관없이 size 만큼 복사돼서 둘 중 큰 값을 세요
        total += Math.max(f.originalSize, f.size);
        if (total > maxBytes) throw new ReviewError("압축을 푼 크기가 너무 커요");
        return true;
      },
    });
  } catch (err) {
    if (err instanceof ReviewError) throw err;
    throw new ReviewError("zip 파일을 열 수 없어요");
  }

  const entries = Object.entries(files);
  for (const [p] of entries) {
    if (p.includes("..") || p.startsWith("/") || p.includes("\\")) throw new ReviewError("잘못된 파일 경로가 있어요");
  }

  let map = Object.fromEntries(entries);
  // 폴더째 압축한 경우 (game/index.html) 맨 위 폴더를 벗겨요
  if (!map["index.html"]) {
    const tops = new Set(entries.map(([p]) => p.split("/")[0]));
    const [only] = [...tops];
    if (tops.size === 1 && map[`${only}/index.html`]) {
      map = Object.fromEntries(entries.map(([p, b]) => [p.slice(only.length + 1), b]));
    }
  }
  if (!map["index.html"]) throw new ReviewError("zip 맨 위에 index.html이 없어요");
  return map;
}
