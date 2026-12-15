#!/usr/bin/env bash
set -euo pipefail

COMPOSE_CMD=(docker compose --env-file local/.env -f local/compose.yaml)

echo "==> [1/3] MariaDB 준비 및 쿼리 확인"
for i in $(seq 1 30); do
  if "${COMPOSE_CMD[@]}" exec -T mariadb sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -e "SELECT 1;"' >/dev/null 2>&1; then
    echo "MariaDB OK"
    break
  fi
  if [ "$i" -eq 30 ]; then
    echo "ERROR: MariaDB 기동 시간 초과" >&2
    exit 1
  fi
  sleep 2
done

echo "==> [2/3] Valkey 준비 및 SET/GET 확인"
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

echo "==> [3/3] Kafka 브로커 메타데이터 응답 확인"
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
