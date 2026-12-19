-- 운영자(공식 계정·관리자)는 하루 업로드 개수 제한을 받지 않아요. 일반 회원은 그대로 하루 5개예요.
-- create_game_upload 를 그대로 다시 정의하고, 개수 확인 한 줄만 바꿨어요. (init.sql 의 원본에서 복사)

create or replace function public.create_game_upload(
  p_game_id uuid,
  p_title text, p_description text, p_howto text,
  p_category_id int, p_tags text[], p_controls text, p_ai_tool text,
  p_leaderboard boolean, p_score_order text,
  p_file_name text
) returns table (game_id uuid, version_number int, upload_key text)
language plpgsql security definer set search_path = '' as $$
declare
  v_me public.profiles;
  v_today int;
  v_game uuid := p_game_id;
  v_version int;
  v_key text;
begin
  select * into v_me from public.profiles where id = auth.uid();
  if v_me.id is null then raise exception '로그인이 필요해요'; end if;
  if v_me.status = 'banned' then raise exception '이용이 정지된 계정이에요'; end if;
  if v_me.status = 'suspended' and v_me.suspended_until > now() then
    raise exception '업로드가 정지된 계정이에요 (% 까지)', to_char(v_me.suspended_until at time zone 'Asia/Seoul', 'YYYY-MM-DD');
  end if;

  select count(*) into v_today from public.game_versions gv
    join public.games g on g.id = gv.game_id
    where g.uploader_id = auth.uid()
      and (gv.created_at at time zone 'Asia/Seoul')::date = (now() at time zone 'Asia/Seoul')::date;
  if not (v_me.is_official or v_me.role = 'admin') and v_today >= 5 then raise exception '오늘은 더 올릴 수 없어요 (하루 5개)'; end if;

  if v_game is null then
    insert into public.games (uploader_id, title, description, howto, category_id, tags, controls, ai_tool, leaderboard_enabled, score_order)
      values (auth.uid(), p_title, p_description, p_howto, p_category_id, coalesce(p_tags, '{}'), p_controls, p_ai_tool,
              coalesce(p_leaderboard, false), coalesce(p_score_order, 'desc'))
      returning id into v_game;
  else
    if not exists (select 1 from public.games where id = v_game and uploader_id = auth.uid() and status <> 'deleted') then
      raise exception '내 게임이 아니에요';
    end if;
    update public.games set title = p_title, description = p_description, howto = p_howto,
      category_id = p_category_id, tags = coalesce(p_tags, '{}'), controls = p_controls, ai_tool = p_ai_tool,
      leaderboard_enabled = coalesce(p_leaderboard, false), score_order = coalesce(p_score_order, 'desc'),
      updated_at = now()
      where id = v_game;
  end if;

  select coalesce(max(gv.version_number), 0) + 1 into v_version from public.game_versions gv where gv.game_id = v_game;
  v_key := 'uploads/' || v_game || '/v' || v_version || '/' || regexp_replace(p_file_name, '[^A-Za-z0-9._-]', '_', 'g');

  insert into public.game_versions (game_id, version_number, upload_key) values (v_game, v_version, v_key);
  return query select v_game, v_version, v_key;
end;
$$;
