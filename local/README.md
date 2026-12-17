# 로컬 통합 개발

이 폴더에서 `docker compose up -d`로 MariaDB(앱 · 모의 오픈뱅킹 · 모의 은행 3대), ai용 PostgreSQL, Valkey와 단일 Kafka 브로커를 실행한다. 종료는 `docker compose down`을 사용한다. 이전 Redis 컨테이너가 포트 6379를 사용 중이면 해당 컨테이너를 멈춘 뒤 Valkey를 실행한다. 기본 프로젝트 이름을 사용하는 경우 `docker stop barobaro-local-redis-1`로 중지할 수 있다.

팀원은 작업하는 서비스만 IntelliJ에서 `local` 프로필로 실행하고, 나머지는 필요한 이미지를 Compose로 실행한다. 로컬 JVM은 MariaDB에 `localhost:3307`로 연결한다. 호스트 포트를 바꾸려면 개인 `.env`에서 `LOCAL_DB_PORT`를 설정한다. Compose 내부에서는 `mariadb:3306`을 사용한다. Valkey는 로컬 JVM에서 `localhost:6379`, Compose 내부에서 `valkey:6379`로 연결한다.

로컬 DB 비밀번호는 Compose와 각 서비스 `application-local.yaml`의 기본값 `local`로 맞춰 두었다. DB 포트가 `127.0.0.1`에만 열리므로 바꾸지 않아도 된다. 포트나 비밀번호를 바꿀 때만 `Copy-Item .env.example .env`로 개인 `.env`를 만든다. 비밀번호를 바꾸면 서비스 실행 환경(IntelliJ 실행 설정의 환경 변수)에도 같은 `LOCAL_DB_PASSWORD`를 준다. `dev-up.ps1`은 `.env` 값을 서비스에 넘긴다. DB 계정은 볼륨이 비어 있을 때 한 번만 만들어지므로 이미 만든 DB의 비밀번호는 바뀌지 않는다(아래 'DB 계정이 바뀌었을 때').

## 서비스 포트

