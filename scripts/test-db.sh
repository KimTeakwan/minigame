#!/usr/bin/env bash
# 빈 Postgres에 Supabase 흉내(역할·auth·realtime)를 만들고, 마이그레이션을 차례로 적용한 뒤 supabase/tests/*.sql 을 돌려요.
# 사용: PGHOST=... PGUSER=... PGPASSWORD=... bash scripts/test-db.sh   (test_db 라는 DB를 새로 만들어요)
set -euo pipefail
cd "$(dirname "$0")/.."
psql -q -v ON_ERROR_STOP=1 -d postgres -c "drop database if exists test_db" -c "create database test_db"
run() { psql -q -v ON_ERROR_STOP=1 -d test_db "$@" >/dev/null; }
run <<'SQL'
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema auth;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid language sql stable as $f$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $f$;
create schema realtime;
create table realtime.messages (id serial, extension text);
alter table realtime.messages enable row level security;
create function realtime.topic() returns text language sql stable as $f$ select current_setting('realtime.topic', true) $f$;
grant usage on schema public, auth, realtime to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
SQL
for f in supabase/migrations/*.sql; do echo "적용: $f"; run -f "$f"; done
for f in supabase/tests/*.sql; do [ -e "$f" ] || continue; echo "확인: $f"; run -f "$f"; done
echo "DB 확인 통과"
