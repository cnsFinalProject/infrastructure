# 통합 스모크 테스트

공통 실행 환경과 서비스 API가 준비되면 실제 연결을 확인하는 통합 스모크 테스트를 이 경로에서 관리한다.

## 구성

- `validate.ps1` · Docker Compose 설정과 `deploy/dev` · `deploy/prod` Kustomize 정적 렌더링 검증 (`infra-ci.yml`)
- `integration/00-infra-smoke.sh` · **0단계** 공통 인프라(MariaDB 11.4 · Valkey 8.1 · Kafka 3.9) 기동 및 기본 응답 검증 (`integration-ci.yml`)
- `integration/run-api-smoke.sh` · **1단계+** Gateway `/actuator/health` 확인 후 `integration/scenarios/*.sh`를 순서대로 자동 실행
- `integration/scenarios/01-gateway-user.sh.template` · Gateway → User 라우팅·인증 스모크 템플릿

공통 인프라 스모크는 관련 파일이 바뀌는 develop 대상 PR과 develop 푸시에서 실행한다.

## 서비스 API 완성 시 확장 방법

1. `integration/scenarios/`에 번호 순서대로 `.sh` 파일을 추가하거나 `.template` 파일의 경로를 실제 API에 맞춘 뒤 `.template` 확장자를 제거한다.
   - 예: `01-gateway-user.sh` → `02-contract-trade.sh` → `03-document-s3.sh`
2. GitHub Repository Variable `DEV_API_BASE_URL`에 개발 Gateway 주소를 등록한다. Argo CD에서 배포 완료를 확인한 다음 Actions에서 `api-smoke` 모드를 수동 실행한다.
3. 실패 시 팀 메신저 알림이 필요하면 Repository Secret `INTEGRATION_WEBHOOK_URL`(Discord/Slack Webhook)을 등록한다.

## 역할 경계

- **자동 CI (`integration-ci.yml`)**: 공통 인프라 기동, 서비스 헬스, 라우팅·인증 차단/허용, 핵심 API 중복 방지 등 반복 가능한 API 스모크
- **수동 앱 E2E**: 카카오 OAuth 실제 로그인, 2인 QR 연결, 차용증 조건 합의·양쪽 서명, WebSocket 실시간 화면 갱신, 모의 송금·상환 전체 흐름 (가상 계좌와 모의 거래만 사용)
