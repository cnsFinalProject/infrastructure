-- =====================================================================================================
-- 바로바로(Borrow) DB v1.4.2 · admin_db  (admin 서비스)
--   관리자 계정 · 감사 로그(해시 체인)
--   테이블 2개: tb_optr_m, tb_adt_log_l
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
CREATE DATABASE IF NOT EXISTS admin_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE admin_db;

-- -----------------------------------------------------------------------------------------------------
-- tb_optr_m · 운영자기본
--   관리자 화면 사용자
--
-- 열 설명
--   lgn_id     로그인 아이디
--   pswd_hash  비밀번호 해시 (bcrypt 등 일방향)
--   optr_nm    이름
--   role_cd    ADMIN / RISK_MANAGER / VIEWER
--   stts_cd    ACTIVE / DISABLED
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_optr_m (
  sn         BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  lgn_id     VARCHAR(50)   NOT NULL                                 COMMENT '로그인아이디',
  pswd_hash  VARCHAR(100)  NOT NULL                                 COMMENT '비밀번호해시',
  optr_nm    VARCHAR(50)   NOT NULL                                 COMMENT '운영자명',
  role_cd    VARCHAR(20)   NOT NULL                                 COMMENT '역할코드',
  stts_cd    VARCHAR(20)   NOT NULL  DEFAULT 'ACTIVE'               COMMENT '상태코드',
  crt_dt     DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt   DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_optr_lgn_id (lgn_id),

  -- 규칙 (CHECK)
  CONSTRAINT ck_optr_role_cd CHECK (role_cd IN ('ADMIN', 'RISK_MANAGER', 'VIEWER')),
  CONSTRAINT ck_optr_stts_cd CHECK (stts_cd IN ('ACTIVE', 'DISABLED'))
) ENGINE=InnoDB COMMENT='운영자기본';

-- -----------------------------------------------------------------------------------------------------
-- tb_adt_log_l · 감사로그이력
--   감사 로그 (해시 체인). 관리자 활동 기록(ADM-07) 포함. 추가만 한다. admin 한 곳에서 차례로 쓰고, 유일 제약
--   충돌이 나면 마지막 기록을 다시 읽어 재시도한다
--
-- 열 설명
--   sn            순번
--   bfr_hash      바로 앞 기록의 artcl_hash. 첫 기록은 0을 64개. 유일 제약이라 두 기록이 같은 앞 기록을
--                 가리킬 수 없다 (갈래 차단)
--   artcl_hash    이 기록과 bfr_hash를 합친 SHA-256. 중간을 고치면 뒤가 전부 어긋난다
--   actr_type_cd  USER / SYSTEM / OPERATOR
--   actr_sn       행위자 회원. 운영자나 시스템이면 비움 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만
--                 저장]
--   optr_sn       행위자 운영자. 행위자 유형이 OPERATOR일 때만 쓰고 그때는 반드시 채운다. v1.3.2: 운영자가
--                 한 일에 누가 했는지 남기려고 추가
--   act_cd        무엇을 했는지 (예: DOCUMENT_CREATED, CONTRACT_AMENDED)
--   trgt_type_cd  대상 종류
--   trgt_id       대상 ID
--   dtl_cn        무엇이 어떻게 바뀌었는지
--   rsn_cn        사유. 운영자가 왜 봤는지 · 왜 바꿨는지 (예: 민원 확인). 없어도 된다 (v1.3.2)
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_adt_log_l (
  sn            BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  bfr_hash      CHAR(64)      NOT NULL                                 COMMENT '이전해시',
  artcl_hash    CHAR(64)      NOT NULL                                 COMMENT '항목해시',
  actr_type_cd  VARCHAR(10)   NOT NULL                                 COMMENT '행위자유형코드',
  actr_sn       BIGINT        NULL                                     COMMENT '행위자일련번호',
  optr_sn       BIGINT        NULL                                     COMMENT '운영자일련번호',
  act_cd        VARCHAR(50)   NOT NULL                                 COMMENT '행위코드',
  trgt_type_cd  VARCHAR(30)   NOT NULL                                 COMMENT '대상유형코드',
  trgt_id       VARCHAR(40)   NOT NULL                                 COMMENT '대상아이디',
  dtl_cn        JSON          NULL                                     COMMENT '상세내용',
  rsn_cn        VARCHAR(200)  NULL                                     COMMENT '사유내용',
  crt_dt        DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_adt_log_artcl_hash (artcl_hash),
  UNIQUE KEY uk_adt_log_bfr_hash (bfr_hash),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_adt_log_optr_sn FOREIGN KEY (optr_sn) REFERENCES tb_optr_m (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_adt_log_actr_type_cd CHECK (actr_type_cd IN ('USER', 'SYSTEM', 'OPERATOR')),
  CONSTRAINT ck_adt_log_optr CHECK ((actr_type_cd = 'OPERATOR' AND optr_sn IS NOT NULL AND actr_sn IS NULL)
        OR (actr_type_cd <> 'OPERATOR' AND optr_sn IS NULL)),

  -- 조회용 인덱스
  KEY ix_adt_log_trgt_type_cd_trgt_id (trgt_type_cd, trgt_id)
) ENGINE=InnoDB COMMENT='감사로그이력';
