-- =====================================================================================================
-- 바로바로(Borrow) DB v1.4.2 · document_db  (document 서비스)
--   차용증 원문 · 서명본 · 영수증 · 완납 증명서의 위치와 지문 · 원본 검증 (파일은 S3)
--   테이블 5개: tb_ctrt_doc_m, tb_doc_cert_l, tb_otbx_evt_t, tb_prcs_evt_l, shedlock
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
CREATE DATABASE IF NOT EXISTS document_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE document_db;

-- -----------------------------------------------------------------------------------------------------
-- tb_ctrt_doc_m · 계약문서기본
--   문서의 위치와 지문. 파일 자체는 S3에 둔다. 차용증은 근거(제안 또는 변경 요청)마다 원문 하나, 서명본 하나. 발급 요청 때
--   GENERATING으로 먼저 만들고, READY가 될 때까지 상태 · S3 · 재시도 열만 고친다. READY 뒤에는 고치지
--   않는다. 지우는 것은 효력 없이 끝난 원문뿐이다: 변경 수락 취소 · 효력 없이 끝난 변경의 원문(v1.4.2 A안), 체결되지
--   않은 원문 30일 뒤 삭제(DB-09). 원본 검증 기록(tb_doc_cert_l)이 일치로 가리키는 원문은 FK로 지울 수
--   없다(1451) — 서명 전 원문을 검증 대상으로 둘지는 document 담당 확인(API-DOC-04) (v1.3.1,
--   v1.4.2)
--
-- 열 설명
--   doc_no          문서번호 (DocumentItem.docNo). 차용증은 그 버전의 문서번호(contract
--                   tb_ctrt_ver_d.ver_doc_no), 영수증 · 확인서 · 증명서는 document가
--                   매긴다. 발급 요청 때 먼저 정한다 (v1.3.1). 수락을 취소하고 다시 수락하면 새 원문이 옛
--                   원문과 같은 번호를 쓰므로, 효력 없이 끝난 원문은 번호가 아니라 옛 문서 ID(sn) · S3
--                   버전으로 지우고 0줄이면 이미 지운 것으로 끝낸다 (v1.4.2)
--   ctrt_sn         계약 [→ contract_db.tb_ctrt_m.sn, 다른 서비스라 값만 저장]
--   crdtr_sn        빌려주는 사람. 문서를 열 때 contract에 묻지 않고 당사자인지 확인한다 [→
--                   user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   dbtr_sn         빌리는 사람 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   doc_type_cd     ORIGINAL (차용증 원문. 합의 때 만들고 서명 대상) / SIGNED (서명본. 체결 뒤 원문에
--                   두 서명을 얹어 만든다) / RECEIPT (회차 영수증) / PAYOFF_CONFIRMATION
--                   (완납 확인서, 계약당 1장) / TRANSACTION_CERTIFICATE (거래 내역 증명서,
--                   계약당 1장. v1.3.3). v1.3.1: API DocumentItem.kind 이름으로 맞춤
--                   (IOU → ORIGINAL, IOU_SIGNED → SIGNED, PAYOFF_CERT →
--                   PAYOFF_CONFIRMATION)
--   bss_prp_sn      근거 제안. 최초 체결의 차용증이면 합의한 제안. 같은 제안으로 다시 요청하면 새로 만들지 않고 있는
--                   문서를 돌려준다 [→ contract_db.tb_ctrt_prp_d.sn, 다른 서비스라 값만 저장]
--   bss_chg_sn      근거 변경 요청. 변경 합의의 차용증이면 그 요청 [→
--                   contract_db.tb_chg_dmnd_t.sn, 다른 서비스라 값만 저장]
--   inst_rfrnc_sn   다 갚은 회차. 영수증(RECEIPT)이면 필수. 회차 하나에 영수증 하나(같은 소식을 두 번 받아도
--                   한 장). 나눈 회차(2-1, 2-2)도 각각 한 장 (F-CTR-26) [→
--                   trade_db.tb_rpmt_inst_d.sn, 다른 서비스라 값만 저장]
--   stts_cd         GENERATING (PDF 만드는 중) / READY / FAILED. 행은 발급 요청 때 먼저
--                   만든다 — API-DOC-03은 만드는 중에도 번호와 내용을 준다 (v1.3.1)
--   s3_key          원본 저장소(S3)의 객체 키. READY일 때만 있다
--   s3_ver_id       S3 버전 ID. 어느 판인지 고정. READY일 때만
--   rtry_cnt        PDF 생성 재시도 횟수 (v1.3.1)
--   last_err_cn     마지막 생성 실패 사유. 관리자 조회용 (v1.3.1)
--   cmptn_ctrt_key  생성 컬럼. 완납 확인서 · 거래 내역 증명서면 계약 ID. 문서 종류와 묶은 유일 제약으로 종류마다
--                   계약당 1장 (v1.3.1 완납 확인서, v1.3.3 거래 내역 증명서)
--   sha256_hash     파일의 SHA-256. 원문이면 contract가 받아 문서 버전의 doc_hash로 적는 값.
--                   내려받을 때와 원본 검증 때 다시 계산해 비교
--   kpng_end_ymd    보관 기한. 지나면 파기 대상
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_ctrt_doc_m (
  sn              BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  doc_no          VARCHAR(40)   NOT NULL                                 COMMENT '문서번호',
  ctrt_sn         BIGINT        NOT NULL                                 COMMENT '계약일련번호',
  crdtr_sn        BIGINT        NOT NULL                                 COMMENT '채권자일련번호',
  dbtr_sn         BIGINT        NOT NULL                                 COMMENT '채무자일련번호',
  doc_type_cd     VARCHAR(30)   NOT NULL                                 COMMENT '문서유형코드',
  bss_prp_sn      BIGINT        NULL                                     COMMENT '근거제안일련번호',
  bss_chg_sn      BIGINT        NULL                                     COMMENT '근거변경일련번호',
  inst_rfrnc_sn   BIGINT        NULL                                     COMMENT '회차참조일련번호',
  stts_cd         VARCHAR(20)   NOT NULL  DEFAULT 'GENERATING'           COMMENT '상태코드',
  s3_key          VARCHAR(300)  NULL                                     COMMENT 'S3키',
  s3_ver_id       VARCHAR(100)  NULL                                     COMMENT 'S3버전아이디',
  rtry_cnt        INT           NOT NULL  DEFAULT 0                      COMMENT '재시도수',
  last_err_cn     VARCHAR(500)  NULL                                     COMMENT '최종오류내용',
  cmptn_ctrt_key  BIGINT
      GENERATED ALWAYS AS (CASE WHEN doc_type_cd IN ('PAYOFF_CONFIRMATION', 'TRANSACTION_CERTIFICATE') THEN ctrt_sn END) STORED
      COMMENT '완료계약키',
  sha256_hash     CHAR(64)      NULL                                     COMMENT 'SHA256해시',
  kpng_end_ymd    DATE          NULL                                     COMMENT '보관종료일자',
  crt_dt          DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt        DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_ctrt_doc_doc_no (doc_no),
  UNIQUE KEY uk_ctrt_doc_doc_type_cd_cmptn_ctrt_key (doc_type_cd, cmptn_ctrt_key),
  UNIQUE KEY uk_ctrt_doc_s3_key_s3_ver_id (s3_key, s3_ver_id),
  UNIQUE KEY uk_ctrt_doc_doc_type_cd_bss_prp_sn (doc_type_cd, bss_prp_sn),
  UNIQUE KEY uk_ctrt_doc_doc_type_cd_bss_chg_sn (doc_type_cd, bss_chg_sn),
  UNIQUE KEY uk_ctrt_doc_doc_type_cd_inst_rfrnc_sn (doc_type_cd, inst_rfrnc_sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_ctrt_doc_doc_type_cd CHECK (doc_type_cd IN ('ORIGINAL', 'SIGNED', 'RECEIPT', 'PAYOFF_CONFIRMATION', 'TRANSACTION_CERTIFICATE')),
  CONSTRAINT ck_ctrt_doc_stts_cd CHECK (stts_cd IN ('GENERATING', 'READY', 'FAILED')),
  CONSTRAINT ck_ctrt_doc_file CHECK ((stts_cd = 'READY') = (s3_key IS NOT NULL) AND (s3_key IS NULL) = (s3_ver_id IS NULL) AND (s3_key IS NULL) = (sha256_hash IS NULL)),
  CONSTRAINT ck_ctrt_doc_rtry_cnt CHECK (rtry_cnt >= 0),
  CONSTRAINT ck_ctrt_doc_bss CHECK ((doc_type_cd IN ('ORIGINAL', 'SIGNED') AND ((bss_prp_sn IS NULL) <> (bss_chg_sn IS NULL)))
        OR (doc_type_cd IN ('RECEIPT', 'PAYOFF_CONFIRMATION', 'TRANSACTION_CERTIFICATE') AND bss_prp_sn IS NULL AND bss_chg_sn IS NULL)),
  CONSTRAINT ck_ctrt_doc_recpt CHECK ((doc_type_cd = 'RECEIPT') = (inst_rfrnc_sn IS NOT NULL)),
  CONSTRAINT ck_ctrt_doc_cncpr CHECK (crdtr_sn <> dbtr_sn),

  -- 조회용 인덱스
  KEY ix_ctrt_doc_ctrt_sn_doc_type_cd (ctrt_sn, doc_type_cd),
  KEY ix_ctrt_doc_sha256_hash (sha256_hash)
) ENGINE=InnoDB COMMENT='계약문서기본';

-- -----------------------------------------------------------------------------------------------------
-- tb_doc_cert_l · 문서인증이력
--   원본 검증 기록. MISMATCH는 위변조 의심으로 표시한다. 추가만 한다
--
-- 열 설명
--   rqstr_sn           검증을 요청한 회원. 외부(법원 등) 검증이면 비움 [→ user_db.tb_mbr_m.sn,
--                      다른 서비스라 값만 저장]
--   sbmsn_sha256_hash  올린 파일의 SHA-256
--   asrt_doc_no        올린 사람이 주장한 문서번호 (파일에 적힌 번호)
--   ccrnc_doc_sn       지문이 일치한 문서. 없으면 비움
--   rslt_cd            MATCH / MISMATCH (문서번호는 있는데 지문이 다름) / NOT_FOUND
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_doc_cert_l (
  sn                 BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  rqstr_sn           BIGINT       NULL                                     COMMENT '요청자일련번호',
  sbmsn_sha256_hash  CHAR(64)     NOT NULL                                 COMMENT '제출SHA256해시',
  asrt_doc_no        VARCHAR(30)  NULL                                     COMMENT '주장문서번호',
  ccrnc_doc_sn       BIGINT       NULL                                     COMMENT '일치문서일련번호',
  rslt_cd            VARCHAR(20)  NOT NULL                                 COMMENT '결과코드',
  crt_dt             DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',

  -- 키
  PRIMARY KEY (sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_doc_cert_ccrnc_doc_sn FOREIGN KEY (ccrnc_doc_sn) REFERENCES tb_ctrt_doc_m (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_doc_cert_rslt_cd CHECK (rslt_cd IN ('MATCH', 'MISMATCH', 'NOT_FOUND')),
  CONSTRAINT ck_doc_cert_ccrnc CHECK ((rslt_cd = 'MATCH') = (ccrnc_doc_sn IS NOT NULL)),

  -- 조회용 인덱스
  KEY ix_doc_cert_rslt_cd_crt_dt (rslt_cd, crt_dt)
) ENGINE=InnoDB COMMENT='문서인증이력';

-- -----------------------------------------------------------------------------------------------------
-- tb_otbx_evt_t · 아웃박스이벤트거래
--   보낼 이벤트. 업무 데이터와 같은 트랜잭션으로 저장하고, 발행기(common OutboxRelay)가 sn 순서로 Kafka에
--   보낸다. 공통 표라 모든 스키마에서 같은 모양 (common V1__common_tables.sql)
--
-- 열 설명
--   sn           순번. 발행기가 이 순서로 보낸다
--   evt_id       이벤트 ID (UUID). Kafka 헤더 eventId로 실어 받는 쪽이 중복 처리를 거른다
--   aggr_sn      대상 ID. Kafka 키로 쓴다(같은 키는 보낸 순서대로 받는다). 계약 이벤트는 계약 ID, 회원
--                이벤트는 회원 ID
--   evt_type_cd  이벤트 이름 = Kafka 토픽 이름 (API 명세 이벤트 탭, 예: disburse-requested ·
--                transfer-result · user-logged-out). 서비스별 목록은 API 명세에 있다
--   telgm_cn     이벤트 내용 (API 명세 이벤트 탭의 내용 칸 JSON)
--   trc_id       요청 추적 번호(X-Trace-Id). 발행할 때 Kafka 헤더에 싣는다
--   rtry_cnt     Kafka 발행 재시도 횟수. 실패하면 1 늘리고 다음 차례에 다시 보낸다
--   last_err_cn  마지막 발행 실패 사유. 성공하면 그대로 둔다
--   stts_cd      PENDING / PUBLISHED
--   pstg_dt      Kafka 발행 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_otbx_evt_t (
  sn           BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  evt_id       CHAR(36)      NOT NULL                                 COMMENT '이벤트아이디',
  aggr_sn      BIGINT        NOT NULL                                 COMMENT '집합체일련번호',
  evt_type_cd  VARCHAR(50)   NOT NULL                                 COMMENT '이벤트유형코드',
  telgm_cn     JSON          NOT NULL                                 COMMENT '전문내용',
  trc_id       VARCHAR(64)   NULL                                     COMMENT '추적아이디',
  rtry_cnt     INT           NOT NULL  DEFAULT 0                      COMMENT '재시도수',
  last_err_cn  VARCHAR(500)  NULL                                     COMMENT '최종오류내용',
  stts_cd      VARCHAR(20)   NOT NULL  DEFAULT 'PENDING'              COMMENT '상태코드',
  crt_dt       DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  pstg_dt      DATETIME(3)   NULL                                     COMMENT '게시일시',
  mdfcn_dt     DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_otbx_evt_evt_id (evt_id),

  -- 규칙 (CHECK)
  CONSTRAINT ck_otbx_evt_stts_cd CHECK (stts_cd IN ('PENDING', 'PUBLISHED')),

  -- 조회용 인덱스
  KEY ix_otbx_evt_stts_cd_sn (stts_cd, sn)
) ENGINE=InnoDB COMMENT='아웃박스이벤트거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_prcs_evt_l · 처리이벤트이력
--   같은 이벤트를 두 번 처리하지 않기 위한 기록. 업무 처리와 같은 트랜잭션에서 INSERT IGNORE로 넣고, 업무가 롤백되면 이
--   줄도 사라진다. 공통 표라 모든 스키마에서 같은 모양 (common V1__common_tables.sql)
--
-- 열 설명
--   evt_id       처리한 이벤트 ID (Kafka 헤더 eventId)
--   evt_type_cd  처리한 이벤트 이름 (Kafka 토픽 이름). 문제가 생겼을 때 어떤 소식이었는지 본다
--   prcs_dt      처리 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_prcs_evt_l (
  evt_id       CHAR(36)     NOT NULL                                 COMMENT '이벤트아이디',
  evt_type_cd  VARCHAR(50)  NOT NULL                                 COMMENT '이벤트유형코드',
  prcs_dt      DATETIME(3)  NOT NULL                                 COMMENT '처리일시',
  crt_dt       DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',

  -- 키
  PRIMARY KEY (evt_id)
) ENGINE=InnoDB COMMENT='처리이벤트이력';

-- -----------------------------------------------------------------------------------------------------
-- shedlock · 예약작업잠금
--   여러 Pod 중 하나만 예약 작업(아웃박스 발행 · 기한 확인 등)을 하게 하는 잠금 (ShedLock, 12-14 공통 뼈대).
--   라이브러리 표라 데이터 표준 예외
--
-- 열 설명
--   name        잠금 이름 (예약 작업 이름). ShedLock 라이브러리가 정한 표 · 열 이름이라 데이터 표준 예외
--   lock_until  이 시각까지 다른 Pod는 같은 작업을 하지 않는다
--   locked_at   잠근 시각
--   locked_by   잠근 Pod 이름
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE shedlock (
  name        VARCHAR(64)   NOT NULL                                 COMMENT '잠금명',
  lock_until  TIMESTAMP(3)  NOT NULL                                 COMMENT '잠금종료일시',
  locked_at   TIMESTAMP(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '잠금일시',
  locked_by   VARCHAR(255)  NOT NULL                                 COMMENT '잠금자명',

  -- 키
  PRIMARY KEY (name)
) ENGINE=InnoDB COMMENT='예약작업잠금';
