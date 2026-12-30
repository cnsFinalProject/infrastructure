#!/usr/bin/env bash
# [1단계 활성 시나리오] Gateway -> 백엔드 헬스 라우팅 · 공개 API · 인증 차단 · (선택) 로그인 스모크
set -euo pipefail

BASE_URL="${BASE_URL:?BASE_URL is required}"
BASE_URL="${BASE_URL%/}"

resp_file=""
login_file=""
auth_cfg=""
cleanup() {
  rm -f -- "${resp_file:-}" "${login_file:-}" "${auth_cfg:-}"
}
trap cleanup EXIT

echo "  [1] Gateway 경유 백엔드 6개 서비스 헬스체크 (기대: HTTP 200, status=UP)"
for svc in user trade contract document admin notification; do
  resp_file="$(mktemp)"
  code="$(curl -sS -o "$resp_file" -w '%{http_code}' --max-time 10 "${BASE_URL}/health/${svc}")" || code="000"
  if [[ "$code" != "200" ]]; then
    echo "FAIL: /health/${svc} 응답 HTTP ${code} (기대: 200)" >&2
    exit 1
  fi
  if ! jq -e 'type == "object" and .status == "UP"' "$resp_file" >/dev/null 2>&1; then
    echo "FAIL: /health/${svc} 최상위 status가 UP이 아닙니다." >&2
    exit 1
  fi
  rm -f -- "$resp_file"
  resp_file=""
  echo "    - /health/${svc}: OK (200 UP)"
done

echo "  [2] 공개 API 조회 확인: GET /api/v1/terms (기대: 200)"
code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 "${BASE_URL}/api/v1/terms")" || code="000"
[[ "$code" == "200" ]] || { echo "FAIL: GET /api/v1/terms 응답 HTTP ${code} (기대: 200)" >&2; exit 1; }

echo "  [3] 미인증 보호 API 차단 확인: GET /api/v1/me (기대: 401)"
code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 "${BASE_URL}/api/v1/me")" || code="000"
[[ "$code" == "401" ]] || { echo "FAIL: 미인증 GET /api/v1/me 응답 HTTP ${code} (기대: 401)" >&2; exit 1; }

echo "  [4] 변조 JWT 토큰 차단 확인: GET /api/v1/me (기대: 401)"
code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 \
  -H "Authorization: Bearer invalid.token.value" \
  "${BASE_URL}/api/v1/me")" || code="000"
[[ "$code" == "401" ]] || { echo "FAIL: 변조 토큰 GET /api/v1/me 응답 HTTP ${code} (기대: 401)" >&2; exit 1; }

if [[ -n "${CI_TEST_LOGIN_ID:-}" || -n "${CI_TEST_LOGIN_PASSWORD:-}" ]]; then
  if [[ -z "${CI_TEST_LOGIN_ID:-}" || -z "${CI_TEST_LOGIN_PASSWORD:-}" ]]; then
    echo "FAIL: CI_TEST_LOGIN_ID와 CI_TEST_LOGIN_PASSWORD는 둘 다 설정하거나 둘 다 비워야 합니다." >&2
    exit 1
  fi
  echo "  [5] 테스트 계정 로그인 및 보호 API 호출 확인: POST /api/v1/auth/login -> GET /api/v1/me"
  login_file="$(mktemp)"
  chmod 600 "$login_file"
  code="$(jq -n '{loginId: env.CI_TEST_LOGIN_ID, password: env.CI_TEST_LOGIN_PASSWORD}' | \
    curl -sS -o "$login_file" -w '%{http_code}' --max-time 10 \
      -X POST "${BASE_URL}/api/v1/auth/login" \
      -H "Content-Type: application/json" \
      --data-binary @-)" || code="000"
  if [[ "$code" != "200" ]]; then
    echo "FAIL: POST /api/v1/auth/login 응답 HTTP ${code} (기대: 200)" >&2
    exit 1
  fi
  token="$(jq -r '((.data? // .) | .accessToken? // empty) | select(type == "string")' "$login_file")"
  rm -f -- "$login_file"
  login_file=""
  [[ -n "$token" ]] || { echo "FAIL: 로그인 응답에서 유효한 문자열 accessToken을 추출하지 못했습니다." >&2; exit 1; }
  if [[ ! "$token" =~ ^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$ ]]; then
    echo "FAIL: 로그인 응답의 accessToken이 유효한 JWT 형식이 아닙니다." >&2
    exit 1
  fi
  echo "::add-mask::${token}"

  auth_cfg="$(mktemp)"
  chmod 600 "$auth_cfg"
  printf 'header = "Authorization: Bearer %s"\n' "$token" > "$auth_cfg"
  code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 -K "$auth_cfg" "${BASE_URL}/api/v1/me")" || code="000"
  rm -f -- "$auth_cfg"
  auth_cfg=""
  [[ "$code" == "200" ]] || { echo "FAIL: 인증 GET /api/v1/me 응답 HTTP ${code} (기대: 200)" >&2; exit 1; }
else
  echo "::notice::CI_TEST_LOGIN_ID/CI_TEST_LOGIN_PASSWORD 미설정으로 [5] 로그인 스모크는 건너뛰었습니다."
fi

echo "  -> Gateway-User 스모크 통과"
