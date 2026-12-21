################################################################################
# 공통
################################################################################

variable "aws_region" {
  description = "AWS 리전"
  type        = string
  default     = "ap-northeast-2"
}

variable "service_name" {
  description = "리소스 이름 prefix. 리소스 이름은 <service_name>-<environment>-<app key> 형식"
  type        = string
}

variable "environment" {
  description = "환경 이름 (dev, stg, prd 등)"
  type        = string
}

variable "tags" {
  description = "모든 리소스에 붙일 공통 태그"
  type        = map(string)
  default     = {}
}

################################################################################
# 공유 네트워크 (VPC, subnet 은 모든 앱이 공유)
################################################################################

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "alb_subnet_ids" {
  description = "internal ALB 를 배치할 private subnet ID 목록 (2개 AZ 이상)"
  type        = list(string)

  validation {
    condition     = length(var.alb_subnet_ids) >= 2
    error_message = "ALB 는 최소 2개 subnet(AZ)이 필요합니다."
  }
}

variable "instance_subnet_ids" {
  description = "ASG 인스턴스를 배치할 private subnet ID 목록"
  type        = list(string)
}

################################################################################
# 앱별 값이 비어 있을 때 쓰는 기본값
################################################################################

variable "default_allowed_cidr_blocks" {
  description = "앱에 allowed_cidr_blocks 가 없을 때 ALB 접근을 허용할 CIDR (사내망, VPN 등)"
  type        = list(string)
  default     = []
}

variable "default_certificate_arn" {
  description = "앱에 certificate_arn 이 없을 때 사용할 ACM 인증서 ARN (예: *.internal.example.com). null 이면 HTTP(80)만 사용"
  type        = string
  default     = null
}

variable "route53_zone_id" {
  description = "ALB alias record 를 만들 Route53 private hosted zone ID. null 이면 DNS record 를 만들지 않음"
  type        = string
  default     = null
}

variable "base_domain" {
  description = "앱에 dns_name 이 없을 때 <app key>.<base_domain> 으로 record 생성"
  type        = string
  default     = null
}

variable "ebs_kms_key_id" {
  description = "EBS 암호화 KMS key ARN. null 이면 AWS 관리형 키(aws/ebs) 사용"
  type        = string
  default     = null
}

################################################################################
# AMI 조회 방식
################################################################################

variable "ami_owners" {
  description = "Packer AMI 를 소유한 계정 ID 목록. 같은 계정에서 빌드하면 [\"self\"]"
  type        = list(string)
  default     = ["self"]
}

variable "ami_lookup_mode" {
  description = <<-EOT
    버전으로 AMI 를 찾는 방법.
      tag  : tag:Name = <ami_name>, tag:Version = <version> 으로 조회 (AMI 를 소유한 계정에서만 동작)
      name : AMI 이름이 "<ami_name>-<version>*" 인 것을 조회 (다른 계정에서 공유받은 AMI 일 때 사용)
  EOT
  type        = string
  default     = "tag"

  validation {
    condition     = contains(["tag", "name"], var.ami_lookup_mode)
    error_message = "ami_lookup_mode 는 tag 또는 name 이어야 합니다."
  }
}

################################################################################
# 앱 정의 (사람이 PR 로 관리)
################################################################################

