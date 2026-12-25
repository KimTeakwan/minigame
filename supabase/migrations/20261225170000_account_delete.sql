-- 회원 탈퇴. 로그인 계정(auth.users: 이메일·카카오·구글 연결 정보)은 지우고,
-- 프로필은 누구인지 알 수 없게 비운 채 남겨요. 저작권 신고 기록(3년 보관)이 게임에 연결돼 있어서예요.
alter table public.profiles drop constraint profiles_id_fkey;
alter table public.profiles add column withdrawn_at timestamptz;
alter table public.games add column purged_at timestamptz; -- 탈퇴한 회원의 파일을 모두 지운 때 (검수 워커)

create function public.delete_my_account() returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_me public.profiles;
begin
  select * into v_me from public.profiles where id = auth.uid() for update;
  if v_me.id is null or v_me.withdrawn_at is not null then raise exception '로그인이 필요해요'; end if;
  if v_me.role = 'admin' or v_me.is_official then
    raise exception '관리자·공식 계정은 여기서 탈퇴할 수 없어요';
  end if;

  -- 게임은 내려요. 저작권 신고가 없는 게임은 내용도 비워요. 파일은 검수 워커가 지워요.
  update public.games set status = 'deleted', updated_at = now() where uploader_id = v_me.id;
  update public.games g
     set title = '삭제된 게임', description = null, howto = null, tags = '{}', thumbnail_url = null, ai_tool = null
   where g.uploader_id = v_me.id
     and not exists (select 1 from public.copyright_claims c where c.game_id = g.id);

  -- 다른 사람의 답글이 달린 댓글은 내용만 비우고, 나머지는 지워요
  update public.comments c set content = '삭제된 댓글이에요'
   where c.user_id = v_me.id
     and exists (select 1 from public.comments r where r.parent_id = c.id and r.user_id <> v_me.id);
  delete from public.comments c
   where c.user_id = v_me.id
     and not exists (select 1 from public.comments r where r.parent_id = c.id and r.user_id <> v_me.id);

  delete from public.likes where user_id = v_me.id;
  delete from public.scores where user_id = v_me.id;
  delete from public.plays where user_id = v_me.id;
  delete from public.live_players where user_id = v_me.id;
  delete from public.reports where reporter_id = v_me.id;
  delete from public.notifications where user_id = v_me.id or actor_id = v_me.id;

  -- 남은 로그인 토큰으로 댓글·업로드를 못 하게 '정지' 상태로 둬요
  update public.profiles
     set nickname = null, avatar_url = null, bio = null, age_confirmed = false,
         status = 'banned', suspended_until = null, withdrawn_at = now()
   where id = v_me.id;

  delete from auth.users where id = v_me.id;
end;
$$;

-- 탈퇴한 회원의 게임은 다시 공개되지 않아요 (저작권 재게시 처리 등)
create function public.keep_withdrawn_deleted() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'deleted'
     and exists (select 1 from public.profiles where id = new.uploader_id and withdrawn_at is not null) then
    new.status := 'deleted';
  end if;
  return new;
end;
$$;
create trigger games_keep_withdrawn_deleted before update of status on public.games
  for each row execute function public.keep_withdrawn_deleted();

revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
revoke execute on function public.keep_withdrawn_deleted() from public, anon, authenticated;
