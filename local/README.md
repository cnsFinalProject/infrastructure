# 로컬 통합 개발

이 폴더에서 `Copy-Item .env.example .env`로 설정 파일을 만들고 LOCAL_DB_PASSWORD에 개인 개발용 값을 입력한다. `docker compose up -d`로 MariaDB, Valkey와 단일 Kafka 브로커를 실행한다. 종료는 `docker compose down`을 사용한다. 이전 Redis 컨테이너가 포트 6379를 사용 중이면 해당 컨테이너를 멈춘 뒤 Valkey를 실행한다. 기본 프로젝트 이름을 사용하는 경우 `docker stop barobaro-local-redis-1`로 중지할 수 있다.

팀원은 작업하는 서비스만 IntelliJ에서 `local` 프로필로 실행하고, 나머지는 필요한 이미지를 Compose로 실행한다. 로컬 JVM은 MariaDB에 `localhost:3307`로 연결한다. 호스트 포트를 바꾸려면 개인 `.env`에서 `LOCAL_DB_PORT`를 설정한다. Compose 내부에서는 `mariadb:3306`을 사용한다. Valkey는 로컬 JVM에서 `localhost:6379`, Compose 내부에서 `valkey:6379`로 연결한다.

비밀값이 필요한 경우 팀에서 승인한 개발용 값을 개인 `.env` 또는 IDE 환경 변수로 주입한다. 로컬 예시는 [.env.example](.env.example)을 참고한다.
