# 로컬 통합 개발

이 폴더에서 `docker compose up -d`로 MariaDB(앱 · 모의 오픈뱅킹 · 모의 은행 3대), ai용 PostgreSQL, Valkey, 단일 Kafka 브로커와 로컬 S3 호환 저장소(Silo)를 실행한다. 종료는 `docker compose down`을 사용한다. Silo(`localhost:9000`, 웹 콘솔 `localhost:9001`, 기본 계정 `minioadmin` / `minioadmin`)는 기동 직후 `silo-init` 컨테이너가 `contracts` · `signatures` 버킷을 만들고 버전 관리를 켠다. 이전 Redis 컨테이너가 포트 6379를 사용 중이면 해당 컨테이너를 멈춘 뒤 Valkey를 실행한다. 기본 프로젝트 이름을 사용하는 경우 `docker stop barobaro-local-redis-1`로 중지할 수 있다.

팀원은 작업하는 서비스만 IntelliJ에서 `local` 프로필로 실행하고, 나머지는 필요한 이미지를 Compose로 실행한다. 로컬 JVM은 MariaDB에 `localhost:3307`로 연결한다. 호스트 포트를 바꾸려면 개인 `.env`에서 `LOCAL_DB_PORT`를 설정한다. Compose 내부에서는 `mariadb:3306`을 사용한다. Valkey는 로컬 JVM에서 `localhost:6379`, Compose 내부에서 `valkey:6379`로 연결한다.

로컬 DB 비밀번호는 Compose와 각 서비스 `application-local.yaml`의 기본값 `local`로 맞춰 두었다. DB 포트가 `127.0.0.1`에만 열리므로 바꾸지 않아도 된다. 포트나 비밀번호를 바꿀 때만 `cp .env.example .env`로 개인 `.env`를 만든다. 비밀번호를 바꾸면 서비스 실행 환경(IntelliJ 실행 설정의 환경 변수)에도 같은 `LOCAL_DB_PASSWORD`를 준다. `dev-up.sh`는 `.env` 값을 서비스에 넘긴다. DB 계정은 볼륨이 비어 있을 때 한 번만 만들어지므로 이미 만든 DB의 비밀번호는 바뀌지 않는다(아래 'DB 계정이 바뀌었을 때').

## 서비스 포트

