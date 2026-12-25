select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000013', false);
set role authenticated;
do $$
begin
  begin
    perform status from public.profiles limit 1;
    raise exception '정지 상태가 읽혀요';
  exception when insufficient_privilege then null;
  end;
  assert (select count(*) from public.profiles where nickname is not null) > 0;
  assert (select status from public.my_profile()) = 'active';
  update public.profiles set bio = 'hi' where id = auth.uid();
end $$;
reset role;
