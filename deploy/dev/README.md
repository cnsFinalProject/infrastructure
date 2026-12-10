# 개발 Kubernetes 환경

개발용 이미지 digest, 실행 프로필, 복제본, 자원 기준과 ConfigMap·Secret 참조를 관리한다. 환경 프로필은 Spring 서비스에서 `dev`를 사용한다.

Argo CD 개발 Application은 기준 브랜치의 이 경로를 읽는다. 클러스터와 네임스페이스가 정해지면 실제 매니페스트와 Application 설정을 추가한다. 배포 후 서비스가 준비 상태인지 확인하고 [통합 검증](../../tests/README.md)에서 작업에 해당하는 경로를 검증한다.