실행 방법은 [최상단 README](../README.md#로컬-실행). 막히면 `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`, JDK 21 필요, 로그는 `logs/<이름>.log`.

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
- ai_db는 아직 v1.3안이다. 벡터 표는 내용이 정해지면 추가한다.
- 시각은 UTC다(MariaDB `time_zone=+00:00`, PostgreSQL `TIMESTAMPTZ`). 문자 집합은 MariaDB `utf8mb4`, PostgreSQL `UTF8`이다.
- 테이블과 열 이름은 팀 데이터 표준을 따른다(`tb_<약어>_<m|d|t|l>`). DDL · Flyway 파일은 DB 담당이 원본에서 생성해 올리므로 직접 고치지 않는다.

### 표가 바뀌었을 때 (Flyway: MariaDB 3대)

볼륨을 지우지 않는다. 서비스 저장소를 받고 서비스를 켜면 Flyway가 새 번호 파일만 더 올린다. 로그에 `Successfully applied`가 나오면 된다.

DB를 다시 만들어야 하는 때는 아래 두 가지뿐이다. 다시 만들면 그 DB 볼륨의 로컬 데이터가 모두 지워진다. 앱 DB 볼륨 하나에 서비스 6개의 데이터가 함께 들어 있다. 명령은 이 폴더에서 PowerShell로 실행한다.

- **옛 DDL이 만든 표가 남아 있을 때.** 표는 있는데 `flyway_schema_history`가 없는 스키마가 그렇다. 서비스가 `Found non-empty schema(s) ... but no schema history table`로 뜨지 않는다. 이 변경(표를 Flyway로) 전에 DB를 띄운 적이 있으면 한 번 생긴다.
- **DB 계정이 바뀌었을 때.** 계정은 볼륨이 비어 있을 때 처음 한 번만 만든다.

순서는 대상 확인 → 백업 → 다시 만들기 → 되돌리기다.

**1. 대상 확인.** `tables`가 1 이상인데 `history`가 0인 스키마가 옛 DDL 스키마다. 그런 줄이 없으면 다시 만들지 않는다(계정이 바뀐 경우는 빼고).

```powershell
"SELECT table_schema, COUNT(*) AS tables, SUM(table_name = 'flyway_schema_history') AS history FROM information_schema.tables WHERE table_schema LIKE '%\_db' GROUP BY table_schema;" | docker compose exec -T mariadb sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb -uroot'
```

**2. 백업.** 남길 데이터가 있을 때만 한다. 데이터만 빼서 저장소 밖(`$HOME`)에 둔다. 저장소 안에 두면 커밋될 수 있다. Flyway 이력 표(`flyway_schema_history`)는 빼야 한다. 이미 Flyway를 적용한 다른 스키마의 이력이 들어가면, 새 DB에서 Flyway가 만든 이력과 겹쳐 되돌리기가 `ERROR 1062`로 멈춘다.

```powershell
docker compose exec mariadb sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb-dump -uroot --no-create-info --no-create-db --skip-triggers --complete-insert --ignore-table=user_db.flyway_schema_history --ignore-table=contract_db.flyway_schema_history --ignore-table=document_db.flyway_schema_history --ignore-table=trade_db.flyway_schema_history --ignore-table=notification_db.flyway_schema_history --ignore-table=admin_db.flyway_schema_history --databases user_db contract_db document_db trade_db notification_db admin_db > /tmp/app-data.sql'
docker compose cp mariadb:/tmp/app-data.sql $HOME\app-data.sql
```

**3. 다시 만들기.** 먼저 지울 볼륨 이름을 확인한다. 이름 앞부분은 Compose 프로젝트 이름이라 `.env`의 `COMPOSE_PROJECT_NAME`을 바꿨으면 기본값(`barobaro-local_mariadb-data`)과 다르다. 첫 줄에 나온 이름을 `docker volume rm`에 넣는다.

```powershell
docker inspect -f '{{range .Mounts}}{{.Name}}{{end}}' $(docker compose ps -q mariadb)
docker compose rm -sf mariadb
docker volume rm <첫 줄에 나온 이름>
docker compose up -d mariadb
```

**4. 되돌리기.** 백업했을 때만 한다. 서비스 6개를 한 번씩 켜서 Flyway가 표를 만든 다음에 실행한다. 표가 없으면 `Table ... doesn't exist`로 멈춘다. 옛 DDL과 Flyway가 만드는 표는 구조가 같아서 데이터만 넣으면 된다.

```powershell
docker compose cp $HOME\app-data.sql mariadb:/tmp/app-data.sql
docker compose exec mariadb sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb -uroot < /tmp/app-data.sql'
```

모의 오픈뱅킹 DB는 Compose 서비스 이름 `mariadb`를 `mariadb-openbank`로, 스키마를 `openbank_db` 하나로(`--ignore-table=openbank_db.flyway_schema_history`), 파일 이름 `app-data.sql`을 `openbank-data.sql`로 바꿔 실행한다. 컨테이너 안 명령(`mariadb` · `mariadb-dump`)은 그대로다. 파일 이름을 바꾸지 않으면 앱 DB 백업을 덮어쓴다. 볼륨 이름도 3단계 첫 줄로 확인한다. 서비스는 open-banking-service 하나다.

모의 은행 DB는 두 은행을 함께 백업한다. 명령이 세 단계로 나뉜다. 앞 단계가 오류 없이 끝났을 때만 다음 단계를 실행한다.

**은행 1) 백업.** bank-service(은행 A · B)를 먼저 끈다. 백업마다 새 파일 이름을 쓰고, 덤프 · 복사가 실패하거나 덤프가 끝까지 쓰이지 않았으면 오류를 내고 멈춘다. 오류가 나면 2)로 가지 않는다.

```powershell
& {
  $bankBackup = "$HOME\bank-data-$(Get-Date -Format yyyyMMdd-HHmmss).sql"
  docker compose exec -T mariadb-bank sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb-dump -uroot --no-create-info --no-create-db --skip-triggers --complete-insert --ignore-table=mockbank_a_db.flyway_schema_history --ignore-table=mockbank_b_db.flyway_schema_history --databases mockbank_a_db mockbank_b_db > /tmp/bank-data.sql'
  if ($LASTEXITCODE -ne 0) { throw '은행 덤프 실패: 볼륨을 지우지 않는다' }
  docker compose cp mariadb-bank:/tmp/bank-data.sql $bankBackup
  if ($LASTEXITCODE -ne 0) { throw '백업 파일 복사 실패: 볼륨을 지우지 않는다' }
  if (-not (Select-String -Path $bankBackup -Pattern '^-- Dump completed' -Quiet)) { throw "백업이 끝까지 쓰이지 않았다: $bankBackup" }
  "백업 완료: $bankBackup"
}
```

