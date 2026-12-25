-- 점수 판정 바꾸기, 정지 계정 제한, 썸네일 주소 확인, 저작권 신고 횟수 제한, 관리자 알림, 플레이 시간

-- ---------------------------------------------------------------------
-- 1. 영구 정지 계정은 댓글·좋아요·신고·점수 등록을 못 해요 (업로드는 원래 막혀 있어요)
-- ---------------------------------------------------------------------
create function public.is_banned() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where id = auth.uid() and status = 'banned');
$$;

create policy "banned cannot comment" on public.comments as restrictive for insert to authenticated
  with check (not (select public.is_banned()));
create policy "banned cannot like" on public.likes as restrictive for insert to authenticated
  with check (not (select public.is_banned()));
create policy "banned cannot report" on public.reports as restrictive for insert to authenticated
  with check (not (select public.is_banned()));

-- ---------------------------------------------------------------------
-- 2. 리더보드 비정상 점수 판정
--    예전: 지금 1등의 10배를 넘으면 표시 → 첫 기록이 낮으면 정상 점수가 빠졌어요.
--    지금: 기록이 있는 사람이 10명 넘게 모인 뒤에, 사람별 최고 기록의 상위 5% 값의 10배를 넘을 때만 표시해요.
--    돌려주는 값: 리더보드에 바로 올랐으면 true, 검토 대상이면 false.
-- ---------------------------------------------------------------------
drop function public.submit_score(uuid, double precision);
create function public.submit_score(p_play_id uuid, p_score double precision) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_play public.plays;
  v_game public.games;
  v_users int;
  v_edge double precision;
  v_flag boolean := false;
begin
  if public.is_banned() then raise exception '이용이 정지된 계정이에요'; end if;
  select * into v_play from public.plays where id = p_play_id;
  if v_play.id is null or v_play.user_id is distinct from auth.uid() then raise exception '잘못된 플레이예요'; end if;
  select * into v_game from public.games where id = v_play.game_id;
  if not v_game.leaderboard_enabled then raise exception '리더보드를 쓰지 않는 게임이에요'; end if;
  if p_score is null or p_score = 'NaN'::double precision or abs(p_score) > 1e12 then
    raise exception '점수가 올바르지 않아요';
  end if;
  -- 3초도 안 돼서 들어온 점수는 받지 않아요
  if now() - v_play.started_at < interval '3 seconds' then raise exception '너무 빨리 들어온 점수예요'; end if;

  select count(*),
         percentile_cont(case when v_game.score_order = 'desc' then 0.95 else 0.05 end) within group (order by b.best)
    into v_users, v_edge
    from (
      select case when v_game.score_order = 'desc' then max(s.score) else min(s.score) end as best
        from public.scores s where s.game_id = v_game.id and not s.flagged
       group by s.user_id
    ) b;
  if v_users >= 10 and v_edge > 0 then
    v_flag := case when v_game.score_order = 'desc' then p_score > v_edge * 10 else p_score < v_edge / 10 end;
  elsif v_users > 0 and v_edge > 0 then
    -- 기록한 사람이 적을 때는 터무니없는 값(100배)만 걸러요
    v_flag := case when v_game.score_order = 'desc' then p_score > v_edge * 100 else p_score < v_edge / 100 end;
  end if;

  insert into public.scores (game_id, user_id, play_id, score, flagged)
    values (v_game.id, auth.uid(), p_play_id, p_score, v_flag);
  return not v_flag;
end;
$$;

