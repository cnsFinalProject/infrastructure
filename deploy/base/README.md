# 공통 Kubernetes 정의

서비스의 공통 `Deployment`와 `Service`는 이 경로에 서비스별로 둔다. 이미지 digest, 복제본 수, 자원 요청·한도, HPA 기준과 클러스터별 설정은 환경 설정에서 관리한다.

서비스 이름, 컨테이너 포트와 상태 확인 경로는 각 팀이 합의한 뒤 추가한다. 개발과 운영은 각각 [dev](../dev/README.md)와 [prod](../prod/README.md)에서 공통 정의를 참조한다.
