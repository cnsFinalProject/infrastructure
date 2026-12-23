-- 이미 만든 로컬 ai DB에 공통 열 네 칸을 더한다 (12-22, WBS 2.3.10). 새로 만드는 DB는 ddl/10_ai_db_postgres.sql에 들어 있어 실행하지 않는다.
-- 먼저: 12-18판(표 11개, tb_rfsl_msg_embd_d 있음)이어야 한다. 그보다 옛 DB면 오류로 멈추고 아무것도 바뀌지 않는다. 그때는 README대로 볼륨을 다시 만든다.
-- 한 번만 실행한다. 두 번째는 「이미 있는 열」 오류로 멈추고 바뀌는 것이 없다.
-- 이미 있던 행: 등록자 · 수정자는 SVC:ai-service로 채운다. 수정일시가 새로 생기는 표는 생성일시와 같게 한다.
--   생성일시도 없던 표 셋(tb_asst_excn_ctrt_d · tb_asst_qstn_d · tb_asst_drft_artcl_d)은 실제 시각을 알 수 없어 이 파일을 실행한 시각이 들어간다.
-- PostgreSQL은 열을 가운데 넣지 못해 새 열이 표 끝에 붙는다. 열 순서만 새 DB와 다르다.
\set ON_ERROR_STOP on
BEGIN;

ALTER TABLE tb_asst_stng_m
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD CONSTRAINT ck_asst_stng_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');

ALTER TABLE tb_asst_excn_t
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD CONSTRAINT ck_asst_excn_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');

ALTER TABLE tb_asst_excn_ctrt_d
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  ADD CONSTRAINT ck_asst_excn_ctrt_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');

ALTER TABLE tb_asst_qstn_d
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  ADD CONSTRAINT ck_asst_qstn_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');

ALTER TABLE tb_asst_mmry_m
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD CONSTRAINT ck_asst_mmry_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');

ALTER TABLE tb_asst_drft_t
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD CONSTRAINT ck_asst_drft_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');

ALTER TABLE tb_asst_drft_artcl_d
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  ADD CONSTRAINT ck_asst_drft_artcl_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');

ALTER TABLE tb_asst_lack_idnty_l
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  ADD CONSTRAINT ck_asst_lack_idnty_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');
UPDATE tb_asst_lack_idnty_l SET mdfcn_dt = crt_dt;

ALTER TABLE tb_otbx_evt_t
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD CONSTRAINT ck_otbx_evt_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');

ALTER TABLE tb_prcs_evt_l
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  ADD CONSTRAINT ck_prcs_evt_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');
UPDATE tb_prcs_evt_l SET mdfcn_dt = crt_dt;

ALTER TABLE tb_rfsl_msg_embd_d
  ADD COLUMN frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  ADD COLUMN mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  ADD CONSTRAINT ck_rfsl_msg_embd_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$');
UPDATE tb_rfsl_msg_embd_d SET mdfcn_dt = crt_dt;

CREATE TRIGGER tg_asst_excn_ctrt_mdfcn_dt BEFORE UPDATE ON tb_asst_excn_ctrt_d FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_qstn_mdfcn_dt BEFORE UPDATE ON tb_asst_qstn_d FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_drft_artcl_mdfcn_dt BEFORE UPDATE ON tb_asst_drft_artcl_d FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_lack_idnty_mdfcn_dt BEFORE UPDATE ON tb_asst_lack_idnty_l FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_prcs_evt_mdfcn_dt BEFORE UPDATE ON tb_prcs_evt_l FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_rfsl_msg_embd_mdfcn_dt BEFORE UPDATE ON tb_rfsl_msg_embd_d FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();

COMMENT ON COLUMN tb_asst_stng_m.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_stng_m.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_excn_t.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_excn_t.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_excn_ctrt_d.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_excn_ctrt_d.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_qstn_d.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_qstn_d.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_mmry_m.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_mmry_m.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_drft_t.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_drft_t.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_drft_artcl_d.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_drft_artcl_d.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_lack_idnty_l.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_lack_idnty_l.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_otbx_evt_t.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_otbx_evt_t.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_prcs_evt_l.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_prcs_evt_l.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON TABLE tb_rfsl_msg_embd_d IS '변경 요청 거절 메시지의 임베딩. 거절 한 건에 한 줄, 넣기만 한다. 찾을 때는 같은 빌린 사람 · 빌려준 사람 줄만 걸러 거리를 잰다(한 쌍의 줄이 적어 벡터 인덱스는 두지 않음). 탈퇴(EVT-13) 때 빌려준 사람이나 빌린 사람이 탈퇴 회원인 줄을 지운다(정말 지움, 원본 거절 메시지는 contract에 남음. 12-18 AI 담당 답)';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';

COMMIT;
