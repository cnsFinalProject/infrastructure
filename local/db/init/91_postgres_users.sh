#!/bin/bash
# ai_db 계정 둘. 로컬 개발용
#   ai_app: ai 서비스가 쓰는 계정. public 스키마의 테이블을 읽고 쓰기만 한다(DDL 권한 없음)
#   ai_adm: DB 담당이 사람 손으로 쓰는 관리 계정. ai_db의 테이블을 가지고 있어 만들고 고치고 지울 수 있다
set -euo pipefail
: "${APP_DB_PASSWORD:?APP_DB_PASSWORD가 비었다}"
# 비밀번호는 psql 변수(:'pw')로 넘겨 따옴표가 들어가도 SQL이 깨지지 않게 한다
psql -v ON_ERROR_STOP=1 -v pw="$APP_DB_PASSWORD" --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
CREATE ROLE ai_app LOGIN PASSWORD :'pw';
CREATE ROLE ai_adm LOGIN PASSWORD :'pw';
-- 주인을 넘기고 기본 권한을 바꾸려면 실행 계정이 ai_adm 역할에 들어 있어야 한다. 슈퍼유저가 아닌 RDS 관리 계정에 필요하다
GRANT ai_adm TO CURRENT_USER;
REVOKE ALL ON DATABASE ai_db FROM PUBLIC;
GRANT CONNECT ON DATABASE ai_db TO ai_app, ai_adm;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
ALTER SCHEMA public OWNER TO ai_adm;
-- DDL로 만든 테이블 · 시퀀스 · 함수의 주인을 ai_adm으로 넘긴다
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p') LOOP
    EXECUTE format('ALTER TABLE public.%I OWNER TO ai_adm', r.relname);
  END LOOP;
  -- 확장(pgvector)이 만든 함수는 확장 것이라 주인을 바꾸지 않는다
  FOR r IN SELECT p.oid::regprocedure AS fn FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'public'
             AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_proc'::regclass AND d.objid = p.oid AND d.deptype = 'e') LOOP
    EXECUTE format('ALTER FUNCTION %s OWNER TO ai_adm', r.fn);
  END LOOP;
END $$;
GRANT USAGE ON SCHEMA public TO ai_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO ai_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO ai_app;
-- ai_adm이 나중에 만드는 테이블도 ai_app이 읽고 쓸 수 있게 한다
ALTER DEFAULT PRIVILEGES FOR ROLE ai_adm IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO ai_app;
ALTER DEFAULT PRIVILEGES FOR ROLE ai_adm IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO ai_app;
SQL
