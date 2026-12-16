-- =====================================================================================================
-- 바로바로(Borrow) DB v1.4.2 · openbank_db  (모의 오픈뱅킹 (바로바로 밖) 서비스)
--   open-banking-service: 은행 목록 · 사용자 · 핀테크 계좌 · 이체 접수 대장 · 발급 토큰 · 인가 코드. 출금
--   · 입금을 잇는 것은 trade
--   테이블 6개: tb_bank_stts_m, tb_opbk_user_m, tb_fntc_bacnt_m, tb_opbk_dlng_t, tb_issu_tkn_t, tb_sncn_cd_t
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
CREATE DATABASE IF NOT EXISTS openbank_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE openbank_db;

-- -----------------------------------------------------------------------------------------------------
-- tb_bank_stts_m · 은행상태기본
--   연결된 모의 은행과 점검 여부 (계획서 ob_banks). 은행 목록(코드 · 이름)의 정본이다
--
-- 열 설명
--   bank_cd       은행 코드 (숫자 3자리 글자, 예: 901 · 902). 지원 은행 목록의 정본. 참가은행 상태
--                 조회(/v2.0/bank/status)로 코드 · 이름 · 상태를 준다
--   bank_nm       은행 이름 (화면 표시)
--   srvr_addr     이 은행 서버 주소 (계획서 base_url). 은행 코드로 어느 은행을 부를지 고른다
--   stts_cd       OPEN (정상) / MAINTENANCE (점검 중: 이 은행으로 새 이체를 보내지 않는다). v1.4:
--                 NORMAL을 계획서 이름 OPEN으로
--   chck_bgng_dt  점검 시작 시각. MAINTENANCE면 반드시 있다
--   chck_end_dt   점검 끝 예정 시각. 모르면 비운다
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_bank_stts_m (
  bank_cd       CHAR(3)       NOT NULL                                 COMMENT '은행코드',
  bank_nm       VARCHAR(50)   NOT NULL                                 COMMENT '은행명',
  srvr_addr     VARCHAR(255)  NOT NULL                                 COMMENT '서버주소',
  stts_cd       VARCHAR(20)   NOT NULL  DEFAULT 'OPEN'                 COMMENT '상태코드',
  chck_bgng_dt  DATETIME(3)   NULL                                     COMMENT '점검시작일시',
  chck_end_dt   DATETIME(3)   NULL                                     COMMENT '점검종료일시',
  crt_dt        DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt      DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (bank_cd),

  -- 규칙 (CHECK)
  CONSTRAINT ck_bank_stts_cd CHECK (stts_cd IN ('OPEN', 'MAINTENANCE')),
  CONSTRAINT ck_bank_stts_chck CHECK (stts_cd <> 'MAINTENANCE' OR chck_bgng_dt IS NOT NULL),
  CONSTRAINT ck_bank_stts_bank_cd CHECK (bank_cd REGEXP '^[0-9]{3}$')
) ENGINE=InnoDB COMMENT='은행상태기본';

-- -----------------------------------------------------------------------------------------------------
-- tb_opbk_user_m · 오픈뱅킹사용자기본
--   오픈뱅킹 사용자 (계획서 ob_users, v1.4). 출금할 때 이 줄을 잠그고 그날 출금 합계가 하루 한도를 넘는지 본다
--
-- 열 설명
--   opbk_user_no  사용자일련번호 (금결원 user_seq_no AN(10))
--   sncn_cd       인가 코드 (계획서 auth_code). 모의에서만 이 값으로 사람을 가리킨다. 테스트베드에서는 토큰을
--                 바꿀 때 받은 사용자일련번호를 쓴다
--   cust_id       은행 고객 ID. 은행 계좌(tb_bacnt_m.cust_id)의 주인과 같은 값
--   user_nm       이름
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_opbk_user_m (
  opbk_user_no  VARCHAR(10)  NOT NULL                                 COMMENT '오픈뱅킹사용자번호',
  sncn_cd       VARCHAR(64)  NOT NULL                                 COMMENT '인가코드',
  cust_id       VARCHAR(64)  NOT NULL                                 COMMENT '고객아이디',
  user_nm       VARCHAR(50)  NOT NULL                                 COMMENT '사용자명',
  crt_dt        DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt      DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (opbk_user_no),
  UNIQUE KEY uk_opbk_user_sncn_cd (sncn_cd)
) ENGINE=InnoDB COMMENT='오픈뱅킹사용자기본';