variable "apps" {
  description = "배포할 앱 목록. key = 앱 이름. 앱마다 ALB, SG, TG, LT, ASG 가 따로 만들어짐"
  type = map(object({
    # --- AMI ---
    # ami_id 와 ami_version 중 하나를 지정. app_versions 에 값이 있으면 그 값이 우선.
    ami_id      = optional(string)
    ami_name    = optional(string) # null 이면 앱 key 사용
    ami_version = optional(string)

    # --- 접근 제어 (ALB SG ingress) ---
    allowed_cidr_blocks        = optional(list(string)) # null 이면 default_allowed_cidr_blocks
    allowed_security_group_ids = optional(list(string), [])
    allowed_prefix_list_ids    = optional(list(string), [])

    # --- ALB / Listener ---
    certificate_arn            = optional(string) # null 이면 default_certificate_arn
    ssl_policy                 = optional(string, "ELBSecurityPolicy-TLS13-1-2-2021-06")
    idle_timeout               = optional(number, 60)
    enable_deletion_protection = optional(bool, true)
    access_logs_bucket         = optional(string)
    dns_name                   = optional(string) # null 이면 <key>.<base_domain>

    # --- Target Group ---
    app_port              = optional(number, 8080)
    app_protocol          = optional(string, "HTTP")
    health_check_path     = optional(string, "/health")
    health_check_matcher  = optional(string, "200")
    health_check_interval = optional(number, 15)
    health_check_timeout  = optional(number, 5)
    healthy_threshold     = optional(number, 2)
    unhealthy_threshold   = optional(number, 3)
    deregistration_delay  = optional(number, 30)

    # --- 인스턴스 SG egress ---
    egress_cidr_blocks = optional(list(string), ["0.0.0.0/0"])

    # --- Launch Template ---
    instance_type              = optional(string, "t3.medium")
    root_device_name           = optional(string, "/dev/xvda") # Ubuntu 계열은 /dev/sda1
    root_volume_size           = optional(number, 30)
    root_volume_type           = optional(string, "gp3")
    user_data                  = optional(string) # 평문. base64 인코딩은 코드에서 처리
    detailed_monitoring        = optional(bool, false)
    iam_instance_profile_name  = optional(string) # null 이면 앱별 role/profile 생성
    additional_iam_policy_arns = optional(list(string), [])

    # --- ASG / 배포 ---
    min_size                  = optional(number, 2)
    max_size                  = optional(number, 4)
    desired_capacity          = optional(number) # null 이면 Terraform 이 관리하지 않음 (오토스케일링 사용 시 권장)
    health_check_grace_period = optional(number, 300)
    termination_policies      = optional(list(string), ["OldestLaunchTemplate", "OldestInstance"])
    instance_warmup           = optional(number, 300)
    min_healthy_percentage    = optional(number, 100)
    max_healthy_percentage    = optional(number, 200)
    auto_rollback             = optional(bool, true)
    scaling_cpu_target        = optional(number) # null 이면 오토스케일링 정책 없음
  }))

  validation {
    condition = alltrue([
      for k, _ in var.apps : can(regex("^[a-z0-9]([a-z0-9-]{0,14}[a-z0-9])?$", k))
    ])
    error_message = "앱 key 는 소문자, 숫자, - 로 16자 이하이며 - 로 시작하거나 끝날 수 없습니다."
  }

  validation {
    condition = alltrue([
      for a in values(var.apps) : a.min_size <= a.max_size
    ])
    error_message = "min_size 는 max_size 보다 클 수 없습니다."
  }

  validation {
    condition = alltrue([
      for a in values(var.apps) :
      a.max_healthy_percentage - a.min_healthy_percentage <= 100 &&
      a.max_healthy_percentage >= 100 && a.max_healthy_percentage <= 200
    ])
    error_message = "max_healthy_percentage 는 100~200 이고, min_healthy_percentage 와의 차이가 100 이하여야 합니다."
  }

  validation {
    condition = alltrue([
      for a in values(var.apps) : a.health_check_timeout < a.health_check_interval
    ])
    error_message = "health_check_timeout 은 health_check_interval 보다 작아야 합니다."
  }
}

################################################################################
# 배포 버전 (CI 가 갱신)
################################################################################

variable "app_versions" {
  description = <<-EOT
    앱별 배포 버전. key = 앱 이름, value = 버전 문자열(예: "1.4.2") 또는 AMI ID(예: "ami-0abc...").
    값이 있으면 apps[*].ami_id / ami_version 보다 우선한다.
    CI 가 versions.auto.tfvars.json 으로 이 값만 갱신하도록 apps 와 분리했다.
  EOT
  type        = map(string)
  default     = {}
}