실행 방법은 [최상단 README](../README.md#로컬-실행). JDK 21 필요, 로그는 `logs/<이름>.log`.

| 이름 | 앱 포트 | 디버그 포트 |
|---|---|---|
| user | 8089 | 5005 |
| contract | 8082 | 5006 |
| trade | 8083 | 5007 |
| notification | 8084 | 5008 |
| admin | 8085 | 5009 |
| document | 8086 | 5010 |
| open-banking | 8088 | 5011 |
| gateway | 8080 | 5012 |
| bank-a | 8091 | 5013 |
| bank-b | 8092 | 5014 |

`bank-a` · `bank-b`는 저장소 `bank-service` 하나를 프로필만 바꿔(`local,bank-a` · `local,bank-b`) 두 번 띄운 것이다. 빌드는 한 번만 하고, `--skip`에도 이 이름을 쓴다(예: `--skip bank-a,bank-b`).

## 로컬 키 · Secret 설정

로컬 환경의 JWT 키 경로, 내부 통신 토큰(`SERVICE_TOKEN`), 포트원 시크릿(`PORTONE_API_SECRET`), 모의 금융망 키(`MOCK_*`)와 시드 이름(`SEED_NAME_01` ~ `08`)은 `infrastructure/local`을 단일 기준으로 관리한다.

- **변수 이름 · 경로 예시**: [.env.example](.env.example) (Git 추적 대상)
- **실제 로컬 값**: `infrastructure/local/.env` (`.gitignore` 제외 대상, 팀원 PC마다 달라도 됨)
- **JWT PEM 파일 위치**: 저장소 밖 팀원별 로컬 경로(기본 `~/.baroborrow/keys/`)에 보관하고 `.env`에는 파일 경로(`file:...`)만 기록한다.

### 1. 자동 로컬 키 쌍 · 토큰 초기화 (`docker compose up -d`)

팀원은 별도 명령을 외울 필요 없이 평소처럼 `docker compose up -d`(또는 `./dev-up.sh`)만 실행하면 된다.

```bash
docker compose up -d
```

- `compose.yaml`의 1회성 `local-init` 컨테이너가 팀원 홈 디렉터리(`~/.baroborrow/keys/`)와 `infrastructure/local/.env`를 확인해 **없는 항목만 자동으로 생성**하고 종료한다.
  - 회원 키 쌍(`jwt-private.pem` · `jwt-public.pem`)과 관리자 키 쌍(`jwt-admin-private.pem` · `jwt-admin-public.pem`)을 각각 확인한다.
  - 각 키 쌍이 둘 다 있으면 쌍 일치 여부를 확인한 뒤 **패스** (재시작해도 같은 키 쌍 유지)
  - 개인키만 있고 공개키가 없으면 기존 개인키에서 **누락된 공개키만 생성**
  - 개인키가 없으면 RSA 2048 PKCS#8 개인키(`chmod 600`)와 X.509 공개키를 새로 생성하고, 회원 키와 관리자 키가 서로 다른 키 쌍인지 확인한다.
  - `.env`가 없으면 `.env.example`을 복사하고, 비어 있는 `JWT_*` 경로 4개(현재 PC OS 홈 기준 `file:...`)와 `SERVICE_TOKEN` · 모의 금융망 키 4개의 초기값만 채운다.
    - macOS 예: `file:/Users/<계정>/.baroborrow/keys/jwt-public.pem`
    - Windows 예: `file:///C:/Users/<계정>/.baroborrow/keys/jwt-public.pem`
    - `.env`는 Git 제외 파일이라 팀원마다 본인 PC 경로가 기록되며 서로 충돌하지 않는다.
- **시드 이름은 직접 채운다.** `.env`의 `SEED_NAME_01` ~ `SEED_NAME_08`에 본인인증 실명과 글자까지 같게 8칸을 모두 적는다(실명이라 저장소에 올리지 않는다). 빈 칸이 있으면 `dev-up.sh`가 경고하고, DB 표가 비어 있을 때는 `open-banking` · `bank-a` · `bank-b`가 뜨지 않는다. 시드는 표가 비어 있을 때 한 번만 들어가므로 나중에 이름을 고쳐도 이미 들어간 값은 바뀌지 않는다.
- `MOCK_OPENBANKING_ACCOUNT_ENC_KEY` · `MOCK_OPENBANKING_ACCOUNT_HASH_KEY`는 시드가 들어간 뒤에 바꾸거나 잃어버리면 저장된 등록 계좌번호를 풀거나 찾지 못한다. `--force`도 이 키는 바꾸지 않는다. `.env`를 지웠다면 모의 오픈뱅킹 DB도 다시 만든다.
- 키 두 쌍을 강제로 새로 교체하고 싶을 때만 `./init-local-keys.sh --force`를 실행한다.
- Gateway에 커밋되어 있던 기존 `src/main/resources/local/jwt-public.pem`은 테스트에서 사용하지 않았고(`TestTokens`가 런타임 키 생성), 로컬 키 기준을 `infrastructure/local/.env` 하나로 통일하기 위해 제거했다.

### 2. 통합 실행(`dev-up.sh`)의 사전 검증과 서비스별 주입

```bash
./dev-up.sh                          # Compose + 전체 서비스 기동
./dev-up.sh --root ../baro_service   # 서비스 저장소 상위 폴더가 다를 때
./dev-up.sh --skip user              # user는 빼고 실행 (IntelliJ에서 user만 따로 실행할 때)
```

- **기동 전 JWT 키 검증**: `user`·`admin`·`gateway`를 띄우기 전에 해당 서비스가 쓰는 `JWT_*_KEY_LOCATION` 누락, 파일 미존재, PEM 형식 오류, 개인키와 공개키 쌍 일치 여부, 그리고 회원 키와 관리자 키가 서로 다른 별개 키 쌍인지를 `openssl`로 검사한다. 문제가 있으면 수정해야 할 `.env` 항목과 해결 명령을 출력하고 즉시 중단한다.
- **서비스별 최소 주입**: `.env` 값을 전역으로 흘리지 않고 서비스 프로세스마다 필요한 변수만 전달한다(회원 개인키는 `user`만, 관리자 개인키는 `admin`만 받도록 분리).

| 환경 변수 | 주입 대상 서비스 | 비고 |
|---|---|---|
| `JWT_PRIVATE_KEY_LOCATION` | `user` | 회원 토큰 RS256 서명용 PKCS#8 개인키 경로 (`file:...`) |
| `JWT_USER_PUBLIC_KEY_LOCATION` | `gateway` | 회원 토큰(`iss=baroborrow-user`) 검증용 X.509 공개키 경로 (`file:...`) |
| `JWT_ADMIN_PRIVATE_KEY_LOCATION` | `admin` | 관리자 토큰 RS256 서명용 PKCS#8 개인키 경로 (`file:...`) |
| `JWT_ADMIN_PUBLIC_KEY_LOCATION` | `gateway` | 관리자 토큰(`iss=baroborrow-admin`) 검증용 X.509 공개키 경로 (`file:...`) |
| `SERVICE_TOKEN` | `user`, `contract`, `trade`, `notification`, `admin`, `document`, `open-banking` | `/internal/**` 호출·검증용 공용 로컬 토큰 (`X-Service-Token`) |
| `PORTONE_API_SECRET`, `PORTONE_STORE_ID` | `user` | `local`·`test` 프로필에서는 쓰이지 않으며, 그 외 프로필로 띄울 때 필요 |
| `MOCK_OPENBANKING_API_KEY` | `open-banking`, `trade`(`OPENBANKING_API_KEY`라는 이름으로) | trade → 모의 오픈뱅킹 호출 키 (`X-API-Key`) |
| `MOCK_BANK_API_KEY` | `open-banking`, `bank-a`, `bank-b` | 모의 오픈뱅킹 → 모의 은행 호출 키 (`X-API-Key`) |
| `MOCK_OPENBANKING_ACCOUNT_ENC_KEY`, `MOCK_OPENBANKING_ACCOUNT_HASH_KEY` | `open-banking` | 등록 계좌번호 암호화 · 지문 키 (base64 32바이트) |
| `SEED_NAME_01` ~ `SEED_NAME_08` | `open-banking`, `bank-a`, `bank-b` | 시드 이름. 세 곳에 같은 값이 들어간다 |
| `OPENBANKING_BASE_URL`, `MOCK_BANK_A_URL`, `MOCK_BANK_B_URL`, `SERVER_PORT` | 각각 `trade`, `open-banking`(2개), `bank-a` · `bank-b` | `.env`에 적지 않는다. `dev-up.sh`가 위 포트 표에 맞춰 준다 |
| `LOCAL_OPENBANK_DB_PORT`, `LOCAL_BANK_DB_PORT` | 각각 `open-banking`, `bank-a` · `bank-b` | Compose DB 포트 변경 시 동기화 |
| `LOCAL_DB_PASSWORD`, `LOCAL_DB_PORT` | 전체 Java 서비스 | Compose DB 비밀번호·포트 변경 시 동기화 |

### 3. IntelliJ에서 특정 서비스만 따로 실행할 때

작업 중인 서비스만 `--skip`으로 빼고 IntelliJ에서 `<서비스> local` 실행 설정으로 띄울 때도 `infrastructure/local/.env`의 같은 값을 사용한다.

- **기본 폴더 배치 자동 로드 (별도 설정 불필요)**
  - `gateway` · `user` · `admin` · `contract` · `trade` · `document` · `notification` 서비스의 `application-local.yaml`은 아래 두 배치의 `.env`를 `spring.config.import`로 자동 로드한다.
    - 같은 상위 폴더 배치: `../infrastructure/local/.env` (예: `workspace/infrastructure` + `workspace/gateway-service`)
    - 하위 서비스 묶음 배치: `../../infrastructure/local/.env` (예: `workspace/infrastructure` + `workspace/baro_service/gateway-service`)
- **경로·초기화 문제가 생길 때 (자주 겪는 2가지 예외)**
  - **1) `docker compose up -d`를 한 번도 실행하지 않고 서비스를 먼저 켠 경우**: `infrastructure/local/.env`가 아직 없어 `JWT_*_KEY_LOCATION` 미설정 오류가 발생한다. `infrastructure/local`에서 `docker compose up -d`(또는 `./init-local-keys.sh`)를 1회 먼저 실행한 뒤 서비스를 다시 켠다.
  - **2) 폴더 배치가 위 2가지와 다른 경우** (예: `~/a/infrastructure`와 `~/b/gateway-service`): 아래 **방법 A(`EnvFile`)**로 `infrastructure/local/.env`를 직접 지정하거나, `./dev-up.sh --root <서비스 상위 폴더>`로 실행한다.

