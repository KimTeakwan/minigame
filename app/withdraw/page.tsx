import { redirect } from "next/navigation";
import { after } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { requestReview } from "@/lib/request-review";

export const metadata = { title: "회원 탈퇴" };

async function withdraw(formData: FormData) {
  "use server";
  if (formData.get("agree") !== "on") redirect("/withdraw?error=agree");
  const supabase = await createClient();
  const { error } = await supabase.rpc("delete_my_account");
  if (error) redirect(`/withdraw?error=${error.code === "P0001" ? "blocked" : "failed"}`);
  // 계정은 이미 지워졌으니 이 브라우저의 로그인 쿠키만 지워요
  await supabase.auth.signOut({ scope: "local" });
  after(requestReview); // 올렸던 파일을 바로 지워요
  redirect("/login");
}

const ERRORS: Record<string, string> = {
  agree: "안내를 확인했다고 체크해주세요",
  blocked: "관리자·공식 계정은 여기서 탈퇴할 수 없어요",
  failed: "탈퇴하지 못했어요. 잠시 뒤에 다시 해주세요",
};

export default async function WithdrawPage({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const { error } = await searchParams;

  return (
    <div className="mx-auto flex w-full max-w-[520px] flex-col gap-5 rounded-2xl border border-line bg-surface p-7">
      <h1 className="m-0 text-[24px] font-black">회원 탈퇴</h1>
      <ul className="m-0 flex list-disc flex-col gap-1.5 pl-5 text-body">
        <li>이메일·카카오·구글 로그인 정보와 닉네임, 자기소개를 지워요.</li>
        <li>올린 게임은 모두 삭제돼요.</li>
        <li>좋아요, 점수, 플레이 기록을 지워요. 댓글도 지우고, 답글이 달린 댓글은 내용만 비워요.</li>
        <li>저작권 신고가 있었던 게임의 기록은 3년 동안 보관해요.</li>
        <li>탈퇴한 뒤에는 되돌릴 수 없어요.</li>
      </ul>
      {error && ERRORS[error] && <p className="m-0 text-sm font-bold text-danger">{ERRORS[error]}</p>}
      <form action={withdraw} className="flex flex-col gap-4">
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" name="agree" required />
          위 내용을 확인했고 탈퇴할게요
        </label>
        <button type="submit" className="h-11 rounded-full border border-line-strong font-bold text-danger">
          탈퇴하기
        </button>
      </form>
    </div>
  );
}
