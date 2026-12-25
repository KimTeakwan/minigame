-- 저작권·삭제로 내려간 게임의 공개 파일을 검수 워커가 지운 시각. 재게시해서 되살리면 다시 null.
alter table public.games add column files_removed_at timestamptz;