-- -----------------------------------------------------------------------------------------------------
-- tb_fntc_bacnt_m · 핀테크계좌기본
--   사용자가 등록한 은행 계좌와 핀테크이용번호 (계획서 ob_accounts)
--
-- 열 설명
--   fntc_utztn_no  핀테크이용번호 24자리. 바로바로는 계좌번호 대신 이 번호만 안다
--   opbk_user_no   계좌 주인 (사용자일련번호). 등록 계좌 조회(user/me)의 열쇠 (v1.4: 소유자 CI 해시를
--                  대신함)
--   bank_cd        계좌가 있는 은행 코드. 어느 은행으로 부를지 이 값으로 고른다
--   bacnt_no_enc   은행 계좌번호. 은행을 부를 때 풀어서 보낸다 [암호화해 저장]
--   bacnt_no_hash  계좌번호 해시. 같은 사람이 같은 계좌를 두 번 등록하지 못하게 하는 열쇠
--   dpstr_nm       예금주 이름
--   stts_cd        ACTIVE (사용) / CLOSED (해지)
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_fntc_bacnt_m (
  sn             BIGINT          NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  fntc_utztn_no  CHAR(24)        NOT NULL                                 COMMENT '핀테크이용번호',
  opbk_user_no   VARCHAR(10)     NOT NULL                                 COMMENT '오픈뱅킹사용자번호',
  bank_cd        CHAR(3)         NOT NULL                                 COMMENT '은행코드',
  bacnt_no_enc   VARBINARY(255)  NOT NULL                                 COMMENT '계좌번호암호문',
  bacnt_no_hash  CHAR(64)        NOT NULL                                 COMMENT '계좌번호해시',
  dpstr_nm       VARCHAR(50)     NOT NULL                                 COMMENT '예금주명',
  stts_cd        VARCHAR(20)     NOT NULL  DEFAULT 'ACTIVE'               COMMENT '상태코드',
  crt_dt         DATETIME(3)     NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt       DATETIME(3)     NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_fntc_bacnt_fntc_utztn_no (fntc_utztn_no),
  UNIQUE KEY uk_fntc_bacnt_user_bank_bacnt (opbk_user_no, bank_cd, bacnt_no_hash),
  UNIQUE KEY uk_fntc_bacnt_user_fntc (opbk_user_no, fntc_utztn_no),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_fntc_bacnt_opbk_user_no FOREIGN KEY (opbk_user_no) REFERENCES tb_opbk_user_m (opbk_user_no),
  CONSTRAINT fk_fntc_bacnt_bank_cd FOREIGN KEY (bank_cd) REFERENCES tb_bank_stts_m (bank_cd),

  -- 규칙 (CHECK)
  CONSTRAINT ck_fntc_bacnt_stts_cd CHECK (stts_cd IN ('ACTIVE', 'CLOSED'))
) ENGINE=InnoDB COMMENT='핀테크계좌기본';

