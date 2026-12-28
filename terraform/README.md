# 바로바로 서울 리전 인프라

구성도 v2.4의 바로바로 VPC를 기준으로 한다. 환경마다 클러스터, 데이터 계층, ECR과 상태 경로가 분리된다. 우선 dev 하나만 계획한다. 로컬 구문 검사와 모의 테스트를 통과했으며 실제 AWS 계획과 배포 검증은 남아 있다.

| 실행 위치 | 관리 대상 |
| --- | --- |
| `bootstrap` | 계정당 한 번 준비할 비공개 S3 상태 버킷, 버전 관리, 암호화 |
| `aws` | Dev(2-AZ: a·c, NAT Instance `t3.small` + EIP) / Prod(3-AZ: a·b·c, AWS 관리형 NAT Gateway + EIP) 서브넷, S3 Gateway Endpoint, EKS와 서비스별 Pod Identity, RDS(MariaDB 11.4 · AI PostgreSQL 17), ElastiCache Valkey 8.1(Dev `cache.t4g.micro` 1노드 / Prod `cache.t4g.small` 2노드 Multi-AZ), Secrets Manager(앱 시크릿 8개 + RDS 마스터 2개), KMS(RSA 2048 문서 서명), ECR, 계약 PDF 버킷, 관리자 웹 S3·CloudFront OAC, 선택형 외부 모의 금융 독립 VPC 2개 및 Peering |
| `aws/envs/` | 환경별 변수 템플릿(`dev.tfvars.example`, `prod.tfvars.example`) 및 S3 상태 백엔드 설정(`backend-dev.hcl`, `backend-prod.hcl`) |
| `platform` | AWS Load Balancer Controller, Cluster Autoscaler, Kafka(Dev: AZ a · 20Gi / Prod: AZ b · 30Gi), 선택한 Gateway의 HTTPS Ingress와 리전 WAF |
| `platform/envs/` | 플랫폼 환경별 변수 템플릿(`dev.tfvars.example`, `prod.tfvars.example`) 및 S3 상태 백엔드 설정(`backend-dev.hcl`, `backend-prod.hcl`) |
| `deploy/dev`, `deploy/prod` | Argo CD가 읽을 서비스별 Kustomize 설정. 플랫폼 차트가 소유하는 리소스를 중복 등록하지 않는다. |

## 로컬 검증

저장소 루트에서 Terraform 1.10 이상과 Helm CLI를 사용한다. 테스트는 모의 공급자로 계획만 평가한다.

```powershell
terraform fmt -check -recursive terraform
foreach ($stage in 'bootstrap','aws','platform') {
  terraform "-chdir=terraform/$stage" init -backend=false
  terraform "-chdir=terraform/$stage" validate
}
terraform -chdir=terraform/aws test
terraform -chdir=terraform/platform test
helm lint terraform/platform/chart --set clusterId=abcdefghijklmnopqrstuv
```

## 개발 환경 구성 순서

AWS CLI v2와 kubectl을 준비한다. 작업할 AWS 프로필의 대상 계정, 리전별 가용 인스턴스, 할당량과 예산을 확인한다. 기존 리소스가 있다면 신규 생성 계획과 중복되는 대상을 먼저 식별한다. 아래 명령은 PowerShell 기준이며 각 단계에서 plan 결과를 검토하고 승인된 경우에만 해당 apply를 실행한다.

### 1. 계정과 상태 버킷

```powershell
aws sts get-caller-identity
$env:TF_VAR_account_id = Read-Host '배포할 AWS 계정 12자리'
$env:TF_VAR_environment = 'dev'
terraform -chdir=terraform/bootstrap init
terraform -chdir=terraform/bootstrap plan -out=bootstrap.tfplan
terraform -chdir=terraform/bootstrap apply bootstrap.tfplan
$bucket = terraform -chdir=terraform/bootstrap output -raw bucket
```

