// 업로드가 끝나면 검수 워크플로(.github/workflows/review-worker.yml)를 바로 실행해요.
// 서버에서만 import 하세요. GITHUB_DISPATCH_TOKEN이 없으면 아무것도 안 하고, 예약 실행이 처리해요.
export async function requestReview() {
  const token = process.env.GITHUB_DISPATCH_TOKEN;
  if (!token) return;
  const repo = process.env.GITHUB_REPO || "KimTeakwan/minigame";
  try {
    const res = await fetch(`https://api.github.com/repos/${repo}/actions/workflows/review-worker.yml/dispatches`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, Accept: "application/vnd.github+json" },
      body: JSON.stringify({ ref: "main" }),
    });
    if (!res.ok) console.error(`검수를 바로 부르지 못했어요 (${res.status})`);
  } catch (err) {
    console.error("검수를 바로 부르지 못했어요", err);
  }
}
