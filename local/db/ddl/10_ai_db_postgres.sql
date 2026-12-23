-- 바로바로 ai_db (ai 서비스, PostgreSQL + pgvector) · v1.3안 (2026-12-11) · 12-18 거절 메시지 임베딩 추가 · 12-22 공통 열 네 칸
-- DB 담당의 원본 스키마에서 복사한다. 구조를 바꿀 때는 DB 담당에게 요청한다(직접 고치지 않는다).
-- 이름은 팀 데이터 표준을 따른다: 테이블 tb_<약어>_<m 기본 · d 상세 · t 거래 · l 이력>, 열은 분류어로 끝나는 표준 약어.
-- 왜 PostgreSQL: 팀 요청(12-11). 다른 서비스 DB는 MariaDB 그대로. 서비스마다 DB가 따로라 섞여도 FK가 끊기지 않는다.
-- 범위: 기능명세 v0.18 F-AI-01~08(상환 일정 도우미) · API 명세서 API-AI-01~11 · 이벤트 EVT-01 · 07 · 10 · 13.
-- 옛 vector_ai.sql(MariaDB VECTOR, RAG 지식 · 조각 · 요청 기록)은 버린다.
-- 12-18 AI 담당 답: 1차에 벡터 검색을 쓴다. 변경 요청 거절 메시지만 임베딩(OpenAI text-embedding-3-small, 1536차원)하고 같은 빌린 사람 · 빌려준 사람 사이에서만 찾는다 → pgvector 확장 + tb_rfsl_msg_embd_d.
--   도우미 대화 상태 표(LangGraph checkpoints 등)는 이 DDL에 두지 않는다. 라이브러리가 표 구조를 정하고 판마다 바꾸므로 ai 서비스가 켜질 때 setup()을 관리 계정(ai_adm)으로 불러 직접 만든다(Java 서비스의 Flyway와 같은 자리). 저장 · 읽기는 ai_app.
--   PostgreSQL은 pgvector가 든 이미지(pgvector/pgvector:pg17)를 쓴다. 확장을 만드는 것은 초기화 때의 관리자 계정이 한다.
-- 규칙(다른 DB와 같음): 돈은 원 단위 BIGINT, 시각은 TIMESTAMPTZ(UTC 저장), 상환일은 한국 날짜 DATE, 다른 DB의 ID는 FK 없이 COMMENT에 [ref:].
-- 개인정보: 거래내역(INT-TR-03)과 최근 3달 들어온 돈은 저장하지 않는다. 계좌번호 · 실명은 두지 않는다(이름은 그때그때 contract에 묻는다).
-- mdfcn_dt(수정일시)는 트리거가 바꾼다(MariaDB의 ON UPDATE 대신).
-- 12-22 공통 열: 모든 표에 등록자 · 생성일시 · 수정자 · 수정일시 네 칸을 둔다. 이미 만든 DB는 ../ai_existing_rgtr_mdfr.sql로 더한다.

CREATE EXTENSION IF NOT EXISTS vector;

CREATE FUNCTION fn_set_mdfcn_dt() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.mdfcn_dt := now();
  RETURN NEW;
END $$;