기존 팀 상태 버킷이 있으면 생성 단계를 생략하고 `$bucket`에 버킷 이름을 넣는다. bootstrap 자체의 로컬 상태는 담당자가 별도 암호화 보관한다. 이후 두 단계는 S3 잠금을 사용한다. 상태와 계획 파일에는 Valkey 토큰 등 민감한 값이 들어갈 수 있어 접근 권한을 배포 담당자로 제한한다.

### 2. AWS 기반 리소스 (Dev / Prod 분리 실행)

환경별로 `terraform/aws/envs/dev.tfvars.example` 또는 `prod.tfvars.example`을 `dev.tfvars` / `prod.tfvars`로 복사(`*.tfvars`는 `.gitignore`로 Git 추적 제외)한 뒤 `backend-dev.hcl` 또는 `backend-prod.hcl`과 함께 사용한다. 기본 EKS API는 사설망 전용이다. 개발 PC에서 다음 단계를 실행하려면 `operator_cidrs`에 해당 PC의 공인 IPv4 한 개를 `/32`로 넣거나 VPC 내부에서 실행한다.

```powershell
$stageName = 'dev' # 운영 배포 시 'prod'로 변경
Copy-Item "terraform/aws/envs/$stageName.tfvars.example" "terraform/aws/envs/$stageName.tfvars"
$env:TF_DATA_DIR = ".terraform/$stageName"
terraform -chdir=terraform/aws init -reconfigure "-backend-config=envs/backend-$stageName.hcl" "-backend-config=bucket=$bucket"
terraform -chdir=terraform/aws plan "-var-file=envs/$stageName.tfvars" -out="aws-$stageName.tfplan"
terraform -chdir=terraform/aws apply "aws-$stageName.tfplan"
terraform -chdir=terraform/aws output
```

- **Dev v2 확정 사양 (`envs/dev.tfvars`)**: 서울 2-AZ(`a, c`), VPC `10.40.0.0/16`, NAT Instance `t3.small` 1대(AZ A, gp3 20 GiB + 고정 EIP), EKS 워커 `t3.medium`(AZ당 min 1 / desired 1 / max 3, 기본 2대·최대 6대 Auto Scale, 루트 gp3 20 GiB, Prometheus·Grafana는 기존 워커 풀 내 Pod 통합), 업무 MariaDB 11.4 `db.t4g.small` Single-AZ(30 GiB gp3), AI PostgreSQL 17 `db.t4g.small` Single-AZ(`ai_db`, 30 GiB gp3), ElastiCache Valkey 8.1 `cache.t4g.micro` 단일 노드(TLS·암호화·인증 토큰), Secrets Manager 앱 시크릿 8개(+RDS 마스터 2개), KMS RSA 2048 키 1개, 외부 모의 금융 독립 VPC 2개(`10.41.0.0/16`, `10.42.0.0/16`, 각 `t3.medium` 1대 + EIP + Peering).
- **Prod 확정 사양 (`envs/prod.tfvars`)**: 서울 3-AZ(`a, b, c`), VPC `10.50.0.0/16`, AWS 관리형 NAT Gateway 1개 + 고정 EIP, EKS 워커 `t3.medium`(3~5대, 루트 gp3 40 GiB), 업무 MariaDB 11.4 `db.t4g.medium` Multi-AZ(`deletion_protection = true`), AI PostgreSQL 17 `db.t4g.medium` Single-AZ(`ai_db`), ElastiCache Valkey 8.1 `cache.t4g.small` 2노드 Multi-AZ(자동 장애 전환·TLS·암호화·인증 토큰), Secrets Manager 앱 시크릿 8개(+RDS 마스터 2개), KMS RSA 2048 키 1개.
- **Secrets Manager 평문 보호**: Terraform은 시크릿 8개의 저장 공간(`baroborrow/{env}/{service}`)만 생성하고 평문 값은 State에 기록하지 않는다. 실제 비밀값은 배포 후 AWS 콘솔/CLI 또는 보안 파이프라인에서 별도 주입한다.

### 3. EKS 내부 설치

