#!/bin/bash
# 서비스마다 계정 하나, 자기 스키마만 읽고 쓴다(DDL 권한 없음). 로컬 개발용
# DB_ACCOUNTS="계정:스키마 계정:스키마:mig ..." (compose에서 DB 서버마다 다르게 준다)
# 끝에 :mig를 붙이면 그 스키마의 표를 만들고 고칠 수 있다(Flyway 전용. 서비스가 켜질 때 마이그레이션을 이 계정으로 돌린다)
# DB_ADMIN="계정" 을 주면 그 계정에 이 서버 스키마 전부의 모든 권한(DDL 포함, 권한 넘기기는 제외)을 준다. DB 담당이 사람 손으로 쓰는 관리 계정이고 앱은 쓰지 않는다
set -euo pipefail

: "${DB_ACCOUNTS:?DB_ACCOUNTS가 비었다}"
: "${APP_DB_PASSWORD:?APP_DB_PASSWORD가 비었다}"
password=${APP_DB_PASSWORD//\\/\\\\}
password=${password//\'/\'\'}
export MYSQL_PWD="${MARIADB_ROOT_PASSWORD:?MARIADB_ROOT_PASSWORD가 비었다}"

read -ra pairs <<<"$DB_ACCOUNTS"
schemas=()
for pair in "${pairs[@]}"; do
  IFS=: read -r acct schema mode <<<"$pair"
  schemas+=("$schema")
  if [[ ! $acct =~ ^[a-z0-9_]+$ || ! $schema =~ ^[a-z0-9_]+$ ]]; then
    echo "잘못된 계정 · 스키마: $pair" >&2
    exit 1
  fi
  case "${mode:-rw}:$schema" in
    mig:*) grants="GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, DROP, INDEX, REFERENCES ON \`${schema}\`.* TO '${acct}'@'%';" ;;
    # 모의 은행: 원장(tb_gnlgr_artcl_t)은 넣기만 한다. 고치거나 지우지 못하고, 계좌 · 처리 기록도 지우지 못한다
    # 표는 나중에 Flyway가 만든다. MariaDB는 없는 표에 권한을 줄 때 CREATE가 같이 있어야 받아 주므로, 같이 준 뒤 CREATE만 바로 거둔다(UPDATE만 남는다)
    # Flyway 실행 전이므로 아직 없는 운영자 표에 CREATE를 임시 부여한 뒤 바로 회수한다.
    rw:admin_db) grants="GRANT SELECT, INSERT ON admin_db.* TO '${acct}'@'%';
GRANT UPDATE, DELETE, CREATE ON admin_db.tb_optr_m TO '${acct}'@'%';
REVOKE CREATE ON admin_db.tb_optr_m FROM '${acct}'@'%';" ;;
    rw:mockbank_*) grants="GRANT SELECT, INSERT ON \`${schema}\`.* TO '${acct}'@'%';
GRANT UPDATE, CREATE ON \`${schema}\`.tb_bacnt_m TO '${acct}'@'%';
REVOKE CREATE ON \`${schema}\`.tb_bacnt_m FROM '${acct}'@'%';
GRANT UPDATE, CREATE ON \`${schema}\`.tb_dlng_t TO '${acct}'@'%';
REVOKE CREATE ON \`${schema}\`.tb_dlng_t FROM '${acct}'@'%';" ;;
    rw:*) grants="GRANT SELECT, INSERT, UPDATE, DELETE ON \`${schema}\`.* TO '${acct}'@'%';" ;;
    *)
      echo "알 수 없는 권한 '${mode}': $pair (rw, mig)" >&2
      exit 1
      ;;
  esac
  mariadb --protocol=socket -uroot <<SQL
CREATE USER IF NOT EXISTS '${acct}'@'%' IDENTIFIED BY '${password}';
${grants}
SQL
done

if [[ -n "${DB_ADMIN:-}" ]]; then
  if [[ ! $DB_ADMIN =~ ^[a-z0-9_]+$ ]]; then
    echo "잘못된 관리 계정: $DB_ADMIN" >&2
    exit 1
  fi
  grants=""
  for schema in $(printf '%s\n' "${schemas[@]}" | sort -u); do
    grants+="GRANT ALL PRIVILEGES ON \`${schema}\`.* TO '${DB_ADMIN}'@'%';"$'\n'
  done
  mariadb --protocol=socket -uroot <<SQL
CREATE USER IF NOT EXISTS '${DB_ADMIN}'@'%' IDENTIFIED BY '${password}';
${grants}
SQL
fi
