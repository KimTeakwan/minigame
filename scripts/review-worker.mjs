// 자동 검수 워커
// 검사 대기(pending) 중인 업로드를 꺼내서 확인하고, 통과하면 공개 위치로 옮겨 게임을 공개해요.
//
// 실행:  npm run worker          (대기 중인 것 한 번 처리하고 끝)
//        npm run worker -- --watch (30초마다 계속 확인)
//
// 저장소·DB 통신 오류는 탈락시키지 않고 다음 실행 때 다시 해요 (하루 넘게 계속 실패하면 탈락).
// 저작권·삭제로 내려간 게임은 공개 버킷의 파일도 지우고, 재게시되면 원본에서 다시 만들어요.
//
// 지금 하는 검사: 파일 형식·용량, index.html 존재, 경로 조작 차단, 위험한 코드 패턴 검사
// 아직 없는 검사: 실제 브라우저로 켜보는 실행 테스트, 썸네일 자동 캡처 (README의 "다음 단계" 참고)

import { createClient } from "@supabase/supabase-js";
import { S3Client, PutObjectCommand, ListObjectsV2Command, DeleteObjectCommand } from "@aws-sdk/client-s3";
import { DANGEROUS } from "./lib/game-rules.mjs";
import { extract, ReviewError } from "./lib/extract.mjs";
import { downloadUpload, uploadBucket } from "./lib/r2-buckets.mjs";

const env = (name) => {
  const v = process.env[name];
  if (!v) throw new Error(`.env.local 에 ${name} 이(가) 없어요`);
  return v;
};

const supabase = createClient(env("NEXT_PUBLIC_SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), {
  auth: { persistSession: false },
});

const r2 = new S3Client({
  region: "auto",
  endpoint: `https://${env("R2_ACCOUNT_ID")}.r2.cloudflarestorage.com`,
  credentials: { accessKeyId: env("R2_ACCESS_KEY_ID"), secretAccessKey: env("R2_SECRET_ACCESS_KEY") },
});
const BUCKET = env("R2_BUCKET");

const CONTENT_TYPES = {
  html: "text/html; charset=utf-8", htm: "text/html; charset=utf-8", js: "text/javascript", mjs: "text/javascript",
  css: "text/css", json: "application/json", png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", gif: "image/gif",
  webp: "image/webp", svg: "image/svg+xml", mp3: "audio/mpeg", ogg: "audio/ogg", wav: "audio/wav", m4a: "audio/mp4",
  woff: "font/woff", woff2: "font/woff2", ttf: "font/ttf", wasm: "application/wasm", txt: "text/plain; charset=utf-8",
};
const typeOf = (path) => CONTENT_TYPES[path.split(".").pop()?.toLowerCase() ?? ""] ?? "application/octet-stream";

function scan(files) {
  const decoder = new TextDecoder();
  for (const [path, bytes] of Object.entries(files)) {
    if (!/\.(html?|js|mjs)$/i.test(path)) continue;
    const text = decoder.decode(bytes);
    for (const rule of DANGEROUS) {
      if (rule.re.test(text)) throw new ReviewError(`${rule.why} (${path})`);
    }
  }
}

async function publish(gameId, version, files) {
  const prefix = `games/${gameId}/v${version}`;
  for (const [path, bytes] of Object.entries(files)) {
    await r2.send(
      new PutObjectCommand({ Bucket: BUCKET, Key: `${prefix}/${path}`, Body: bytes, ContentType: typeOf(path), CacheControl: "public, max-age=3600" }),
    );
  }
  return prefix;
}

// Supabase는 실패해도 예외를 던지지 않아서 직접 확인해요
async function must(query) {
  const res = await query;
  if (res.error) throw new Error(res.error.message);
  return res.data;
}

const RETRY_LIMIT_MS = 24 * 60 * 60 * 1000;
let failed = false;
const DOWN = ["deleted", "hidden_copyright"];