```powershell
$cluster = terraform -chdir=terraform/aws output -raw cluster_name
aws eks update-kubeconfig --region ap-northeast-2 --name $cluster
kubectl get nodes -L topology.kubernetes.io/zone
Copy-Item "terraform/platform/envs/$stageName.tfvars.example" "terraform/platform/envs/$stageName.tfvars"
terraform -chdir=terraform/platform init -reconfigure "-backend-config=envs/backend-$stageName.hcl" "-backend-config=bucket=$bucket"
terraform -chdir=terraform/platform plan "-var-file=envs/$stageName.tfvars" -out="platform-$stageName.tfplan"
terraform -chdir=terraform/platform apply "platform-$stageName.tfplan"
kubectl -n kube-system get deployment aws-load-balancer-controller cluster-autoscaler ebs-csi-controller
kubectl -n $cluster get pods,svc,pvc
kubectl -n $cluster exec kafka-0 -- /opt/kafka/bin/kafka-broker-api-versions.sh --bootstrap-server kafka:9092
```

- Kafka는 로컬과 같은 Apache Kafka 3.9.1이다. Dev는 AZ `a` · gp3 `20Gi`, Prod는 AZ `b` · gp3 `30Gi`의 단일 KRaft 브로커를 사용한다. 같은 네임스페이스에서 `kafka:9092`로 연결한다. 내부 평문 통신이며 브로커 장애 시 서비스가 중단된다. 운영 전 복제, TLS와 접근 제어를 별도로 검토한다. 기존 볼륨을 다시 쓰려면 원래 KRaft ID와 PVC를 유지한다.
- `t3.medium` 워커는 ENI Trunking(Security Groups for Pods)을 지원하지 않으므로 AI DB 접근은 Secrets Manager(`baroborrow/{env}/ai`) Pod Identity 최소 권한 격리와 Kubernetes NetworkPolicy로 분리한다. 문서 서비스는 같은 네임스페이스에 `document-service` ServiceAccount를 만들어 사용한다. 서비스 코드와 DB 자격 증명, 애플리케이션 배포, Argo CD 및 모니터링 설치는 별도 작업이다.
- `document-service` 배포 시 `terraform/aws`에서 `terraform output buckets`를 실행해 `contracts` 버킷 이름을 확인하고 `STORAGE_BUCKET` 환경 변수에 주입한다.
- 외부 모의 금융(오픈뱅킹·모의 은행)은 `enable_mock_finance = true`일 때 독립 VPC 2개·EC2 및 VPC Peering이 함께 구성된다. 관리자 웹은 CloudFront 기본 도메인을 사용하며 빌드 산출물을 별도 업로드한다.

### 4. Gateway 외부 공개

같은 네임스페이스에 `gateway-service` Kubernetes Service와 정상 응답하는 Pod를 먼저 배포한다. 서울 리전에서 도메인에 맞는 발급 완료 ACM 인증서를 준비한다. `terraform/platform/envs/$stageName.tfvars`(`envs/$stageName.tfvars.example`에서 복사)에서 `gateway` 블록의 주석을 해제해 실제 호스트, 인증서 ARN, Service의 `port`와 같은 값인 `service_port`, 인증 없이 200을 반환하는 상태 확인 경로를 넣는다. 3단계의 platform 계획과 적용을 반복한다.

컨트롤러가 Ingress를 보고 공개 ALB와 IP 대상 그룹을 만든다. `kubectl -n $cluster get ingress gateway`에서 확인한 ALB 주소로 DNS를 연결하고 HTTPS와 WSS, WAF 차단 기록을 점검한다. Controller를 올릴 때는 [공식 IAM 정책](https://github.com/kubernetes-sigs/aws-load-balancer-controller/blob/v3.7.1/docs/install/iam_policy.json)과 CRD도 버전에 맞게 확인한다.

환경을 바꿀 때는 별도 작업 디렉터리와 상태 키를 사용하고 VPC 주소 중복을 확인한다. 복구 시 직전 코드로 plan을 검토한다. 철거는 platform부터 진행해 ALB 삭제를 확인하고 AWS 단계로 넘어간다. RDS 삭제 보호와 최종 스냅샷 이름, 보존된 Kafka 볼륨, 버전 관리 버킷과 ECR 데이터는 철거 전에 확인한다.