- **방법 A (`EnvFile` 플러그인 사용, 폴더 배치가 다를 때 권장)**
  1. IntelliJ Marketplace에서 `EnvFile` 플러그인 설치
  2. 실행 설정(`user local`, `gateway local` 등) → `EnvFile` 탭 → `Enable EnvFile` 체크 → `+`로 `infrastructure/local/.env` 추가
  3. 서비스 코드에 필요 없는 변수가 있더라도 각 서비스는 자기 설정에 선언된 변수만 읽는다(`PORTONE_API_SECRET`은 `local`·`test` 외 프로필로 띄울 때만 필요).
- **방법 B (플러그인 없이 Run Configuration 환경 변수에 직접 입력)**
  - 실행 설정 → `Environment variables`에 `infrastructure/local/.env`에서 해당 서비스에 필요한 항목만 복사해 넣는다.
    - `user local`: `JWT_PRIVATE_KEY_LOCATION`, `SERVICE_TOKEN` (`local`·`test` 외 프로필 실행 시 `PORTONE_API_SECRET`, `PORTONE_STORE_ID` 추가)
    - `admin local`: `JWT_ADMIN_PRIVATE_KEY_LOCATION`, `SERVICE_TOKEN`
    - `gateway local`: `JWT_USER_PUBLIC_KEY_LOCATION`, `JWT_ADMIN_PUBLIC_KEY_LOCATION`
    - 그 외 내부 HTTP 참여 서비스(`contract` · `trade` · `notification` · `document` · `open-banking`): `SERVICE_TOKEN`
    - `trade local`에 추가: `OPENBANKING_BASE_URL=http://localhost:8088`, `OPENBANKING_API_KEY`(`MOCK_OPENBANKING_API_KEY`와 같은 값)
    - `open-banking local`에 추가: `MOCK_OPENBANKING_*` 3개, `MOCK_BANK_API_KEY`, `MOCK_BANK_A_URL=http://localhost:8091`, `MOCK_BANK_B_URL=http://localhost:8092`, `SEED_NAME_01` ~ `08`
    - bank-service(프로필 `local,bank-a` 또는 `local,bank-b`): `SERVER_PORT`(8091 또는 8092), `MOCK_BANK_API_KEY`, `SEED_NAME_01` ~ `08`
  - 방법 A로 띄울 때도 `.env`에 없는 `OPENBANKING_*` · `MOCK_BANK_A_URL` · `MOCK_BANK_B_URL` · `SERVER_PORT`는 실행 설정에 직접 넣는다.

