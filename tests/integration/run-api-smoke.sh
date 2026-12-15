#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${TARGET_BASE_URL:-}"
if [ -z "$BASE_URL" ]; then
  echo "ERROR: TARGET_BASE_URL(또는 Repository Variable DEV_API_BASE_URL)이 비어 있습니다." >&2
  exit 1
fi

BASE_URL="${BASE_URL%/}"
echo "==> API 통합 스모크 대상: ${BASE_URL}"

echo "==> [공통] Gateway /actuator/health 확인"
HEALTH_CODE="$(curl -sS -o /tmp/health.json -w '%{http_code}' --max-time 10 "${BASE_URL}/actuator/health" || echo "000")"
if [ "$HEALTH_CODE" != "200" ]; then
  echo "ERROR: Gateway health check 실패 (HTTP ${HEALTH_CODE})" >&2
  cat /tmp/health.json 2>/dev/null || true
  exit 1
fi
echo "Gateway Health OK (HTTP 200)"

SCENARIO_DIR="$(cd "$(dirname "$0")/scenarios" && pwd)"
shopt -s nullglob
SCENARIOS=("${SCENARIO_DIR}"/*.sh)
shopt -u nullglob

if [ "${#SCENARIOS[@]}" -eq 0 ]; then
  echo "::notice::등록된 활성 API 시나리오(*.sh)가 없어 Gateway 헬스 체크만 완료했습니다."
  echo "서비스 API가 완성되면 tests/integration/scenarios/에 .sh 파일을 추가해 확장하세요."
  exit 0
fi

for script in "${SCENARIOS[@]}"; do
  echo "==> 시나리오 실행: $(basename "$script")"
  BASE_URL="${BASE_URL}" bash "$script"
done

echo "==> 모든 API 통합 스모크 시나리오 통과 (${#SCENARIOS[@]}건)"
