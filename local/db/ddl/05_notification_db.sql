-- =====================================================================================================
-- 바로바로(Borrow) DB v1.4.2 · notification_db  (notification 서비스)
--   푸시 기기 · 알림함 · 알림 설정 (웹소켓 · FCM 발송 주체)
--   테이블 6개: tb_istr_tkn_m, tb_noti_l, tb_noti_stng_m, tb_otbx_evt_t, tb_prcs_evt_l, shedlock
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
CREATE DATABASE IF NOT EXISTS notification_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE notification_db;

-- -----------------------------------------------------------------------------------------------------
-- tb_istr_tkn_m · 기기토큰기본
--   푸시를 받을 기기. 계정당 지금 세션의 기기 하나만 남긴다(F-USR-14 한 계정 한 기기, API-NTF-07). 다른 회원에게
--   묶인 주소면 지금 회원으로 옮긴다 (v1.3.3)
--
-- 열 설명
--   mbr_sn       회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   pltfm_cd     ANDROID / IOS
--   push_tkn_vl  푸시 토큰
--   ssn_id       이 주소를 등록한 로그인 세션(X-Session-Id). 로그아웃 · 다른 기기 로그인 이벤트가 늦게 와도
--                그 세션이 등록한 줄만 지워, 새 기기의 등록을 지우지 않는다 (API-NTF-07 · EVT-11 ·
--                EVT-12, v1.3.3)
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_istr_tkn_m (
  sn           BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  mbr_sn       BIGINT        NOT NULL                                 COMMENT '회원일련번호',
  pltfm_cd     VARCHAR(10)   NOT NULL                                 COMMENT '플랫폼코드',
  push_tkn_vl  VARCHAR(255)  NOT NULL                                 COMMENT '푸시토큰값',
  ssn_id       VARCHAR(64)   NOT NULL                                 COMMENT '세션아이디',
  crt_dt       DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt     DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_istr_tkn_push_tkn_vl (push_tkn_vl),
  UNIQUE KEY uk_istr_tkn_mbr_sn (mbr_sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_istr_tkn_pltfm_cd CHECK (pltfm_cd IN ('ANDROID', 'IOS'))
) ENGINE=InnoDB COMMENT='기기토큰기본';

-- -----------------------------------------------------------------------------------------------------
-- tb_noti_l · 알림이력
--   알림 내역
--
-- 열 설명
--   mbr_sn        받는 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   ctrt_sn       관련 계약 [→ contract_db.tb_ctrt_m.sn, 다른 서비스라 값만 저장]
--   noti_type_cd  INVITE / INVITE_DECLINED / OFFER / SIGN_REQUEST / SIGNED /
--                 NEGOTIATION_ENDED / DISBURSED / REPAYMENT_DUE / REPAID /
--                 OVERDUE / AMENDMENT_REQUEST / AMENDMENT_RESULT /
--                 RECEIPT_READY 등. 상환 요청(재촉)은 12-07에 뺐다
--   ttl_nm        제목
--   mtxt_cn       본문
--   bss_evt_id    알림을 만든 이벤트 ID. 같은 이벤트를 다시 받아도 같은 회원에게 한 번만 (v1.3.1 UNIQUE)
--   rmt_sn        송금 결과 알림이면 그 송금 (Notification.link의 transferId). 보낸 사람 알림만
--                 채운다 (v1.3.1) [→ trade_db.tb_rmt_t.sn, 다른 서비스라 값만 저장]
--   prsl_dt       읽은 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_noti_l (
  sn            BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  mbr_sn        BIGINT        NOT NULL                                 COMMENT '회원일련번호',
  ctrt_sn       BIGINT        NULL                                     COMMENT '계약일련번호',
  noti_type_cd  VARCHAR(40)   NOT NULL                                 COMMENT '알림유형코드',
  ttl_nm        VARCHAR(100)  NOT NULL                                 COMMENT '제목명',
  mtxt_cn       VARCHAR(500)  NOT NULL                                 COMMENT '본문내용',
  bss_evt_id    CHAR(36)      NULL                                     COMMENT '근거이벤트아이디',
  rmt_sn        BIGINT        NULL                                     COMMENT '송금일련번호',
  prsl_dt       DATETIME(3)   NULL                                     COMMENT '열람일시',
  crt_dt        DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt      DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_noti_mbr_sn_bss_evt_id (mbr_sn, bss_evt_id),

  -- 조회용 인덱스
  KEY ix_noti_mbr_sn_crt_dt (mbr_sn, crt_dt)
) ENGINE=InnoDB COMMENT='알림이력';

-- -----------------------------------------------------------------------------------------------------
-- tb_noti_stng_m · 알림설정기본
--   회원별 알림 설정 (내 정보 > 알림 설정). 행이 없으면 기본값으로 본다
--
-- 열 설명
--   mbr_sn              회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   rpmt_noti_yn        상환일 알림 받기. 며칠 전(1 · 3 · 5 · 7일 전)과 시각은 서버 정책 상수라 저장하지
--                       않는다 (F-NTF-01)
--   arg_noti_yn         연체 알림 받기
--   rpmt_cmptn_noti_yn  상환 들어옴 알림 받기 (채권자)
--   dnd_bgng_tm         알림을 보내지 않는 시작 시각 (한국 시간)
--   dnd_end_tm          알림을 보내지 않는 끝 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_noti_stng_m (
  mbr_sn              BIGINT       NOT NULL                                 COMMENT '회원일련번호',
  rpmt_noti_yn        TINYINT(1)   NOT NULL  DEFAULT 1                      COMMENT '상환알림여부',
  arg_noti_yn         TINYINT(1)   NOT NULL  DEFAULT 1                      COMMENT '연체알림여부',
  rpmt_cmptn_noti_yn  TINYINT(1)   NOT NULL  DEFAULT 1                      COMMENT '상환완료알림여부',
  dnd_bgng_tm         TIME         NOT NULL  DEFAULT '21:00:00'             COMMENT '방해금지시작시각',
  dnd_end_tm          TIME         NOT NULL  DEFAULT '08:00:00'             COMMENT '방해금지종료시각',
  crt_dt              DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt            DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (mbr_sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_noti_stng_rpmt_noti_yn CHECK (rpmt_noti_yn IN (0, 1)),
  CONSTRAINT ck_noti_stng_arg_noti_yn CHECK (arg_noti_yn IN (0, 1)),
  CONSTRAINT ck_noti_stng_rpmt_cmptn_noti_yn CHECK (rpmt_cmptn_noti_yn IN (0, 1))
) ENGINE=InnoDB COMMENT='알림설정기본';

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
