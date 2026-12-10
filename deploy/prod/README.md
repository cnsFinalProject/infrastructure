# 운영 Kubernetes 환경

운영용 이미지 digest, 자원 기준, ConfigMap·Secret 참조와 배포 설정을 관리한다. 환경 프로필은 Spring 서비스에서 `prod`를 사용한다.

개발 환경에서 검증한 이미지 digest를 운영 설정 변경 PR에 반영한다. Argo CD 운영 Application은 기준 브랜치의 이 경로를 읽는다. 운영 환경의 클러스터, 네임스페이스와 Secret 공급 방식은 팀 결정에 맞춰 추가한다.

배포 검증에 실패하면 이전 설정과 이미지 digest로 되돌린다. DB 스키마 변경이 포함됐으면 이미지 롤백 전에 이전 버전과 스키마의 호환성을 확인한다.