### 4. 후속 작업 연계 기준 (AWS Dev·Prod 주입)

로컬 환경의 회원·관리자 JWT 키 분리 초기화와 서비스별 최소 주입은 반영되어 있다. AWS Dev·Prod 배포 작업에서 아래 변수명과 담당 서비스 기준으로 이어간다.

| 구분 | 환경 변수명 | 담당 서비스 | 후속 작업 위치 |
|---|---|---|---|
| 회원 JWT 서명 | `JWT_PRIVATE_KEY_LOCATION` | `user-service` | AWS Dev·Prod Secrets Manager + Pod Identity 마운트/주입 |
| 회원 JWT 검증 | `JWT_USER_PUBLIC_KEY_LOCATION` | `gateway-service` | AWS Dev·Prod Secrets Manager / Config 주입 |
| 관리자 JWT 서명 | `JWT_ADMIN_PRIVATE_KEY_LOCATION` | `admin-service` | AWS Dev·Prod Secrets Manager + Pod Identity 마운트/주입 |
| 관리자 JWT 검증 | `JWT_ADMIN_PUBLIC_KEY_LOCATION` | `gateway-service` | AWS Dev·Prod Secrets Manager / Config 주입 |
| 내부 HTTP 서비스 토큰 | `SERVICE_TOKEN` | 내부 호출 참여 전체 (`user`, `contract`, `trade`, `notification`, `admin`, `document`, `open-banking`, `ai`) | AWS Dev·Prod 공통 Secret 주입 (환경별 별도 값) |
| 포트원 V2 시크릿 | `PORTONE_API_SECRET`, `PORTONE_STORE_ID` | `user-service` | AWS Dev·Prod `user-service` 전용 Secret 주입 |

## DB 스키마 (DDL v1.4.2)

