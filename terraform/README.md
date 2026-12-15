# 바로바로 서울 리전 인프라

구성도 v2.4의 바로바로 VPC를 기준으로 한다. 환경마다 클러스터, 데이터 계층, ECR과 상태 경로가 분리된다. 우선 dev 하나만 계획한다. 로컬 구문 검사와 모의 테스트를 통과했으며 실제 AWS 계획과 배포 검증은 남아 있다.

| 실행 위치 | 관리 대상 |
| --- | --- |
| `bootstrap` | 계정당 한 번 준비할 비공개 S3 상태 버킷, 버전 관리, 암호화 |
| `aws` | 공개·앱·데이터 서브넷 각 3개, NAT 인스턴스와 EIP, S3 Gateway Endpoint, EKS와 Pod Identity, RDS, Valkey, ECR, 계약 PDF 버킷, 관리자 웹 S3·CloudFront OAC |
| `platform` | AWS Load Balancer Controller, Cluster Autoscaler, Kafka와 EBS, AI Pod 보안 그룹 연결, 선택한 Gateway의 HTTPS Ingress와 리전 WAF |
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
helm lint terraform/platform/chart --set aiSecurityGroup=sg-00000000000000000 --set clusterId=abcdefghijklmnopqrstuv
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

### 2. AWS 기반 리소스

`terraform/aws/terraform.tfvars.example`을 같은 폴더의 `terraform.tfvars`로 복사한다. 기본 EKS API는 사설망 전용이다. 개발 PC에서 다음 단계를 실행하려면 `operator_cidrs`에 해당 PC의 공인 IPv4 한 개를 /32로 넣거나 VPC 내부에서 실행한다. AWS CLI와 Terraform은 같은 계정과 클러스터 생성 주체를 사용한다.

```powershell
$stageName = $env:TF_VAR_environment
terraform -chdir=terraform/aws init -reconfigure "-backend-config=bucket=$bucket" "-backend-config=key=barobaro/$stageName/aws.tfstate" -backend-config=region=ap-northeast-2
terraform -chdir=terraform/aws plan -out=aws.tfplan
terraform -chdir=terraform/aws apply aws.tfplan
terraform -chdir=terraform/aws output
```

계획 시 `valkey_auth_token`에 비밀 저장소에서 가져온 고정 임의값(영숫자 32~128자)을 입력한다. 자동화 시 `TF_VAR_valkey_auth_token`으로 주입한다. RDS 관리자 암호는 RDS가 Secrets Manager에서 관리한다. 서비스 계정과 스키마 생성은 DB 담당 작업이다.

기본 사양은 검토용이다. 환경마다 EKS 클러스터는 1개이며 사설 관리형 워커는 서울 리전 A·B·C에 `m6i.large` 한 대씩 배치한다. A와 C에 한 대씩 더 늘릴 수 있다. 첫 배포 전에 [eks.tf](aws/eks.tf#L94)의 `instance_types`에서 타입을 선택한다. 배포 후 타입을 바꿀 때는 새 노드 그룹으로 Pod를 옮기며, Kafka 볼륨을 연결할 B 영역의 워커를 유지한다. NAT t3.small 한 대가 세 AZ의 외부 송신을 담당하므로 장애 시 외부 API 접근이 중단될 수 있다. 업무 MariaDB 11.4는 Multi-AZ, AI PostgreSQL 17은 단일 AZ, 두 DB는 db.t4g.medium이다. Valkey 8.1은 cache.t4g.small 기본 노드와 복제본 각 1대, TLS와 자동 장애 조치를 사용한다.

### 3. EKS 내부 설치

```powershell
$cluster = terraform -chdir=terraform/aws output -raw cluster_name
aws eks update-kubeconfig --region ap-northeast-2 --name $cluster
kubectl get nodes -L topology.kubernetes.io/zone
terraform -chdir=terraform/platform init -reconfigure "-backend-config=bucket=$bucket" "-backend-config=key=barobaro/$stageName/platform.tfstate" -backend-config=region=ap-northeast-2
terraform -chdir=terraform/platform plan -out=platform.tfplan
terraform -chdir=terraform/platform apply platform.tfplan
kubectl -n kube-system get deployment aws-load-balancer-controller cluster-autoscaler ebs-csi-controller
kubectl -n $cluster get pods,svc,pvc
kubectl -n $cluster exec kafka-0 -- /opt/kafka/bin/kafka-broker-api-versions.sh --bootstrap-server kafka:9092
```

- Kafka는 로컬과 같은 Apache Kafka 3.9.1이다. AZ B의 단일 KRaft 브로커와 암호화한 gp3 30Gi를 사용한다. 같은 네임스페이스에서 `kafka:9092`로 연결한다. 내부 평문 통신이며 브로커 장애 시 서비스가 중단된다. 운영 전 복제, TLS와 접근 제어를 별도로 검토한다. 기존 볼륨을 다시 쓰려면 원래 KRaft ID와 PVC를 유지한다.
- AI Pod에는 `app.kubernetes.io/name: ai-service` 라벨을 지정한다. 문서 서비스는 같은 네임스페이스에 `document-service` ServiceAccount를 만들어 사용한다. 서비스 코드와 DB 자격 증명, 애플리케이션 배포, Argo CD 및 모니터링 설치는 별도 작업이다.
- 모의 은행과 오픈뱅킹의 ECR만 준비한다. 별도 금융 VPC와 피어링은 연동 방식과 주소 확정 후 구성한다. 관리자 웹은 CloudFront 기본 도메인을 사용하며 빌드 산출물을 별도 업로드한다.

### 4. Gateway 외부 공개

같은 네임스페이스에 `gateway-service` Kubernetes Service와 정상 응답하는 Pod를 먼저 배포한다. 서울 리전에서 도메인에 맞는 발급 완료 ACM 인증서를 준비한다. `platform/terraform.tfvars.example`을 `platform/terraform.tfvars`로 복사하고 주석을 해제해 실제 호스트, 인증서 ARN, Service의 `port`와 같은 값인 `service_port`, 인증 없이 200을 반환하는 상태 확인 경로를 넣는다. 3단계의 platform 계획과 적용을 반복한다.

컨트롤러가 Ingress를 보고 공개 ALB와 IP 대상 그룹을 만든다. `kubectl -n $cluster get ingress gateway`에서 확인한 ALB 주소로 DNS를 연결하고 HTTPS와 WSS, WAF 차단 기록을 점검한다. Controller를 올릴 때는 [공식 IAM 정책](https://github.com/kubernetes-sigs/aws-load-balancer-controller/blob/v3.7.1/docs/install/iam_policy.json)과 CRD도 버전에 맞게 확인한다.

환경을 바꿀 때는 별도 작업 디렉터리와 상태 키를 사용하고 VPC 주소 중복을 확인한다. 복구 시 직전 코드로 plan을 검토한다. 철거는 platform부터 진행해 ALB 삭제를 확인하고 AWS 단계로 넘어간다. RDS 삭제 보호와 최종 스냅샷 이름, 보존된 Kafka 볼륨, 버전 관리 버킷과 ECR 데이터는 철거 전에 확인한다.
