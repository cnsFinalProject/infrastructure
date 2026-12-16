# 로컬 통합 개발

이 폴더에서 `Copy-Item .env.example .env`로 설정 파일을 만들고 LOCAL_DB_PASSWORD에 개인 개발용 값을 입력한다. `docker compose up -d`로 MariaDB(앱 · 모의 오픈뱅킹 · 모의 은행 3대), ai용 PostgreSQL, Valkey와 단일 Kafka 브로커를 실행한다. 종료는 `docker compose down`을 사용한다. 이전 Redis 컨테이너가 포트 6379를 사용 중이면 해당 컨테이너를 멈춘 뒤 Valkey를 실행한다. 기본 프로젝트 이름을 사용하는 경우 `docker stop barobaro-local-redis-1`로 중지할 수 있다.

팀원은 작업하는 서비스만 IntelliJ에서 `local` 프로필로 실행하고, 나머지는 필요한 이미지를 Compose로 실행한다. 로컬 JVM은 MariaDB에 `localhost:3307`로 연결한다. 호스트 포트를 바꾸려면 개인 `.env`에서 `LOCAL_DB_PORT`를 설정한다. Compose 내부에서는 `mariadb:3306`을 사용한다. Valkey는 로컬 JVM에서 `localhost:6379`, Compose 내부에서 `valkey:6379`로 연결한다.

비밀값이 필요한 경우 팀에서 승인한 개발용 값을 개인 `.env` 또는 IDE 환경 변수로 주입한다. 로컬 예시는 [.env.example](.env.example)을 참고한다.

## DB 스키마 (DDL v1.4.2)

MariaDB는 설계와 같게 3대로 띄우고, ai 서비스는 PostgreSQL을 따로 쓴다. 처음 켤 때 계정이 만들어진다. 앱 DB와 모의 오픈뱅킹 DB는 빈 스키마만 만들고([db/init/](db/init/)의 `00_*.sql`), 표는 서비스가 켜질 때 그 서비스 저장소의 Flyway 파일(`src/main/resources/db/migration`)이 만든다. 모의 은행 · ai DB는 지금처럼 [db/ddl/](db/ddl/)의 DDL이 처음 켤 때 표까지 만든다.

| DB 서버 | Compose 서비스 | 로컬 주소 | 스키마 | 관리 계정 |
|---|---|---|---|---|
| 앱 | `mariadb` | `localhost:3307` | `user_db` `contract_db` `document_db` `trade_db` `notification_db` `admin_db` | `app_adm` |
| 모의 오픈뱅킹 | `mariadb-openbank` | `localhost:3316` | `openbank_db` | `openbank_adm` |
| 모의 은행 | `mariadb-bank` | `localhost:3326` | `mockbank_a_db` `mockbank_b_db` | `bank_adm` |
| ai (PostgreSQL 17) | `postgres-ai` | `localhost:5433` | `ai_db` (`public` 스키마) | `ai_adm` |

계정 이름 끝이 역할을 나타낸다. 비밀번호는 모두 개인 `.env`의 `LOCAL_DB_PASSWORD`다. 로컬에서만 쓰고 포트도 `127.0.0.1`에만 열리므로 값 하나로 맞췄다. dev · prod 계정과 비밀번호는 배포 Secret에서 따로 관리한다.

