# 개발 Kubernetes 환경

개발용 이미지 태그(커밋 SHA), 실행 프로필, 복제본, 자원 기준과 ConfigMap·ExternalSecret 참조를 관리한다. Spring 서비스의 실행 프로필은 `dev`를 사용한다.

Argo CD `baroborrow-dev` Application이 기준 브랜치(`develop`)의 이 경로를 자동 동기화한다.

## 배포 보호 및 PostSync 스모크 검증

- **무중단 RollingUpdate**: 모든 백엔드 `Deployment`에 `maxUnavailable: 0`, `maxSurge: 1`, `progressDeadlineSeconds: 300`, `revisionHistoryLimit: 5`를 적용한다. 새 이미지가 `readinessProbe`를 통과하지 못하면 기존 정상 파드가 유지되고 마지막 진행 후 300초 이상 진전이 없으면 실패 조건(`ProgressDeadlineExceeded`)이 보고된다.
- **ArgoCD PostSync 스모크 훅 (`postsync-smoke-job.yaml`)**: ArgoCD Sync로 리소스가 Healthy 상태에 도달한 직후 클러스터 내부에서 8개 서비스(`gateway`, `user`, `trade`, `contract`, `document`, `admin`, `notification`, `ai`)의 `/actuator/health` 또는 `/health`가 120초 내 HTTP 200 및 최상위 `"status": "UP"`을 반환하는지 자동 검증한다.
  - 성공 시 Job은 자동 삭제(`HookSucceeded`)된다.
  - 실패 시 ArgoCD Sync 상태가 `Failed`로 표시되며, Job/Pod는 최대 10분(`ttlSecondsAfterFinished: 600`) 또는 다음 Sync 전까지 보존되어 로그로 원인을 확인할 수 있다.
  - 주의: PostSync 실패는 동기화 상태를 `Failed`로 표시하지만 이미 배포된 리비전을 자동으로 롤백하지 않는다. 또한 `Deployment` 자체가 `Healthy` 상태에 도달하지 못하면 PostSync 훅은 실행되지 않는다.

## GitOps 롤백 런북 (이슈 #59)

ArgoCD는 `selfHeal: true`로 동작하므로 **`kubectl rollout undo`만 실행하면 ArgoCD가 곧바로 실패한 Git 상태로 되돌린다.** 배포 실패 시 아래 GitOps 절차로 복구한다.

1. **실패 원인 확인**
   ```bash
   kubectl get deploy,pods -n baroborrow-dev
   kubectl logs -n baroborrow-dev job/dev-postsync-smoke
   kubectl describe deploy <서비스명> -n baroborrow-dev
   ```
2. **Git Revert로 이전 정상 리비전 영구 복구 (권장)**
   ```bash
   # 일반 커밋: git revert <배포_커밋_SHA>
   # PR 병합 커밋: git revert -m 1 <병합_커밋_SHA>
   git push origin <복구_브랜치>
   # PR 머지 후 ArgoCD가 이전 정상 이미지 태그로 자동 Sync + PostSync 스모크 재검증
   ```
3. **긴급 임시 조치 (PR 머지 전 즉시 복구가 필요할 때만)**
   - 진행 중인 ArgoCD Sync를 종료하고 해당 Application의 Auto-Sync를 잠시 중지한다.
   - `kubectl rollout undo deployment/<서비스명> -n baroborrow-dev` 실행 후 `kubectl rollout status deployment/<서비스명> -n baroborrow-dev`로 복구를 확인한다.
   - 복구 직후 반드시 2단계 `git revert` PR을 머지한 뒤 ArgoCD Auto-Sync를 다시 켠다.

## 운영(Prod) 전환 시 확장 계획

- **자동 롤백 고도화**: 운영 전환 시 트래픽 급증 중 실패 리비전 스케일 아웃을 막기 위해 Argo Rollouts(Canary + `AnalysisTemplate`) 도입을 검토한다.
- **외부 API 스모크 연계**: Gateway ALB HTTPS(443) 도메인 공개 후 저장소 Variable `DEV_API_BASE_URL`을 등록해 [Integration Smoke CI](../../.github/workflows/integration-ci.yml)의 `api-smoke` 모드(`tests/integration/run-api-smoke.sh`) 및 Webhook 실패 알림을 연계한다.
