-- =====================================================================================================
-- 바로바로(Borrow) DB v1.4.2 · mockbank_a_db  (모의 은행 A (바로바로 밖, 코드 901) 서비스)
--   bank-service의 은행 A: 계좌 · 거래번호별 처리 기록 · 복식 원장. 은행 B와 같은 DB 서버의 다른 스키마
--   테이블 3개: tb_bacnt_m, tb_dlng_t, tb_gnlgr_artcl_t
--
-- 읽는 법
--   * COMMENT는 논리명(한글 이름)이고, 뜻과 규칙은 테이블 머리말의 '열 설명'에 있다.
--   * 다른 서비스의 ID는 FK를 걸지 않고 값으로만 저장한다. 열 설명에 [→ 스키마.테이블.열] 로 적었다.
--   * 이름은 팀 데이터 표준을 따른다: 테이블 tb_<약어>_<m 기본 · d 상세 · t 거래 · l 이력>, 열은 표준 약어로 잇고 분류어(_dt _amt _sn _cd _yn …)로 끝난다.
--   * 테이블 COMMENT는 논리명 = 표준 단어 + 성질어(기본 · 상세 · 거래 · 이력). 예: tb_mbr_m 회원기본, tb_ctrt_stts_hstry_l 계약상태이력.
--   * 금액은 원 단위 BIGINT, 시각은 DATETIME(3) UTC, 율은 DECIMAL(5,2).
-- DB 담당의 원본 스키마에서 자동 생성한다. 구조를 바꿀 때는 DB 담당에게 요청한다(직접 고치지 않는다).
-- =====================================================================================================

SET NAMES utf8mb4;
CREATE DATABASE IF NOT EXISTS mockbank_a_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE mockbank_a_db;

-- -----------------------------------------------------------------------------------------------------
-- tb_bacnt_m · 계좌기본
--   이 은행의 계좌 · 예금주 · 잔액 (계획서 accounts)
--
-- 열 설명
--   bacnt_no       계좌번호 (이 은행 안에서 유일)
--   bacnt_type_cd  CUSTOMER (고객) / UNSETTLED (미결제: 출금한 돈이 입금 전까지 머무는 약정계좌 역할)
--                  / EXTERNAL_IN (외부 입금: 시연 시작 돈의 짝). v1.4: 청산 · 자본 계좌를 뺌
--   cust_id        은행 고객 ID. 고객 계좌면 반드시 있고 내부 계좌는 비운다. 고객 계좌 목록 조회의 열쇠 (v1.4:
--                  소유자 CI 해시를 대신함)
--   dpstr_nm       예금주 이름
--   blnc           잔액 (원). 원장 누적과 같아야 한다(대사 쿼리). 고객 계좌는 0 이상. 두 은행의 미결제 잔액 합은
--                  0이어야 한다(정산 대신 하는 점검)
--   stts_cd        ACTIVE / SUSPENDED (정지: 실패 시연용) / CLOSED (해지)
--   ver            낙관적 잠금용 버전
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_bacnt_m (
  sn             BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  bacnt_no       VARCHAR(20)  NOT NULL                                 COMMENT '계좌번호',
  bacnt_type_cd  VARCHAR(20)  NOT NULL                                 COMMENT '계좌유형코드',
  cust_id        VARCHAR(64)  NULL                                     COMMENT '고객아이디',
  dpstr_nm       VARCHAR(50)  NOT NULL                                 COMMENT '예금주명',
  blnc           BIGINT       NOT NULL  DEFAULT 0                      COMMENT '잔액',
  stts_cd        VARCHAR(20)  NOT NULL  DEFAULT 'ACTIVE'               COMMENT '상태코드',
  ver            INT          NOT NULL  DEFAULT 0                      COMMENT '버전',
  crt_dt         DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt       DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_bacnt_bacnt_no (bacnt_no),

  -- 규칙 (CHECK)
  CONSTRAINT ck_bacnt_type_cd CHECK (bacnt_type_cd IN ('CUSTOMER', 'UNSETTLED', 'EXTERNAL_IN')),
  CONSTRAINT ck_bacnt_cust CHECK (bacnt_type_cd <> 'CUSTOMER' OR (blnc >= 0 AND cust_id IS NOT NULL)),
  CONSTRAINT ck_bacnt_stts_cd CHECK (stts_cd IN ('ACTIVE', 'SUSPENDED', 'CLOSED')),

  -- 조회용 인덱스
  KEY ix_bacnt_cust_id (cust_id)
) ENGINE=InnoDB COMMENT='계좌기본';

