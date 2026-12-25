-- 저작권·삭제로 내려간 게임의 공개 파일을 검수 워커가 지운 시각. 재게시해서 되살리면 다시 null.
alter table public.games add column files_removed_at timestamptz;

-- 검수 워커가 일시적인 오류로 처음 실패한 때 (여기서부터 하루가 지나면 탈락)
alter table public.game_versions add column first_failed_at timestamptz;
