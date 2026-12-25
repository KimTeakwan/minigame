-- 남의 정지 상태·경고 횟수·역할·나이 확인 여부는 못 읽게 해요. 본인 것은 my_profile()로 읽어요.
-- 화면이 my_profile()·admin_list_users()를 쓰는 배포가 끝난 '뒤에' 적용해야 해요.
revoke select on public.profiles from anon, authenticated;
grant select (id, nickname, avatar_url, bio, is_official, created_at) on public.profiles to authenticated;