MariaDB는 설계와 같게 3대로 띄우고, ai 서비스는 PostgreSQL을 따로 쓴다. 처음 켤 때 계정이 만들어진다. MariaDB 3대는 빈 스키마만 만들고([db/init/](db/init/)의 `00_*.sql`), 표는 서비스가 켜질 때 그 서비스 저장소의 Flyway 파일(`src/main/resources/db/migration`)이 만든다. 모의 은행은 bank-service를 은행마다 하나씩(프로필 `bank-a` · `bank-b`) 띄운다. ai DB는 지금처럼 [db/ddl/](db/ddl/)의 DDL이 처음 켤 때 표까지 만든다.

| DB 서버 | Compose 서비스 | 로컬 주소 | 스키마 | 관리 계정 |
|---|---|---|---|---|
| 앱 | `mariadb` | `localhost:3307` | `user_db` `contract_db` `document_db` `trade_db` `notification_db` `admin_db` | `app_adm` |
| 모의 오픈뱅킹 | `mariadb-openbank` | `localhost:3316` | `openbank_db` | `openbank_adm` |
| 모의 은행 | `mariadb-bank` | `localhost:3326` | `mockbank_a_db` `mockbank_b_db` | `bank_adm` |
| ai (PostgreSQL 17) | `postgres-ai` | `localhost:5433` | `ai_db` (`public` 스키마) | `ai_adm` |

계정 이름 끝이 역할을 나타낸다. 비밀번호는 모두 `LOCAL_DB_PASSWORD`(기본값 `local`)다. 로컬에서만 쓰고 포트도 `127.0.0.1`에만 열리므로 값 하나로 맞췄다. dev · prod 계정과 비밀번호는 배포 Secret에서 따로 관리한다.

| 끝 | 역할 | 계정 | 할 수 있는 것 |
|---|---|---|---|
| `_app` | 서비스가 접속하는 계정 | `user_app` `contract_app` `document_app` `trade_app` `notification_app` `admin_app` `openbank_app` `bank_a_app` `bank_b_app` `ai_app` | 자기 스키마의 데이터만 읽고 쓴다. 테이블을 만들거나 고치지 못한다 |
| `_mig` | Flyway 마이그레이션 계정 | `user_mig` `contract_mig` `document_mig` `trade_mig` `notification_mig` `admin_mig` `openbank_mig` `bank_a_mig` `bank_b_mig` | 자기 스키마의 표를 만들고 고칠 수 있다(데이터 읽고 쓰기 포함). 서비스는 켜질 때 이 계정으로 Flyway를 돌린다(서비스 `application-local.yaml`). 다른 스키마는 못 본다 |
| `_adm` | DB 담당이 직접 쓰는 관리 계정 | `app_adm` `openbank_adm` `bank_adm` `ai_adm` | 그 서버 스키마 전부에 모든 권한(테이블 만들기 · 고치기 포함)이 있다. 앱 설정에 넣지 않는다 |

- 모의 은행 계정은 은행마다 따로다. `bank_a_app`은 `mockbank_a_db`만, `bank_b_app`은 `mockbank_b_db`만 쓴다. 원장(`tb_gnlgr_artcl_t`)에는 넣기만 할 수 있고 고치거나 지우지 못한다. 계좌와 처리 기록도 지우지 못한다.
- ai_db는 표 11개다. 거절 메시지 임베딩 표(`tb_rfsl_msg_embd_d`)와 공통 열 네 칸(등록자 · 생성일시 · 수정자 · 수정일시)이 들어 있다.
- 시각은 UTC다(MariaDB `time_zone=+00:00`, PostgreSQL `TIMESTAMPTZ`). 문자 집합은 MariaDB `utf8mb4`, PostgreSQL `UTF8`이다.
- 테이블과 열 이름은 팀 데이터 표준을 따른다(`tb_<약어>_<m|d|t|l>`). DDL · Flyway 파일은 DB 담당이 원본에서 생성해 올리므로 직접 고치지 않는다.

### 표가 바뀌었을 때 (Flyway: MariaDB 3대)

볼륨을 지우지 않는다. 서비스 저장소를 받고 서비스를 켜면 Flyway가 새 번호 파일만 더 올린다. 로그에 `Successfully applied`가 나오면 된다.

DB를 다시 만들어야 하는 때는 아래 두 가지뿐이다. 다시 만들면 그 DB 볼륨의 로컬 데이터가 모두 지워진다. 앱 DB 볼륨 하나에 서비스 6개의 데이터가 함께 들어 있다. 명령은 이 폴더에서 Git Bash(맥은 터미널)로 실행한다.

