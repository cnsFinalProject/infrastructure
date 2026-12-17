# 바로바로 Infrastructure

서비스별 레포에서 만든 이미지를 로컬 통합 개발 환경과 Kubernetes에 배치하는 설정을 관리한다. 로컬 공통 의존성과 환경별 Namespace를 정의한다. 서비스 워크로드는 이미지, 연결 주소, 자원 기준이 확정되면 추가한다.

## 폴더 구성

- [terraform/](terraform/README.md) · 서울 리전 AWS 기반 리소스와 EKS 클러스터 내부 설치
- [local/](local/README.md) · 개발 PC에서 함께 실행할 서비스 이미지와 공통 의존성의 Compose 설정
- [deploy/base/](deploy/base/README.md) · 환경 공통 Kubernetes 리소스 정의
- [deploy/dev/](deploy/dev/README.md) · 개발 환경의 이미지와 실행 설정
- [deploy/prod/](deploy/prod/README.md) · 운영 환경의 이미지와 실행 설정
- [tests/](tests/README.md) · 서비스 간 통합 환경 스모크 테스트 기준

## 로컬 실행

`local/`에서 실행한다. Windows는 Git Bash, 맥은 터미널.

```bash
./dev-up.sh                 # Compose + 서비스 전부 띄우기
./dev-up.sh --skip user     # user는 빼고 (IntelliJ로 따로 띄울 때)
./dev-up.sh --logs          # 서비스마다 로그 창 열기
./dev-down.sh               # 서비스 끄기 (Compose는 유지)
```

## 이미지 빌드와 배포

```mermaid
flowchart LR
  serviceRepos["서비스별 레포"] -->|"CI 빌드"| registry["컨테이너 이미지 저장소"]
  registry -->|"필요한 이미지"| composeLocal["local/ · Docker Compose"]
  registry -->|"이미지 digest 지정"| devSettings["deploy/dev/"]
  baseSettings["deploy/base/ · 공통 정의"] --> devSettings
  baseSettings --> prodSettings["deploy/prod/"]
  devSettings -->|"Argo CD 동기화"| devRuntime["개발 Kubernetes 환경"]
  devRuntime -->|"검증한 동일 digest로 배포 PR"| prodSettings
  prodSettings -->|"Argo CD 동기화"| prodRuntime["운영 Kubernetes 환경"]
```

- 바로바로 백엔드 레포는 `gateway-service`, `user-service`, `contract-service`, `document-service`, `trade-service`, `notification-service`, `admin-service`, `ai-service`다. 코드, 애플리케이션 기본 설정과 서비스 전용 Dockerfile은 해당 레포에서 관리한다.
- 모의 금융은 기존 설계에서 `open-banking-service`가 연동 API, `bank-service`가 계좌·잔액·원장을 맡는다. `mock-banking-service`의 역할과 배포 편입은 기존 두 서비스와의 책임 경계를 정한 뒤 반영한다.
- `FrontEnd`와 `FrontEnd-Admin`은 각각 사용자 앱과 관리자 웹 레포에서 빌드를 관리한다. 이 레포의 Kubernetes 경로는 백엔드 컨테이너 배포 기준이다.
- `dev`와 `prod`는 기준 브랜치 안의 디렉터리로 구분한다. 작업 브랜치에서 설정을 바꾸고 `develop`으로 PR을 올린 뒤 `develop → main`으로 반영한다. Argo CD Application은 `main`의 해당 환경 경로를 바라보도록 구성한다. 자세한 작업 절차는 [기여 가이드](CONTRIBUTING.md)를 따른다.
- 비밀값은 실행 환경에서 주입한다. 이 레포에는 변수 이름과 Secret 참조를 기록한다.

### 공통 Java 이미지 빌드

- [공통 Java Dockerfile](docker/java/Dockerfile)은 Java 21 런타임에서 Gradle이 만든 실행 JAR를 실행한다. [공통 CI](.github/workflows/reusable-service-ci.yml)를 호출할 때 `use-default-java-image: true`를 지정하고 `bootJar` 출력 이름을 `app.jar`로 설정한다.
- 공통 CI는 호출한 워크플로우와 같은 인프라 커밋에서 Dockerfile을 가져온다. Docker 빌드 컨텍스트에는 `build/libs/app.jar`만 전달한다.
- 서비스 루트에 자체 `Dockerfile`이 있으면 기존대로 해당 파일을 사용한다.

## 설계 근거

- 공통 실행 환경과 배포 설정을 한곳에서 관리하고 서비스별 이미지 빌드는 독립적으로 유지한다.
- 운영에 반영하는 이미지는 개발 환경에서 검증한 digest로 식별한다.
- 시연과 운영 환경의 클러스터, AWS 리소스 배치, 비밀값 저장소는 합의된 인프라 설계가 확정될 때 연결한다.
