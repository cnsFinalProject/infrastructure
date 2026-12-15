# 바로바로 Infrastructure 작업 지침

1. [README](README.md)에서 서비스 레포와 공통 인프라의 책임을 확인하고, [기여 가이드](CONTRIBUTING.md)에 따라 작업한다.
2. 로컬 통합 실행은 [local/](local/README.md), 공통 배포 선언은 [deploy/base/](deploy/base/README.md), 환경별 값은 [deploy/dev/](deploy/dev/README.md)와 [deploy/prod/](deploy/prod/README.md)에서 관리한다. [공통 Java Dockerfile](docker/java/Dockerfile)과 CI는 인프라 레포에서 관리한다. 애플리케이션 설정, 실행 JAR 생성과 서비스 자체 Dockerfile은 서비스 레포에서 관리한다.
3. 서비스 주소, 이미지, 포트, 자원 수치, 권한 또는 연동 계약은 최신 합의 문서와 서비스 레포를 확인한다. 미정 항목은 문서에 표시하고 검증 결과와 구분한다.
4. DB 비밀번호, 토큰, 인증서 개인키, kubeconfig, Terraform 상태 파일, 실제 개인정보는 커밋하지 않는다. 환경 변수 이름과 Secret 참조를 사용하고 검증에는 모의 데이터를 사용한다.
5. 운영 배포에서는 개발 환경에서 검증한 이미지 digest를 사용한다. 설정 변경 시 영향받는 환경, 검증 방법과 복구 방법을 PR에 기록한다.
6. 승인 없이 실제 클러스터나 클라우드 리소스를 변경하지 않는다. 커밋과 푸시는 사용자 요청에 따라 진행한다.
