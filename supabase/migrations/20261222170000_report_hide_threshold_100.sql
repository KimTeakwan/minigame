-- 신고 자동 비공개 기준을 서로 다른 유저 3명에서 100명으로 올려요 (2026-12-22 소유자 결정).
-- on_report_created 를 그대로 다시 정의하고, 기준 숫자 한 줄만 바꿨어요. (init.sql 의 원본에서 복사)

create or replace function public.on_report_created() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_open int;
  v_owner uuid;
begin
  if new.target_type = 'game' then
    select count(distinct reporter_id) into v_open
      from public.reports where game_id = new.game_id and target_type = 'game' and status = 'open';
    if v_open >= 100 then
      update public.games set status = 'hidden', updated_at = now()
        where id = new.game_id and status = 'published'
        returning uploader_id into v_owner;
      if v_owner is not null then
        insert into public.notifications (user_id, type, game_id)
          values (v_owner, 'hidden_by_reports', new.game_id);
      end if;
    end if;
  end if;
  return new;
end;
$$;
