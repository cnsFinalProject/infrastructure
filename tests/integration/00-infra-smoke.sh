#!/usr/bin/env bash
set -euo pipefail

COMPOSE_CMD=(docker compose --env-file local/.env -f local/compose.yaml)

# 서비스 Flyway가 쓸 빈 스키마와 계정을 확인한다: 스키마는 있고 표는 없다, _mig는 표를 만들 수 있다, _app은 접속되고 표는 못 만든다
# 인자는 계정 앞부분(user → user_db). 스키마 이름이 다르면 계정=스키마로 준다(bank_a=mockbank_a_db)
check_flyway_db() {
  local svc=$1; shift
  local cid
  cid="$("${COMPOSE_CMD[@]}" ps -q "$svc")"
  for i in $(seq 1 30); do
    [ "$(docker inspect -f '{{.State.Health.Status}}' "$cid")" = "healthy" ] && break
    if [ "$i" -eq 30 ]; then
      echo "ERROR: $svc 기동 시간 초과" >&2
      exit 1
    fi
    sleep 2
  done
  for s in "$@"; do
    local db="${s#*=}"
    s="${s%%=*}"
    [ "$db" = "$s" ] && db="${s}_db"
    local found
    found="$("${COMPOSE_CMD[@]}" exec -T "$svc" sh -c "MYSQL_PWD=\"\$MARIADB_ROOT_PASSWORD\" mariadb -uroot -N -e \"SELECT (SELECT COUNT(*) FROM information_schema.schemata WHERE schema_name='$db'), (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='$db')\"" | tr -d '\r')"
    if [ "$found" != "1	0" ]; then
      echo "ERROR: $svc $db 스키마가 없거나 비어 있지 않다 (스키마 수 · 표 수: $found)" >&2
      exit 1
    fi
    if ! "${COMPOSE_CMD[@]}" exec -T "$svc" sh -c "MYSQL_PWD=\"\$APP_DB_PASSWORD\" mariadb -u${s}_mig -e 'CREATE TABLE $db.ci_smoke (id INT); DROP TABLE $db.ci_smoke;'" >/dev/null; then
      echo "ERROR: ${s}_mig가 $db에 표를 만들지 못한다" >&2
      exit 1
    fi
    if ! "${COMPOSE_CMD[@]}" exec -T "$svc" sh -c "MYSQL_PWD=\"\$APP_DB_PASSWORD\" mariadb -u${s}_app $db -e 'SELECT 1;'" >/dev/null; then
      echo "ERROR: ${s}_app으로 $db에 접속하지 못한다" >&2
      exit 1
    fi
    # 권한 부족(1142)으로 거절돼야 한다. 계정이 없거나(1045) 다른 이유로 실패하면 통과시키지 않는다
    local out
    out="$("${COMPOSE_CMD[@]}" exec -T "$svc" sh -c "MYSQL_PWD=\"\$APP_DB_PASSWORD\" mariadb -u${s}_app -e 'CREATE TABLE $db.ci_smoke (id INT);'" 2>&1 || true)"
    if ! printf '%s' "$out" | grep -q 'ERROR 1142'; then
      echo "ERROR: ${s}_app의 표 만들기가 권한 부족(1142)으로 거절되지 않았다: $out" >&2
      exit 1
    fi
  done
  echo "$svc OK ($*)"
}

echo "==> [1/5] 앱 MariaDB: 빈 스키마 · _mig 표 만들기 · _app 표 만들기 거부"
check_flyway_db mariadb user contract document trade notification admin

echo "==> [2/5] 모의 오픈뱅킹 MariaDB: 같은 확인"
check_flyway_db mariadb-openbank openbank

echo "==> [3/5] 모의 은행 MariaDB: 같은 확인 (은행 둘)"
check_flyway_db mariadb-bank bank_a=mockbank_a_db bank_b=mockbank_b_db
# 은행 앱 계정은 계좌 · 처리 기록 표에 UPDATE만 있다. 초기화 때 잠깐 준 CREATE가 남아 있으면 Flyway보다 먼저 그 이름으로 표를 만들 수 있다
for s in bank_a=mockbank_a_db bank_b=mockbank_b_db; do
  for t in tb_bacnt_m tb_dlng_t; do
    out="$("${COMPOSE_CMD[@]}" exec -T mariadb-bank sh -c "MYSQL_PWD=\"\$APP_DB_PASSWORD\" mariadb -u${s%%=*}_app -e 'CREATE TABLE ${s#*=}.$t (id INT);'" 2>&1 || true)"
    if ! printf '%s' "$out" | grep -q 'ERROR 1142'; then
      echo "ERROR: ${s%%=*}_app이 ${s#*=}.$t 를 만들 수 있다(CREATE가 남음): $out" >&2
      exit 1
    fi
  done
done
echo "mariadb-bank 은행 앱 계정 표 만들기 거부 OK"

echo "==> [4/5] Valkey 준비 및 SET/GET 확인"
for i in $(seq 1 20); do
  if [ "$("${COMPOSE_CMD[@]}" exec -T valkey valkey-cli PING 2>/dev/null | tr -d '\r')" = "PONG" ]; then
    "${COMPOSE_CMD[@]}" exec -T valkey valkey-cli SET ci:smoke ok EX 30 >/dev/null
    VAL="$("${COMPOSE_CMD[@]}" exec -T valkey valkey-cli GET ci:smoke | tr -d '\r')"
    if [ "$VAL" = "ok" ]; then
      echo "Valkey OK"
      break
    fi
  fi
  if [ "$i" -eq 20 ]; then
    echo "ERROR: Valkey 기동 또는 읽기/쓰기 실패" >&2
    exit 1
  fi
  sleep 2
done

echo "==> [5/5] Kafka 브로커 메타데이터 응답 확인"
for i in $(seq 1 30); do
  if "${COMPOSE_CMD[@]}" exec -T broker /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --list >/dev/null 2>&1; then
    echo "Kafka OK"
    break
  fi
  if [ "$i" -eq 30 ]; then
    echo "ERROR: Kafka 브로커 응답 시간 초과" >&2
    exit 1
  fi
  sleep 2
done

echo "==> 0단계 공통 인프라 스모크 통과"