- **옛 DDL이 만든 표가 남아 있을 때.** 표는 있는데 `flyway_schema_history`가 없는 스키마가 그렇다. 서비스가 `Found non-empty schema(s) ... but no schema history table`로 뜨지 않는다. 이 변경(표를 Flyway로) 전에 DB를 띄운 적이 있으면 한 번 생긴다.
- **DB 계정이 바뀌었을 때.** 계정은 볼륨이 비어 있을 때 처음 한 번만 만든다.

순서는 대상 확인 → 백업 → 다시 만들기 → 되돌리기다.

**1. 대상 확인.** `tables`가 1 이상인데 `history`가 0인 스키마가 옛 DDL 스키마다. 그런 줄이 없으면 다시 만들지 않는다(계정이 바뀐 경우는 빼고).

```bash
echo "SELECT table_schema, COUNT(*) AS tables, SUM(table_name = 'flyway_schema_history') AS history FROM information_schema.tables WHERE table_schema LIKE '%\_db' GROUP BY table_schema;" | docker compose exec -T mariadb sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb -uroot'
```

**2. 백업.** 남길 데이터가 있을 때만 한다. 데이터만 빼서 저장소 밖(홈 폴더 `~`)에 둔다. 저장소 안에 두면 커밋될 수 있다. Flyway 이력 표(`flyway_schema_history`)는 빼야 한다. 이미 Flyway를 적용한 다른 스키마의 이력이 들어가면, 새 DB에서 Flyway가 만든 이력과 겹쳐 되돌리기가 `ERROR 1062`로 멈춘다.

```bash
docker compose exec -T mariadb sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb-dump -uroot --no-create-info --no-create-db --skip-triggers --complete-insert --ignore-table=user_db.flyway_schema_history --ignore-table=contract_db.flyway_schema_history --ignore-table=document_db.flyway_schema_history --ignore-table=trade_db.flyway_schema_history --ignore-table=notification_db.flyway_schema_history --ignore-table=admin_db.flyway_schema_history --databases user_db contract_db document_db trade_db notification_db admin_db' > ~/app-data.sql
```

**3. 다시 만들기.** 먼저 지울 볼륨 이름을 확인한다. 이름 앞부분은 Compose 프로젝트 이름이라 `.env`의 `COMPOSE_PROJECT_NAME`을 바꿨으면 기본값(`barobaro-local_mariadb-data`)과 다르다. 첫 줄에 나온 이름을 `docker volume rm`에 넣는다.

```bash
docker inspect -f '{{range .Mounts}}{{.Name}}{{end}}' $(docker compose ps -q mariadb)
docker compose rm -sf mariadb
docker volume rm <첫 줄에 나온 이름>
docker compose up -d mariadb
```

**4. 되돌리기.** 백업했을 때만 한다. 서비스 6개를 한 번씩 켜서 Flyway가 표를 만든 다음에 실행한다. 표가 없으면 `Table ... doesn't exist`로 멈춘다. 옛 DDL과 Flyway가 만드는 표는 구조가 같아서 데이터만 넣으면 된다.

```bash
docker compose exec -T mariadb sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb -uroot' < ~/app-data.sql
```

모의 오픈뱅킹 DB는 Compose 서비스 이름 `mariadb`를 `mariadb-openbank`로, 스키마를 `openbank_db` 하나로(`--ignore-table=openbank_db.flyway_schema_history`), 파일 이름 `app-data.sql`을 `openbank-data.sql`로 바꿔 실행한다. 컨테이너 안 명령(`mariadb` · `mariadb-dump`)은 그대로다. 파일 이름을 바꾸지 않으면 앱 DB 백업을 덮어쓴다. 볼륨 이름도 3단계 첫 줄로 확인한다. 서비스는 open-banking-service 하나다.

모의 은행 DB는 두 은행을 함께 백업한다. 명령이 세 단계로 나뉜다. 앞 단계가 오류 없이 끝났을 때만 다음 단계를 실행한다.

**은행 1) 백업.** bank-service(은행 A · B)를 먼저 끈다. 백업마다 새 파일 이름을 쓰고, 덤프가 실패하거나 끝까지 쓰이지 않았으면 오류를 내고 멈춘다. 오류가 나면 2)로 가지 않는다.

