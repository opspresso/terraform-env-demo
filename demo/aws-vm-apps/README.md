# aws-vm-apps

하나의 Terraform state 에서 **N 개의 사내(internal) 앱**을 EC2 기반으로 배포하는 Terraform 코드입니다.
앱마다 internal ALB, Security Group, Target Group, Launch Template, Auto Scaling Group 이 따로 만들어지고, VPC 와 subnet 은 모든 앱이 공유합니다.

새 버전은 Packer 로 만든 AMI 로 배포합니다. 앱별 **버전(tag)** 이나 **AMI ID** 만 바꾸면 ASG instance refresh 가 rolling 교체를 수행합니다.

## 구성

```
                     shared VPC / subnets
┌──────────────────────────────────────────────────────────────┐
│                                                              │
│  [사내망 CIDR / SG / prefix list]                            │
│        │ 80, 443                                             │
│        ▼                                                     │
│  ┌─ app: api ───────────────────────────────────────────┐    │
│  │ ALB SG → internal ALB → Listener → TG                │    │
│  │                                     │ app_port       │    │
│  │                                     ▼                │    │
│  │               Instance SG ← ASG ← Launch Template    │    │
│  │                                     (Packer AMI)     │    │
│  └──────────────────────────────────────────────────────┘    │
│  ┌─ app: admin ─┐  ┌─ app: worker ─┐  ...                    │
│  └──────────────┘  └───────────────┘                         │
│                                                              │
│  Route53 private zone: api.internal.example.com → ALB(alias) │
└──────────────────────────────────────────────────────────────┘
```

앱마다 생성되는 리소스는 다음과 같습니다.

| 리소스 | 이름 | 비고 |
|---|---|---|
| `aws_lb` | `<service>-<env>-<app>` | `internal = true` 고정 |
| `aws_security_group` | `...-alb`, `...-instance` | 인스턴스는 자기 ALB 에서 오는 `app_port` 만 허용 |
| `aws_lb_target_group` | `name_prefix` 사용 | 포트를 바꿀 때 새 TG 를 먼저 생성 |
| `aws_lb_listener` | 80 / 443 | 인증서가 있으면 80 → 443 redirect |
| `aws_launch_template` | `<service>-<env>-<app>` | IMDSv2, EBS 암호화 고정 |
| `aws_autoscaling_group` | `<service>-<env>-<app>` | ELB health check, instance refresh |
| `aws_iam_role` / `instance_profile` | `...-ec2` | `iam_instance_profile_name` 을 지정하지 않은 앱만 생성 |
| `aws_autoscaling_policy` | `...-cpu` | `scaling_cpu_target` 을 지정한 앱만 생성 |
| `aws_route53_record` | `dns_name` | `route53_zone_id` 가 있을 때만 생성 |

## 파일 구조

```
.
├── .terraform-version
├── 00-variables.tf      # 공유 변수, apps(map), app_versions(map)
├── 02-backend.tf        # Terraform / provider 버전, S3 backend, AWS provider
├── 03-locals.tf         # 리전, 공통 태그, 기본값 적용, AMI 결정 로직
├── 10-ami.tf            # Packer AMI 조회 (tag 또는 name)
├── 15-iam.tf            # 인스턴스 role / profile
├── 20-sg.tf             # ALB SG, Instance SG, rule 단위 리소스
├── 30-alb.tf            # ALB, Target Group, Listener
├── 40-asg.tf            # Launch Template, ASG, 오토스케일링 정책
├── 80-r53.tf            # private zone alias record
├── 99-outputs.tf
├── policies/trust/ec2.json  # 인스턴스 role 의 신뢰 정책
├── examples/
│   ├── apps.auto.tfvars           # 구조 설정 예시 (사람이 PR 로 관리)
│   └── versions.auto.tfvars.json  # 배포 버전 예시 (CI 가 갱신)
└── scripts/
    ├── bump-version.sh  # 앱 하나의 버전만 갱신
    └── wait-refresh.sh  # instance refresh 완료 대기
```

## 변수

### 공유 변수

