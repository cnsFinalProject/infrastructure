-- =====================================================================================================
-- 바로바로(Borrow) DB v1.4.2 · trade_db  (trade 서비스)
--   송금과 은행 호출 단계(출금 · 입금 · 반환) · 상환 회차 · 오픈뱅킹 사용자 토큰 · 지연손해금(2차) · 점검 알림 요청.
--   모의 오픈뱅킹을 부르는 유일한 창구
--   테이블 9개: tb_rpmt_inst_d, tb_rmt_t, tb_rmt_stp_d, tb_dly_dmgs_ocrn_t, tb_chck_noti_dmnd_t, tb_opbk_user_tkn_m, tb_otbx_evt_t, tb_prcs_evt_l, shedlock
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
CREATE DATABASE IF NOT EXISTS trade_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE trade_db;

-- -----------------------------------------------------------------------------------------------------
-- tb_rpmt_inst_d · 상환회차상세
--   상환 회차. 대여 송금의 입금이 성공하면 송금에 저장해 둔 일정으로 만든다. 변경 합의가 되면 갚지 않은 회차는
--   SUPERSEDED로 두고 새 버전 번호로 다시 만든다. 이미 갚은 회차와 영수증은 그대로. 들어온 돈의 기록은 갚기
--   송금(tb_rmt_t) 한 줄이고 상환 표는 따로 두지 않는다(v1.4). 실패하지 않은 갚기(결과 모름 · 성공)가 걸린 회차는
--   SUPERSEDED로 바꿀 수 없다(1451): 변경 적용(EVT-06)이 결과 모르는 갚기와 겹치면 trade는 덮어쓰지 말고
--   갚기 결과가 정해진 뒤 남은 돈을 다시 맞춰 보고 적용하며, 갚은 회차는 대체 대상에서 뺀다. 단, 새 차용증 서명 중에 갚기가
--   성공해 PAID가 된 회차는 미납 회차만 대체하는 문장에서 조용히 빠지므로(오류 없음), 서명안대로 새 회차를 넣으면 갚은 돈이 새
--   일정에 다시 생긴다(시험 T4-30). DB로는 막을 수 없어 두 번 대조한다(12-16 trade 담당 C안): contract가
--   둘째 서명 때 남은 돈이 새 일정 합과 같은지 다시 확인해 다르면 409 SCHEDULE_CHANGED로 서명을 막고(변경은
--   적용되지 않음, 바뀐 남은 돈으로 다시 요청), trade도 변경 적용(EVT-06) 때 미납 합과 새 일정 합이 다르면 적용하지
--   않고 운영자 알람을 보낸다. 서명 확인과 적용 사이에 갚기가 성공할 수 있어 trade 대조는 빠뜨릴 수 없다(1451은 결과
--   모르는 갚기만 막는다). 결과가 나오기 전에 회차를 PAID로 먼저 바꾸는 것은 DB가 막지 않으므로 trade가 성공을 확인한
--   뒤에만 PAID로 바꾼다. 매일 연체를 판정할 때 결과를 모르는 갚기(REQUESTED · UNKNOWN)나 반환
--   보류(RETURN_HELD) 갚기가 걸린 회차는 새 연체 판정과 연체 알림에서 뺀다(이미 연체면 그대로, 12-16 trade 담당
--   답). 갚기 결과가 정해진 뒤 다음 판정부터 다시 본다(F-TR-08 · 22). DB는 SCHEDULED → OVERDUE를 막지
--   않으므로(막으면 이미 연체인 회차까지 막힘) trade가 연체 갱신과 알림 직전에 보류 여부를 다시 확인한다 (v1.4.2)
--
-- 열 설명
--   ctrt_sn            계약 [→ contract_db.tb_ctrt_m.sn, 다른 서비스라 값만 저장]
--   ctrt_ver_no        이 일정을 만든 문서 버전. 변경 합의가 되면 새 버전으로 다시 만든다
--   doc_no             이 버전의 차용증 번호 (API contractNo). 처음 일정은 대여 송금의 문서번호, 변경
--                      뒤 일정은 변경 수락 이벤트(EVT-06)가 준 새 차용증 번호. 갚을 때 효력이 있던 차용증
--                      번호로 영수증 이벤트(EVT-08)에 싣는다 (v1.4, API v0.6.18)
--   inst_no            버전 안 정렬 순서 (1부터). 화면에 보이는 회차 이름은 inst_indct_nm
--   inst_indct_nm      회차 표시. 나눈 회차는 구분자로 잇는다: 2 → 2-1 · 2-2, 2-1을 다시 나누면
--                      2-1-1 (12-08 분할의 분할)
--   up_inst_sn         나뉘기 전 원래 회차 (같은 계약). 나눈 회차가 아니면 비움
--   dudt_ymd           납부 기한
--   prn_clm_amt        이 회차에 갚을 원금
--   int_clm_amt        이 회차에 갚을 이자
--   clm_amt            생성 컬럼. 이 회차에 갚을 돈 전체(원금 + 이자, 1차는 원금만). 갚기 송금의 금액이 이
--                      값과 같아야 한다(복합 FK, 나눠 내기 없음) (v1.4.2)
--   pay_prn_amt        갚은 원금. 갚기 송금의 입금이 성공한 트랜잭션에서 채운다
--   pay_int_amt        갚은 이자
--   stts_cd            SCHEDULED (v1.3.1: PENDING에서 API 이름으로) / PAID (회차 금액을
--                      다 갚음, 이때 영수증) / OVERDUE / SUPERSEDED (변경 합의로 새 버전 일정에
--                      대체됨). 일부 납부는 12-07에 뺐고 「일부 갚음」 상태도 두지 않는다(12-15 trade
--                      담당 확인)
--   vld_flag           생성 컬럼. 대체되지 않은 회차(SCHEDULED · OVERDUE · PAID)면 1,
--                      대체됐으면(SUPERSEDED) NULL. 실패하지 않은 갚기 송금이 복합 FK로 이 값을 잡아,
--                      결과를 모르거나 성공한 갚기가 걸린 회차는 SUPERSEDED로 바꿀 수 없고 대체된 회차에는 새
--                      갚기가 들어가지 않는다 (v1.4.2)
--   arg_noti_sndng_dt  연체 알림 신호를 보낸 시각. 비어 있으면 아직 안 보냄, 값이 있으면 보냄. 매일 09:00에
--                      OVERDUE이면서 이 값이 빈 회차만 골라 notification에 신호를 보내고 같은
--                      트랜잭션에서 채운다(회차마다 한 번만 알림). 일정 변경으로 새로 만든 회차는 빈 값으로 시작한다
--                      (12-16)
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_rpmt_inst_d (
  sn                 BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  ctrt_sn            BIGINT       NOT NULL                                 COMMENT '계약일련번호',
  ctrt_ver_no        INT          NOT NULL                                 COMMENT '계약버전번호',
  doc_no             VARCHAR(30)  NOT NULL                                 COMMENT '문서번호',
  inst_no            INT          NOT NULL                                 COMMENT '회차번호',
  inst_indct_nm      VARCHAR(20)  NOT NULL                                 COMMENT '회차표시명',
  up_inst_sn         BIGINT       NULL                                     COMMENT '상위회차일련번호',
  dudt_ymd           DATE         NOT NULL                                 COMMENT '납기일자',
  prn_clm_amt        BIGINT       NOT NULL                                 COMMENT '원금청구금액',
  int_clm_amt        BIGINT       NOT NULL                                 COMMENT '이자청구금액',
  clm_amt            BIGINT
      GENERATED ALWAYS AS (prn_clm_amt + int_clm_amt) STORED
      COMMENT '청구금액',
  pay_prn_amt        BIGINT       NOT NULL  DEFAULT 0                      COMMENT '납부원금금액',
  pay_int_amt        BIGINT       NOT NULL  DEFAULT 0                      COMMENT '납부이자금액',
  stts_cd            VARCHAR(20)  NOT NULL                                 COMMENT '상태코드',
  vld_flag           TINYINT
      GENERATED ALWAYS AS (CASE WHEN stts_cd <> 'SUPERSEDED' THEN 1 END) STORED
      COMMENT '유효플래그',
  arg_noti_sndng_dt  DATETIME(3)  NULL                                     COMMENT '연체알림발송일시',
  crt_dt             DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt           DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_rpmt_inst_sn_ctrt_sn (sn, ctrt_sn),
  UNIQUE KEY uk_rpmt_inst_sn_ctrt_sn_clm_amt (sn, ctrt_sn, clm_amt),
  UNIQUE KEY uk_rpmt_inst_sn_ctrt_sn_vld_flag (sn, ctrt_sn, vld_flag),
  UNIQUE KEY uk_rpmt_inst_ver_inst (ctrt_sn, ctrt_ver_no, inst_no),
  UNIQUE KEY uk_rpmt_inst_ver_indct (ctrt_sn, ctrt_ver_no, inst_indct_nm),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_rpmt_inst_up_inst_sn FOREIGN KEY (up_inst_sn, ctrt_sn) REFERENCES tb_rpmt_inst_d (sn, ctrt_sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_rpmt_inst_indct CHECK (inst_indct_nm REGEXP '^[1-9][0-9]*(-[1-9][0-9]*)*$'),
  CONSTRAINT ck_rpmt_inst_pay CHECK (stts_cd <> 'PAID' OR (pay_prn_amt = prn_clm_amt AND pay_int_amt = int_clm_amt)),
  CONSTRAINT ck_rpmt_inst_stts_cd CHECK (stts_cd IN ('SCHEDULED', 'PAID', 'OVERDUE', 'SUPERSEDED')),
  CONSTRAINT ck_rpmt_inst_inst_no CHECK (inst_no >= 1),
  CONSTRAINT ck_rpmt_inst_amt CHECK (prn_clm_amt >= 0 AND int_clm_amt >= 0 AND pay_prn_amt BETWEEN 0 AND prn_clm_amt AND pay_int_amt BETWEEN 0 AND int_clm_amt),

  -- 조회용 인덱스
  KEY ix_rpmt_inst_stts_cd_dudt_ymd (stts_cd, dudt_ymd)
) ENGINE=InnoDB COMMENT='상환회차상세';

-- -----------------------------------------------------------------------------------------------------
-- tb_rmt_t · 송금거래
--   계약에 묶인 송금. 송금 1번 = 출금이체 + 입금이체이고 trade가 두 이체를 따로 부른다(12-15 결정). 은행 호출 단계는
--   tb_rmt_stp_d에 둔다. UNKNOWN은 응답을 못 받아 결과 조회로 결론을 내야 하는 상태. 실패한 건만 같은 계약으로
--   다시 시도할 수 있다. 갚기는 같은 계약 · 회차 · 회차 금액이어야 하고(복합 FK), 결과를 모르는 동안 그 회차를 잡는다
--   (v1.4.2). 완료(SUCCEEDED)면 입금 단계가 성공했어야 하는데, 표가 달라 DB 제약이 아니라 trade가 같은
--   트랜잭션에서 지킨다
--
-- 열 설명
--   dmnd_no              송금 요청번호 (API requestNo = TransferStatus.transferNo,
--                        예: T-20270131-0193, 36자 이내). 대여 · 갚기 모두 있다. 대여 송금은
--                        contract가 발급한 번호(tb_ctrt_m.dtbn_rfrnc_no)를 그대로 쓰고
--                        API-TR-13 조회 열쇠다. 갚기는 trade가 만든다(관리자 조회 INT-TR-05).
--                        멱등 키(idem_key) · 은행 거래번호(20자)와는 다른 값이다 (v1.4.2: 옛
--                        clnt_rfrnc_id)
--   idem_key             멱등 키 (앱이 보낸 Idempotency-Key UUID). 대여는 EVT-02
--                        idemKey(API-CTR-23 헤더), 갚기는 API-TR-04 헤더. (보낸 회원, 이
--                        키)가 유일해 같은 사람이 같은 키로 다시 보내면 새 송금을 만들지 않고 첫 줄을 돌려준다.
--                        내용(계약 · 회차 · 금액)이 다르면 trade가 422
--                        IDEMPOTENCY_KEY_REUSED. 다른 사람의 같은 키는 따로 처리 (v1.4.2)
--   ctrt_sn              묶인 계약 [→ contract_db.tb_ctrt_m.sn, 다른 서비스라 값만 저장]
--   doc_no               송금할 때 효력이 있던 차용증 번호 (API contractNo)
--   prps_cd              DISBURSEMENT (빌려줌) / REPAYMENT (갚음)
--   inst_sn              갚는 회차 (같은 계약). 갚기는 회차 하나를 골라서 하므로 갚기 송금이면 반드시 있고 대여
--                        송금이면 비운다. 돈과 회차의 연결은 이 칸 하나다 (v1.4)
--   sndr_mbr_sn          보내는 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   addrse_mbr_sn        받는 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   sndr_nm              보내는 사람 이름. 버튼을 누른 때 값으로 저장하고 고치지 않는다. 통장 적요와 거래 내역
--                        증명서에 쓴다 (v1.4)
--   addrse_nm            받는 사람 이름. 버튼을 누른 때 값 (v1.4)
--   tkmny_fntc_utztn_no  출금 핀테크이용번호 (보내는 사람 주계좌). 버튼을 누른 때 값. 계좌번호와 은행 코드는
--                        저장하지 않는다 (v1.4, 12-15 trade 담당 답)
--   dpst_fntc_utztn_no   입금 핀테크이용번호 (받는 사람 주계좌). 버튼을 누른 때 값 (v1.4)
--   amt                  금액 (원). 합의된 금액으로 고정. CHECK로 0보다 커야 한다
--   schdl_cn             상환 일정 (회차별 날짜 · 금액). 대여 송금이면 반드시 담는다(회차가 하나 이상인 배열,
--                        v1.4.1). 버튼을 누른 때 값으로 저장하고 고치지 않으며, 입금이 성공하면 이 값으로
--                        회차 줄을 만든다 (v1.4). DB는 배열 · 1개 이상만 본다. 원소는 trade가 대여
--                        송금 쪽지(EVT-02)를 저장하기 전에 검사한다: 원소가 null이 아님, 회차 번호 ·
--                        날짜 · 금액 필수, 금액 > 0, 날짜 순서, 합계 = 원금. 실패하면 이 줄을 만들지
--                        않고(돈은 안 움직임) contract에 실패로 알리고 운영자 알람 (12-16)
--   addrse_nm_idnty_dt   이체 직전에 수취 계좌 예금주와 계약서상 실명이 같음을 확인한 시각
--   stts_cd              내부 값 (API 코드 정의 transfer.status 내부, v1.3.1):
--                        REQUESTED / SUCCEEDED / FAILED / UNKNOWN (결과 모름, 조회로
--                        결론) / RETURN_HELD (입금 거절 뒤 반환까지 거절돼 자동으로 다시 보내지 않음,
--                        F-TR-22). 앱에는 REQUESTED · CONFIRMING(UNKNOWN ·
--                        RETURN_HELD) · COMPLETED(SUCCEEDED) · FAILED로 바꿔 보여
--                        준다. REQUESTED는 오픈뱅킹 호출 전에 먼저 커밋한다
--   last_idnty_dt        복구 작업이 이 송금의 결과를 마지막으로 조회한 시각
--   idnty_cnt            결과 조회 횟수. 정한 횟수를 넘기면 TransferUnresolved 이벤트를 내고 관리자
--                        지연 · 실패 목록(ADM-06)에 나온다
--   actvtn_dtbn_key      생성 컬럼. 진행 중이거나 끝난 대여 송금이면 계약 ID, 아니면 NULL. 유일 제약으로
--                        계약당 대여 송금을 1건으로 막는다
--   actvtn_rpmt_key      생성 컬럼. 결과를 아직 모르는 갚기 송금이면 계약 ID. 같은 계약의 다른 회차를 동시에
--                        갚아도 하나만 통과한다 (12-15 trade 담당 답: 확인 중인 갚기가 있으면 새 갚기를
--                        막는다)
--   actvtn_inst_key      생성 컬럼. 실패하지 않은 갚기 송금(요청 · 결과 모름 · 반환 보류 · 성공 포함, 실패만
--                        제외)이면 회차 ID, 실패면 NULL. 유일 제약으로 회차 하나에 살아 있는 갚기를 1건으로
--                        막는다: 이미 갚은 회차에는 새 요청부터 들어가지 않아 출금 전에 막히고, 실패한 뒤에는 같은
--                        회차를 다시 갚을 수 있다. 계약 단위 actvtn_rpmt_key는 성공하면 풀리지만 이
--                        키는 성공해도 남는다 (v1.4.1, v1.4.2에 옛 cmptn_inst_key에서 이름만
--                        바꿈)
--   inst_lck_flag        생성 컬럼. 실패하지 않은 갚기(요청 · 결과 모름 · 반환 보류 · 성공)면 1. 복합
--                        FK로 회차의 vld_flag = 1을 잡아, 대체된 회차(SUPERSEDED)에는 들어가지
--                        않고 갚기가 살아 있는 동안 회차를 대체하지 못하게 한다. 실패로 확정되면 NULL이 되어
--                        풀린다 (v1.4.2)
--   fail_cd              실패 사유 코드
--   dmnd_dt              요청 시각
--   cmptn_dt             완료 시각
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_rmt_t (
  sn                   BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  dmnd_no              CHAR(36)     NOT NULL                                 COMMENT '요청번호',
  idem_key             CHAR(36)     NOT NULL                                 COMMENT '멱등키',
  ctrt_sn              BIGINT       NOT NULL                                 COMMENT '계약일련번호',
  doc_no               VARCHAR(30)  NOT NULL                                 COMMENT '문서번호',
  prps_cd              VARCHAR(20)  NOT NULL                                 COMMENT '목적코드',
  inst_sn              BIGINT       NULL                                     COMMENT '회차일련번호',
  sndr_mbr_sn          BIGINT       NOT NULL                                 COMMENT '송금인회원일련번호',
  addrse_mbr_sn        BIGINT       NOT NULL                                 COMMENT '수취인회원일련번호',
  sndr_nm              VARCHAR(50)  NOT NULL                                 COMMENT '송금인명',
  addrse_nm            VARCHAR(50)  NOT NULL                                 COMMENT '수취인명',
  tkmny_fntc_utztn_no  CHAR(24)     NOT NULL                                 COMMENT '출금핀테크이용번호',
  dpst_fntc_utztn_no   CHAR(24)     NOT NULL                                 COMMENT '입금핀테크이용번호',
  amt                  BIGINT       NOT NULL                                 COMMENT '금액',
  schdl_cn             JSON         NULL                                     COMMENT '일정내용',
  addrse_nm_idnty_dt   DATETIME(3)  NULL                                     COMMENT '수취인명확인일시',
  stts_cd              VARCHAR(30)  NOT NULL                                 COMMENT '상태코드',
  last_idnty_dt        DATETIME(3)  NULL                                     COMMENT '최종확인일시',
  idnty_cnt            INT          NOT NULL  DEFAULT 0                      COMMENT '확인수',
  actvtn_dtbn_key      BIGINT
      GENERATED ALWAYS AS (CASE WHEN prps_cd = 'DISBURSEMENT' AND stts_cd IN ('REQUESTED','UNKNOWN','RETURN_HELD','SUCCEEDED') THEN ctrt_sn END) STORED
      COMMENT '활성교부키',
  actvtn_rpmt_key      BIGINT
      GENERATED ALWAYS AS (CASE WHEN prps_cd = 'REPAYMENT' AND stts_cd IN ('REQUESTED','UNKNOWN','RETURN_HELD') THEN ctrt_sn END) STORED
      COMMENT '활성상환키',
  actvtn_inst_key      BIGINT
      GENERATED ALWAYS AS (CASE WHEN prps_cd = 'REPAYMENT' AND stts_cd <> 'FAILED' THEN inst_sn END) STORED
      COMMENT '활성회차키',
  inst_lck_flag        TINYINT
      GENERATED ALWAYS AS (CASE WHEN prps_cd = 'REPAYMENT' AND stts_cd <> 'FAILED' THEN 1 END) STORED
      COMMENT '회차잠금플래그',
  fail_cd              VARCHAR(50)  NULL                                     COMMENT '실패코드',
  dmnd_dt              DATETIME(3)  NOT NULL                                 COMMENT '요청일시',
  cmptn_dt             DATETIME(3)  NULL                                     COMMENT '완료일시',
  crt_dt               DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt             DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_rmt_dmnd_no (dmnd_no),
  UNIQUE KEY uk_rmt_sndr_mbr_sn_idem_key (sndr_mbr_sn, idem_key),
  UNIQUE KEY uk_rmt_actvtn_dtbn_key (actvtn_dtbn_key),
  UNIQUE KEY uk_rmt_actvtn_rpmt_key (actvtn_rpmt_key),
  UNIQUE KEY uk_rmt_actvtn_inst_key (actvtn_inst_key),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_rmt_inst_amt FOREIGN KEY (inst_sn, ctrt_sn, amt) REFERENCES tb_rpmt_inst_d (sn, ctrt_sn, clm_amt),
  CONSTRAINT fk_rmt_inst_lck FOREIGN KEY (inst_sn, ctrt_sn, inst_lck_flag) REFERENCES tb_rpmt_inst_d (sn, ctrt_sn, vld_flag),

  -- 규칙 (CHECK)
  CONSTRAINT ck_rmt_amt CHECK (amt > 0),
  CONSTRAINT ck_rmt_inst CHECK ((prps_cd = 'REPAYMENT') = (inst_sn IS NOT NULL)),
  CONSTRAINT ck_rmt_schdl CHECK (prps_cd <> 'DISBURSEMENT' OR (schdl_cn IS NOT NULL AND JSON_TYPE(schdl_cn) = 'ARRAY' AND JSON_LENGTH(schdl_cn) >= 1)),
  CONSTRAINT ck_rmt_stts_cd CHECK (stts_cd IN ('REQUESTED', 'SUCCEEDED', 'FAILED', 'UNKNOWN', 'RETURN_HELD')),
  CONSTRAINT ck_rmt_prps_cd CHECK (prps_cd IN ('DISBURSEMENT', 'REPAYMENT')),

  -- 조회용 인덱스
  KEY ix_rmt_ctrt_sn_prps_cd (ctrt_sn, prps_cd),
  KEY ix_rmt_ctrt_sn_stts_cd (ctrt_sn, stts_cd),
  KEY ix_rmt_stts_cd_dmnd_dt (stts_cd, dmnd_dt)
) ENGINE=InnoDB COMMENT='송금거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_rmt_stp_d · 송금단계상세
--   송금 한 건 아래의 은행 호출 단계 (계획서 transfer_legs, v1.4). 출금 → 입금 순서로 만들고, 입금이 확정
--   거절되면 반환 단계를 더한다. 같은 송금 · 같은 종류 · 같은 차례는 한 줄뿐이라 반환이 두 번 나가지 않는다. 결과를 모르면
--   다시 보내지 않고 조회로 확정한다
--
-- 열 설명
--   rmt_sn                송금
--   stp_type_cd           WITHDRAW (출금이체: 보내는 사람 계좌 → 약정계좌) / DEPOSIT (입금이체:
--                         약정계좌 → 받는 사람 계좌) / RETURN (반환: 입금이 확정 거절됐을 때 보낸
--                         사람에게 돌려주는 입금이체). API 코드 정의 transfer_leg.kind
--   stp_seq               같은 종류 안의 차례 (1부터, 계획서 attempt_no). 반환이 보류된 뒤나 입금을
--                         다시 보내면(v1.4.2) 2, 3으로 늘고 그때마다 새 은행 거래번호를 쓴다
--   bank_dlng_id          은행 거래번호 (금결원 bank_tran_id AN(20): 이용기관코드 10자 + U +
--                         일련번호 9자리). 단계마다 하나. 오픈뱅킹 접수
--                         대장(openbank_db.tb_opbk_dlng_t)과 은행 원장을 잇는 유일한 고리이고,
--                         영수증 · 거래 내역 증명서의 출금 · 입금 거래번호가 된다
--   fntc_utztn_no         이 단계가 부르는 핀테크이용번호. 출금은 보내는 사람, 입금은 받는 사람, 반환은 보낼 때의
--                         보낸 사람 주계좌(주계좌가 바뀌었으면 바뀐 계좌)
--   amt                   금액 (원). 결과 조회에 원거래 금액으로 넣는다
--   stts_cd               REQUESTED (보내기 전에 먼저 커밋) / SUCCEEDED / REJECTED (확정
--                         거절) / UNKNOWN (결과 모름: 다시 보내지 않고 1분 조회로 확정)
--   dmnd_dt               요청 시각. 결과 조회의 원거래일은 이 값의 한국 날짜
--   cmptn_dt              은행 거래 시각. 성공(SUCCEEDED)이면 반드시 있고 아니면 비운다 (v1.4.1).
--                         1분 조회로 확정했으면 결과 조회 응답의 시각 (가안: 응답 칸 이름은 테스트베드에서 확인)
--   actvtn_dpst_gvbk_key  생성 컬럼. 거절로 끝나지 않은 입금 · 반환 단계(요청 · 결과 모름 · 성공)이면 송금
--                         ID, 아니면 NULL. 송금 하나에 살아 있는 입금 · 반환은 합쳐서 하나다: 입금을 다시
--                         보내거나 반환하려면 앞 단계가 REJECTED로 끝나야 하고, 입금이 결과 모름인 동안
--                         반환을 넣거나 반환이 성공한 뒤 입금을 넣지 못한다(같은 송금에 입금과 반환이 둘 다
--                         성공하는 일을 막음). 출금은 빠진다 (v1.4.2, 입금 키 · 반환 키를 하나로 합침)
--   optr_noti_dt          30분째 결과를 모를 때 운영자에게 알람을 보낸 시각. 같은 알람이 두 번 나가지 않게 한다
--                         (가안, 계획서 alarmed_at)
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_rmt_stp_d (
  sn                    BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  rmt_sn                BIGINT       NOT NULL                                 COMMENT '송금일련번호',
  stp_type_cd           VARCHAR(20)  NOT NULL                                 COMMENT '단계유형코드',
  stp_seq               SMALLINT     NOT NULL  DEFAULT 1                      COMMENT '단계순서',
  bank_dlng_id          CHAR(20)     NOT NULL                                 COMMENT '은행거래아이디',
  fntc_utztn_no         CHAR(24)     NOT NULL                                 COMMENT '핀테크이용번호',
  amt                   BIGINT       NOT NULL                                 COMMENT '금액',
  stts_cd               VARCHAR(20)  NOT NULL  DEFAULT 'REQUESTED'            COMMENT '상태코드',
  dmnd_dt               DATETIME(3)  NOT NULL                                 COMMENT '요청일시',
  cmptn_dt              DATETIME(3)  NULL                                     COMMENT '완료일시',
  actvtn_dpst_gvbk_key  BIGINT
      GENERATED ALWAYS AS (CASE WHEN stp_type_cd IN ('DEPOSIT', 'RETURN') AND stts_cd <> 'REJECTED' THEN rmt_sn END) STORED
      COMMENT '활성입금반환키',
  optr_noti_dt          DATETIME(3)  NULL                                     COMMENT '운영자알림일시',
  crt_dt                DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt              DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_rmt_stp_bank_dlng_id (bank_dlng_id),
  UNIQUE KEY uk_rmt_stp_rmt_type_seq (rmt_sn, stp_type_cd, stp_seq),
  UNIQUE KEY uk_rmt_stp_actvtn_dpst_gvbk_key (actvtn_dpst_gvbk_key),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_rmt_stp_rmt_sn FOREIGN KEY (rmt_sn) REFERENCES tb_rmt_t (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_rmt_stp_type_cd CHECK (stp_type_cd IN ('WITHDRAW', 'DEPOSIT', 'RETURN')),
  CONSTRAINT ck_rmt_stp_stts_cd CHECK (stts_cd IN ('REQUESTED', 'SUCCEEDED', 'REJECTED', 'UNKNOWN')),
  CONSTRAINT ck_rmt_stp_seq CHECK (stp_seq >= 1),
  CONSTRAINT ck_rmt_stp_amt CHECK (amt > 0),
  CONSTRAINT ck_rmt_stp_cmptn CHECK ((stts_cd = 'SUCCEEDED') = (cmptn_dt IS NOT NULL)),

  -- 조회용 인덱스
  KEY ix_rmt_stp_stts_cd_dmnd_dt (stts_cd, dmnd_dt)
) ENGINE=InnoDB COMMENT='송금단계상세';

-- -----------------------------------------------------------------------------------------------------
-- tb_dly_dmgs_ocrn_t · 지연손해금발생거래
--   일자별 지연손해금 (2차 개발). 하루에 한 번만 쌓이도록 유일성을 건다
--
-- 열 설명
--   inst_sn   연체된 회차
--   ocrn_ymd  발생 일자
--   crtr_amt  계산 기준이 된 미납 원금
--   anl_rt    적용한 연 지연이율 (%). 약정 지연이율도 최고이자율을 넘을 수 없어 CHECK로 막는다
--   amt       그날 발생한 지연손해금 (원)
--   pay_amt   갚은 금액
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_dly_dmgs_ocrn_t (
  sn        BIGINT        NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  inst_sn   BIGINT        NOT NULL                                 COMMENT '회차일련번호',
  ocrn_ymd  DATE          NOT NULL                                 COMMENT '발생일자',
  crtr_amt  BIGINT        NOT NULL                                 COMMENT '기준금액',
  anl_rt    DECIMAL(5,2)  NOT NULL                                 COMMENT '연간비율',
  amt       BIGINT        NOT NULL                                 COMMENT '금액',
  pay_amt   BIGINT        NOT NULL  DEFAULT 0                      COMMENT '납부금액',
  crt_dt    DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt  DATETIME(3)   NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_dly_dmgs_ocrn_inst_sn_ocrn_ymd (inst_sn, ocrn_ymd),

  -- 참조 (같은 스키마 안의 FK)
  CONSTRAINT fk_dly_dmgs_ocrn_inst_sn FOREIGN KEY (inst_sn) REFERENCES tb_rpmt_inst_d (sn),

  -- 규칙 (CHECK)
  CONSTRAINT ck_dly_dmgs_ocrn_rt CHECK (anl_rt >= 0 AND anl_rt <= 20.00),
  CONSTRAINT ck_dly_dmgs_ocrn_amt CHECK (crtr_amt >= 0 AND amt >= 0 AND pay_amt BETWEEN 0 AND amt)
) ENGINE=InnoDB COMMENT='지연손해금발생거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_chck_noti_dmnd_t · 점검알림요청거래
--   은행 점검 끝 알림 요청 (API-TR-07, F-TR-08 · 10, v1.3.1). 점검이 끝나면 WAITING 건에 알림
--   이벤트를 보내고 SENT로 바꾼다
--
-- 열 설명
--   sn        점검 알림 요청 ID (API-TR-07 alertId)
--   mbr_sn    알림을 받을 회원 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   bank_cd   점검 중인 은행 코드 (숫자 3자리 글자, 금결원 bank_code_std. v1.4: 정수에서 바꿈)
--   ctrt_sn   보내려던 송금의 계약. 알림을 누르면 이 계약으로 돌아간다 [→ contract_db.tb_ctrt_m.sn,
--             다른 서비스라 값만 저장]
--   stts_cd   WAITING (점검 끝나기를 기다림) / SENT (점검이 끝나 알림을 보냄) / CANCELLED
--   sndng_dt  알림을 보낸 시각. SENT일 때만
--   opn_key   생성 컬럼. 기다리는 요청이면 회원 ID. 은행 코드와 묶어 회원 · 은행당 기다리는 요청은 1건
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_chck_noti_dmnd_t (
  sn        BIGINT       NOT NULL  AUTO_INCREMENT                 COMMENT '일련번호',
  mbr_sn    BIGINT       NOT NULL                                 COMMENT '회원일련번호',
  bank_cd   CHAR(3)      NOT NULL                                 COMMENT '은행코드',
  ctrt_sn   BIGINT       NOT NULL                                 COMMENT '계약일련번호',
  stts_cd   VARCHAR(20)  NOT NULL  DEFAULT 'WAITING'              COMMENT '상태코드',
  sndng_dt  DATETIME(3)  NULL                                     COMMENT '발송일시',
  opn_key   BIGINT
      GENERATED ALWAYS AS (CASE WHEN stts_cd = 'WAITING' THEN mbr_sn END) STORED
      COMMENT '개방키',
  crt_dt    DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt  DATETIME(3)  NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (sn),
  UNIQUE KEY uk_chck_noti_dmnd_opn_key_bank_cd (opn_key, bank_cd),

  -- 규칙 (CHECK)
  CONSTRAINT ck_chck_noti_dmnd_stts_cd CHECK (stts_cd IN ('WAITING', 'SENT', 'CANCELLED')),
  CONSTRAINT ck_chck_noti_dmnd_bank_cd CHECK (bank_cd REGEXP '^[0-9]{3}$'),
  CONSTRAINT ck_chck_noti_dmnd_sndng CHECK ((stts_cd = 'SENT') = (sndng_dt IS NOT NULL)),

  -- 조회용 인덱스
  KEY ix_chck_noti_dmnd_bank_cd_stts_cd (bank_cd, stts_cd)
) ENGINE=InnoDB COMMENT='점검알림요청거래';

-- -----------------------------------------------------------------------------------------------------
-- tb_opbk_user_tkn_m · 오픈뱅킹사용자토큰기본
--   회원과 오픈뱅킹 사용자일련번호의 연결, 그리고 사용자 토큰 (계획서 openbanking_user_tokens, v1.4).
--   이용기관 쪽 토큰은 모두 trade에 둔다. 같은 회원의 동시 갱신은 이 줄을 잠가 막는다. 인가 요청의 state는 표가 아니라
--   Valkey에 둔다(10분)
--
-- 열 설명
--   mbr_sn         회원. 회원당 한 줄 [→ user_db.tb_mbr_m.sn, 다른 서비스라 값만 저장]
--   opbk_user_no   금결원 사용자일련번호 (user_seq_no AN(10)). 1단계부터 등록 계좌 조회(user/me)에
--                  쓴다
--   acs_tkn_enc    사용자 접근 토큰. 토큰을 켜는 단계(계획서 P6)부터 채우고 그 전에는 비운다 [암호화해 저장]
--   updt_tkn_enc   갱신 토큰(refresh). 갱신하면 새 것으로 바꾼다 [암호화해 저장]
--   scp_cn         토큰 범위 (예: login inquiry transfer)
--   acs_expry_dt   접근 토큰 만료 시각 (발급 + 90일)
--   updt_expry_dt  갱신 토큰 만료 시각
--   stts_cd        LINKED (사용자일련번호만 연결, 토큰 없음) / ACTIVE (토큰 있음) /
--                  REAUTH_REQUIRED (갱신 실패 · 동의 만료, 다시 동의하면 ACTIVE). 가안: 이름은
--                  계획서 표시 그대로
-- -----------------------------------------------------------------------------------------------------
CREATE TABLE tb_opbk_user_tkn_m (
  mbr_sn         BIGINT           NOT NULL                                 COMMENT '회원일련번호',
  opbk_user_no   VARCHAR(10)      NOT NULL                                 COMMENT '오픈뱅킹사용자번호',
  acs_tkn_enc    VARBINARY(2048)  NULL                                     COMMENT '접근토큰암호문',
  updt_tkn_enc   VARBINARY(2048)  NULL                                     COMMENT '갱신토큰암호문',
  scp_cn         VARCHAR(64)      NULL                                     COMMENT '범위내용',
  acs_expry_dt   DATETIME(3)      NULL                                     COMMENT '접근만료일시',
  updt_expry_dt  DATETIME(3)      NULL                                     COMMENT '갱신만료일시',
  stts_cd        VARCHAR(20)      NOT NULL  DEFAULT 'LINKED'               COMMENT '상태코드',
  crt_dt         DATETIME(3)      NOT NULL  DEFAULT CURRENT_TIMESTAMP(3)   COMMENT '생성일시',
  mdfcn_dt       DATETIME(3)      NOT NULL  DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
      COMMENT '수정일시',

  -- 키
  PRIMARY KEY (mbr_sn),
  UNIQUE KEY uk_opbk_user_tkn_opbk_user_no (opbk_user_no),

  -- 규칙 (CHECK)
  CONSTRAINT ck_opbk_user_tkn_stts_cd CHECK (stts_cd IN ('LINKED', 'ACTIVE', 'REAUTH_REQUIRED'))
) ENGINE=InnoDB COMMENT='오픈뱅킹사용자토큰기본';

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
