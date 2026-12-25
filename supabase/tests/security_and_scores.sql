-- 마이그레이션 동작 확인. scripts/test-db.sh 가 빈 DB에 마이그레이션을 적용한 뒤 실행해요. 틀리면 예외가 나요.
insert into auth.users (id) select ('00000000-0000-0000-0000-0000000000' || lpad(i::text, 2, '0'))::uuid from generate_series(1, 14) i;
update public.profiles set nickname = 'u' || right(id::text, 2), age_confirmed = true;
update public.profiles set role = 'admin' where nickname = 'u01';
insert into public.games (id, uploader_id, title, category_id, controls, status, leaderboard_enabled, storage_path)
  values ('10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002', 'g', 1, 'both', 'published', true, 'x');

create function pg_temp.as_user(n int) returns void language sql as $$
  select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000' || lpad(n::text, 2, '0'), false);
$$;
-- 플레이를 만들고 점수를 넣어요
create function pg_temp.play(n int, p_score double precision) returns boolean language plpgsql as $$
declare v uuid;
begin
  perform pg_temp.as_user(n);
  insert into public.plays (game_id, user_id, started_at) values ('10000000-0000-0000-0000-000000000001', auth.uid(), now() - interval '1 minute') returning id into v;
  return public.submit_score(v, p_score);
end $$;
create function pg_temp.expect_error(q text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then return; end;
  raise exception '오류가 나야 해요: %', q;
end $$;

do $$
declare i int; v uuid;
begin
  -- 첫 기록이 낮아도 높은 점수가 빠지지 않아요
  assert pg_temp.play(2, 50), '첫 점수';
  assert pg_temp.play(3, 5000), '100배 점수도 기록이 적을 때는 올라가요';
  for i in 4..11 loop perform pg_temp.play(i, 1000 * i); end loop;
  assert not pg_temp.play(12, 100000000), '10명 뒤에는 터무니없는 점수를 걸러요';
  assert pg_temp.play(13, 20000), '정상 점수는 올라가요';

  select id into v from public.scores where flagged;
  perform pg_temp.as_user(2);
  perform pg_temp.expect_error(format('select public.admin_resolve_score(%L, true)', v));
  perform pg_temp.as_user(1);
  perform public.admin_resolve_score(v, true);
  assert not exists (select 1 from public.scores where flagged);
  assert (select count(*) from public.admin_playtime(30)) = 1;
  assert (select count(*) from public.admin_list_users('u0')) = 9;

  -- 플레이 시간
  perform pg_temp.as_user(13);
  perform public.heartbeat('10000000-0000-0000-0000-000000000001');
  assert exists (select 1 from public.plays where user_id = auth.uid() and last_seen_at is not null);

  -- 썸네일 주소
  perform pg_temp.as_user(2);
  perform pg_temp.expect_error($q$select public.complete_game_upload('10000000-0000-0000-0000-000000000001', 1, 'https://evil.test/a.png')$q$);
  perform public.complete_game_upload('10000000-0000-0000-0000-000000000001', 1, 'https://play.test/thumbnails/10000000-0000-0000-0000-000000000001/v1.png');
  insert into public.app_settings values ('game_origin', 'https://play.test');
  perform pg_temp.expect_error($q$select public.complete_game_upload('10000000-0000-0000-0000-000000000001', 1, 'https://evil.test/thumbnails/10000000-0000-0000-0000-000000000001/v1.png')$q$);

  -- 신고 → 관리자 알림 묶음
  insert into public.reports (target_type, game_id, reporter_id, reason) values
    ('game', '10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000003', 'malicious'),
    ('game', '10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000004', 'malicious');
  assert (select count from public.notifications where type = 'admin_report') = 2;

  -- 저작권 신고 횟수 제한
  for i in 1..5 loop
    insert into public.copyright_claims (game_id, claimant_name, claimant_email, work_description)
      values ('10000000-0000-0000-0000-000000000001', 'n', 'a@b.c', 'w');
  end loop;
  perform pg_temp.expect_error($q$insert into public.copyright_claims (game_id, claimant_name, claimant_email, work_description) values ('10000000-0000-0000-0000-000000000001', 'n', 'A@B.C', 'w')$q$);
  assert (select count(*) from public.notifications where type = 'admin_claim') = 5;
  update public.games set status = 'published';
end $$;

-- 정지 계정은 RLS에서 막혀요 (회원 권한으로 확인)
update public.profiles set status = 'banned' where nickname = 'u14';
select pg_temp.as_user(14);
set role authenticated;
do $$
begin
  begin
    insert into public.comments (game_id, user_id, content) values ('10000000-0000-0000-0000-000000000001', auth.uid(), 'x');
    raise exception '정지 계정이 댓글을 달았어요';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.app_settings;
    raise exception '회원이 app_settings를 읽었어요';
  exception when insufficient_privilege then null;
  end;
  assert (select nickname from public.my_profile()) = 'u14';
end $$;
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000013', false);
set role authenticated;
insert into public.comments (game_id, user_id, content) values ('10000000-0000-0000-0000-000000000001', auth.uid(), '정상 계정');
reset role;
\echo 통과