async function processOne(v) {
  console.log(`· ${v.game_id} v${v.version_number} 검사 시작`);
  let game;
  let saved = false; // 게임이 새 버전으로 바뀐 뒤에는 탈락시키지 않아요
  try {
    game = await must(supabase.from("games").select("*").eq("id", v.game_id).single());
    // 내려간 게임의 새 버전은 공개 버킷에 올리지 않고 대기열에 둬요 (재게시되면 그때 검사해요)
    if (DOWN.includes(game.status)) return;

    const files = extract(v.upload_key, await downloadUpload(r2, v.upload_key));
    scan(files);
    const storagePath = await publish(v.game_id, v.version_number, files);

    // 신고 때문에 내려간 게임은 새 버전이 통과해도 공개 상태로 돌리지 않아요
    const nextStatus = ["pending", "published", "rejected", "uploading"].includes(game.status) ? "published" : game.status;
    // 검사하는 동안 상태가 바뀌었으면(저작권 신고 등) 덮어쓰지 않아요
    const updated = await must(
      supabase
        .from("games")
        .update({
          storage_path: storagePath, current_version: v.version_number, status: nextStatus, reject_reason: null, updated_at: new Date().toISOString(),
          ...("files_removed_at" in game ? { files_removed_at: null } : {}),
        })
        .eq("id", v.game_id)
        .eq("status", game.status)
        .select("id"),
    );
    if (!updated.length) {
      const now = await must(supabase.from("games").select("status").eq("id", v.game_id).single());
      if (DOWN.includes(now.status)) await removeFiles(BUCKET, `${storagePath}/`);
      return console.log("  검사 중에 게임 상태가 바뀌었어요. 다음 실행 때 다시 해요");
    }
    saved = true;
    // 게임을 먼저 바꾸고 마지막에 '통과'로 표시해요. 중간에 끊기면 대기 상태로 남아 다시 해요.
    await must(supabase.from("game_versions").update({ status: "passed", reviewed_at: new Date().toISOString() }).eq("id", v.id));
    await must(supabase.from("notifications").insert({ user_id: game.uploader_id, type: "review_passed", game_id: v.game_id }));
    console.log(`  ✓ 통과 → ${storagePath}`);
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    // 일시적인 오류는 '처음 실패한 때'부터 하루가 지나야 탈락이에요
    const firstFailed = v.first_failed_at ? new Date(v.first_failed_at).getTime() : null;
    const expired = firstFailed !== null && Date.now() - firstFailed > RETRY_LIMIT_MS;
    if (saved || (!(err instanceof ReviewError) && !(expired && game))) {
      failed = true;
      if (!saved && !firstFailed) await supabase.from("game_versions").update({ first_failed_at: new Date().toISOString() }).eq("id", v.id);
      console.error(`  ! 검사를 마치지 못했어요. 다음 실행 때 다시 해요: ${message}`);
      return;
    }
    const reason = err instanceof ReviewError ? message : "검사 중 오류가 계속 났어요. 다시 올려주세요";
    await must(supabase.from("game_versions").update({ status: "rejected", reject_reason: reason, reviewed_at: new Date().toISOString() }).eq("id", v.id));
    if (["pending", "uploading"].includes(game.status)) {
      await must(supabase.from("games").update({ status: "rejected", reject_reason: reason }).eq("id", v.game_id));
    }
    await must(supabase.from("notifications").insert({ user_id: game.uploader_id, type: "review_failed", game_id: v.game_id, message: reason }));
    console.log(`  ✗ 실패: ${reason} (${message})`);
  }
}

// 원본이 남아 있는지 (없으면 공개 파일을 지우지 않아요. 지우면 되살릴 수 없어요)
async function originalOf(game) {
  const version = await must(
    supabase.from("game_versions").select("upload_key").eq("game_id", game.id).eq("version_number", game.current_version).maybeSingle(),
  );
  if (!version) throw new Error("원본 버전 기록이 없어요");
  return { key: version.upload_key, bytes: await downloadUpload(r2, version.upload_key) };
}

async function removeFiles(Bucket, prefix) {
  for (;;) {
    const list = await r2.send(new ListObjectsV2Command({ Bucket, Prefix: prefix }));
    const keys = (list.Contents ?? []).map((o) => o.Key);
    for (const Key of keys) await r2.send(new DeleteObjectCommand({ Bucket, Key }));
    if (!list.IsTruncated || !keys.length) return;
  }
}