| 변수 | 타입 | 기본값 | 설명 |
|---|---|---|---|
| `service_name` | string | (필수) | 이름 prefix |
| `environment` | string | (필수) | dev / stg / prd |
| `tags` | map(string) | `{}` | 공통 태그 |
| `vpc_id` | string | (필수) | 공유 VPC |
| `alb_subnet_ids` | list(string) | (필수) | ALB 용 private subnet, 2개 이상 |
| `instance_subnet_ids` | list(string) | (필수) | 인스턴스용 private subnet |
| `default_allowed_cidr_blocks` | list(string) | `[]` | 앱별 값이 없을 때 쓰는 허용 CIDR |
| `default_certificate_arn` | string | `null` | 앱별 값이 없을 때 쓰는 인증서 |
| `route53_zone_id` | string | `null` | private hosted zone |
| `base_domain` | string | `null` | `<app>.<base_domain>` |
| `ebs_kms_key_id` | string | `null` | EBS 암호화 KMS key |
| `ami_owners` | list(string) | `["self"]` | Packer AMI 를 소유한 계정 |
| `ami_lookup_mode` | string | `tag` | `tag` 또는 `name` |

### `apps` (앱별, map)

key 는 앱 이름입니다. 소문자, 숫자, `-` 로 16자 이하여야 합니다. 대부분 `optional()` 기본값이 있으니 필요한 값만 적으면 됩니다.

| 그룹 | 필드 | 기본값 |
|---|---|---|
| AMI | `ami_id`, `ami_name`(=key), `ami_version` | – |
| 접근 제어 | `allowed_cidr_blocks`(=default), `allowed_security_group_ids`, `allowed_prefix_list_ids` | `[]` |
| ALB | `certificate_arn`(=default), `ssl_policy`, `idle_timeout`, `enable_deletion_protection`, `access_logs_bucket`, `dns_name` | TLS13-1-2, 60, true |
| TG | `app_port`, `app_protocol`, `health_check_*`, `healthy_threshold`, `unhealthy_threshold`, `deregistration_delay` | 8080, HTTP, `/health`, 30 |
| 인스턴스 | `instance_type`, `root_device_name`, `root_volume_size`, `root_volume_type`, `user_data`, `detailed_monitoring`, `egress_cidr_blocks` | t3.medium, `/dev/xvda`, 30, gp3 |
| IAM | `iam_instance_profile_name`, `additional_iam_policy_arns` | null → SSM + CloudWatch role 생성 |
| ASG | `min_size`, `max_size`, `desired_capacity`, `health_check_grace_period`, `termination_policies` | 2, 4, null, 300 |
| 배포 | `instance_warmup`, `min_healthy_percentage`, `max_healthy_percentage`, `auto_rollback` | 300, 100, 200, true |
| 스케일링 | `scaling_cpu_target` | null |

`desired_capacity` 를 `null` 로 두면 Terraform 이 이 값을 관리하지 않습니다. 오토스케일링 정책이 바꾼 값을 다음 apply 에서 되돌리지 않도록 하려면 null 로 두세요.

### `app_versions` (배포 버전, map)

```json
{ "app_versions": { "api": "1.4.2", "worker": "ami-0123456789abcdef0" } }
```

AMI 는 아래 우선순위로 결정됩니다.

1. `app_versions[<app>]`
2. `apps.<app>.ami_id`
3. `apps.<app>.ami_version`

값이 `ami-` 로 시작하면 AMI ID 로 바로 쓰고, 그렇지 않으면 버전 문자열로 보고 AMI 를 조회합니다.

## Packer AMI 규칙

`ami_lookup_mode` 에 맞춰 Packer 에서 태그와 이름을 붙여 주세요.

```hcl
source "amazon-ebs" "app" {
  ami_name = "${var.app_name}-${var.app_version}-{{timestamp}}"   # name 모드에서 사용

  tags = {
    Name    = var.app_name      # tag 모드에서 사용
    Version = var.app_version
  }
}
```

> **주의** AMI 태그는 다른 계정과 공유되지 않습니다. 빌드 계정에서 만든 AMI 를 서비스 계정에 공유해서 쓴다면, 서비스 계정에서는 `tag:` 필터로 AMI 를 찾을 수 없습니다. 이 경우 `ami_lookup_mode = "name"` 을 쓰거나, `app_versions` 에 AMI ID 를 직접 넣으세요.

## 사용법

### 처음 구성

```bash
cp examples/apps.auto.tfvars .
cp examples/versions.auto.tfvars.json .
# 값 수정 후
terraform init
terraform plan
```

state 는 `02-backend.tf` 의 S3 backend 에 저장합니다. 리전은 `03-locals.tf` 의 `local.region` 입니다. 바꿀 때는 새 state 로 시작하세요.