**은행 2) 다시 만들기.** 지금 은행 컨테이너가 쓰는 데이터 볼륨 이름을 찾아 보여 주고, `y`를 입력해야 지운다. Compose 프로젝트 이름을 바꿨어도 실제 쓰는 볼륨을 찾는다.

```powershell
& {
  $bankVolume = ((docker inspect $(docker compose ps -q mariadb-bank) | ConvertFrom-Json).Mounts | Where-Object Destination -eq '/var/lib/mysql').Name
  if (-not $bankVolume) { throw '은행 DB 볼륨을 찾지 못했다: mariadb-bank가 떠 있는지 본다' }
  if ((Read-Host "지울 볼륨: $bankVolume  지우려면 y") -ne 'y') { throw '취소했다' }
  docker compose rm -sf mariadb-bank
  if ($LASTEXITCODE -ne 0) { throw '컨테이너를 지우지 못했다' }
  docker volume rm $bankVolume
  if ($LASTEXITCODE -ne 0) { throw "볼륨을 지우지 못했다: $bankVolume" }
  docker compose up -d --wait mariadb-bank
  if ($LASTEXITCODE -ne 0) { throw '은행 DB를 다시 띄우지 못했다' }
  "다시 만들었다: $bankVolume"
}
```

**은행 3) 되돌리기.** bank-service를 `local,bank-a`와 `local,bank-b`로 한 번씩 켜서 두 은행 모두 로그에 `Successfully applied 1 migration`이 나온 다음에 실행한다. 먼저 1)에서 나온 백업 파일을 컨테이너로 복사한다.

```powershell
$bankBackup = "$HOME\bank-data-<1)에서 나온 시각>.sql"
& {
  if (-not (Test-Path $bankBackup)) { throw "백업 파일이 없다: $bankBackup" }
  docker compose cp $bankBackup mariadb-bank:/tmp/bank-data.sql
  if ($LASTEXITCODE -ne 0) { throw '백업 파일 복사 실패: 반영하지 않는다' }
  '복사 완료'
}
```

복사가 끝났으면 DB에 반영한다.

```powershell
& {
  docker compose exec -T mariadb-bank sh -c 'MYSQL_PWD=$MARIADB_ROOT_PASSWORD mariadb -uroot < /tmp/bank-data.sql'
  if ($LASTEXITCODE -ne 0) { throw '되돌리기 실패: 오류를 보고 다시 한다' }
  '되돌리기 완료'
}
```

**지우기 전에 먼저 시험해 보고 싶을 때.** 지금 DB는 멈추기만 하고 지우지 않는다. 이름이 다른 Compose 프로젝트로 빈 DB를 띄워 서비스가 뜨는지 본다. 포트가 같으므로 원래 DB를 먼저 멈춘다.

```powershell
docker compose stop mariadb
docker compose -p barobaro-fwcheck up -d mariadb
```

서비스를 켜서 확인한 뒤 시험용 DB를 지우고 원래 DB를 다시 켠다. 데이터는 그대로다. 그다음 위 1~4를 진행한다.

```powershell
docker compose -p barobaro-fwcheck down -v
docker compose start mariadb
```

### DDL이 바뀌었을 때 (ai DB)

DDL은 **볼륨이 비어 있는 처음 한 번만** 실행된다. 파일을 새로 받고 `docker compose up -d`만 하면 이미 만든 DB는 바뀌지 않는다. 위와 같은 순서로 `postgres-ai` 컨테이너와 볼륨(`barobaro-local_ai-data`)을 지우고 다시 띄운다.

볼륨 이름 앞부분은 Compose 프로젝트 이름(기본 `barobaro-local`)이다. `.env`에서 `COMPOSE_PROJECT_NAME`을 바꿨다면 `docker volume ls`로 이름을 확인한다. `docker compose down -v`는 Kafka 데이터까지 지우므로 쓰지 않는다.