// 탈퇴한 회원의 파일(공개본·미리보기·원본)은 모두 지워요. 저작권 신고가 있었던 게임은 원본을 남겨요.
async function purgeWithdrawn() {
  const res = await supabase
    .from("games")
    .select("id,profiles!games_uploader_id_fkey!inner(withdrawn_at),copyright_claims(id)")
    .eq("status", "deleted")
    .is("purged_at", null)
    .not("profiles.withdrawn_at", "is", null)
    .limit(500);
  // 마이그레이션이 아직 적용되지 않았으면 건너뛰어요
  if (res.error) return console.log(`탈퇴 회원 파일 정리를 건너뛰었어요: ${res.error.message}`);
  for (const game of res.data) {
    if (game.copyright_claims.length) continue;
    try {
      await removeFiles(BUCKET, `games/${game.id}/`);
      await removeFiles(BUCKET, `thumbnails/${game.id}/`);
      for (const bucket of new Set([uploadBucket(), BUCKET])) await removeFiles(bucket, `uploads/${game.id}/`);
      const now = new Date().toISOString();
      await must(supabase.from("games").update({ purged_at: now, files_removed_at: now }).eq("id", game.id));
      console.log(`· ${game.id} 탈퇴한 회원의 파일을 지웠어요`);
    } catch (err) {
      failed = true;
      console.error(`  ! ${game.id} 탈퇴 회원 파일 정리 실패: ${err.message ?? err}`);
    }
  }
}

// 저작권·삭제로 내려간 게임은 주소를 알아도 열리지 않게 하고, 재게시된 게임은 되살려요
async function syncTakedowns() {
  const columns = "id,status,current_version,storage_path,files_removed_at";
  const down = await supabase
    .from("games")
    .select(columns)
    .in("status", ["hidden_copyright", "deleted"])
    .is("files_removed_at", null)
    .not("storage_path", "is", null)
    .limit(500);
  // 마이그레이션이 아직 적용되지 않았으면 건너뛰어요
  if (down.error) return console.log(`내린 게임 파일 정리를 건너뛰었어요: ${down.error.message}`);
  const restored = await must(supabase.from("games").select(columns).eq("status", "published").not("files_removed_at", "is", null).limit(500));

  for (const game of down.data) {
    try {
      await originalOf(game);
      await removeFiles(BUCKET, `games/${game.id}/`);
      await must(supabase.from("games").update({ files_removed_at: new Date().toISOString() }).eq("id", game.id));
      console.log(`· ${game.id} 내려간 게임의 공개 파일을 지웠어요`);
    } catch (err) {
      failed = true;
      console.error(`  ! ${game.id} 파일 정리 실패: ${err.message ?? err}`);
    }
  }
  for (const game of restored) {
    try {
      const original = await originalOf(game);
      const files = extract(original.key, original.bytes);
      scan(files); // 업로드 주소가 살아 있는 동안 원본이 바뀌었을 수 있어요
      await publish(game.id, game.current_version, files);
      await must(supabase.from("games").update({ files_removed_at: null }).eq("id", game.id));
      console.log(`· ${game.id} 재게시된 게임의 파일을 되살렸어요`);
    } catch (err) {
      failed = true;
      console.error(`  ! ${game.id} 되살리기 실패: ${err.message ?? err}`);
    }
  }
}

async function runOnce() {
  // DB 함수가 썸네일 주소를 확인할 때 쓰는 값이에요 (표가 아직 없으면 그냥 지나가요)
  const origin = process.env.NEXT_PUBLIC_GAME_ORIGIN?.replace(/\/+$/, "");
  if (origin) await supabase.from("app_settings").upsert({ key: "game_origin", value: origin });

  await purgeWithdrawn();
  await syncTakedowns();

  const data = await must(
    supabase
      .from("game_versions")
      .select("*,games!inner(status)")
      .eq("status", "pending")
      .not("games.status", "in", "(deleted,hidden_copyright)")
      .order("created_at")
      .limit(20),
  );
  if (!data.length) return console.log("검사할 업로드가 없어요");
  for (const v of data) await processOne(v);
}

if (process.argv.includes("--watch")) {
  console.log("30초마다 검사 대기열을 확인해요 (멈추려면 Ctrl+C)");
  for (;;) {
    await runOnce().catch((e) => console.error(e));
    await new Promise((r) => setTimeout(r, 30_000));
  }
} else {
  await runOnce();
  // 다시 해야 하는 일이 남으면 Actions에 실패로 보여요
  if (failed) process.exitCode = 1;
}
