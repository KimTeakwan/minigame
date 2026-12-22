// 게임 검사 규칙. 검수 워커(review-worker.mjs), 공식 게임 검사(check-game.mjs),
// 공식 게임 올리기(publish-official-games.mjs)가 같이 써요.

// 모든 업로드 게임에서 나오면 안 되는 코드 패턴. 걸리면 검사 실패로 처리하고 사유를 알려줘요.
export const DANGEROUS = [
  { re: /document\.cookie/i, why: "쿠키에 접근하는 코드가 있어요" },
  { re: /(top|parent)\.location\s*(=|\.href\s*=|\.replace|\.assign)/i, why: "바깥 페이지를 다른 곳으로 보내는 코드가 있어요" },
  { re: /<form[^>]+action\s*=\s*["']https?:/i, why: "외부 사이트로 정보를 보내는 입력 양식이 있어요" },
  { re: /(eval|Function)\s*\(\s*atob\s*\(/i, why: "숨겨진 코드를 실행하는 부분이 있어요" },
  { re: /coinhive|cryptonight|coin-hive|webminer/i, why: "채굴 코드로 보이는 부분이 있어요" },
];

// 공식 게임에만 추가로 거는 규칙 (games/README.md "게임 규칙")
export const OFFICIAL_RULES = [
  { re: /https?:\/\/(?!www\.w3\.org\/)/i, why: "외부 주소가 들어 있어요. 모든 걸 index.html 안에 넣어야 해요" },
  { re: /\b(localStorage|sessionStorage|indexedDB)\b/, why: "저장소(localStorage 등)를 써요. 사이트 iframe에서는 오류가 나요" },
  { re: /(^|[^.\w$])(alert|confirm|prompt)\s*\(/m, why: "alert/confirm/prompt를 써요. 사이트 iframe에서는 막혀 있어요" },
  { re: /window\.open\s*\(/, why: "window.open을 써요. 사이트 iframe에서는 막혀 있어요" },
  { re: /requestFullscreen/, why: "전체화면을 직접 요청해요. 전체화면은 사이트 버튼이 맡아요" },
];

export const CATEGORIES = ["액션", "퍼즐", "캐주얼", "아케이드", "리듬", "스포츠", "기타"];
export const MAX_OFFICIAL_HTML_BYTES = 1024 * 1024;
export const SLUG_RE = /^[a-z0-9]+(-[a-z0-9]+)*$/;
export const ALLOWED_FILES = ["index.html", "game.json", "thumbnail.png"];

// game.json 확인. 문제 목록을 돌려줘요 (비어 있으면 통과).
export function validateGameJson(meta) {
  const errors = [];
  const str = (v) => typeof v === "string";
  if (!str(meta.title) || !meta.title.trim() || meta.title.length > 60) errors.push("title은 1~60자여야 해요");
  if (!str(meta.description) || !meta.description.trim() || meta.description.length > 2000) errors.push("description은 1~2000자여야 해요");
  if (!str(meta.howto) || !meta.howto.trim() || meta.howto.length > 1000) errors.push("howto는 1~1000자여야 해요");
  if (!CATEGORIES.includes(meta.category)) errors.push(`category는 ${CATEGORIES.join(", ")} 중 하나여야 해요`);
  if (!Array.isArray(meta.tags) || meta.tags.length > 10 || meta.tags.some((t) => !str(t) || !t.trim() || t.length > 20)) {
    errors.push("tags는 20자 이하 글자 최대 10개여야 해요");
  }
  if (!["keyboard", "touch", "both"].includes(meta.controls)) errors.push("controls는 keyboard, touch, both 중 하나여야 해요");
  if (typeof meta.leaderboard !== "boolean") errors.push("leaderboard는 true 또는 false여야 해요");
  if (!["asc", "desc"].includes(meta.score_order)) errors.push("score_order는 asc 또는 desc여야 해요");
  if (meta.ai_tool !== "Claude") errors.push('ai_tool은 "Claude"여야 해요');
  if (meta.idea !== undefined && (!str(meta.idea) || !meta.idea.trim())) errors.push("idea는 글자여야 해요 (없으면 항목을 빼요)");
  if (meta.multiplayer !== undefined && typeof meta.multiplayer !== "boolean") errors.push("multiplayer는 true 또는 false여야 해요");
  if (meta.multiplayer === true) {
    if (!Number.isInteger(meta.max_players) || meta.max_players < 2 || meta.max_players > 8) errors.push("멀티 게임은 max_players가 2~8이어야 해요");
  } else if (meta.max_players !== undefined) {
    errors.push("max_players는 멀티 게임(multiplayer: true)에만 적어요");
  }
  const known = ["title", "description", "howto", "category", "tags", "controls", "leaderboard", "score_order", "ai_tool", "idea", "multiplayer", "max_players"];
  for (const k of Object.keys(meta)) if (!known.includes(k)) errors.push(`모르는 항목이 있어요: ${k}`);
  return errors;
}

// 50스테이지 규칙 (2026-12-22 소유자 결정). 이날 이후 새로 만드는 공식 게임부터 적용해요.
// 게임은 window.__studio.plan()으로 스테이지 50개의 구성을 돌려줘요:
//   [{ stage: 1, parts: ["굴러오는 돌", "좁은 길"], level: 1, boss: false }, ...]
//   parts = 그 스테이지에 나오는 재료(장애물·적·규칙·변주) 이름, level = 난이도 값
// 재료는 여러 스테이지에 다시 쓰이는 것만 재료로 세요. 한 스테이지에만 붙은 이름("변주7" 같은 꼬리표)으로
// 구성을 다르게 보이게 할 수 없어요. 예외로 보스 스테이지는 그 보스만의 재료를 세요.
export const STAGE_RULES = { count: 50, chapter: 10, bossStages: [10, 20, 30, 40, 50], minParts: 12 };
export const STAGE_RULES_FROM = Date.parse("2026-12-23T00:00:00+09:00"); // 이 시각 이후 저장소에 처음 들어온 게임부터

// 스테이지 계획 확인. { errors, warnings }를 돌려줘요 (errors가 비어 있으면 통과).
export function validateStagePlan(plan) {
  const errors = [];
  const warnings = [];
  const { count, chapter, bossStages, minParts } = STAGE_RULES;
  if (!Array.isArray(plan)) return { errors: ["plan()이 배열을 돌려주지 않아요"], warnings };
  if (plan.length !== count) errors.push(`스테이지가 ${count}개여야 해요 (지금 ${plan.length}개)`);

  const partsOf = (s) => [...new Set((Array.isArray(s?.parts) ? s.parts : []).filter((p) => typeof p === "string" && p.trim()).map((p) => p.trim()))];
  const uses = new Map(); // 재료 → 나온 스테이지 수
  for (const s of plan) for (const p of partsOf(s)) uses.set(p, (uses.get(p) ?? 0) + 1);

  const seen = new Map(); // 구성 → 처음 나온 스테이지
  const firstChapterOf = new Map(); // 재료 → 처음 나온 구역
  plan.forEach((s, i) => {
    const n = i + 1;
    const isBoss = bossStages.includes(n);
    if (!s || s.stage !== n) errors.push(`${n}번째 항목의 stage가 ${n}이 아니에요`);
    const all = partsOf(s);
    const parts = isBoss ? all : all.filter((p) => uses.get(p) >= 2);
    if (!all.length) errors.push(`${n}스테이지에 재료(parts)가 없어요`);
    else if (!parts.length) errors.push(`${n}스테이지의 재료가 모두 이 스테이지에만 있어요. 여러 스테이지에 쓰이는 재료로 짜요`);
    if (typeof s?.level !== "number" || !Number.isFinite(s.level)) errors.push(`${n}스테이지의 난이도(level)가 숫자가 아니에요`);
    else if (i > 0 && typeof plan[i - 1]?.level === "number" && !(s.level > plan[i - 1].level)) {
      errors.push(`${n}스테이지가 ${n - 1}스테이지보다 어렵지 않아요 (level ${s.level} ≤ ${plan[i - 1].level})`);
    }
    if (Boolean(s?.boss) !== isBoss) {
      errors.push(isBoss ? `${n}스테이지는 보스여야 해요` : `${n}스테이지는 보스가 아니어야 해요 (보스는 ${bossStages.join("·")})`);
    }
    if (parts.length) {
      const key = [...parts].sort().join(" + ");
      if (seen.has(key)) errors.push(`${n}스테이지가 ${seen.get(key)}스테이지와 구성이 같아요 (${key})`);
      else seen.set(key, n);
    }
    const ch = Math.ceil(n / chapter);
    for (const p of parts) if (!firstChapterOf.has(p)) firstChapterOf.set(p, ch);
    // 뒤 스테이지가 앞 스테이지 재료의 일부만 쓰면 "같은 걸 덜 하는" 반복일 수 있어요
    if (!isBoss) {
      for (let j = 0; j < i; j++) {
        const prev = new Set(partsOf(plan[j]));
        if (parts.length && parts.length < prev.size && parts.every((p) => prev.has(p))) {
          warnings.push(`${n}스테이지 재료가 ${j + 1}스테이지 재료의 일부뿐이에요. 새로운 게 있는지 확인해요`);
          break;
        }
      }
    }
  });

  if (firstChapterOf.size < minParts) errors.push(`재료 종류가 ${minParts}가지 이상이어야 해요 (지금 ${firstChapterOf.size}가지)`);
  for (let ch = 2; ch <= Math.ceil(count / chapter); ch++) {
    if (![...firstChapterOf.values()].includes(ch)) errors.push(`${(ch - 1) * chapter + 1}~${ch * chapter}스테이지 구역에 처음 나오는 재료가 없어요`);
  }
  return { errors, warnings: [...new Set(warnings)].slice(0, 5) };
}

// 텍스트 파일 한 개에 대해 패턴 검사. 걸린 사유 목록을 돌려줘요.
export function scanText(text, rules) {
  return rules.filter((r) => r.re.test(text)).map((r) => r.why);
}
