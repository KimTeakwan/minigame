-- 회원 탈퇴. 앞 테스트가 만든 사용자·게임을 쓰지 않고 따로 만들어요.
do $$
declare
  a uuid := '00000000-0000-0000-0000-0000000000a1';
  b uuid := '00000000-0000-0000-0000-0000000000b2';
  g uuid := '10000000-0000-0000-0000-0000000000c3';
  c1 uuid;
begin
  insert into auth.users values (a), (b);
  update public.profiles set nickname = 'quitter', age_confirmed = true where id = a;
  update public.profiles set nickname = 'stayer', age_confirmed = true where id = b;
  insert into public.games (id, uploader_id, title, category_id, controls, status)
    values (g, a, '내 게임', 1, 'both', 'published');
  insert into public.comments (game_id, user_id, content) values (g, a, '답글 있는 댓글') returning id into c1;
  insert into public.comments (game_id, user_id, parent_id, content) values (g, b, c1, '답글');
  insert into public.comments (game_id, user_id, content) values (g, a, '혼자 댓글');
  insert into public.likes (game_id, user_id) values (g, a);

  perform set_config('request.jwt.claim.sub', a::text, true);
  perform public.delete_my_account();

  assert not exists (select 1 from auth.users where id = a), '로그인 계정은 지워져요';
  assert (select nickname is null and withdrawn_at is not null and status = 'banned' from public.profiles where id = a);
  assert (select status = 'deleted' and title = '삭제된 게임' from public.games where id = g);
  assert (select content from public.comments where id = c1) = '삭제된 댓글이에요';
  assert (select count(*) from public.comments where game_id = g) = 2, '남의 답글은 남아요';
  assert (select like_count from public.games where id = g) = 0;
  update public.games set status = 'published' where id = g;
  assert (select status from public.games where id = g) = 'deleted', '다시 공개되지 않아요';
  assert exists (select 1 from auth.users where id = b);
end $$;