TFE workspace 에서 실행하려면 `02-backend.tf` 의 `backend "s3"` 블록을 `cloud` 블록으로 바꾸세요. 두 블록은 함께 쓸 수 없습니다. AWS 인증은 workspace 의 dynamic credentials(OIDC) 사용을 권장합니다. 아래의 CI 배포 절차와 운영 시 주의점에서 TFE 를 언급한 항목은 이 구성을 전제로 합니다.

### 앱 추가

`apps.auto.tfvars` 에 key 를 하나 추가하고 `app_versions` 에 버전을 넣은 뒤 PR 을 올립니다.

### 새 버전 배포 (CI)

```bash
# 1. Packer 빌드
packer build -var app_name=api -var app_version=1.4.3 .

# 2. 버전 갱신 (버전 문자열이나 AMI ID)
./scripts/bump-version.sh api 1.4.3
#   또는 Packer manifest 의 AMI ID
./scripts/bump-version.sh api "$(jq -r '.builds[-1].artifact_id' manifest.json | cut -d: -f2)"

# 3. 커밋, 푸시 → TFE run → apply
git commit -am "deploy(api): 1.4.3" && git push

# 4. (선택) rolling 교체 완료 대기
./scripts/wait-refresh.sh "$(terraform output -json asg_names | jq -r .api)"
```

apply 이후에는 다음 순서로 교체가 진행됩니다.

1. Launch Template 에 새 버전이 만들어집니다.
2. ASG 의 `launch_template.version` 이 바뀌면서 instance refresh 가 시작됩니다.
3. `max_healthy_percentage = 200` 이므로 새 인스턴스가 먼저 떠서 healthy 상태가 된 뒤 기존 인스턴스가 내려갑니다.
4. 교체가 실패하면 `auto_rollback = true` 설정에 따라 이전 Launch Template 버전으로 되돌아갑니다.

### 롤백

`versions.auto.tfvars.json` 커밋을 revert 하거나 이전 버전으로 `bump-version.sh` 를 다시 실행하면 됩니다.

## 운영 시 주의점

- **TFE HCL 변수는 부분 수정이 안 됩니다.** workspace 변수로 `apps` 를 넣으면 앱 하나를 바꿀 때도 전체 값을 다시 넣어야 합니다. 구조는 `apps.auto.tfvars`, 버전은 `versions.auto.tfvars.json` 으로 VCS 에 두는 방식을 권장합니다.
- **blast radius**: 앱 하나만 배포해도 plan 은 workspace 전체를 대상으로 돕니다. 다른 앱에 drift 가 있으면 그것도 함께 적용되므로, plan 의 변경 대상이 해당 앱의 `["<app>"]` 리소스뿐인지 확인하는 정책(Sentinel/OPA)이나 리뷰 단계를 두세요.
- **동시 배포**: 한 workspace 에서는 run 이 순서대로 처리됩니다. 여러 앱을 같은 시간대에 배포하면 대기가 생깁니다.
- **instance refresh 는 비동기**입니다. apply 가 성공했다고 교체가 끝난 것은 아니므로, 완료 여부는 `wait-refresh.sh` 로 확인하세요. 교체가 진행 중일 때 다시 apply 하면 새 refresh 가 기존 것을 취소하고 다시 시작합니다.
- **앱 제거**: `apps` 에서 key 를 빼면 해당 앱의 ALB, ASG 등이 모두 destroy 됩니다. ALB 는 `enable_deletion_protection = true` 가 기본값이므로, 먼저 false 로 바꿔 apply 한 뒤 key 를 제거하세요.
- **쿼터**: 앱마다 ALB 1개와 SG 2개가 생성됩니다. 리전당 ALB(기본 50개), VPC 당 SG 수, SG 당 rule 수 한도를 확인하세요.
- **subnet IP**: instance refresh 중에는 인스턴스가 일시적으로 최대 두 배까지 늘어납니다. 공유 subnet 에 그만큼의 여유 IP 가 있어야 합니다.
- **이름 길이**: ALB 이름 `<service>-<env>-<app>` 은 32자 이하여야 합니다. 넘으면 precondition 에서 실패합니다.
- **root device**: Amazon Linux 는 `/dev/xvda`, Ubuntu 는 `/dev/sda1` 입니다. AMI 와 맞지 않으면 볼륨 설정이 무시되거나 볼륨이 하나 더 붙습니다.

## 요구 사항

- Terraform `1.17.3`, AWS provider `6.75.0` (`02-backend.tf` 에 고정)