-- F-AI-01 도우미 켜기 · 끄기 (API-AI-01 · 02)
CREATE TABLE tb_asst_stng_m (
  sn BIGINT GENERATED ALWAYS AS IDENTITY,
  mbr_sn BIGINT NOT NULL,
  use_yn BOOLEAN NOT NULL DEFAULT false,
  agre_ver VARCHAR(20) NULL,
  agre_dt TIMESTAMPTZ(3) NULL,
  ver INT NOT NULL DEFAULT 0,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_asst_stng PRIMARY KEY (sn),
  CONSTRAINT uk_asst_stng_mbr_sn UNIQUE (mbr_sn),
  CONSTRAINT ck_asst_stng_agre CHECK (NOT use_yn OR (agre_ver IS NOT NULL AND agre_dt IS NOT NULL)),
  CONSTRAINT ck_asst_stng_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
COMMENT ON TABLE tb_asst_stng_m IS '도우미 설정. 회원당 한 줄. 처음엔 꺼짐. 끄면 tb_asst_mmry_m를 같은 트랜잭션에서 지운다';
COMMENT ON COLUMN tb_asst_stng_m.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_stng_m.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_stng_m.mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 빌린 사람. 빌린 약속이 있는지는 서비스가 contract에 묻는다';
COMMENT ON COLUMN tb_asst_stng_m.use_yn IS '켜짐 여부. 켠 사람만 7일 전 점검(F-AI-02) 대상. 빌려준 사람에게는 보이지 않는다';
COMMENT ON COLUMN tb_asst_stng_m.agre_ver IS '켤 때 동의한 동의 화면 문구 버전 (API-AI-02 consentVersion)';
COMMENT ON COLUMN tb_asst_stng_m.agre_dt IS '마지막으로 동의한 시각';
COMMENT ON COLUMN tb_asst_stng_m.ver IS '낙관적 잠금';

-- F-AI-04 · 05 · 08 요청안 짜기 한 번 (API-AI-03 · 04 · 07 · 08의 runId)
CREATE TABLE tb_asst_excn_t (
  sn BIGINT GENERATED ALWAYS AS IDENTITY,
  rls_id UUID NOT NULL DEFAULT gen_random_uuid(),
  mbr_sn BIGINT NOT NULL,
  excn_type_cd VARCHAR(10) NOT NULL,
  idem_key UUID NOT NULL,
  bss_drft_sn BIGINT NULL,
  mdfcn_dmnd_cn VARCHAR(200) NULL,
  stts_cd VARCHAR(20) NOT NULL DEFAULT 'RUNNING',
  lack_none_yn BOOLEAN NOT NULL DEFAULT false,
  err_cd VARCHAR(40) NULL,
  stp_cn JSONB NOT NULL DEFAULT '[]',
  warn_cn JSONB NOT NULL DEFAULT '[]',
  tool_clot_cnt SMALLINT NOT NULL DEFAULT 0,
  mdl_clot_cnt SMALLINT NOT NULL DEFAULT 0,
  mdl_nm VARCHAR(100) NULL,
  inpt_tkn_cnt INT NOT NULL DEFAULT 0,
  otpt_tkn_cnt INT NOT NULL DEFAULT 0,
  bgng_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  end_dt TIMESTAMPTZ(3) NULL,
  ver INT NOT NULL DEFAULT 0,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_asst_excn PRIMARY KEY (sn),
  CONSTRAINT uk_asst_excn_rls_id UNIQUE (rls_id),
  CONSTRAINT uk_asst_excn_mbr_sn_idem_key UNIQUE (mbr_sn, idem_key),
  CONSTRAINT ck_asst_excn_excn_type_cd CHECK (excn_type_cd IN ('CREATE', 'REVISE')),
  CONSTRAINT ck_asst_excn_mdfcn CHECK ((excn_type_cd = 'REVISE') = (bss_drft_sn IS NOT NULL AND mdfcn_dmnd_cn IS NOT NULL)),
  CONSTRAINT ck_asst_excn_stts_cd CHECK (stts_cd IN ('RUNNING', 'NEEDS_USER', 'SUCCEEDED', 'FAILED')),
  CONSTRAINT ck_asst_excn_end CHECK ((stts_cd IN ('SUCCEEDED', 'FAILED')) = (end_dt IS NOT NULL)),
  CONSTRAINT ck_asst_excn_err_cd CHECK ((stts_cd = 'FAILED') = (err_cd IS NOT NULL)),
  CONSTRAINT ck_asst_excn_lack_none_yn CHECK (NOT lack_none_yn OR (stts_cd = 'SUCCEEDED' AND mdl_clot_cnt = 0)),
  CONSTRAINT ck_asst_excn_lmt CHECK (tool_clot_cnt BETWEEN 0 AND 15 AND mdl_clot_cnt BETWEEN 0 AND 10),
  CONSTRAINT ck_asst_excn_tkn CHECK (inpt_tkn_cnt >= 0 AND otpt_tkn_cnt >= 0),
  CONSTRAINT ck_asst_excn_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
CREATE INDEX ix_asst_excn_mbr_sn_bgng_dt ON tb_asst_excn_t (mbr_sn, bgng_dt DESC);
-- 짜는 중이거나 질문 중인 실행은 회원당 하나 (탭을 누르면 그 화면을 이어서 연다, F-AI-07)
CREATE UNIQUE INDEX uq_asst_excn_mbr_sn_actvtn ON tb_asst_excn_t (mbr_sn) WHERE stts_cd IN ('RUNNING', 'NEEDS_USER');
COMMENT ON TABLE tb_asst_excn_t IS '요청안 짜기 실행. 버튼 한 번 = 한 줄. 실패해도 약속은 바뀌지 않는다. 자동으로 다시 짜지 않는다';
COMMENT ON COLUMN tb_asst_excn_t.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_excn_t.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_excn_t.rls_id IS '밖에 보이는 runId. 순번 id는 밖에 내지 않는다';
COMMENT ON COLUMN tb_asst_excn_t.mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 빌린 사람. 서버가 토큰에서 넣는다';
COMMENT ON COLUMN tb_asst_excn_t.excn_type_cd IS 'CREATE (요청안 만들어 줘요, API-AI-04) / REVISE (도우미에게 다시 부탁하기, API-AI-08)';
COMMENT ON COLUMN tb_asst_excn_t.idem_key IS 'Idempotency-Key 헤더. 두 번 눌러도 한 번만 짠다';
COMMENT ON COLUMN tb_asst_excn_t.bss_drft_sn IS 'REVISE일 때 고칠 요청안';
COMMENT ON COLUMN tb_asst_excn_t.mdfcn_dmnd_cn IS 'REVISE일 때 사용자가 적은 말. 최대 200자. 지시가 아닌 요청으로만 다룬다';
COMMENT ON COLUMN tb_asst_excn_t.stts_cd IS 'RUNNING (짜는 중) / NEEDS_USER (질문 중) / SUCCEEDED / FAILED';
COMMENT ON COLUMN tb_asst_excn_t.lack_none_yn IS '모자람 없음. true면 LLM을 부르지 않고 지금 일정으로 갚을 수 있어요로 끝냄';
COMMENT ON COLUMN tb_asst_excn_t.err_cd IS 'FAILED 사유. STOPPED_BY_USER (그만두기 · 직접 채울게요) / TIMEOUT / LIMIT_EXCEEDED / CHECK_FAILED / MODEL_ERROR 등';
COMMENT ON COLUMN tb_asst_excn_t.stp_cn IS '진행 단계 [{name, done}]. 약속 읽기 · 남은 회차와 변경 요청 횟수 보기 · 최근 3달 들어온 돈 보기 · 일정 다시 계산 · 요청안 정리. 화면을 나갔다 와도 이어서 보인다';
COMMENT ON COLUMN tb_asst_excn_t.warn_cn IS '일부 약속을 못 불러왔을 때 노란 안내 목록';
COMMENT ON COLUMN tb_asst_excn_t.tool_clot_cnt IS '도구 호출 수. 한 번 짤 때 15번까지';
COMMENT ON COLUMN tb_asst_excn_t.mdl_clot_cnt IS '모델 호출 수. 한 번 짤 때 10번까지';
COMMENT ON COLUMN tb_asst_excn_t.mdl_nm IS '마지막으로 응답한 모델 (오류 뒤 다른 모델로 바꿀 수 있음)';
COMMENT ON COLUMN tb_asst_excn_t.inpt_tkn_cnt IS '입력 토큰 합계 (비용 보기)';
COMMENT ON COLUMN tb_asst_excn_t.otpt_tkn_cnt IS '출력 토큰 합계';
COMMENT ON COLUMN tb_asst_excn_t.ver IS '낙관적 잠금. 사용자 그만두기와 작업 끝남이 겹칠 때';
COMMENT ON COLUMN tb_asst_excn_t.bgng_dt IS '짜기 시작한 시각';
COMMENT ON COLUMN tb_asst_excn_t.end_dt IS '끝난 시각. 60초 넘으면 TIMEOUT으로 끝낸다';

-- 체크한 약속 (API-AI-04 contractIds[])
CREATE TABLE tb_asst_excn_ctrt_d (
  excn_sn BIGINT NOT NULL,
  ctrt_sn BIGINT NOT NULL,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_asst_excn_ctrt PRIMARY KEY (excn_sn, ctrt_sn),
  CONSTRAINT fk_asst_excn_ctrt_excn_sn FOREIGN KEY (excn_sn) REFERENCES tb_asst_excn_t (sn),
  CONSTRAINT ck_asst_excn_ctrt_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
COMMENT ON TABLE tb_asst_excn_ctrt_d IS '실행에서 사용자가 체크한 약속. 체크 안 한 약속을 바꾸면 tb_asst_drft_artcl_d.chc_yn=false로 남는다';
COMMENT ON COLUMN tb_asst_excn_ctrt_d.excn_sn IS '실행';
COMMENT ON COLUMN tb_asst_excn_ctrt_d.ctrt_sn IS '[ref:contract_db.tb_ctrt_m.sn] 체크한 약속';
COMMENT ON COLUMN tb_asst_excn_ctrt_d.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_excn_ctrt_d.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';

-- F-AI-03 질문 (API-AI-03 question, API-AI-05)
CREATE TABLE tb_asst_qstn_d (
  sn BIGINT GENERATED ALWAYS AS IDENTITY,
  rls_id UUID NOT NULL DEFAULT gen_random_uuid(),
  excn_sn BIGINT NOT NULL,
  seq SMALLINT NOT NULL,
  tpc_cd VARCHAR(40) NOT NULL,
  crdtr_mbr_sn BIGINT NULL,
  qstn_cn VARCHAR(200) NOT NULL,
  chip_cn JSONB NOT NULL DEFAULT '[]',
  rspns_vl VARCHAR(200) NULL,
  mmry_yn BOOLEAN NOT NULL DEFAULT false,
  qstn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  rspns_dt TIMESTAMPTZ(3) NULL,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_asst_qstn PRIMARY KEY (sn),
  CONSTRAINT uk_asst_qstn_rls_id UNIQUE (rls_id),
  CONSTRAINT uk_asst_qstn_excn_sn_seq UNIQUE (excn_sn, seq),
  CONSTRAINT fk_asst_qstn_excn_sn FOREIGN KEY (excn_sn) REFERENCES tb_asst_excn_t (sn),
  CONSTRAINT ck_asst_qstn_seq CHECK (seq BETWEEN 1 AND 3),
  CONSTRAINT ck_asst_qstn_rspns_cd CHECK ((rspns_vl IS NULL) = (rspns_dt IS NULL)),
  CONSTRAINT ck_asst_qstn_mmry_yn CHECK (NOT mmry_yn OR rspns_vl IS NOT NULL),
  CONSTRAINT ck_asst_qstn_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
COMMENT ON TABLE tb_asst_qstn_d IS '도우미가 멈추고 물은 것. 한 번 짤 때 3개까지(seq 1~3). 보여 준 최근 3달 들어온 돈은 저장하지 않는다';
COMMENT ON COLUMN tb_asst_qstn_d.rls_id IS '밖에 보이는 questionId';
COMMENT ON COLUMN tb_asst_qstn_d.excn_sn IS '질문이 나온 실행. 답하면 같은 실행을 이어서 짠다';
COMMENT ON COLUMN tb_asst_qstn_d.qstn_dt IS '물은 시각';
COMMENT ON COLUMN tb_asst_qstn_d.rspns_dt IS '답한 시각';
COMMENT ON COLUMN tb_asst_qstn_d.seq IS '실행 안에서 몇 번째 질문인지. 3을 넘을 수 없다';
COMMENT ON COLUMN tb_asst_qstn_d.tpc_cd IS '무엇을 물었는지. NEXT_INCOME_DATE (다음에 돈 들어오는 날) / SHARE_DELAY (다른 약속도 같이 미룰지) 등. 기억과 맞출 때 쓴다';
COMMENT ON COLUMN tb_asst_qstn_d.crdtr_mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 어느 빌려준 사람에 관한 질문인지. 모두에 해당하면 NULL';
COMMENT ON COLUMN tb_asst_qstn_d.qstn_cn IS '화면에 보인 질문';
COMMENT ON COLUMN tb_asst_qstn_d.chip_cn IS '보기 칩 목록. 예: 2/5 월급, 잘 모르겠어요';
COMMENT ON COLUMN tb_asst_qstn_d.rspns_vl IS '칩 값이나 직접 쓴 답. 잘 모르겠어요면 늦은 날짜로 짠다';
COMMENT ON COLUMN tb_asst_qstn_d.mmry_yn IS '이 답 기억하기. true면 tb_asst_mmry_m에 넣거나 고친다';
COMMENT ON COLUMN tb_asst_qstn_d.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_qstn_d.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';

-- F-AI-03 기억한 답 (API-AI-09 · 10 · 11)
CREATE TABLE tb_asst_mmry_m (
  sn BIGINT GENERATED ALWAYS AS IDENTITY,
  rls_id UUID NOT NULL DEFAULT gen_random_uuid(),
  mbr_sn BIGINT NOT NULL,
  crdtr_mbr_sn BIGINT NULL,
  tpc_cd VARCHAR(40) NOT NULL,
  qstn_cn VARCHAR(200) NOT NULL,
  vl VARCHAR(200) NOT NULL,
  bss_qstn_sn BIGINT NULL,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_asst_mmry PRIMARY KEY (sn),
  CONSTRAINT uk_asst_mmry_rls_id UNIQUE (rls_id),
  CONSTRAINT uk_asst_mmry_mbr_crdtr_tpc UNIQUE NULLS NOT DISTINCT (mbr_sn, crdtr_mbr_sn, tpc_cd),
  CONSTRAINT fk_asst_mmry_bss_qstn_sn FOREIGN KEY (bss_qstn_sn) REFERENCES tb_asst_qstn_d (sn),
  CONSTRAINT ck_asst_mmry_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
COMMENT ON TABLE tb_asst_mmry_m IS '기억한 답. 빌려준 사람별로 하나. 도우미를 끄거나 탈퇴하면 지운다(남기지 않음, 정말 지움)';
COMMENT ON COLUMN tb_asst_mmry_m.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_mmry_m.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_mmry_m.rls_id IS '밖에 보이는 memoryId';
COMMENT ON COLUMN tb_asst_mmry_m.mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 빌린 사람';
COMMENT ON COLUMN tb_asst_mmry_m.crdtr_mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 빌려준 사람. 모두에 해당하면 NULL (NULL끼리도 같은 것으로 보고 하나만)';
COMMENT ON COLUMN tb_asst_mmry_m.tpc_cd IS '무엇에 대한 답인지 (tb_asst_qstn_d.tpc_cd와 같은 값)';
COMMENT ON COLUMN tb_asst_mmry_m.qstn_cn IS '기억 목록에 보일 질문';
COMMENT ON COLUMN tb_asst_mmry_m.vl IS '기억한 답. 사용자가 고칠 수 있다';
COMMENT ON COLUMN tb_asst_mmry_m.bss_qstn_sn IS '처음 기억하게 된 질문';

-- F-AI-04 · 08 요청안 (API-AI-03 draft, API-AI-06 · 08)
CREATE TABLE tb_asst_drft_t (
  sn BIGINT GENERATED ALWAYS AS IDENTITY,
  rls_id UUID NOT NULL DEFAULT gen_random_uuid(),
  excn_sn BIGINT NOT NULL,
  mbr_sn BIGINT NOT NULL,
  stts_cd VARCHAR(20) NOT NULL DEFAULT 'READY',
  ttl_nm VARCHAR(100) NOT NULL,
  knd_cd VARCHAR(20) NOT NULL,
  optn_cn JSONB NOT NULL DEFAULT '[]',
  sum_same_yn BOOLEAN NOT NULL,
  last_ymd_same_yn BOOLEAN NOT NULL,
  pay_psblty_yn BOOLEAN NOT NULL,
  chg_dmnd_rmnd_cnt SMALLINT NOT NULL,
  sndng_dt TIMESTAMPTZ(3) NULL,
  end_dt TIMESTAMPTZ(3) NULL,
  ver INT NOT NULL DEFAULT 0,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_asst_drft PRIMARY KEY (sn),
  CONSTRAINT uk_asst_drft_rls_id UNIQUE (rls_id),
  CONSTRAINT uk_asst_drft_excn_sn UNIQUE (excn_sn),
  CONSTRAINT fk_asst_drft_excn_sn FOREIGN KEY (excn_sn) REFERENCES tb_asst_excn_t (sn),
  CONSTRAINT ck_asst_drft_stts_cd CHECK (stts_cd IN ('READY', 'SENT', 'DONE', 'REJECTED', 'DISCARDED')),
  CONSTRAINT ck_asst_drft_knd_cd CHECK (knd_cd IN ('POSTPONE', 'SPLIT', 'BOTH')),
  CONSTRAINT ck_asst_drft_sndng CHECK (stts_cd NOT IN ('SENT', 'DONE', 'REJECTED') OR sndng_dt IS NOT NULL),
  CONSTRAINT ck_asst_drft_insp CHECK (stts_cd NOT IN ('SENT', 'DONE') OR (sum_same_yn AND last_ymd_same_yn AND pay_psblty_yn)),
  CONSTRAINT ck_asst_drft_end CHECK ((stts_cd IN ('DONE', 'DISCARDED')) = (end_dt IS NOT NULL)),
  CONSTRAINT ck_asst_drft_rmnd CHECK (chg_dmnd_rmnd_cnt >= 0),
  CONSTRAINT ck_asst_drft_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
-- 보낸 요청안은 회원당 하나. 취소하기 전에는 새 요청안을 보내지 않는다(F-AI-08)
CREATE UNIQUE INDEX uq_asst_drft_mbr_sn_sndng ON tb_asst_drft_t (mbr_sn) WHERE stts_cd = 'SENT';
CREATE INDEX ix_asst_drft_mbr_sn_stts_cd ON tb_asst_drft_t (mbr_sn, stts_cd);
ALTER TABLE tb_asst_excn_t ADD CONSTRAINT fk_asst_excn_bss_drft_sn FOREIGN KEY (bss_drft_sn) REFERENCES tb_asst_drft_t (sn);
COMMENT ON TABLE tb_asst_drft_t IS '도우미가 짠 요청안. 보내기는 앱이 contract 변경 요청 API(API-CTR-29 · 34)를 부르며 rls_id를 싣는다. 도우미가 대신 보내지 않는다';
COMMENT ON COLUMN tb_asst_drft_t.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_drft_t.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_drft_t.rls_id IS '밖에 보이는 draftId. 변경 요청에 assistantDraftId로 실린다';
COMMENT ON COLUMN tb_asst_drft_t.excn_sn IS '이 요청안을 만든 실행. 실행 하나에 요청안 하나';
COMMENT ON COLUMN tb_asst_drft_t.mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 빌린 사람 (실행과 같은 값. 회원별 조회와 보낸 요청안 하나 검사용)';
COMMENT ON COLUMN tb_asst_drft_t.stts_cd IS 'READY (보내기 전 · 요청 취소 뒤 다시 READY) / SENT (보냄) / DONE (확정) / REJECTED (거절 · 답 기한 지남) / DISCARDED (버림 · 다시 부탁해 새 안이 나옴)';
COMMENT ON COLUMN tb_asst_drft_t.ttl_nm IS '요청안 제목';
COMMENT ON COLUMN tb_asst_drft_t.knd_cd IS 'POSTPONE (날짜 미루기) / SPLIT (회차 나누기) / BOTH. 감액 · 보내기 · 서명 · 송금은 하지 않는다';
COMMENT ON COLUMN tb_asst_drft_t.optn_cn IS '다른 안 보기 목록. 각 안은 items와 같은 모양에 자동 확인 결과를 함께 담는다';
COMMENT ON COLUMN tb_asst_drft_t.sum_same_yn IS '자동 확인: 남은 돈 합계 그대로 (INT-CTR-04로 contract와 같은 규칙)';
COMMENT ON COLUMN tb_asst_drft_t.last_ymd_same_yn IS '자동 확인: 마지막 상환일 그대로';
COMMENT ON COLUMN tb_asst_drft_t.pay_psblty_yn IS '자동 확인: 바뀐 날짜에 잔액으로 낼 수 있음. 셋 중 하나라도 false면 보낼 수 없다';
COMMENT ON COLUMN tb_asst_drft_t.chg_dmnd_rmnd_cnt IS '보내기 전 남은 변경 요청 횟수 (F-CTR-27 규칙, contract에서 받은 값)';
COMMENT ON COLUMN tb_asst_drft_t.sndng_dt IS '처음 보낸 시각. 요청 취소로 READY가 돼도 남긴다';
COMMENT ON COLUMN tb_asst_drft_t.end_dt IS 'DONE 또는 DISCARDED가 된 시각';
COMMENT ON COLUMN tb_asst_drft_t.ver IS '낙관적 잠금. 거절 이벤트와 사용자 버리기가 겹칠 때';

-- 요청안에 든 약속 하나씩 (API-AI-03 draft.items[])
CREATE TABLE tb_asst_drft_artcl_d (
  sn BIGINT GENERATED ALWAYS AS IDENTITY,
  drft_sn BIGINT NOT NULL,
  ctrt_sn BIGINT NOT NULL,
  crdtr_mbr_sn BIGINT NOT NULL,
  chc_yn BOOLEAN NOT NULL,
  bfr_inst_cn JSONB NOT NULL,
  aftr_inst_cn JSONB NOT NULL,
  chg_rsn_cn VARCHAR(300) NULL,
  msg_cn VARCHAR(100) NULL,
  chg_sn BIGINT NULL,
  rspns_cd VARCHAR(10) NULL,
  rspns_rsn_cn TEXT NULL,
  rspns_dt TIMESTAMPTZ(3) NULL,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_asst_drft_artcl PRIMARY KEY (sn),
  CONSTRAINT uk_asst_drft_artcl_drft_sn_ctrt_sn UNIQUE (drft_sn, ctrt_sn),
  CONSTRAINT uk_asst_drft_artcl_chg_sn UNIQUE (chg_sn),
  CONSTRAINT fk_asst_drft_artcl_drft_sn FOREIGN KEY (drft_sn) REFERENCES tb_asst_drft_t (sn),
  CONSTRAINT ck_asst_drft_artcl_chg_rsn_cn CHECK (chc_yn OR chg_rsn_cn IS NOT NULL),
  CONSTRAINT ck_asst_drft_artcl_rspns_cd CHECK (rspns_cd IS NULL OR rspns_cd IN ('REJECTED', 'EXPIRED')),
  CONSTRAINT ck_asst_drft_artcl_rspns CHECK ((rspns_cd IS NULL) = (rspns_dt IS NULL)),
  CONSTRAINT ck_asst_drft_artcl_rsn_cn CHECK (rspns_rsn_cn IS NULL OR rspns_cd IS NOT DISTINCT FROM 'REJECTED'),
  CONSTRAINT ck_asst_drft_artcl_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
COMMENT ON TABLE tb_asst_drft_artcl_d IS '요청안 속 약속 하나의 바뀌기 전 · 후 일정. 빌려준 사람이 여럿이면 여러 줄 (F-AI-06)';
COMMENT ON COLUMN tb_asst_drft_artcl_d.drft_sn IS '요청안';
COMMENT ON COLUMN tb_asst_drft_artcl_d.ctrt_sn IS '[ref:contract_db.tb_ctrt_m.sn] 바꿀 약속';
COMMENT ON COLUMN tb_asst_drft_artcl_d.crdtr_mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 그 약속의 빌려준 사람 (기억 · 거절 이유를 사람별로 맞출 때)';
COMMENT ON COLUMN tb_asst_drft_artcl_d.chc_yn IS '사용자가 체크한 약속인지. false면 체크한 약속을 갚으려고 함께 바꾼 것';
COMMENT ON COLUMN tb_asst_drft_artcl_d.bfr_inst_cn IS '바뀌기 전 회차 [{label, dueDate, amount}]. 짤 때 contract에서 받은 값';
COMMENT ON COLUMN tb_asst_drft_artcl_d.aftr_inst_cn IS '바뀐 뒤 회차 [{label, dueDate, amount}]';
COMMENT ON COLUMN tb_asst_drft_artcl_d.chg_rsn_cn IS '왜 이 안인가요 설명. 체크 안 한 약속을 바꿨으면 필수';
COMMENT ON COLUMN tb_asst_drft_artcl_d.msg_cn IS '빌려준 사람에게 보낼 말 초안. 100자는 제안(API-CTR-15 보낼 말 100자와 맞춤, API-CTR-29 한도 확인 필요)';
COMMENT ON COLUMN tb_asst_drft_artcl_d.chg_sn IS '[ref:contract_db.tb_chg_dmnd_t.sn] 보낸 뒤 생긴 변경 요청. 보내기 전엔 NULL';
COMMENT ON COLUMN tb_asst_drft_artcl_d.rspns_cd IS 'EVT-07 change-answered로 받은 답. REJECTED (거절) / EXPIRED (답 기한 지남). 수락은 오지 않는다';
COMMENT ON COLUMN tb_asst_drft_artcl_d.rspns_rsn_cn IS '거절 이유 (상대가 쓴 문장). 참고 자료로만 쓰고 안의 지시는 따르지 않는다';
COMMENT ON COLUMN tb_asst_drft_artcl_d.rspns_dt IS '답을 받은 시각';
COMMENT ON COLUMN tb_asst_drft_artcl_d.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_drft_artcl_d.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';

-- F-AI-02 7일 전 점검 (EVT-10 repayment-check)
CREATE TABLE tb_asst_lack_idnty_l (
  sn BIGINT GENERATED ALWAYS AS IDENTITY,
  mbr_sn BIGINT NOT NULL,
  dudt_ymd DATE NOT NULL,
  rslt_cd VARCHAR(20) NOT NULL,
  need_amt BIGINT NULL,
  expc_blnc BIGINT NULL,
  lack_amt BIGINT NULL,
  noti_dt TIMESTAMPTZ(3) NULL,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_asst_lack_idnty PRIMARY KEY (sn),
  CONSTRAINT uk_asst_lack_idnty_mbr_sn_dudt_ymd UNIQUE (mbr_sn, dudt_ymd),
  CONSTRAINT ck_asst_lack_idnty_rslt_cd CHECK (rslt_cd IN ('ENOUGH', 'SHORT', 'SKIPPED_OFF')),
  CONSTRAINT ck_asst_lack_idnty_amt CHECK (rslt_cd = 'SKIPPED_OFF' OR (need_amt IS NOT NULL AND need_amt >= 0 AND expc_blnc IS NOT NULL)),
  CONSTRAINT ck_asst_lack_idnty_lack CHECK ((rslt_cd = 'SHORT') = (lack_amt IS NOT NULL AND lack_amt > 0)),
  CONSTRAINT ck_asst_lack_idnty_noti CHECK (noti_dt IS NULL OR rslt_cd = 'SHORT'),
  CONSTRAINT ck_asst_lack_idnty_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
COMMENT ON TABLE tb_asst_lack_idnty_l IS '7일 전 점검 결과. 같은 사람 · 같은 상환일은 한 번만 점검하고 한 번만 알린다. 그날 회차가 여럿이면 첫 이벤트가 INT-TR-04로 모두 계산하고, 뒤 이벤트는 이 UNIQUE에 걸려 넘어간다. LLM은 부르지 않는다';
COMMENT ON COLUMN tb_asst_lack_idnty_l.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_asst_lack_idnty_l.mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 빌린 사람';
COMMENT ON COLUMN tb_asst_lack_idnty_l.dudt_ymd IS '상환일 (한국 날짜)';
COMMENT ON COLUMN tb_asst_lack_idnty_l.rslt_cd IS 'ENOUGH (충분, 알림 없음) / SHORT (모자람) / SKIPPED_OFF (도우미 꺼짐)';
COMMENT ON COLUMN tb_asst_lack_idnty_l.need_amt IS '그날 갚을 돈 합계 (원)';
COMMENT ON COLUMN tb_asst_lack_idnty_l.expc_blnc IS '그날 예상 잔액 (원). 음수일 수 있다. 거래내역 자체는 저장하지 않는다';
COMMENT ON COLUMN tb_asst_lack_idnty_l.lack_amt IS '모자란 돈 (원). SHORT일 때만';
COMMENT ON COLUMN tb_asst_lack_idnty_l.noti_dt IS '모자람 알림(EVT-01 signal, ASSISTANT_SHORTFALL)을 outbox에 넣은 시각';
COMMENT ON COLUMN tb_asst_lack_idnty_l.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';

-- 보내는 쪽 outbox (EVT-01 signal: ASSISTANT_SHORTFALL · DRAFT_READY · DRAFT_FAILED)
CREATE TABLE tb_otbx_evt_t (
  sn BIGINT GENERATED ALWAYS AS IDENTITY,
  evt_id UUID NOT NULL,
  aggr_sn BIGINT NOT NULL,
  evt_type_cd VARCHAR(50) NOT NULL,
  telgm_cn JSONB NOT NULL,
  stts_cd VARCHAR(20) NOT NULL DEFAULT 'PENDING',
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  pstg_dt TIMESTAMPTZ(3) NULL,
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_otbx_evt PRIMARY KEY (sn),
  CONSTRAINT uk_otbx_evt_evt_id UNIQUE (evt_id),
  CONSTRAINT ck_otbx_evt_stts_cd CHECK (stts_cd IN ('PENDING', 'PUBLISHED')),
  CONSTRAINT ck_otbx_evt_pstg CHECK ((stts_cd = 'PUBLISHED') = (pstg_dt IS NOT NULL)),
  CONSTRAINT ck_otbx_evt_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
CREATE INDEX ix_otbx_evt_stts_cd_sn ON tb_otbx_evt_t (stts_cd, sn);
COMMENT ON TABLE tb_otbx_evt_t IS '보낼 이벤트. 상태 변경과 같은 트랜잭션으로 저장한 뒤 발행한다';
COMMENT ON COLUMN tb_otbx_evt_t.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_otbx_evt_t.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_otbx_evt_t.evt_id IS '이벤트 ID. 받는 쪽이 중복 처리 방지에 쓴다';
COMMENT ON COLUMN tb_otbx_evt_t.aggr_sn IS '[ref:user_db.tb_mbr_m.sn] 알림 받을 빌린 사람';
COMMENT ON COLUMN tb_otbx_evt_t.evt_type_cd IS 'signal (EVT-01). payload의 type은 ASSISTANT_SHORTFALL / ASSISTANT_DRAFT_READY / ASSISTANT_DRAFT_FAILED';
COMMENT ON COLUMN tb_otbx_evt_t.telgm_cn IS '이벤트 내용 {type, contractId, version, targetUserIds[]}. 금액 · 이름은 싣지 않는다';
COMMENT ON COLUMN tb_otbx_evt_t.stts_cd IS 'PENDING / PUBLISHED';
COMMENT ON COLUMN tb_otbx_evt_t.pstg_dt IS 'Kafka 발행 시각';

-- 받는 쪽 (EVT-07 change-answered, EVT-10 repayment-check, EVT-13 user-withdrawn)
CREATE TABLE tb_prcs_evt_l (
  evt_id UUID NOT NULL,
  prcs_dt TIMESTAMPTZ(3) NOT NULL,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_prcs_evt PRIMARY KEY (evt_id),
  CONSTRAINT ck_prcs_evt_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
COMMENT ON TABLE tb_prcs_evt_l IS '같은 이벤트를 두 번 처리하지 않기 위한 기록. 처리와 같은 트랜잭션에 넣는다';
COMMENT ON COLUMN tb_prcs_evt_l.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_prcs_evt_l.evt_id IS '처리한 이벤트 ID';
COMMENT ON COLUMN tb_prcs_evt_l.prcs_dt IS '처리 시각';
COMMENT ON COLUMN tb_prcs_evt_l.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';

-- 거절 메시지 비슷한 것 찾기 (12-18 AI 담당 답, F-AI-06 · 08). 거절 이력은 INT-CTR-03 rejections[]로 받는다
CREATE TABLE tb_rfsl_msg_embd_d (
  sn BIGINT GENERATED ALWAYS AS IDENTITY,
  chg_dmnd_sn BIGINT NOT NULL,
  crdtr_mbr_sn BIGINT NOT NULL,
  dbtr_mbr_sn BIGINT NOT NULL,
  rfsl_msg_cn VARCHAR(100) NOT NULL,
  mdl_nm VARCHAR(100) NOT NULL,
  embd_vctr vector(1536) NOT NULL,
  frst_rgtr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  crt_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  last_mdfr_id VARCHAR(50) NOT NULL DEFAULT 'SVC:ai-service',
  mdfcn_dt TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  CONSTRAINT pk_rfsl_msg_embd PRIMARY KEY (sn),
  CONSTRAINT uk_rfsl_msg_embd_chg_dmnd_sn UNIQUE (chg_dmnd_sn),
  CONSTRAINT ck_rfsl_msg_embd_pty CHECK (crdtr_mbr_sn <> dbtr_mbr_sn),
  CONSTRAINT ck_rfsl_msg_embd_rgtr CHECK (frst_rgtr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$' AND last_mdfr_id ~ '^(MBR:[1-9][0-9]*|OPTR:[1-9][0-9]*|SVC:[a-z]+(-[a-z]+)*-service)$')
);
CREATE INDEX ix_rfsl_msg_embd_crdtr_mbr_sn_dbtr_mbr_sn ON tb_rfsl_msg_embd_d (crdtr_mbr_sn, dbtr_mbr_sn);
COMMENT ON TABLE tb_rfsl_msg_embd_d IS '변경 요청 거절 메시지의 임베딩. 거절 한 건에 한 줄, 넣기만 한다. 찾을 때는 같은 빌린 사람 · 빌려준 사람 줄만 걸러 거리를 잰다(한 쌍의 줄이 적어 벡터 인덱스는 두지 않음). 탈퇴(EVT-13) 때 빌려준 사람이나 빌린 사람이 탈퇴 회원인 줄을 지운다(정말 지움, 원본 거절 메시지는 contract에 남음. 12-18 AI 담당 답)';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.frst_rgtr_id IS '최초 등록자. 이 행을 처음 만들게 한 주체. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.chg_dmnd_sn IS '[ref:contract_db.tb_chg_dmnd_t.sn] 거절된 변경 요청. 같은 거절을 두 번 넣지 않는다';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.crdtr_mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 빌려준 사람 (거절한 사람일 수도, 요청한 사람일 수도 있다)';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.dbtr_mbr_sn IS '[ref:user_db.tb_mbr_m.sn] 빌린 사람. 검색은 이 사람과 빌려준 사람이 같은 줄에서만';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.rfsl_msg_cn IS '거절할 때 덧붙인 말 사본 (contract tb_chg_dmnd_t.rfsl_msg_cn, 100자)';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.mdl_nm IS '임베딩 모델 (text-embedding-3-small). 모델을 바꾸면 다시 만들 줄을 이것으로 고른다';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.embd_vctr IS '임베딩 벡터 (1536차원, pgvector)';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.crt_dt IS '만든 시각';
COMMENT ON COLUMN tb_rfsl_msg_embd_d.last_mdfr_id IS '최종 수정자. 이 행을 마지막으로 바꾸게 한 주체. 수정할 때 앱이 채운다. MBR:회원 ID(sn) · OPTR:운영자 ID(sn) · SVC:서비스 이름. 요청한 회원 · 운영자를 적고, 예약 작업 · 이벤트 처리처럼 사람이 시키지 않은 일만 SVC. 앱이 비우면 기본값 SVC:ai-service (공통 열, 12-22)';

CREATE TRIGGER tg_asst_stng_mdfcn_dt BEFORE UPDATE ON tb_asst_stng_m FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_excn_mdfcn_dt BEFORE UPDATE ON tb_asst_excn_t FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_mmry_mdfcn_dt BEFORE UPDATE ON tb_asst_mmry_m FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_drft_mdfcn_dt BEFORE UPDATE ON tb_asst_drft_t FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_otbx_evt_mdfcn_dt BEFORE UPDATE ON tb_otbx_evt_t FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_excn_ctrt_mdfcn_dt BEFORE UPDATE ON tb_asst_excn_ctrt_d FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_qstn_mdfcn_dt BEFORE UPDATE ON tb_asst_qstn_d FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_drft_artcl_mdfcn_dt BEFORE UPDATE ON tb_asst_drft_artcl_d FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_asst_lack_idnty_mdfcn_dt BEFORE UPDATE ON tb_asst_lack_idnty_l FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_prcs_evt_mdfcn_dt BEFORE UPDATE ON tb_prcs_evt_l FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
CREATE TRIGGER tg_rfsl_msg_embd_mdfcn_dt BEFORE UPDATE ON tb_rfsl_msg_embd_d FOR EACH ROW EXECUTE FUNCTION fn_set_mdfcn_dt();