-- -----------------------------------------------------------------------------------------------------
-- tb_opbk_dlng_t · 오픈뱅킹거래거래
--   오픈뱅킹 접수 대장 (계획서 ob_transactions, v1.4). 이체 요청 한 번 = 한 줄. 오픈뱅킹은 단건만 처리하고
--   스스로 다시 보내거나 되돌리지 않는다. 출금 · 입금 · 반환을 잇는 것은 trade(tb_rmt_stp_d)다
--
-- 열 설명
--   bank_dlng_id   은행 거래번호 (bank_tran_id AN(20)). trade가 정해 보낸다. 같은 번호가 다시 오면
--                  새로 접수하지 않는다(A0326). 은행 멱등 표 · 원장과 같은 번호로 이어진다
--   dlng_type_cd   WITHDRAW (출금이체) / DEPOSIT (입금이체. 반환도 입금이체로 온다)
--   opbk_user_no   사용자일련번호. 그날 출금 합계(하루 한도)를 이 값으로 센다. 계좌와 한 쌍이어야 한다(복합 FK,
--                  v1.4.1). 번호만 닫은 줄(CLOSED)은 계좌와 함께 비울 수 있다
--   fntc_utztn_no  핀테크이용번호. 번호만 닫은 줄(CLOSED)은 비울 수 있다
--   amt            금액 (원). 0보다 커야 한다
--   stts_cd        RECEIVED (접수: 은행을 부르기 전에 먼저 커밋) / SUCCEEDED / REJECTED (은행
--                  거절 · 한도 초과) / CLOSED (결과 조회 때 접수 기록이 없어 그 번호를 닫음: 응답 813,
--                  확정 실패). 결과는 RECEIVED일 때만 저장한다
--   rspns_cd       오픈뱅킹 응답 코드 (예: A0000)
--   bank_rspns_cd  은행 응답 코드. 상태와 묶인다(v1.4.1): RECEIVED면 없음 / SUCCEEDED면 000 /
--                  CLOSED면 813 / REJECTED면 000 · 813이 아닌 거절 코드(은행을 부르지 않은 거절은
--                  없음)
--   crt_dt         접수 시각. 30초가 지나도 RECEIVED면 결과 조회 때 은행에 확정을 묻는다
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_opbk_dlng_t (
  bank_dlng_id   CHAR(20)     NOT NULL                                 COMMENT '은행거래아이디',
  dlng_type_cd   VARCHAR(20)  NOT NULL                                 COMMENT '거래유형코드',
  opbk_user_no   VARCHAR(10)  NULL                                     COMMENT '오픈뱅킹사용자번호',
  fntc_utztn_no  CHAR(24)     NULL                                     COMMENT '핀테크이용번호',
  amt            BIGINT       NOT NULL                                 COMMENT '금액',
  stts_cd        VARCHAR(20)  NOT NULL  DEFAULT 'RECEIVED'             COMMENT '상태코드',
  rspns_cd       VARCHAR(10)  NULL                                     COMMENT '응답코드',
  bank_rspns_cd  CHAR(3)      NULL                                     COMMENT '은행응답코드',
  crt_dt         DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt       DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (bank_dlng_id),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_opbk_dlng_fntc_utztn_no FOREIGN KEY (opbk_user_no, fntc_utztn_no) REFERENCES tb_fntc_bacnt_m (opbk_user_no, fntc_utztn_no),

  -- 규칙 (CHECK)
  CONSTRAINT ck_opbk_dlng_type_cd CHECK (dlng_type_cd IN ('WITHDRAW', 'DEPOSIT')),
  CONSTRAINT ck_opbk_dlng_stts_cd CHECK (stts_cd IN ('RECEIVED', 'SUCCEEDED', 'REJECTED', 'CLOSED')),
  CONSTRAINT ck_opbk_dlng_amt CHECK (amt > 0),
  CONSTRAINT ck_opbk_dlng_trgt CHECK (((opbk_user_no IS NULL) = (fntc_utztn_no IS NULL)) AND (stts_cd = 'CLOSED' OR opbk_user_no IS NOT NULL)),
  CONSTRAINT ck_opbk_dlng_rspns CHECK ((stts_cd = 'RECEIVED' AND bank_rspns_cd IS NULL)
        OR (stts_cd = 'SUCCEEDED' AND bank_rspns_cd IS NOT NULL AND bank_rspns_cd = '000')
        OR (stts_cd = 'CLOSED' AND bank_rspns_cd IS NOT NULL AND bank_rspns_cd = '813')
        OR (stts_cd = 'REJECTED' AND (bank_rspns_cd IS NULL OR bank_rspns_cd NOT IN ('000', '813')))),

  -- 조회용 인덱스
  KEY ix_opbk_dlng_user_type_crt_dt (opbk_user_no, dlng_type_cd, crt_dt)
) ENGINE=InnoDB COMMENT='오픈뱅킹거래거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_issu_tkn_t · 발급토큰거래
--   오픈뱅킹이 발급한 토큰 (계획서 ob_oauth_tokens, P6, v1.4). 갱신하면 옛 줄을 REFRESHED로 바꾸고 새
--   줄을 ACTIVE로 넣는다(한 트랜잭션). 연결 해제 · 탈퇴면 그 사용자 줄을 모두 REVOKED로
--
-- 열 설명
--   tkn_id         토큰 ID (토큰 payload의 jti). 토큰 문자열은 저장하지 않는다: 서명으로 확인하고 이 ID로
--                  상태만 본다
--   tkn_type_cd    USER (사용자 토큰, 3-legged) / ORG (이용기관 토큰, 2-legged)
--   opbk_user_no   사용자일련번호. USER일 때만
--   clnt_utztn_cd  이용기관코드 (client_use_code)
--   scp_cn         토큰 범위 (login inquiry transfer 또는 oob)
--   updt_tkn_id    갱신 토큰 ID (refresh_jti). USER일 때만(ORG는 갱신 토큰이 없다)
--   acs_expry_dt   접근 토큰 만료 시각 (발급 + 90일)
--   updt_expry_dt  갱신 토큰 만료 시각
--   stts_cd        ACTIVE / REFRESHED (갱신해서 옛 것이 됨, 가안) / REVOKED (연결 해제 ·
--                  탈퇴)
--   issu_dt        발급 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_issu_tkn_t (
  tkn_id         CHAR(36)     NOT NULL                                 COMMENT '토큰아이디',
  tkn_type_cd    VARCHAR(10)  NOT NULL                                 COMMENT '토큰유형코드',
  opbk_user_no   VARCHAR(10)  NULL                                     COMMENT '오픈뱅킹사용자번호',
  clnt_utztn_cd  VARCHAR(10)  NOT NULL                                 COMMENT '클라이언트이용코드',
  scp_cn         VARCHAR(64)  NOT NULL                                 COMMENT '범위내용',
  updt_tkn_id    CHAR(36)     NULL                                     COMMENT '갱신토큰아이디',
  acs_expry_dt   DATETIME(3)  NOT NULL                                 COMMENT '접근만료일시',
  updt_expry_dt  DATETIME(3)  NULL                                     COMMENT '갱신만료일시',
  stts_cd        VARCHAR(20)  NOT NULL  DEFAULT 'ACTIVE'               COMMENT '상태코드',
  issu_dt        DATETIME(3)  NOT NULL                                 COMMENT '발급일시',
  crt_dt         DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt       DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (tkn_id),
  UNIQUE KEY uk_issu_tkn_updt_tkn_id (updt_tkn_id),

  -- 규칙 (CHECK)
  CONSTRAINT ck_issu_tkn_type_cd CHECK (tkn_type_cd IN ('USER', 'ORG')),
  CONSTRAINT ck_issu_tkn_user CHECK (tkn_type_cd <> 'USER' OR opbk_user_no IS NOT NULL),
  CONSTRAINT ck_issu_tkn_stts_cd CHECK (stts_cd IN ('ACTIVE', 'REFRESHED', 'REVOKED')),

  -- 조회용 인덱스
  KEY ix_issu_tkn_opbk_user_no_stts_cd (opbk_user_no, stts_cd)
) ENGINE=InnoDB COMMENT='발급토큰거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_sncn_cd_t · 인가코드거래
--   인가 코드 (계획서 ob_auth_codes, P6, v1.4). 토큰으로 바꿀 때 「아직 안 썼고 만료 전」인 한 줄만 쓴 것으로
--   바꾼다
--
-- 열 설명
--   sncn_cd       인가 코드. 한 번만 쓴다
--   opbk_user_no  사용자일련번호
--   clnt_id       이용기관 client_id
--   rply_addr     회신 주소 (redirect_uri). 토큰으로 바꿀 때 같은 값이어야 한다
--   scp_cn        요청한 범위
--   expry_dt      만료 시각 (발급 + 10분, 가안: 명세에 없음)
--   use_dt        쓴 시각. 값이 있으면 이미 쓴 코드다(상태 칸 없음)
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_sncn_cd_t (
  sncn_cd       VARCHAR(64)   NOT NULL                                 COMMENT '인가코드',
  opbk_user_no  VARCHAR(10)   NOT NULL                                 COMMENT '오픈뱅킹사용자번호',
  clnt_id       VARCHAR(40)   NOT NULL                                 COMMENT '클라이언트아이디',
  rply_addr     VARCHAR(255)  NOT NULL                                 COMMENT '회신주소',
  scp_cn        VARCHAR(64)   NOT NULL                                 COMMENT '범위내용',
  expry_dt      DATETIME(3)   NOT NULL                                 COMMENT '만료일시',
  use_dt        DATETIME(3)   NULL                                     COMMENT '사용일시',
  crt_dt        DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt      DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sncn_cd)
) ENGINE=InnoDB COMMENT='인가코드거래';