| 끝 | 역할 | 계정 | 할 수 있는 것 |
|---|---|---|---|
| `_app` | 서비스가 접속하는 계정 | `user_app` `contract_app` `document_app` `trade_app` `notification_app` `admin_app` `openbank_app` `bank_a_app` `bank_b_app` `ai_app` | 자기 스키마의 데이터만 읽고 쓴다. 테이블을 만들거나 고치지 못한다 |
| `_mig` | Flyway 마이그레이션 계정 | `user_mig` `contract_mig` `document_mig` `trade_mig` `notification_mig` `admin_mig` `openbank_mig` `bank_a_mig` `bank_b_mig` | 자기 스키마의 표를 만들고 고칠 수 있다(데이터 읽고 쓰기 포함). 앱 서비스 6개와 open-banking-service는 켜질 때 이 계정으로 Flyway를 돌린다(서비스 `application-local.yaml`). 모의 은행은 아직 DDL이 표를 만든다. 다른 스키마는 못 본다 |
| `_ro` | 읽기 전용 계정 | `recon_ro` | 오픈뱅킹과 두 은행 DB를 읽기만 한다. 오픈뱅킹 기록과 은행 원장이 맞는지 비교(대사)하거나 시험 · 시연에서 확인할 때 쓴다. 앱 코드는 쓰지 않는다 |
| `_adm` | DB 담당이 직접 쓰는 관리 계정 | `app_adm` `openbank_adm` `bank_adm` `ai_adm` | 그 서버 스키마 전부에 모든 권한(테이블 만들기 · 고치기 포함)이 있다. 앱 설정에 넣지 않는다 |

- 모의 은행 계정은 은행마다 따로다. `bank_a_app`은 `mockbank_a_db`만, `bank_b_app`은 `mockbank_b_db`만 쓴다. 원장(`tb_gnlgr_artcl_t`)에는 넣기만 할 수 있고 고치거나 지우지 못한다. 계좌와 처리 기록도 지우지 못한다.
- ai_db는 아직 v1.3안이다. 벡터 표는 내용이 정해지면 추가한다.
- 시각은 UTC다(MariaDB `time_zone=+00:00`, PostgreSQL `TIMESTAMPTZ`). 문자 집합은 MariaDB `utf8mb4`, PostgreSQL `UTF8`이다.
- 테이블과 열 이름은 팀 데이터 표준을 따른다(`tb_<약어>_<m|d|t|l>`). DDL · Flyway 파일은 DB 담당이 원본에서 생성해 올리므로 직접 고치지 않는다.

### 표가 바뀌었을 때 (Flyway: 앱 · 모의 오픈뱅킹 DB)

볼륨을 지우지 않는다. 서비스 저장소를 받고 서비스를 켜면 Flyway가 새 번호 파일만 더 올린다. 로그에 `Successfully applied`가 나오면 된다.

DB를 다시 만들어야 하는 때는 두 가지다. 그 DB에 넣어 둔 로컬 데이터는 지워진다. 이 폴더에서 실행한다.

- 이 변경(표를 Flyway로) 전에 띄운 적이 있을 때 한 번. 예전 DDL이 만든 표가 남아 있으면 서비스가 `Found non-empty schema(s) ... but no schema history table`로 뜨지 않는다.
- DB 계정이 바뀌었을 때(계정은 처음 켤 때만 만든다).

```powershell
docker compose rm -sf mariadb
docker volume rm barobaro-local_mariadb-data
docker compose up -d mariadb
```

모의 오픈뱅킹 DB는 `mariadb-openbank` · `barobaro-local_openbank-data`로 바꿔 실행한다.

### DDL이 바뀌었을 때 (모의 은행 · ai DB)

DDL은 **볼륨이 비어 있는 처음 한 번만** 실행된다. 파일을 새로 받고 `docker compose up -d`만 하면 이미 만든 DB는 바뀌지 않는다. 위와 같은 순서로 그 DB의 컨테이너와 볼륨을 지우고 다시 띄운다. 은행은 `mariadb-bank` · `barobaro-local_bank-data`, ai는 `postgres-ai` · `barobaro-local_ai-data`다.

볼륨 이름 앞부분은 Compose 프로젝트 이름(기본 `barobaro-local`)이다. `.env`에서 `COMPOSE_PROJECT_NAME`을 바꿨다면 `docker volume ls`로 이름을 확인한다. `docker compose down -v`는 Kafka 데이터까지 지우므로 쓰지 않는다.