-- -----------------------------------------------------------------------------------------------------
-- tb_dlng_t · 거래거래
--   은행 거래번호별 처리 기록 (계획서 idempotency_keys, v1.4). 번호 닫음 = FAILED + 813 + 해시 없음
--
-- 열 설명
--   bank_dlng_id   은행 거래번호 (bank_tran_id). 같은 번호가 다시 오면 새로 처리하지 않고 저장된 결과를
--                  그대로 돌려준다
--   dmnd_hash      요청 본문 해시. 같은 번호인데 내용이 다르면 409로 거절한다. 결과 확정(settle)이 번호만 닫은
--                  줄은 비운다
--   stts_cd        PROCESSING (처리 중: 같은 번호가 오면 1초 기다린다) / SUCCEEDED / FAILED
--   bank_rspns_cd  은행 응답 코드: 000 (성공) / 404 · 410 · 422 · 423 (거절) / 813 (기록이
--                  없어 번호를 닫음). 상태 · 해시와 묶인다(v1.4.1): 처리 중이면 없음, 성공이면 000,
--                  거절이면 000 · 813이 아닌 코드, 번호 닫음이면 해시 없이 813
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_dlng_t (
  bank_dlng_id   CHAR(20)     NOT NULL                                 COMMENT '은행거래아이디',
  dmnd_hash      CHAR(64)     NULL                                     COMMENT '요청해시',
  stts_cd        VARCHAR(20)  NOT NULL                                 COMMENT '상태코드',
  bank_rspns_cd  CHAR(3)      NULL                                     COMMENT '은행응답코드',
  crt_dt         DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt       DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (bank_dlng_id),

  -- 규칙 (CHECK)
  CONSTRAINT ck_dlng_stts_cd CHECK (stts_cd IN ('PROCESSING', 'SUCCEEDED', 'FAILED')),
  CONSTRAINT ck_dlng_clsg CHECK ((stts_cd = 'PROCESSING' AND dmnd_hash IS NOT NULL AND bank_rspns_cd IS NULL)
        OR (stts_cd = 'SUCCEEDED' AND dmnd_hash IS NOT NULL AND bank_rspns_cd IS NOT NULL AND bank_rspns_cd = '000')
        OR (stts_cd = 'FAILED' AND dmnd_hash IS NOT NULL AND bank_rspns_cd IS NOT NULL AND bank_rspns_cd NOT IN ('000', '813'))
        OR (stts_cd = 'FAILED' AND dmnd_hash IS NULL AND bank_rspns_cd IS NOT NULL AND bank_rspns_cd = '813'))
) ENGINE=InnoDB COMMENT='거래거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_gnlgr_artcl_t · 원장항목거래
--   복식 원장 (계획서 ledger_entries). 거래 한 건 = 서로 다른 계좌의 두 줄(합 0), 잔액과 같은 트랜잭션에서
--   쓴다. 추가만 한다(앱 계정에 INSERT · SELECT 권한만)
--
-- 열 설명
--   sn             원장 줄 번호. 은행마다 따로 매긴다
--   bank_dlng_id   은행 거래번호. 거래 한 건 = 두 줄이라 유일하지 않다
--   bacnt_sn       계좌
--   amt            금액 (원). 빠지는 줄은 음수, 들어가는 줄은 양수. 거래 한 건의 두 줄 합은 0
--   aftr_blnc      이 줄을 반영한 뒤 계좌 잔액
--   artcl_type_cd  WITHDRAW (출금: 고객 → 미결제) / DEPOSIT (입금 · 반환: 미결제 → 고객) /
--                  OPENING (시드 초기 잔액: 외부 입금 → 고객)
--   memo_cn        통장 적요 (print_content). 고객 줄에 찍힌다: 바로바로 + 상대 이름, 반환은 바로바로
--                  반환
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_gnlgr_artcl_t (
  sn             BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  bank_dlng_id   CHAR(20)     NOT NULL                                 COMMENT '은행거래아이디',
  bacnt_sn       BIGINT       NOT NULL                                 COMMENT '계좌일련번호',
  amt            BIGINT       NOT NULL                                 COMMENT '금액',
  aftr_blnc      BIGINT       NOT NULL                                 COMMENT '이후잔액',
  artcl_type_cd  VARCHAR(20)  NOT NULL                                 COMMENT '항목유형코드',
  memo_cn        VARCHAR(20)  NULL                                     COMMENT '메모내용',
  crt_dt         DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',

  -- 키
  PRIMARY KEY (sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_gnlgr_artcl_bacnt_sn FOREIGN KEY (bacnt_sn) REFERENCES tb_bacnt_m (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_gnlgr_artcl_type_cd CHECK (artcl_type_cd IN ('WITHDRAW', 'DEPOSIT', 'OPENING')),
  CONSTRAINT ck_gnlgr_artcl_amt CHECK (amt <> 0),

  -- 조회용 인덱스
  KEY ix_gnlgr_artcl_bank_dlng_id (bank_dlng_id),
  KEY ix_gnlgr_artcl_bacnt_sn_sn (bacnt_sn, sn)
) ENGINE=InnoDB COMMENT='원장항목거래';
