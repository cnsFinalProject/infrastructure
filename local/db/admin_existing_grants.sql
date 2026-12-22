-- 기존 로컬 환경에서만 DB 권한 관리자가 실행. 신규 설치는 90_mariadb_users.sh에서 처리한다.
-- 아래 조회에 위반 행이 있으면 V4 적용을 중지하고 기록 보존 방안을 먼저 협의한다.
-- 적용한 뒤 admin-service를 다시 켠다. 이미 연결돼 있던 세션은 다시 연결할 때까지 옛 권한(감사 로그 수정 · 삭제)을 그대로 쓴다(11.4에서 확인).
SELECT sn, actr_type_cd, act_cd FROM admin_db.tb_adt_log_l
WHERE (actr_type_cd = 'USER' AND actr_sn IS NULL)
   OR (act_cd = 'RETURN_RETRY_REQUESTED' AND (rsn_cn IS NULL OR rsn_cn NOT REGEXP '[^[:space:]]'));
GRANT UPDATE, DELETE ON admin_db.tb_optr_m TO 'admin_app'@'%';
REVOKE UPDATE, DELETE ON admin_db.* FROM 'admin_app'@'%';
SHOW GRANTS FOR 'admin_app'@'%';