-- 관리자가 의심 점수를 인정하거나(p_keep) 지워요
create function public.admin_resolve_score(p_score_id uuid, p_keep boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '관리자만 할 수 있어요'; end if;
  if p_keep then
    update public.scores set flagged = false where id = p_score_id;
  else
    delete from public.scores where id = p_score_id;
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- 3. 썸네일 주소는 우리 게임 도메인의 그 게임 폴더만 (API를 거치지 않고 함수를 바로 불러도)
--    게임 도메인은 검수 워커가 app_settings 에 적어요. 아직 없으면 경로 모양만 확인해요.
-- ---------------------------------------------------------------------
create table public.app_settings (
  key text primary key,
  value text not null
);
alter table public.app_settings enable row level security;
revoke all on public.app_settings from anon, authenticated;

create or replace function public.complete_game_upload(p_game_id uuid, p_version int, p_thumbnail_url text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_origin text;
begin
  if not exists (select 1 from public.games where id = p_game_id and uploader_id = auth.uid()) then
    raise exception '내 게임이 아니에요';
  end if;
  if p_thumbnail_url is not null then
    select value into v_origin from public.app_settings where key = 'game_origin';
    if p_thumbnail_url !~ ('^https?://[^/?#]+(/[^?#]*)?/thumbnails/' || p_game_id::text || '/v[0-9]+\.(png|jpg|webp)$')
       or (v_origin is not null and not starts_with(p_thumbnail_url, v_origin || '/thumbnails/' || p_game_id::text || '/')) then
      raise exception '썸네일 주소가 올바르지 않아요';
    end if;
  end if;
  update public.game_versions set status = 'pending'
    where game_id = p_game_id and version_number = p_version and status = 'uploading';
  update public.games set
      status = case when status in ('uploading', 'rejected') then 'pending' else status end,
      thumbnail_url = coalesce(p_thumbnail_url, thumbnail_url),
      updated_at = now()
    where id = p_game_id;
end;
$$;

-- ---------------------------------------------------------------------
-- 4. 저작권 신고 횟수 제한 (신고 한 번에 게임이 바로 내려가서, 자동으로 쏟아붓는 걸 막아요)
--    같은 이메일 하루 5건, 사이트 전체 1시간 20건
-- ---------------------------------------------------------------------
create function public.limit_copyright_claims() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('copyright_claims', 0));
  if (select count(*) from public.copyright_claims
       where lower(claimant_email) = lower(new.claimant_email) and created_at > now() - interval '24 hours') >= 5
     or (select count(*) from public.copyright_claims where created_at > now() - interval '1 hour') >= 20 then
    raise exception '신고가 많아 지금은 접수할 수 없어요. 잠시 뒤 다시 시도하거나 신고 접수 담당자에게 알려주세요';
  end if;
  return new;
end;
$$;
create trigger copyright_claims_limit before insert on public.copyright_claims
  for each row execute function public.limit_copyright_claims();

-- ---------------------------------------------------------------------
-- 5. 신고·저작권 접수를 관리자에게 알려요
-- ---------------------------------------------------------------------
alter table public.notifications drop constraint notifications_type_check;
alter table public.notifications add constraint notifications_type_check check (type in (
  'comment', 'reply', 'like',
  'review_passed', 'review_failed',
  'hidden_by_reports', 'game_restored', 'game_removed', 'strike',
  'copyright_takedown', 'copyright_restored',
  'admin_report', 'admin_claim'
));

create function public.notify_admins_of_report() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- 같은 게임의 안 읽은 알림이 있으면 숫자만 올려요
  update public.notifications n set count = n.count + 1, created_at = now()
    from public.profiles p
   where p.id = n.user_id and p.role = 'admin' and n.type = 'admin_report'
     and n.game_id is not distinct from new.game_id and not n.is_read;
  insert into public.notifications (user_id, type, game_id)
    select p.id, 'admin_report', new.game_id from public.profiles p
     where p.role = 'admin' and not exists (
       select 1 from public.notifications n
        where n.user_id = p.id and n.type = 'admin_report' and n.game_id is not distinct from new.game_id and not n.is_read);
  return new;
end;
$$;
create trigger reports_notify_admins after insert on public.reports
  for each row execute function public.notify_admins_of_report();

create function public.notify_admins_of_claim() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.notifications (user_id, type, game_id, claim_id)
    select p.id, 'admin_claim', new.game_id, new.id from public.profiles p where p.role = 'admin';
  return new;
end;
$$;
create trigger copyright_claims_notify_admins after insert on public.copyright_claims
  for each row execute function public.notify_admins_of_claim();

-- ---------------------------------------------------------------------
-- 6. 플레이 시간: 접속 알림(heartbeat) 때 마지막으로 본 시각을 남겨요 (30초 단위라 대략이에요)
-- ---------------------------------------------------------------------
alter table public.plays add column last_seen_at timestamptz;

create or replace function public.heartbeat(p_game_id uuid, p_keep_room boolean default false) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception '로그인이 필요해요'; end if;
  if not exists (select 1 from public.games where id = p_game_id and status = 'published') then return; end if;

  insert into public.live_players (user_id, game_id, room_id, last_seen)
    values (auth.uid(), p_game_id, null, now())
  on conflict (user_id) do update set
    room_id = case when p_keep_room and public.live_players.game_id = excluded.game_id
                   then public.live_players.room_id end,
    game_id = excluded.game_id,
    last_seen = now();

  update public.plays set last_seen_at = now()
   where id = (select id from public.plays
                where user_id = auth.uid() and game_id = p_game_id and started_at > now() - interval '6 hours'
                order by started_at desc limit 1);
end;
$$;

create function public.admin_playtime(p_days int default 30)
returns table (game_id uuid, title text, players bigint, plays bigint, avg_seconds int)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '관리자만 할 수 있어요'; end if;
  return query
    select g.id, g.title, count(distinct p.user_id), count(*),
           coalesce(avg(extract(epoch from p.last_seen_at - p.started_at)), 0)::int
      from public.plays p join public.games g on g.id = p.game_id
     where p.started_at > now() - make_interval(days => p_days)
     group by g.id, g.title
     order by count(*) desc
     limit 50;
end;
$$;

-- ---------------------------------------------------------------------
-- 7. 내 정보·유저 관리용 함수
--    다음 마이그레이션에서 profiles의 정지·경고 컬럼을 남이 못 읽게 막으려면 화면이 먼저 이 함수를 써야 해요.
-- ---------------------------------------------------------------------
create function public.my_profile() returns public.profiles
language sql stable security definer set search_path = '' as $$
  select * from public.profiles where id = auth.uid();
$$;

create function public.admin_list_users(p_query text default null) returns setof public.profiles
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '관리자만 할 수 있어요'; end if;
  return query
    select * from public.profiles p
     where p_query is null or p_query = '' or strpos(lower(p.nickname), lower(p_query)) > 0
     order by p.created_at desc limit 50;
end;
$$;

-- ---------------------------------------------------------------------
-- 8. 외래 키 인덱스 (Supabase 성능 점검에서 알려준 것)
-- ---------------------------------------------------------------------
create index comments_parent_idx on public.comments (parent_id);
create index comments_user_idx on public.comments (user_id);
create index copyright_claims_game_idx on public.copyright_claims (game_id);
create index games_category_idx on public.games (category_id);
create index likes_user_idx on public.likes (user_id);
create index notifications_game_idx on public.notifications (game_id);
create index scores_user_idx on public.scores (user_id);

-- ---------------------------------------------------------------------
-- 실행 권한: 로그인한 회원만 (트리거 함수는 직접 부를 수 없게)
-- ---------------------------------------------------------------------
revoke execute on function
  public.is_banned(), public.submit_score(uuid, double precision), public.admin_resolve_score(uuid, boolean),
  public.admin_playtime(int), public.my_profile(), public.admin_list_users(text)
  from public, anon;
grant execute on function
  public.is_banned(), public.submit_score(uuid, double precision), public.admin_resolve_score(uuid, boolean),
  public.admin_playtime(int), public.my_profile(), public.admin_list_users(text)
  to authenticated;
revoke execute on function
  public.limit_copyright_claims(), public.notify_admins_of_report(), public.notify_admins_of_claim()
  from public, anon, authenticated;
