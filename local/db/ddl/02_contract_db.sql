-- =====================================================================================================
-- 바로바로(Borrow) DB v1.4.2 · contract_db  (contract 서비스)
--   두 사람 연결 · 조건 협상 · 문서 버전 · 서명 · 변경 · 취소 · 송금 선점
--   테이블 18개: tb_ctpt_lnkg_t, tb_ctpt_idnty_l, tb_rmte_sign_dmnd_t, tb_qrcd_issu_l, tb_ftf_rcd_l, tb_ctrt_m, tb_ctrt_prp_d, tb_prp_inst_d, tb_ctrt_ver_d, tb_sign_d, tb_sfty_idnty_l, tb_chg_bndl_t, tb_chg_dmnd_t, tb_rtrcn_dmnd_t, tb_ctrt_stts_hstry_l, tb_otbx_evt_t, tb_prcs_evt_l, shedlock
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
CREATE DATABASE IF NOT EXISTS contract_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE contract_db;

-- -----------------------------------------------------------------------------------------------------
-- tb_ctpt_lnkg_t · 상대방연결거래
--   두 사람의 연결 기록. 실패와 만료도 남긴다. 계약 행(tb_ctrt_m)은 연결을 열 때 같은 트랜잭션에서 함께
--   만든다(v1.3.3, API contractId). 앱이 보는 연결 단계는 계약 상태가 기준이고, 이 표의 상태는 같은 트랜잭션에서
--   함께 바꾼다: OPEN = WAITING_PEER, PAIRED = PEER_JOINED · PEER_CONFIRMED,
--   CONFIRMED = NEGOTIATING부터, REJECTED · EXPIRED · CANCELLED = 계약
--   CANCELLED(CONNECT_* · INVITE_*)
--
-- 열 설명
--   rqstr_sn       차용증 쓰기를 시작한 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   rqstr_role_cd  LENDER / BORROWER
--   ctpt_sn        상대. QR이 찍히거나 원격 요청을 열면 채운다 [→ user_db.tb_mbr_m.sn, 다른 서비스라
--                  값만 저장]
--   mth_cd         QR / REMOTE
--   stts_cd        OPEN / PAIRED (상대가 정해짐) / CONFIRMED (양쪽 확인) / REJECTED /
--                  EXPIRED / CANCELLED
--   cfmtn_dt       양쪽 확인이 끝난 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_ctpt_lnkg_t (
  sn             BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  rqstr_sn       BIGINT       NOT NULL                                 COMMENT '요청자일련번호',
  rqstr_role_cd  VARCHAR(10)  NOT NULL                                 COMMENT '요청자역할코드',
  ctpt_sn        BIGINT       NULL                                     COMMENT '상대방일련번호',
  mth_cd         VARCHAR(10)  NOT NULL                                 COMMENT '방식코드',
  stts_cd        VARCHAR(20)  NOT NULL                                 COMMENT '상태코드',
  cfmtn_dt       DATETIME(3)  NULL                                     COMMENT '확정일시',
  crt_dt         DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt       DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_ctpt_lnkg_stts_cd CHECK (stts_cd IN ('OPEN', 'PAIRED', 'CONFIRMED', 'REJECTED', 'EXPIRED', 'CANCELLED')),
  CONSTRAINT ck_ctpt_lnkg_cfmtn CHECK (stts_cd NOT IN ('PAIRED', 'CONFIRMED') OR ctpt_sn IS NOT NULL),
  CONSTRAINT ck_ctpt_lnkg_cfmtn_dt CHECK ((stts_cd = 'CONFIRMED') = (cfmtn_dt IS NOT NULL)),
  CONSTRAINT ck_ctpt_lnkg_role_cd CHECK (rqstr_role_cd IN ('LENDER', 'BORROWER')),
  CONSTRAINT ck_ctpt_lnkg_mth_cd CHECK (mth_cd IN ('QR', 'REMOTE')),
  CONSTRAINT ck_ctpt_lnkg_onslf CHECK (ctpt_sn IS NULL OR ctpt_sn <> rqstr_sn),

  -- 조회용 인덱스
  KEY ix_ctpt_lnkg_rqstr_sn_stts_cd (rqstr_sn, stts_cd),
  KEY ix_ctpt_lnkg_ctpt_sn_stts_cd (ctpt_sn, stts_cd)
) ENGINE=InnoDB COMMENT='상대방연결거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_ctpt_idnty_l · 상대방확인이력
--   상대 확인 응답 (CTR-06). 사람마다 한 행. 추가만 한다
--
-- 열 설명
--   ctpt_lnkg_sn  연결
--   mbr_sn        응답한 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   rspns_cd      YES (맞아요) / NO (아니에요)
--   rspns_dt      응답 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_ctpt_idnty_l (
  sn            BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctpt_lnkg_sn  BIGINT       NOT NULL                                 COMMENT '상대방연결일련번호',
  mbr_sn        BIGINT       NOT NULL                                 COMMENT '회원일련번호',
  rspns_cd      VARCHAR(5)   NOT NULL                                 COMMENT '응답코드',
  rspns_dt      DATETIME(3)  NOT NULL                                 COMMENT '응답일시',
  crt_dt        DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_ctpt_idnty_ctpt_lnkg_sn_mbr_sn (ctpt_lnkg_sn, mbr_sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_ctpt_idnty_ctpt_lnkg_sn FOREIGN KEY (ctpt_lnkg_sn) REFERENCES tb_ctpt_lnkg_t (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_ctpt_idnty_rspns_cd CHECK (rspns_cd IN ('YES', 'NO'))
) ENGINE=InnoDB COMMENT='상대방확인이력';

-- -----------------------------------------------------------------------------------------------------
-- tb_rmte_sign_dmnd_t · 원격서명요청거래
--   원격(비대면) 초대 (F-CTR-07 · 08). 푸시와 알림함으로 간다. 여는 것 · 거두는 것은 조건부 UPDATE 한 번으로만
--   한다(SENT이고 만료 전인 행만). 둘이 겹치면 먼저 바꾼 쪽만 성공
--
-- 열 설명
--   ctpt_lnkg_sn  연결
--   sndr_sn       보낸 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   rcvr_sn       받는 회원. 보낸 사람이 아이디로 찾아 고른다. 이 회원으로 로그인해야만 열 수 있다 (F-CTR-07 ·
--                 08) [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   stts_cd       SENT / OPENED / EXPIRED (3분 지남) / WITHDRAWN (열기 전에 보낸 사람이
--                 거둠) / DECLINED (받은 사람이 「제 상대가 아니에요」)
--   expry_dt      만료 시각 (보낸 뒤 3분. 대면 QR과 같음, 서버 시각)
--   opn_dt        연 시각. 연 사람은 rcvr_sn
--   end_dt        거둠 · 거절 · 만료 처리 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_rmte_sign_dmnd_t (
  sn            BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctpt_lnkg_sn  BIGINT       NOT NULL                                 COMMENT '상대방연결일련번호',
  sndr_sn       BIGINT       NOT NULL                                 COMMENT '송금인일련번호',
  rcvr_sn       BIGINT       NOT NULL                                 COMMENT '수신자일련번호',
  stts_cd       VARCHAR(20)  NOT NULL                                 COMMENT '상태코드',
  expry_dt      DATETIME(3)  NOT NULL                                 COMMENT '만료일시',
  opn_dt        DATETIME(3)  NULL                                     COMMENT '개방일시',
  end_dt        DATETIME(3)  NULL                                     COMMENT '종료일시',
  crt_dt        DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt      DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_rmte_sign_dmnd_sn_ctpt_lnkg_sn (sn, ctpt_lnkg_sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_rmte_sign_dmnd_ctpt_lnkg_sn FOREIGN KEY (ctpt_lnkg_sn) REFERENCES tb_ctpt_lnkg_t (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_rmte_sign_dmnd_stts_cd CHECK (stts_cd IN ('SENT', 'OPENED', 'EXPIRED', 'WITHDRAWN', 'DECLINED')),
  CONSTRAINT ck_rmte_sign_dmnd_opn CHECK ((stts_cd = 'OPENED') = (opn_dt IS NOT NULL)),
  CONSTRAINT ck_rmte_sign_dmnd_end CHECK ((stts_cd IN ('EXPIRED', 'WITHDRAWN', 'DECLINED')) = (end_dt IS NOT NULL)),
  CONSTRAINT ck_rmte_sign_dmnd_onslf CHECK (rcvr_sn <> sndr_sn),

  -- 조회용 인덱스
  KEY ix_rmte_sign_dmnd_ctpt_lnkg_sn_crt_dt (ctpt_lnkg_sn, crt_dt),
  KEY ix_rmte_sign_dmnd_rcvr_sn_stts_cd (rcvr_sn, stts_cd)
) ENGINE=InnoDB COMMENT='원격서명요청거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_qrcd_issu_l · QR코드발급이력
--   QR 발급 기록. 화면이 바뀔 때마다 한 행. 만료와 실패도 남긴다
--
-- 열 설명
--   ctpt_lnkg_sn  연결
--   rqstr_sn      QR을 띄운 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   tkn_hash      일회용 QR 값의 해시. 원문은 Redis에 짧게 둔다
--   stts_cd       ISSUED / SCANNED / EXPIRED / FAILED
--   expry_dt      만료 시각 (30초마다 새 QR. 서버 시각 기준). 3분 동안 아무도 안 찍으면 연결을 EXPIRED로
--                 (F-CTR-05)
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_qrcd_issu_l (
  sn            BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctpt_lnkg_sn  BIGINT       NOT NULL                                 COMMENT '상대방연결일련번호',
  rqstr_sn      BIGINT       NOT NULL                                 COMMENT '요청자일련번호',
  tkn_hash      CHAR(64)     NOT NULL                                 COMMENT '토큰해시',
  stts_cd       VARCHAR(20)  NOT NULL                                 COMMENT '상태코드',
  expry_dt      DATETIME(3)  NOT NULL                                 COMMENT '만료일시',
  crt_dt        DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt      DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_qrcd_issu_tkn_hash (tkn_hash),
  UNIQUE KEY uk_qrcd_issu_sn_ctpt_lnkg_sn (sn, ctpt_lnkg_sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_qrcd_issu_ctpt_lnkg_sn FOREIGN KEY (ctpt_lnkg_sn) REFERENCES tb_ctpt_lnkg_t (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_qrcd_issu_stts_cd CHECK (stts_cd IN ('ISSUED', 'SCANNED', 'EXPIRED', 'FAILED')),

  -- 조회용 인덱스
  KEY ix_qrcd_issu_ctpt_lnkg_sn_crt_dt (ctpt_lnkg_sn, crt_dt)
) ENGINE=InnoDB COMMENT='QR코드발급이력';

-- -----------------------------------------------------------------------------------------------------
-- tb_ftf_rcd_l · 대면기록이력
--   대면(QR) 연결 기록. 두 사람이 모두 확인한 뒤 한 번만 만든다. 추가만 한다. 같은 자리에 있었다는 증명은 아니다
--
-- 열 설명
--   ctpt_lnkg_sn   연결
--   qrcd_issu_sn   찍힌 QR의 발급 기록. 같은 연결에서 발급한 QR만 가리킨다(복합 FK)
--   crdtr_sn       빌려주는 사람 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   dbtr_sn        빌리는 사람 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   scnr_sn        QR을 찍은 사람 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   crdtr_istr_id  빌려주는 사람 기기 식별값
--   dbtr_istr_id   빌리는 사람 기기 식별값
--   qrcd_issu_dt   찍힌 QR을 서버가 발급한 시각
--   scan_dt        서버가 스캔을 받은 시각
--   cfmtn_dt       두 사람의 확인이 모두 끝난 시각
--   rcd_hash       이 기록 전체의 SHA-256
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_ftf_rcd_l (
  sn             BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctpt_lnkg_sn   BIGINT       NOT NULL                                 COMMENT '상대방연결일련번호',
  qrcd_issu_sn   BIGINT       NOT NULL                                 COMMENT 'QR코드발급일련번호',
  crdtr_sn       BIGINT       NOT NULL                                 COMMENT '채권자일련번호',
  dbtr_sn        BIGINT       NOT NULL                                 COMMENT '채무자일련번호',
  scnr_sn        BIGINT       NOT NULL                                 COMMENT '스캔자일련번호',
  crdtr_istr_id  VARCHAR(64)  NOT NULL                                 COMMENT '채권자기기아이디',
  dbtr_istr_id   VARCHAR(64)  NOT NULL                                 COMMENT '채무자기기아이디',
  qrcd_issu_dt   DATETIME(3)  NOT NULL                                 COMMENT 'QR코드발급일시',
  scan_dt        DATETIME(3)  NOT NULL                                 COMMENT '스캔일시',
  cfmtn_dt       DATETIME(3)  NOT NULL                                 COMMENT '확정일시',
  rcd_hash       CHAR(64)     NOT NULL                                 COMMENT '기록해시',
  crt_dt         DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_ftf_rcd_ctpt_lnkg_sn (ctpt_lnkg_sn),
  UNIQUE KEY uk_ftf_rcd_qrcd_issu_sn (qrcd_issu_sn),
  UNIQUE KEY uk_ftf_rcd_sn_ctpt_lnkg_sn (sn, ctpt_lnkg_sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_ftf_rcd_ctpt_lnkg_sn FOREIGN KEY (ctpt_lnkg_sn) REFERENCES tb_ctpt_lnkg_t (sn),
  CONSTRAINT fk_ftf_rcd_qrcd_issu_sn FOREIGN KEY (qrcd_issu_sn, ctpt_lnkg_sn) REFERENCES tb_qrcd_issu_l (sn, ctpt_lnkg_sn)
) ENGINE=InnoDB COMMENT='대면기록이력';

-- -----------------------------------------------------------------------------------------------------
-- tb_ctrt_m · 계약기본
--   차용 계약. 상태와 현재 조건의 기준. 연결을 열 때 만든다(v1.3.3, 12-15 결정: API가 QR을 열 때부터
--   contractId를 준다). 연결 단계에서는 상대 · 금액 · 날짜 · 문서번호가 비어 있을 수 있고, 상대는 연결되면, 조건과
--   문서번호는 SIGNING부터 반드시 있다(CHECK). 계좌는 적지 않는다(대표계좌는 송금 때 읽는다). 서명 전 「다시 협상」은
--   SIGNING → NEGOTIATING으로 되돌린다
--
-- 열 설명
--   doc_no         문서번호 (API contractNo). 차용증·연결 기록·이체를 하나로 묶는 열쇠. 합의해 원문이 생길
--                  때(SIGNING) 매기고 그 전에는 비운다 (v1.3.3)
--   ctpt_lnkg_sn   이 계약이 나온 연결. 연결 하나에 계약은 하나
--   crdtr_sn       채권자 (빌려주는 사람). QR을 열고 상대를 기다리는 동안(WAITING_PEER)은 한쪽이 비어 있을
--                  수 있다 (v1.3.3) [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   dbtr_sn        채무자 (빌리는 사람). 위와 같음 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   stts_cd        WAITING_PEER (QR을 열었거나 초대를 보냄) / PEER_JOINED (상대가 QR을 찍음)
--                  / PEER_CONFIRMED (찍은 사람이 맞아요) / NEGOTIATING (연결됨. 첫 제안은
--                  빌리는 사람) / SIGNING (합의해 원문이 생김, 서명 진행 중. 「다시 협상」이면
--                  NEGOTIATING으로) / CONCLUDED (두 사람 서명, 송금 대기) / DISBURSING
--                  (송금 처리 중) / REPAYING (연체는 회차 상태라 계약은 REPAYING 그대로) /
--                  COMPLETED / CANCELLED (서명 뒤 송금 전 취소, 또는 연결 단계에서 끊김.
--                  end_rsn_cd 필수) / ENDED (서명 전 협상 종료, end_rsn_cd 필수).
--                  v1.3.1: API 코드 정의 이름으로 맞춤 (AGREED → SIGNING, SIGNED →
--                  CONCLUDED, OVERDUE 없앰). v1.3.3: 계약 행을 연결 때 만들기로 해 연결 단계
--                  3개를 넣음
--   prn_amt        원금 (원). 합의 전에는 비울 수 있고 SIGNING부터는 반드시 있다 (v1.3.3)
--   int_rt         연 이자율 (%). CHECK로 0~20만 허용 (이자제한법 최고이자율)
--   dudt_ymd       최종 상환일. 합의 전에는 비울 수 있고 SIGNING부터는 반드시 있다 (v1.3.3)
--   rpmt_type_cd   LUMP_SUM / INSTALLMENT. 합의 전에는 비울 수 있고 SIGNING부터는 반드시 있다
--                  (v1.3.3)
--   inst_cnt       분할 횟수
--   now_ver_no     현재 유효한 문서 버전. 서명 전에는 0
--   dtbn_rmt_sn    교부(빌려준 돈 이체) 건 [→ trade_db.tb_rmt_t.sn, 다른 서비스라 값만 저장]
--   dtbn_rfrnc_no  송금 요청번호 (API requestNo). 송금 시작 때 contract가 발급하고 trade가
--                  tb_rmt_t.dmnd_no로 그대로 쓴다. 앱이 보낸 멱등 키(dtbn_idem_key)와는 다른
--                  값이다 (v1.4.2). 이체가 실패로 확정돼 CONCLUDED로 돌아오면 다음 시도 때 새 번호. 송금
--                  시작 이벤트(disburse-requested)에 이 번호 · 금액 · 받는 계좌를 싣는다
--   dtbn_idem_key  대여 송금 멱등 키 (API-CTR-23의 Idempotency-Key, 앱이 만든 UUID). 같은
--                  키로 다시 오면 이 줄의 송금 요청번호로 첫 결과를 돌려준다. EVT-02 idemKey로 trade에
--                  넘기고, trade는 (빌려준 사람, 이 키)로 한 번만 처리한다. DISBURSING이면 반드시 있다.
--                  다음 시도 때는 새 키 (v1.4.2)
--   dtbn_bgng_dt   송금 선점(CONCLUDED → DISBURSING) 시각. 오래 머물면 trade에 결과를 조회해
--                  복구한다
--   dtbn_dt        교부 완료 시각. 이체가 SUCCEEDED일 때만 채운다
--   cmptn_dt       완납 시각
--   rtrcn_dt       취소 확정 시각. 송금 전 취소(F-CTR-23 · 24)와 연결 단계에서 끊긴 것 모두. 취소된 계약과
--                  기록은 지우지 않는다
--   end_rsn_cd     끝난 이유. ENDED(F-CTR-14): REJECTED (거절) / PEER_DENIED (모르는
--                  사람이에요) / EXPIRED (24시간 무응답) / COUNTER_LIMIT (역제안 5번 초과, 계약
--                  파기) / SAFETY_STOP (안전 확인 중단. 상대에게는 사유를 보여 주지 않는다) / QUIT
--                  (서명 전 그만두기). CANCELLED: CANCEL_AGREED (취소 요청에 상대 동의) /
--                  UNSENT_24H (서명 뒤 24시간 송금 없음) / 연결 단계에서 끊김:
--                  CONNECT_REJECTED (아니에요) · CONNECT_CANCELLED (연결 끊기) ·
--                  CONNECT_EXPIRED (3분 지남) · INVITE_DECLINED (초대 거절) ·
--                  INVITE_WITHDRAWN (초대 거둠) · INVITE_EXPIRED (초대 3분 지남).
--                  v1.3.1: API endReason 이름으로 맞춤 (NO_RESPONSE → EXPIRED,
--                  WITHDRAWN_BEFORE_SIGN → QUIT, SAFETY_STOPPED →
--                  SAFETY_STOP, PEER_DISCONNECTED → PEER_DENIED). v1.3.3: 연결
--                  단계 이유 6개를 넣음
--   ver            낙관적 잠금용 버전
--   crt_dt         연결을 연 시각 (QR 열기 · 초대 보내기). v1.3.3 전에는 첫 조건 제안 시각이었다
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_ctrt_m (
  sn             BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  doc_no         VARCHAR(30)   NULL                                     COMMENT '문서번호',
  ctpt_lnkg_sn   BIGINT        NOT NULL                                 COMMENT '상대방연결일련번호',
  crdtr_sn       BIGINT        NULL                                     COMMENT '채권자일련번호',
  dbtr_sn        BIGINT        NULL                                     COMMENT '채무자일련번호',
  stts_cd        VARCHAR(30)   NOT NULL                                 COMMENT '상태코드',
  prn_amt        BIGINT        NULL                                     COMMENT '원금금액',
  int_rt         DECIMAL(5,2)  NOT NULL  DEFAULT 0                      COMMENT '이자비율',
  dudt_ymd       DATE          NULL                                     COMMENT '납기일자',
  rpmt_type_cd   VARCHAR(20)   NULL                                     COMMENT '상환유형코드',
  inst_cnt       INT           NOT NULL  DEFAULT 1                      COMMENT '회차수',
  now_ver_no     INT           NOT NULL  DEFAULT 0                      COMMENT '현재버전번호',
  dtbn_rmt_sn    BIGINT        NULL                                     COMMENT '교부송금일련번호',
  dtbn_rfrnc_no  CHAR(36)      NULL                                     COMMENT '교부참조번호',
  dtbn_idem_key  CHAR(36)      NULL                                     COMMENT '교부멱등키',
  dtbn_bgng_dt   DATETIME(3)   NULL                                     COMMENT '교부시작일시',
  dtbn_dt        DATETIME(3)   NULL                                     COMMENT '교부일시',
  cmptn_dt       DATETIME(3)   NULL                                     COMMENT '완료일시',
  rtrcn_dt       DATETIME(3)   NULL                                     COMMENT '취소일시',
  end_rsn_cd     VARCHAR(30)   NULL                                     COMMENT '종료사유코드',
  ver            INT           NOT NULL  DEFAULT 0                      COMMENT '버전',
  crt_dt         DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt       DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_ctrt_doc_no (doc_no),
  UNIQUE KEY uk_ctrt_ctpt_lnkg_sn (ctpt_lnkg_sn),
  UNIQUE KEY uk_ctrt_dtbn_rfrnc_no (dtbn_rfrnc_no),
  UNIQUE KEY uk_ctrt_crdtr_sn_dtbn_idem_key (crdtr_sn, dtbn_idem_key),
  UNIQUE KEY uk_ctrt_sn_ctpt_lnkg_sn (sn, ctpt_lnkg_sn),
  UNIQUE KEY uk_ctrt_sn_crdtr_sn (sn, crdtr_sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_ctrt_ctpt_lnkg_sn FOREIGN KEY (ctpt_lnkg_sn) REFERENCES tb_ctpt_lnkg_t (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_ctrt_prn CHECK (prn_amt > 0),
  CONSTRAINT ck_ctrt_int CHECK (int_rt >= 0 AND int_rt <= 20.00),
  CONSTRAINT ck_ctrt_dtbn CHECK (stts_cd <> 'DISBURSING' OR (dtbn_rfrnc_no IS NOT NULL AND dtbn_idem_key IS NOT NULL AND dtbn_bgng_dt IS NOT NULL)),
  CONSTRAINT ck_ctrt_rtrcn CHECK ((stts_cd = 'CANCELLED') = (rtrcn_dt IS NOT NULL)),
  CONSTRAINT ck_ctrt_stts_cd CHECK (stts_cd IN ('WAITING_PEER', 'PEER_JOINED', 'PEER_CONFIRMED', 'NEGOTIATING', 'SIGNING', 'CONCLUDED', 'DISBURSING', 'REPAYING', 'COMPLETED', 'CANCELLED', 'ENDED')),
  CONSTRAINT ck_ctrt_rpmt_type_cd CHECK (rpmt_type_cd IN ('LUMP_SUM', 'INSTALLMENT')),
  CONSTRAINT ck_ctrt_inst CHECK ((rpmt_type_cd = 'LUMP_SUM' AND (inst_cnt IS NULL OR inst_cnt = 1))
        OR (rpmt_type_cd = 'INSTALLMENT' AND inst_cnt >= 2)),
  CONSTRAINT ck_ctrt_cncpr CHECK (crdtr_sn <> dbtr_sn),
  CONSTRAINT ck_ctrt_pty CHECK ((crdtr_sn IS NOT NULL OR dbtr_sn IS NOT NULL) AND (stts_cd = 'WAITING_PEER' OR (stts_cd = 'CANCELLED' AND end_rsn_cd IS NOT NULL AND end_rsn_cd IN ('CONNECT_REJECTED', 'CONNECT_CANCELLED', 'CONNECT_EXPIRED', 'INVITE_DECLINED', 'INVITE_WITHDRAWN', 'INVITE_EXPIRED'))
        OR (crdtr_sn IS NOT NULL AND dbtr_sn IS NOT NULL))),
  CONSTRAINT ck_ctrt_cnd CHECK ((stts_cd NOT IN ('SIGNING', 'CONCLUDED', 'DISBURSING', 'REPAYING', 'COMPLETED') AND NOT (stts_cd = 'CANCELLED' AND end_rsn_cd IS NOT NULL AND end_rsn_cd IN ('CANCEL_AGREED', 'UNSENT_24H')))
        OR (doc_no IS NOT NULL AND prn_amt IS NOT NULL AND dudt_ymd IS NOT NULL AND rpmt_type_cd IS NOT NULL)),
  CONSTRAINT ck_ctrt_end_rsn CHECK ((stts_cd IN ('ENDED', 'CANCELLED')) = (end_rsn_cd IS NOT NULL)),
  CONSTRAINT ck_ctrt_end_rsn_cd CHECK (end_rsn_cd IS NULL OR (stts_cd = 'ENDED' AND end_rsn_cd IN ('REJECTED', 'PEER_DENIED', 'EXPIRED', 'COUNTER_LIMIT', 'SAFETY_STOP', 'QUIT'))
        OR (stts_cd = 'CANCELLED' AND end_rsn_cd IN ('CANCEL_AGREED', 'UNSENT_24H', 'CONNECT_REJECTED', 'CONNECT_CANCELLED', 'CONNECT_EXPIRED', 'INVITE_DECLINED', 'INVITE_WITHDRAWN', 'INVITE_EXPIRED'))),

  -- 조회용 인덱스
  KEY ix_ctrt_crdtr_sn_stts_cd (crdtr_sn, stts_cd),
  KEY ix_ctrt_dbtr_sn_stts_cd (dbtr_sn, stts_cd),
  KEY ix_ctrt_crdtr_sn_cmptn_dt (crdtr_sn, cmptn_dt),
  KEY ix_ctrt_dbtr_sn_cmptn_dt (dbtr_sn, cmptn_dt)
) ENGINE=InnoDB COMMENT='계약기본';

-- -----------------------------------------------------------------------------------------------------
-- tb_ctrt_prp_d · 계약제안상세
--   협상 제안. 차수별로 추가만 한다 (F-CTR-13). 첫 제안은 빌리는 사람
--
-- 열 설명
--   ctrt_sn       계약
--   cycl_no       제안 차수 (1부터). 거둔 제안도 차수를 쓴다. 역제안 "두 사람 합쳐 5번"은 contract 서비스가
--                 센다(거둔 제안을 셀지 미정이라 DB 상한을 두지 않음)
--   prpsr_sn      제안한 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   prn_amt       제안 원금
--   int_rt        제안 이자율. 20 초과 제안은 DB에서도 막는다
--   dudt_ymd      제안 상환일
--   rpmt_type_cd  LUMP_SUM / INSTALLMENT
--   inst_cnt      제안 분할 횟수
--   add_cnd_cn    추가 조건: 지연손해금 이율, 기한이익 상실 특약, 용도 메모 (CTR-11)
--   msg_cn        상대에게 보내는 말 (100자까지, F-CTR-12)
--   stts_cd       PROPOSED / ACCEPTED / REJECTED / COUNTERED / WITHDRAWN (상대가
--                 답하기 전에 거둠. 협상은 이어진다) / EXPIRED (답 기한 24시간이 지남, v1.3.1)
--   acpt_flag     생성 컬럼. 수락된 제안이면 1, 아니면 NULL. 문서 버전의 복합 FK가 이 열까지 맞추므로 수락되지
--                 않은 제안에서는 버전을 만들 수 없다
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_ctrt_prp_d (
  sn            BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctrt_sn       BIGINT        NOT NULL                                 COMMENT '계약일련번호',
  cycl_no       INT           NOT NULL                                 COMMENT '차수번호',
  prpsr_sn      BIGINT        NOT NULL                                 COMMENT '제안자일련번호',
  prn_amt       BIGINT        NOT NULL                                 COMMENT '원금금액',
  int_rt        DECIMAL(5,2)  NOT NULL                                 COMMENT '이자비율',
  dudt_ymd      DATE          NOT NULL                                 COMMENT '납기일자',
  rpmt_type_cd  VARCHAR(20)   NOT NULL                                 COMMENT '상환유형코드',
  inst_cnt      INT           NOT NULL  DEFAULT 1                      COMMENT '회차수',
  add_cnd_cn    JSON          NULL                                     COMMENT '추가조건내용',
  msg_cn        VARCHAR(100)  NULL                                     COMMENT '메시지내용',
  stts_cd       VARCHAR(20)   NOT NULL                                 COMMENT '상태코드',
  acpt_flag     TINYINT
      GENERATED ALWAYS AS (CASE WHEN stts_cd = 'ACCEPTED' THEN 1 END) STORED
      COMMENT '수락플래그',
  crt_dt        DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt      DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_ctrt_prp_ctrt_sn_cycl_no (ctrt_sn, cycl_no),
  UNIQUE KEY uk_ctrt_prp_acpt_rfrnc (sn, ctrt_sn, acpt_flag),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_ctrt_prp_ctrt_sn FOREIGN KEY (ctrt_sn) REFERENCES tb_ctrt_m (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_ctrt_prp_int CHECK (int_rt >= 0 AND int_rt <= 20.00),
  CONSTRAINT ck_ctrt_prp_stts_cd CHECK (stts_cd IN ('PROPOSED', 'ACCEPTED', 'REJECTED', 'COUNTERED', 'WITHDRAWN', 'EXPIRED')),
  CONSTRAINT ck_ctrt_prp_rpmt_type_cd CHECK (rpmt_type_cd IN ('LUMP_SUM', 'INSTALLMENT')),
  CONSTRAINT ck_ctrt_prp_cycl_no CHECK (cycl_no >= 1),
  CONSTRAINT ck_ctrt_prp_prn CHECK (prn_amt > 0)
) ENGINE=InnoDB COMMENT='계약제안상세';

-- -----------------------------------------------------------------------------------------------------
-- tb_prp_inst_d · 제안회차상세
--   제안 당시 회차표 (API-CTR-15 installments[], v1.3.1). 추가만 하고 고치지 않는다. 합의한 제안의
--   회차표가 체결 일정의 근거
--
-- 열 설명
--   prp_sn    제안. 역제안마다 새 제안이라 이전 제안의 회차표도 그대로 남는다
--   inst_no   회차 순서 (API OfferInstallment.seq, 1부터)
--   dudt_ymd  이 회차 상환일. 위에서 아래로 늘어나고 한 달에 1번까지는 서비스가 검사
--   prn_amt   이 회차 원금. 합계가 제안 원금과 같은지는 서비스가 검사
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_prp_inst_d (
  sn        BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  prp_sn    BIGINT       NOT NULL                                 COMMENT '제안일련번호',
  inst_no   INT          NOT NULL                                 COMMENT '회차번호',
  dudt_ymd  DATE         NOT NULL                                 COMMENT '납기일자',
  prn_amt   BIGINT       NOT NULL                                 COMMENT '원금금액',
  crt_dt    DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_prp_inst_prp_sn_inst_no (prp_sn, inst_no),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_prp_inst_prp_sn FOREIGN KEY (prp_sn) REFERENCES tb_ctrt_prp_d (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_prp_inst_inst_no CHECK (inst_no >= 1),
  CONSTRAINT ck_prp_inst_prn_amt CHECK (prn_amt > 0)
) ENGINE=InnoDB COMMENT='제안회차상세';

-- -----------------------------------------------------------------------------------------------------
-- tb_ctrt_ver_d · 계약버전상세
--   차용증 문서 버전. 추가만 하고 수정하지 않는다. 지우는 것은 효력이 생기기 전에 수락이 취소되거나 효력 없이 끝난 변경
--   버전뿐이다(v1.4.2 A안, tb_sign_d 설명의 순서). 유효한 버전은 tb_ctrt_m.now_ver_no 하나(두 사람
--   서명이 끝난 버전). 서명 전에 「다시 협상」으로 풀린 버전과 바뀌기 전 버전(대체됨)은 가리키지 않는 것으로 구분한다
--
-- 열 설명
--   ctrt_sn            계약
--   ver_no             버전 번호. 처음 합의가 1. 「다시 협상」 뒤 다시 합의하거나 조건을 바꾸면 다음 번호
--   ver_doc_no         이 버전 차용증의 문서번호. 처음은 tb_ctrt_m.doc_no, 변경할 때마다 새 번호(예
--                      L-20261119-0042-2) (F-CTR-29). 수락을 취소하고 다시 수락하면 같은 번호를
--                      다시 쓰고 지문 · 수락 시각만 새로 한다. 옛 버전을 먼저 지우므로 UNIQUE에 걸리지
--                      않는다(12-15 contract 담당 답, v1.4.2)
--   chg_type_cd        INITIAL / AMENDMENT
--   cnd_cn             이 버전의 조건 전체 (원금, 이자율, 상환일, 계좌 등)
--   doc_hash           문서 지문. 합의 때 document 서비스가 만든 차용증 원문 PDF의 SHA-256을 받아
--                      적는다. 서명은 이 값에 한다. document_db의 파일 지문과 같은지는 서비스 코드가
--                      비교한다(다른 스키마라 FK 없음)
--   bss_prp_sn         근거 제안 ID. 최초 체결(INITIAL)이면 합의한 제안. 제안 하나에 버전 하나 (준혁 메모
--                      8)
--   bss_chg_sn         근거 변경 요청 ID. 변경 합의(AMENDMENT)면 그 변경 요청. 같은 트랜잭션에서 요청을
--                      ACCEPTED로 바꾼다
--   bss_prp_acpt_flag  INITIAL이면 1. 복합 FK가 tb_ctrt_prp_d.acpt_flag(수락된 제안일 때만
--                      1)와 맞춰 보는 값
--   bss_chg_vld_flag   AMENDMENT면 1. 복합 FK가 tb_chg_dmnd_t.vld_flag(거절 · 철회되지
--                      않은 요청, 또는 새 버전이 달린 묶음 요청일 때만 1)와 맞춰 보는 값
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_ctrt_ver_d (
  sn                 BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctrt_sn            BIGINT       NOT NULL                                 COMMENT '계약일련번호',
  ver_no             INT          NOT NULL                                 COMMENT '버전번호',
  ver_doc_no         VARCHAR(40)  NOT NULL                                 COMMENT '버전문서번호',
  chg_type_cd        VARCHAR(20)  NOT NULL                                 COMMENT '변경유형코드',
  cnd_cn             JSON         NOT NULL                                 COMMENT '조건내용',
  doc_hash           CHAR(64)     NOT NULL                                 COMMENT '문서해시',
  crt_dt             DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  bss_prp_sn         BIGINT       NULL                                     COMMENT '근거제안일련번호',
  bss_chg_sn         BIGINT       NULL                                     COMMENT '근거변경일련번호',
  bss_prp_acpt_flag  TINYINT      NULL                                     COMMENT '근거제안수락플래그',
  bss_chg_vld_flag   TINYINT      NULL                                     COMMENT '근거변경유효플래그',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_ctrt_ver_ctrt_sn_ver_no (ctrt_sn, ver_no),
  UNIQUE KEY uk_ctrt_ver_ver_doc_no (ver_doc_no),
  UNIQUE KEY uk_ctrt_ver_sn_ctrt_sn (sn, ctrt_sn),
  UNIQUE KEY uk_ctrt_ver_chg_type_cd_rfrnc (sn, ctrt_sn, chg_type_cd),
  UNIQUE KEY uk_ctrt_ver_bss_prp_sn (bss_prp_sn),
  UNIQUE KEY uk_ctrt_ver_bss_chg_sn (bss_chg_sn),
  UNIQUE KEY uk_ctrt_ver_sn_ctrt_sn_bss_chg_sn (sn, ctrt_sn, bss_chg_sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_ctrt_ver_ctrt_sn FOREIGN KEY (ctrt_sn) REFERENCES tb_ctrt_m (sn),
  CONSTRAINT fk_ctrt_ver_bss_prp_sn FOREIGN KEY (bss_prp_sn, ctrt_sn, bss_prp_acpt_flag) REFERENCES tb_ctrt_prp_d (sn, ctrt_sn, acpt_flag),

  -- 규칙 (CHECK)
  CONSTRAINT ck_ctrt_ver_bss CHECK ((chg_type_cd = 'INITIAL' AND bss_prp_sn IS NOT NULL AND bss_prp_acpt_flag IS NOT NULL AND bss_prp_acpt_flag = 1 AND bss_chg_sn IS NULL AND bss_chg_vld_flag IS NULL)
        OR (chg_type_cd = 'AMENDMENT' AND bss_chg_sn IS NOT NULL AND bss_chg_vld_flag IS NOT NULL AND bss_chg_vld_flag = 1 AND bss_prp_sn IS NULL AND bss_prp_acpt_flag IS NULL)),
  CONSTRAINT ck_ctrt_ver_ver_no CHECK (ver_no >= 1),
  CONSTRAINT ck_ctrt_ver_chg_type_cd CHECK (chg_type_cd IN ('INITIAL', 'AMENDMENT'))
) ENGINE=InnoDB COMMENT='계약버전상세';

-- -----------------------------------------------------------------------------------------------------
-- tb_sign_d · 서명상세
--   문서 버전별 서명. 양쪽이 모두 있어야 그 버전이 유효하다. 버전 · 서명자당 1건. 변경 수락을 취소하면(API-CTR-36) 그
--   버전의 서명 줄을 지운다(12-15 contract 담당 A안). 효력 없이 끝난 버전은 차용증 원문까지 지운다(담당 답). 수락
--   취소 때 버전까지 지우고 다시 수락하면 같은 문서번호로 새 버전(새 지문 · 수락 시각)을 만들어 서명한다(12-15
--   contract 담당 답). 원문은 변경 요청당 1건(document
--   uk_ctrt_doc_doc_type_cd_bss_chg_sn)이라 옛 원문을 먼저 지워야 새 원문이 들어간다. 효력 없이 끝나는
--   변경(단건 만료 · 묶음 취소)도 같은 순서를 밟는다: 요청을 PENDING으로 되돌리며 결과 버전을 비우고 → 서명 · 버전 ·
--   원문을 지운 뒤 → 끝난 상태로 바꾼다(결과 버전이 남은 채로는 버전을 못 지우고, 끝난 상태로 먼저 바꾸면 버전 FK가 막는다).
--   반영(APPLIED)된 버전은 결과 버전 FK가 남아 지울 수 없다. 정리는 한 트랜잭션에서 묶음 → 요청 → 버전 순서로 FOR
--   UPDATE로 잠근 뒤, 첫 문장을 UPDATE ... SET stts_cd = ''PENDING'', prcs_dt = NULL,
--   rslt_ver_sn = NULL, sign_expry_dt = NULL WHERE sn = ? AND stts_cd =
--   ''ACCEPTED'' AND rslt_ver_sn = ?로 하고 0줄이면 전체를 롤백한다(APPLIED · 이미 취소된 요청
--   보호). 서명 쪽도 같은 순서로 잠그고 현재 상태 · 버전 · 지문을 다시 본다. 이렇게 하면 늦은 서명은 정리가 끝날 때까지
--   기다렸다가 1452로 거절된다(시험 C9) (v1.4.2)
--
-- 열 설명
--   ctrt_ver_sn        서명한 문서 버전
--   ctrt_sn            계약. 문서 버전과 같은 계약이어야 한다(복합 FK)
--   ctpt_lnkg_sn       그 계약이 나온 연결. 근거 기록(대면 · 원격)이 같은 연결의 것인지 복합 FK로 맞춘다
--   ver_chg_type_cd    서명한 버전의 유형 INITIAL / AMENDMENT. 복합 FK로 문서 버전의 값과 같아야
--                      한다
--   sgnr_sn            서명한 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   sgnr_role_cd       LENDER / BORROWER
--   mth_cd             IN_PERSON_QR (만나서) / REMOTE (원격 초대 링크) / APP (변경 합의
--                      재서명, 근거 기록 없음 · 제안). APP은 변경 합의(AMENDMENT) 버전에만 쓸 수 있다
--   ftf_rcd_sn         대면 체결일 때의 대면 연결 기록
--   rmte_sign_dmnd_sn  원격 체결일 때의 원격 서명 요청
--   onslf_cert_sn      서명 직전의 포트원 본인인증 (12-07: PIN 대신 포트원). v1.3.1: 변경 새 차용증도
--                      필수 (API-CTR-22가 identityVerificationId를 보낸다) [→
--                      user_db.tb_onslf_cert_l.sn, 다른 서비스라 값만 저장]
--   doc_prsl_cfmtn_yn  필수 확인 1: 원문을 끝까지 읽고 이해했다 (F-CTR-19). 처음 차용증(INITIAL)은
--                      1이어야 저장, 변경 새 차용증은 묻지 않아 NULL (v1.3.1)
--   elsgn_agre_yn      필수 확인 2: 전자서명으로 도장을 대신하는 데 동의한다. INITIAL은 1,
--                      AMENDMENT는 NULL (v1.3.1)
--   sign_vl            문서 지문에 대한 전자서명 값
--   sign_dt            서명 시각
--   ip_addr            서명 당시 IP
--   istr_info_cn       서명 당시 기기 정보
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_sign_d (
  sn                 BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctrt_ver_sn        BIGINT        NOT NULL                                 COMMENT '계약버전일련번호',
  ctrt_sn            BIGINT        NOT NULL                                 COMMENT '계약일련번호',
  ctpt_lnkg_sn       BIGINT        NOT NULL                                 COMMENT '상대방연결일련번호',
  ver_chg_type_cd    VARCHAR(20)   NOT NULL                                 COMMENT '버전변경유형코드',
  sgnr_sn            BIGINT        NOT NULL                                 COMMENT '서명자일련번호',
  sgnr_role_cd       VARCHAR(10)   NOT NULL                                 COMMENT '서명자역할코드',
  mth_cd             VARCHAR(20)   NOT NULL                                 COMMENT '방식코드',
  ftf_rcd_sn         BIGINT        NULL                                     COMMENT '대면기록일련번호',
  rmte_sign_dmnd_sn  BIGINT        NULL                                     COMMENT '원격서명요청일련번호',
  onslf_cert_sn      BIGINT        NOT NULL                                 COMMENT '본인인증일련번호',
  doc_prsl_cfmtn_yn  TINYINT(1)    NULL                                     COMMENT '문서열람확정여부',
  elsgn_agre_yn      TINYINT(1)    NULL                                     COMMENT '전자서명동의여부',
  sign_vl            TEXT          NOT NULL                                 COMMENT '서명값',
  sign_dt            DATETIME(3)   NOT NULL                                 COMMENT '서명일시',
  ip_addr            VARCHAR(45)   NULL                                     COMMENT 'IP주소',
  istr_info_cn       VARCHAR(200)  NULL                                     COMMENT '기기정보내용',
  crt_dt             DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_sign_ctrt_ver_sn_sgnr_sn (ctrt_ver_sn, sgnr_sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_sign_ctrt_ver_sn FOREIGN KEY (ctrt_ver_sn, ctrt_sn, ver_chg_type_cd) REFERENCES tb_ctrt_ver_d (sn, ctrt_sn, chg_type_cd),
  CONSTRAINT fk_sign_ctrt_sn FOREIGN KEY (ctrt_sn, ctpt_lnkg_sn) REFERENCES tb_ctrt_m (sn, ctpt_lnkg_sn),
  CONSTRAINT fk_sign_ftf_rcd_sn FOREIGN KEY (ftf_rcd_sn, ctpt_lnkg_sn) REFERENCES tb_ftf_rcd_l (sn, ctpt_lnkg_sn),
  CONSTRAINT fk_sign_rmte_sign_dmnd_sn FOREIGN KEY (rmte_sign_dmnd_sn, ctpt_lnkg_sn) REFERENCES tb_rmte_sign_dmnd_t (sn, ctpt_lnkg_sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_sign_app_chg CHECK (mth_cd <> 'APP' OR ver_chg_type_cd = 'AMENDMENT'),
  CONSTRAINT ck_sign_agre CHECK ((ver_chg_type_cd = 'INITIAL' AND doc_prsl_cfmtn_yn = 1 AND elsgn_agre_yn = 1)
        OR (ver_chg_type_cd = 'AMENDMENT' AND doc_prsl_cfmtn_yn IS NULL AND elsgn_agre_yn IS NULL)),
  CONSTRAINT ck_sign_sgnr_role_cd CHECK (sgnr_role_cd IN ('LENDER', 'BORROWER')),
  CONSTRAINT ck_sign_mth_cd CHECK ((mth_cd = 'IN_PERSON_QR' AND ftf_rcd_sn IS NOT NULL AND rmte_sign_dmnd_sn IS NULL)
        OR (mth_cd = 'REMOTE' AND rmte_sign_dmnd_sn IS NOT NULL AND ftf_rcd_sn IS NULL)
        OR (mth_cd = 'APP' AND ftf_rcd_sn IS NULL AND rmte_sign_dmnd_sn IS NULL))
) ENGINE=InnoDB COMMENT='서명상세';

-- -----------------------------------------------------------------------------------------------------
-- tb_sfty_idnty_l · 안전확인이력
--   서명 전 안전 확인 응답. 서명 API는 같은 회원의 최근 PASS가 있어야 진행한다. STOPPED면 서명을 멈추고 상대에게는
--   협상 종료로만 보인다. 그 상대와 처음 맺는 약속일 때만 묻는다 (F-CTR-15)
--
-- 열 설명
--   ctrt_sn       계약
--   mbr_sn        답한 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   sgnr_role_cd  LENDER / BORROWER
--   qitem_ver     질문 세트 버전. 문항이 바뀌어도 당시 질문을 알 수 있게
--   rspns_cn      문항별 답 (예: [{"q":"Q1","a":"NO"}]). 목업 S4-2의 3문항
--   rslt_cd       PASS / STOPPED (위험한 답 → 서명 중단, 112 · 1332 안내) / RENEGOTIATE
--                 (빌리는 사람 "이 일정대로 갚을 수 있나요?"에 잘 모르겠어요 → 합의를 풀고 다시 협상)
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_sfty_idnty_l (
  sn            BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctrt_sn       BIGINT       NOT NULL                                 COMMENT '계약일련번호',
  mbr_sn        BIGINT       NOT NULL                                 COMMENT '회원일련번호',
  sgnr_role_cd  VARCHAR(10)  NOT NULL                                 COMMENT '서명자역할코드',
  qitem_ver     INT          NOT NULL                                 COMMENT '문항버전',
  rspns_cn      JSON         NOT NULL                                 COMMENT '응답내용',
  rslt_cd       VARCHAR(12)  NOT NULL                                 COMMENT '결과코드',
  crt_dt        DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',

  -- 키
  PRIMARY KEY (sn),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_sfty_idnty_ctrt_sn FOREIGN KEY (ctrt_sn) REFERENCES tb_ctrt_m (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_sfty_idnty_rslt_cd CHECK (rslt_cd IN ('PASS', 'STOPPED', 'RENEGOTIATE')),
  CONSTRAINT ck_sfty_idnty_sgnr_role_cd CHECK (sgnr_role_cd IN ('LENDER', 'BORROWER')),

  -- 조회용 인덱스
  KEY ix_sfty_idnty_ctrt_sn_mbr_sn_crt_dt (ctrt_sn, mbr_sn, crt_dt)
) ENGINE=InnoDB COMMENT='안전확인이력';

-- -----------------------------------------------------------------------------------------------------
-- tb_chg_bndl_t · 변경묶음거래
--   도우미 요청안으로 여러 계약을 함께 바꾸는 묶음 (F-AI-06, API-CTR-34~37, v1.3.3). 묶음 1줄에 계약마다
--   변경 요청 1줄(tb_chg_dmnd_t.chg_bndl_sn). 하나라도 열린 요청이 있는 계약이 있으면 만들지 않는다. 모두
--   수락 · 서명해야 함께 바뀌고, 한 건이라도 거절 · 만료되면 모두 원래대로
--
-- 열 설명
--   sn            변경 묶음 ID (API batchId)
--   rqstr_sn      묶음을 보낸 회원 (빌린 사람) [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   asst_drft_id  이 묶음을 만든 도우미 요청안 (API assistantDraftId, ai_db
--                 tb_asst_drft_t.rls_id 값. DB가 달라 FK 없음). 거둔 뒤 같은 요청안으로 다시 보낼
--                 수 있어 유일 제약은 두지 않는다
--   stts_cd       OPEN (답 · 서명을 기다림) / CONFIRMED (모두 수락하고 계약마다 두 사람이 새 차용증에
--                 서명해 함께 바뀜) / CANCELLED (한 건이라도 거절 · 만료되거나 빌린 사람이 거둠 → 모두
--                 원래대로). API 코드 정의 change_batch.status
--   end_rsn_cd    CANCELLED일 때 이유: WITHDRAWN (빌린 사람이 묶음을 거둠, API-CTR-35) /
--                 REJECTED (한 명이라도 거절) / EXPIRED (한 명이라도 답 기한이 지남). 값 이름은 가안
--                 (API-CTR-37이 이유를 주지만 값이 아직 정해지지 않음)
--   end_dt        확정 또는 취소 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_chg_bndl_t (
  sn            BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  rqstr_sn      BIGINT       NOT NULL                                 COMMENT '요청자일련번호',
  asst_drft_id  CHAR(36)     NOT NULL                                 COMMENT '도우미초안아이디',
  stts_cd       VARCHAR(20)  NOT NULL  DEFAULT 'OPEN'                 COMMENT '상태코드',
  end_rsn_cd    VARCHAR(20)  NULL                                     COMMENT '종료사유코드',
  end_dt        DATETIME(3)  NULL                                     COMMENT '종료일시',
  crt_dt        DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt      DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_chg_bndl_stts_cd CHECK (stts_cd IN ('OPEN', 'CONFIRMED', 'CANCELLED')),
  CONSTRAINT ck_chg_bndl_end CHECK ((stts_cd = 'OPEN') = (end_dt IS NULL)),
  CONSTRAINT ck_chg_bndl_end_rsn CHECK ((stts_cd = 'CANCELLED') = (end_rsn_cd IS NOT NULL)),
  CONSTRAINT ck_chg_bndl_end_rsn_cd CHECK (end_rsn_cd IS NULL OR end_rsn_cd IN ('WITHDRAWN', 'REJECTED', 'EXPIRED')),

  -- 조회용 인덱스
  KEY ix_chg_bndl_rqstr_sn_stts_cd (rqstr_sn, stts_cd),
  KEY ix_chg_bndl_asst_drft_id (asst_drft_id)
) ENGINE=InnoDB COMMENT='변경묶음거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_chg_dmnd_t · 변경요청거래
--   갚는 중 조건 변경 요청 (F-CTR-27 · 28). 빌린 사람 · 빌려준 사람 모두 보낼 수 있다. 받은 쪽은 수락 ·
--   거절만(역제안 없음). 수락하면 새 버전 차용증에 두 사람이 다시 서명한다(F-CTR-29). 도우미가 짠 안도 같은 표에
--   src_cd = AI로 들어오고, 여러 계약을 함께 바꾸면 묶음(tb_chg_bndl_t)에 묶인다. 묶음 요청은 묶음이 확정될 때
--   함께 APPLIED가 되고, 확정 전에는 수락을 취소해 PENDING으로 돌아갈 수 있다(API-CTR-36) (v1.3.3).
--   서명 중에 갚을 날이 지난 회차는 EXPIRED로 끝난 뒤 다음 연체 배치부터 연체로 본다(12-15 contract 담당 답,
--   연체 판정은 2차). 서명 중에도 갚기는 받으므로 둘째 서명 때 남은 돈이 새 일정 합과 다르면 409
--   SCHEDULE_CHANGED로 서명을 막는다(API-CTR-22, 12-16 C안, 서비스) (v1.4.2)
--
-- 열 설명
--   ctrt_sn        계약
--   rqstr_sn       요청한 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   chg_no         이 계약의 몇 번째 변경인지 (1부터). 변경 하나 = 처음 요청부터 수락되거나 끝날 때까지의 요청 묶음
--                  (F-CTR-27, 12-09). 수락된 변경 3번 한도와 회차 나누기 한도는 수락될 때만 세므로
--                  서비스가 센다
--   cycl_no        그 변경 안에서 몇 번째 요청인지 (1~3, 거둔 요청도 1번). 거절된 뒤 고쳐 보내면 다음 차례.
--                  같은 차례 두 건은 UNIQUE가 막아 동시 요청 경합도 여기서 걸린다
--   chg_type_cd    SPLIT (회차 나누기, 나눈 회차도 다시 나눌 수 있음) / POSTPONE (날짜 미루기). 감액
--                  · 계좌 변경은 없다 (F-CTR-27)
--   rsn_cn         요청 사유
--   src_cd         MANUAL (사람이 직접 씀) / AI (도우미 요청안을 보냄). API
--                  ChangeRequest.source (v1.3.3)
--   asst_drft_id   도우미 요청안 번호 (API assistantDraftId, ai_db
--                  tb_asst_drft_t.rls_id 값. DB가 달라 FK 없음). AI일 때 반드시 있다. 요청
--                  상태가 바뀌면(보냄 · 수락 · 거절 · 만료 · 거둠 · 묶음 취소) 이 번호와 묶음 번호를 실어
--                  outbox로 ai에 알린다(EVT-07, 12-15 ai 담당 요청 · API 명세 반영 확인 필요)
--                  (v1.3.3)
--   chg_bndl_sn    변경 묶음 (API batchId). 여러 계약을 함께 바꾸는 요청이면 채운다. 묶음 하나에 계약마다
--                  요청 1줄 (v1.3.3)
--   prp_cnd_cn     바꾸려는 일정 (회차 표시 · 날짜 · 금액). 합계가 남은 돈과 같은지는 서비스가 검사
--   stts_cd        PENDING (답 기다림) / ACCEPTED (수락, 새 차용증 서명 중) / APPLIED (두
--                  사람이 새 차용증에 서명해 일정에 반영) / REJECTED / WITHDRAWN (답하기 전에 요청한
--                  사람이 거둠) / EXPIRED (24시간 안에 답이 없음 → 원래 약속 유지). v1.3.1: API
--                  이름으로 맞춤 (REQUESTED → PENDING, APPLIED 추가)
--   expry_dt       답 기한 (요청 뒤 24시간, F-CTR-28). 수락을 취소해 PENDING으로 돌아가도 처음 기한
--                  그대로 두고, 이미 지났으면 같은 트랜잭션에서 바로 EXPIRED로 끝낸다(12-15 contract
--                  담당 답)
--   rfsl_rsn_cd    거절 이유 (고르지 않아도 됨): MORE_INSTALLMENTS (회차가 늘어나요) / DATE /
--                  AMOUNT / OTHER
--   rfsl_msg_cn    거절할 때 덧붙인 말
--   rslt_ver_sn    결과 문서 버전 ID. 수락되어 만들어진 문서 버전
--   sign_expry_dt  서명 기한. 수락(ACCEPTED)할 때 수락 시각 + 24시간으로 채운다(12-15 contract
--                  담당 답). 묶음이면 마지막 수락 + 24시간이라, 수락할 때마다 같은 묶음의 ACCEPTED 줄 기한을
--                  함께 늦춘다(서비스). 기한이 지나면 A안 순서로 정리한 뒤 EXPIRED, 묶음은 하나라도 지나면 묶음
--                  전체를 취소한다. 회차표 잠금 만료도 이 시각에 맞춘다. 수락 취소로 PENDING에 돌아가면 비우고,
--                  APPLIED에서도 그대로 남긴다(지우면 검사 제약이 막는다). 수락 시각 + 24시간보다 이를 수
--                  없다(묶음은 더 늦을 수 있다). 반영할 때 값을 바꾸지 않는 것은 서비스가 지킨다 (v1.4.2)
--   chg_dt         일정에 반영된 시각 (API appliedAt). APPLIED일 때만 채운다 (v1.3.1)
--   vld_flag       생성 컬럼. 거절 · 거둠 · 만료되지 않은 요청이면 1(반영된 요청 포함), 아니면 NULL. 문서
--                  버전의 복합 FK가 이 열까지 맞춘다: 끝난 요청에서는 버전을 만들 수 없고, 버전이 남은 요청은 끝낼
--                  수 없다. v1.4.2에 묶음 예외(새 버전이 달린 묶음 요청은 끝난 뒤에도 1)를 뺐다 — 효력 없이
--                  끝나는 변경은 버전을 먼저 지우고 끝내므로(A안) 죽은 버전이 남지 않게 DB가 순서를 강제한다
--                  (v1.3.3, v1.4.2)
--   opn_key        생성 컬럼. 답을 기다리거나(PENDING) 수락돼 새 차용증 서명 중(ACCEPTED)인 요청이면 계약
--                  ID. 유일 제약으로 계약당 열린 변경 요청은 1건. 수락을 취소해 PENDING으로 돌아가도 다른
--                  요청과 부딪히지 않는다. 서명이 끝나지 않은 요청을 끝낼 때는 PENDING으로 되돌려 결과 버전을
--                  비우고 서명 · 버전을 지운 뒤 EXPIRED · WITHDRAWN으로 바꾸면 풀린다 (v1.4.2:
--                  ACCEPTED 포함)
--   prcs_dt        처리 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_chg_dmnd_t (
  sn             BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctrt_sn        BIGINT        NOT NULL                                 COMMENT '계약일련번호',
  rqstr_sn       BIGINT        NOT NULL                                 COMMENT '요청자일련번호',
  chg_no         INT           NOT NULL                                 COMMENT '변경번호',
  cycl_no        INT           NOT NULL                                 COMMENT '차수번호',
  chg_type_cd    VARCHAR(20)   NOT NULL                                 COMMENT '변경유형코드',
  rsn_cn         VARCHAR(200)  NULL                                     COMMENT '사유내용',
  src_cd         VARCHAR(10)   NOT NULL  DEFAULT 'MANUAL'               COMMENT '출처코드',
  asst_drft_id   CHAR(36)      NULL                                     COMMENT '도우미초안아이디',
  chg_bndl_sn    BIGINT        NULL                                     COMMENT '변경묶음일련번호',
  prp_cnd_cn     JSON          NOT NULL                                 COMMENT '제안조건내용',
  stts_cd        VARCHAR(20)   NOT NULL                                 COMMENT '상태코드',
  expry_dt       DATETIME(3)   NOT NULL                                 COMMENT '만료일시',
  rfsl_rsn_cd    VARCHAR(20)   NULL                                     COMMENT '거절사유코드',
  rfsl_msg_cn    VARCHAR(100)  NULL                                     COMMENT '거절메시지내용',
  rslt_ver_sn    BIGINT        NULL                                     COMMENT '결과버전일련번호',
  sign_expry_dt  DATETIME(3)   NULL                                     COMMENT '서명만료일시',
  chg_dt         DATETIME(3)   NULL                                     COMMENT '변경일시',
  vld_flag       TINYINT
      GENERATED ALWAYS AS (CASE WHEN stts_cd IN ('PENDING', 'ACCEPTED', 'APPLIED') THEN 1 END) STORED
      COMMENT '유효플래그',
  opn_key        BIGINT
      GENERATED ALWAYS AS (CASE WHEN stts_cd IN ('PENDING', 'ACCEPTED') THEN ctrt_sn END) STORED
      COMMENT '개방키',
  crt_dt         DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  prcs_dt        DATETIME(3)   NULL                                     COMMENT '처리일시',
  mdfcn_dt       DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_chg_dmnd_chg_bndl_sn_ctrt_sn (chg_bndl_sn, ctrt_sn),
  UNIQUE KEY uk_chg_dmnd_vld_rfrnc (sn, ctrt_sn, vld_flag),
  UNIQUE KEY uk_chg_dmnd_opn_key (opn_key),
  UNIQUE KEY uk_chg_dmnd_ctrt_sn_chg_no_cycl_no (ctrt_sn, chg_no, cycl_no),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_chg_dmnd_ctrt_sn FOREIGN KEY (ctrt_sn) REFERENCES tb_ctrt_m (sn),
  CONSTRAINT fk_chg_dmnd_chg_bndl_sn FOREIGN KEY (chg_bndl_sn) REFERENCES tb_chg_bndl_t (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_chg_dmnd_src_cd CHECK (src_cd IN ('MANUAL', 'AI')),
  CONSTRAINT ck_chg_dmnd_src CHECK ((src_cd = 'AI') = (asst_drft_id IS NOT NULL)),
  CONSTRAINT ck_chg_dmnd_bndl CHECK (chg_bndl_sn IS NULL OR src_cd = 'AI'),
  CONSTRAINT ck_chg_dmnd_stts_cd CHECK (stts_cd IN ('PENDING', 'ACCEPTED', 'APPLIED', 'REJECTED', 'WITHDRAWN', 'EXPIRED')),
  CONSTRAINT ck_chg_dmnd_type CHECK (chg_type_cd IN ('SPLIT', 'POSTPONE')),
  CONSTRAINT ck_chg_dmnd_chg_no CHECK (chg_no >= 1),
  CONSTRAINT ck_chg_dmnd_cycl_no CHECK (cycl_no BETWEEN 1 AND 3),
  CONSTRAINT ck_chg_dmnd_prcs CHECK ((stts_cd = 'PENDING') = (prcs_dt IS NULL)),
  CONSTRAINT ck_chg_dmnd_rfsl CHECK (stts_cd = 'REJECTED' OR (rfsl_rsn_cd IS NULL AND rfsl_msg_cn IS NULL)),
  CONSTRAINT ck_chg_dmnd_rfsl_cd CHECK (rfsl_rsn_cd IS NULL OR rfsl_rsn_cd IN ('MORE_INSTALLMENTS', 'DATE', 'AMOUNT', 'OTHER')),
  CONSTRAINT ck_chg_dmnd_acpt CHECK (stts_cd NOT IN ('ACCEPTED', 'APPLIED')
        OR (rslt_ver_sn IS NOT NULL AND prcs_dt IS NOT NULL)),
  CONSTRAINT ck_chg_dmnd_aply CHECK ((stts_cd = 'APPLIED') = (chg_dt IS NOT NULL)),
  CONSTRAINT ck_chg_dmnd_sign_expry CHECK ((stts_cd IN ('ACCEPTED', 'APPLIED')) = (sign_expry_dt IS NOT NULL) AND (sign_expry_dt IS NULL OR sign_expry_dt >= prcs_dt + INTERVAL 24 HOUR)),

  -- 조회용 인덱스
  KEY ix_chg_dmnd_ctrt_sn_crt_dt (ctrt_sn, crt_dt),
  KEY ix_chg_dmnd_stts_cd_expry_dt (stts_cd, expry_dt),
  KEY ix_chg_dmnd_stts_cd_sign_expry_dt (stts_cd, sign_expry_dt)
) ENGINE=InnoDB COMMENT='변경요청거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_rtrcn_dmnd_t · 취소요청거래
--   송금 전 취소 요청 (CTR-22 · CTR-23). 추가만 하고 상태만 바꾼다. 동의하면 같은 트랜잭션에서
--   tb_ctrt_m.stts_cd를 CONCLUDED 조건으로 CANCELLED로 바꾸고, 바뀐 줄이 0이면(송금이 먼저 시작)
--   요청을 VOIDED로 둔다
--
-- 열 설명
--   ctrt_sn       계약 (CONCLUDED, 송금 전)
--   rqstr_sn      요청한 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   dmnd_type_cd  MUTUAL (F-CTR-23: 한 사람이 요청, 상대 동의 필요) / DEADLINE_PASSED
--                 (F-CTR-24: 서명 24시간 뒤 송금이 없어 빌린 사람이 단독 취소)
--   rsn_cn        취소 사유
--   stts_cd       REQUESTED / ACCEPTED (취소 확정) / REJECTED / WITHDRAWN (요청 철회)
--                 / VOIDED (그 사이 송금이 먼저 시작됨)
--   rspdnt_sn     동의하거나 거절한 상대. DEADLINE_PASSED면 비움 [→ user_db.tb_mbr_m.sn,
--                 다른 서비스라 값만 저장]
--   rspns_dt      응답 시각
--   opn_key       생성 컬럼. 열린 요청이면 계약 ID. 유일 제약으로 계약당 열린 취소 요청은 1건
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_rtrcn_dmnd_t (
  sn            BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctrt_sn       BIGINT        NOT NULL                                 COMMENT '계약일련번호',
  rqstr_sn      BIGINT        NOT NULL                                 COMMENT '요청자일련번호',
  dmnd_type_cd  VARCHAR(20)   NOT NULL                                 COMMENT '요청유형코드',
  rsn_cn        VARCHAR(200)  NULL                                     COMMENT '사유내용',
  stts_cd       VARCHAR(20)   NOT NULL                                 COMMENT '상태코드',
  rspdnt_sn     BIGINT        NULL                                     COMMENT '응답자일련번호',
  rspns_dt      DATETIME(3)   NULL                                     COMMENT '응답일시',
  opn_key       BIGINT
      GENERATED ALWAYS AS (CASE WHEN stts_cd = 'REQUESTED' THEN ctrt_sn END) STORED
      COMMENT '개방키',
  crt_dt        DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt      DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_rtrcn_dmnd_opn_key (opn_key),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_rtrcn_dmnd_ctrt_sn FOREIGN KEY (ctrt_sn) REFERENCES tb_ctrt_m (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_rtrcn_dmnd_type CHECK (dmnd_type_cd IN ('MUTUAL', 'DEADLINE_PASSED')),
  CONSTRAINT ck_rtrcn_dmnd_term CHECK (dmnd_type_cd <> 'DEADLINE_PASSED' OR (stts_cd IN ('ACCEPTED', 'VOIDED') AND rspdnt_sn IS NULL)),
  CONSTRAINT ck_rtrcn_dmnd_rspns_cd CHECK (stts_cd NOT IN ('ACCEPTED', 'REJECTED') OR dmnd_type_cd = 'DEADLINE_PASSED' OR (rspdnt_sn IS NOT NULL AND rspdnt_sn <> rqstr_sn AND rspns_dt IS NOT NULL)),
  CONSTRAINT ck_rtrcn_dmnd_stts_cd CHECK (stts_cd IN ('REQUESTED', 'ACCEPTED', 'REJECTED', 'WITHDRAWN', 'VOIDED')),

  -- 조회용 인덱스
  KEY ix_rtrcn_dmnd_ctrt_sn_crt_dt (ctrt_sn, crt_dt)
) ENGINE=InnoDB COMMENT='취소요청거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_ctrt_stts_hstry_l · 계약상태이력
--   계약 상태 변경 이력. 추가만 한다. 송금 선점 줄(→ DISBURSING)은 회원 · 빌려준 사람 · 멱등 키 · 요청번호를 모두
--   남겨 시도별 대응표가 된다. 선점은 계약 행 변경 · 이 줄 · 아웃박스를 한 트랜잭션으로 쓰고, 이 줄이 유일 키에 걸리면 전체를
--   롤백한 뒤 이력에서 첫 요청번호를 다시 찾는다 (v1.4.2)
--
-- 열 설명
--   ctrt_sn         계약
--   bfr_stts_cd     이전 상태
--   aftr_stts_cd    바뀐 상태
--   rsn_cn          바뀐 이유
--   actr_type_cd    USER / SYSTEM
--   actr_sn         바꾼 회원. 시스템이면 비움 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   bss_evt_id      상태를 바꾼 이벤트 ID (예: 이체 완료)
--   dtbn_rfrnc_no   송금 명령 번호. 송금 선점 · 실패 복귀 때 어느 명령이었는지 (재시도 추적)
--   dtbn_idem_key   그 송금 선점에 쓴 앱 멱등 키(API-CTR-23 Idempotency-Key). 시도마다 남아 계약
--                   행의 키가 다음 시도로 덮여도 옛 키로 다시 오면 (빌려준 사람, 키)로 첫 요청번호를 찾아 첫 결과를
--                   돌려준다(같은 계약이 아니면 422). 송금 선점 줄에만 채운다 (v1.4.2)
--   dtbn_idem_flag  생성 컬럼. 송금 선점 줄(→ DISBURSING, 검사 제약이 멱등 키 · 요청번호를 함께 요구)이면
--                   1, 아니면 NULL. 요청번호와 묶어 선점 줄끼리만 요청번호를 유일하게 한다: 한 요청번호가 두 키에
--                   붙지 못하고, 실패 복귀 줄은 같은 번호를 남길 수 있다 (v1.4.2)
--   dtbn_crdtr_sn   생성 컬럼. 송금 선점 줄의 행위자. 계약의 빌려준 사람과 같아야 한다(복합 FK) (v1.4.2)
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_ctrt_stts_hstry_l (
  sn              BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctrt_sn         BIGINT        NOT NULL                                 COMMENT '계약일련번호',
  bfr_stts_cd     VARCHAR(30)   NULL                                     COMMENT '이전상태코드',
  aftr_stts_cd    VARCHAR(30)   NOT NULL                                 COMMENT '이후상태코드',
  rsn_cn          VARCHAR(200)  NULL                                     COMMENT '사유내용',
  actr_type_cd    VARCHAR(10)   NOT NULL                                 COMMENT '행위자유형코드',
  actr_sn         BIGINT        NULL                                     COMMENT '행위자일련번호',
  bss_evt_id      CHAR(36)      NULL                                     COMMENT '근거이벤트아이디',
  crt_dt          DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  dtbn_rfrnc_no   CHAR(36)      NULL                                     COMMENT '교부참조번호',
  dtbn_idem_key   CHAR(36)      NULL                                     COMMENT '교부멱등키',
  dtbn_idem_flag  TINYINT
      GENERATED ALWAYS AS (CASE WHEN aftr_stts_cd = 'DISBURSING' THEN 1 END) STORED
      COMMENT '교부멱등플래그',
  dtbn_crdtr_sn   BIGINT
      GENERATED ALWAYS AS (CASE WHEN aftr_stts_cd = 'DISBURSING' THEN actr_sn END) STORED
      COMMENT '교부채권자일련번호',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_ctrt_stts_hstry_actr_sn_dtbn_idem_key (actr_sn, dtbn_idem_key),
  UNIQUE KEY uk_ctrt_stts_hstry_dtbn_rfrnc_no_dtbn_idem_flag (dtbn_rfrnc_no, dtbn_idem_flag),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_ctrt_stts_hstry_ctrt_sn FOREIGN KEY (ctrt_sn) REFERENCES tb_ctrt_m (sn),
  CONSTRAINT fk_ctrt_stts_hstry_dtbn_crdtr FOREIGN KEY (ctrt_sn, dtbn_crdtr_sn) REFERENCES tb_ctrt_m (sn, crdtr_sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_ctrt_stts_hstry_actr_type_cd CHECK (actr_type_cd IN ('USER', 'SYSTEM')),
  CONSTRAINT ck_ctrt_stts_hstry_dtbn_idem CHECK ((aftr_stts_cd = 'DISBURSING') = (dtbn_idem_key IS NOT NULL) AND (dtbn_idem_key IS NULL OR (actr_type_cd = 'USER' AND actr_sn IS NOT NULL AND dtbn_rfrnc_no IS NOT NULL))),

  -- 조회용 인덱스
  KEY ix_ctrt_stts_hstry_ctrt_sn_crt_dt (ctrt_sn, crt_dt),
  KEY ix_ctrt_stts_hstry_ctrt_sn_dtbn_crdtr_sn (ctrt_sn, dtbn_crdtr_sn)
) ENGINE=InnoDB COMMENT='계약상태이력';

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

-- -----------------------------------------------------------------------------------------------------
-- 서로를 가리키는 참조. 두 테이블을 모두 만든 뒤에 건다
-- -----------------------------------------------------------------------------------------------------
ALTER TABLE tb_ctrt_ver_d ADD CONSTRAINT fk_ctrt_ver_bss_chg_sn FOREIGN KEY (bss_chg_sn, ctrt_sn, bss_chg_vld_flag) REFERENCES tb_chg_dmnd_t (sn, ctrt_sn, vld_flag);
ALTER TABLE tb_chg_dmnd_t ADD CONSTRAINT fk_chg_dmnd_rslt_ver_sn FOREIGN KEY (rslt_ver_sn, ctrt_sn, sn) REFERENCES tb_ctrt_ver_d (sn, ctrt_sn, bss_chg_sn);
