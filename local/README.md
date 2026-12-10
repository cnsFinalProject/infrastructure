# 로컬 통합 개발

이 폴더에서 `Copy-Item .env.example .env`로 설정 파일을 만들고 LOCAL_DB_PASSWORD에 개인 개발용 값을 입력한다. `docker compose up -d`로 MariaDB, Redis와 단일 Kafka 브로커를 실행한다. 종료는 `docker compose down`을 사용한다.

팀원은 작업하는 서비스만 IntelliJ에서 `local` 프로필로 실행하고, 나머지는 필요한 이미지를 Compose로 실행한다. 로컬 JVM은 호스트에 열린 포트를 사용하고, 컨테이너끼리는 Compose 서비스 이름으로 접근한다.

비밀값이 필요한 경우 팀에서 승인한 개발용 값을 개인 `.env` 또는 IDE 환경 변수로 주입한다. 로컬 예시는 [.env.example](.env.example)을 참고한다.