```bash
(
  bak="$HOME/bank-data-$(date +%Y%m%d-%H%M%S).sql"
  docker compose exec -T mariadb-bank sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb-dump -uroot --no-create-info --no-create-db --skip-triggers --complete-insert --ignore-table=mockbank_a_db.flyway_schema_history --ignore-table=mockbank_b_db.flyway_schema_history --databases mockbank_a_db mockbank_b_db' > "$bak" || { echo '은행 덤프 실패: 볼륨을 지우지 않는다'; exit 1; }
  grep -q '^-- Dump completed' "$bak" || { echo "백업이 끝까지 쓰이지 않았다: $bak"; exit 1; }
  echo "백업 완료: $bak"
)
```

**은행 2) 다시 만들기.** 지금 은행 컨테이너가 쓰는 데이터 볼륨 이름을 찾아 보여 주고, `y`를 입력해야 지운다. Compose 프로젝트 이름을 바꿨어도 실제 쓰는 볼륨을 찾는다.

```bash
(
  vol=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/var/lib/mysql"}}{{.Name}}{{end}}{{end}}' $(docker compose ps -q mariadb-bank))
  [ -n "$vol" ] || { echo '은행 DB 볼륨을 찾지 못했다: mariadb-bank가 떠 있는지 본다'; exit 1; }
  printf '지울 볼륨: %s  지우려면 y: ' "$vol"; read -r yes
  [ "$yes" = y ] || { echo '취소했다'; exit 1; }
  docker compose rm -sf mariadb-bank || { echo '컨테이너를 지우지 못했다'; exit 1; }
  docker volume rm "$vol" || { echo "볼륨을 지우지 못했다: $vol"; exit 1; }
  docker compose up -d --wait mariadb-bank || { echo '은행 DB를 다시 띄우지 못했다'; exit 1; }
  echo "다시 만들었다: $vol"
)
```

**은행 3) 되돌리기.** bank-service를 `local,bank-a`와 `local,bank-b`로 한 번씩 켜서 두 은행 모두 로그에 `Successfully applied 1 migration`이 나온 다음에 실행한다. 첫 줄에 1)에서 나온 백업 파일 이름을 넣는다.

```bash
bak="$HOME/bank-data-<1)에서 나온 시각>.sql"
(
  [ -f "$bak" ] || { echo "백업 파일이 없다: $bak"; exit 1; }
  docker compose exec -T mariadb-bank sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb -uroot' < "$bak" || { echo '되돌리기 실패: 오류를 보고 다시 한다'; exit 1; }
  echo '되돌리기 완료'
)
```

**지우기 전에 먼저 시험해 보고 싶을 때.** 지금 DB는 멈추기만 하고 지우지 않는다. 이름이 다른 Compose 프로젝트로 빈 DB를 띄워 서비스가 뜨는지 본다. 포트가 같으므로 원래 DB를 먼저 멈춘다.

```bash
docker compose stop mariadb
docker compose -p barobaro-fwcheck up -d mariadb
```

서비스를 켜서 확인한 뒤 시험용 DB를 지우고 원래 DB를 다시 켠다. 데이터는 그대로다. 그다음 위 1~4를 진행한다.

```bash
docker compose -p barobaro-fwcheck down -v
docker compose start mariadb
```

### DDL이 바뀌었을 때 (ai DB)

DDL은 **볼륨이 비어 있는 처음 한 번만** 실행된다. 파일을 새로 받고 `docker compose up -d`만 하면 이미 만든 DB는 바뀌지 않는다. 위와 같은 순서로 `postgres-ai` 컨테이너와 볼륨(`barobaro-local_ai-data`)을 지우고 다시 띄운다.

**공통 열 네 칸(12-22)은 데이터를 두고 더할 수 있다.** 12-18판(표 11개)으로 만든 ai DB라면 볼륨을 지우지 않고 아래를 한 번만 실행한다. 중간에 오류가 나면 아무것도 바뀌지 않는다. `tb_rfsl_msg_embd_d`가 없다는 오류가 나오면 더 옛 DB이니 위 방법으로 다시 만든다.

```bash
docker compose exec -T postgres-ai sh -c 'PGPASSWORD=$APP_DB_PASSWORD psql -h 127.0.0.1 -U ai_adm -d ai_db' < db/ai_existing_rgtr_mdfr.sql
```

볼륨 이름 앞부분은 Compose 프로젝트 이름(기본 `barobaro-local`)이다. `.env`에서 `COMPOSE_PROJECT_NAME`을 바꿨다면 `docker volume ls`로 이름을 확인한다. `docker compose down -v`는 Kafka 데이터까지 지우므로 쓰지 않는다.
