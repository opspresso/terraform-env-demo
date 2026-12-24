# 예시: 사람이 PR 로 관리하는 구조 설정
# 루트 디렉터리로 복사해서 사용 (TFE 는 *.auto.tfvars 를 자동으로 읽음)

service_name = "platform"
environment  = "prd"

tags = {
  Owner = "sre"
}

# --- 공유 네트워크 ---
vpc_id              = "vpc-0123456789abcdef0"
alb_subnet_ids      = ["subnet-0aaa1111", "subnet-0bbb2222", "subnet-0ccc3333"]
instance_subnet_ids = ["subnet-0aaa1111", "subnet-0bbb2222", "subnet-0ccc3333"]

# --- 앱 기본값 ---
default_allowed_cidr_blocks = ["10.0.0.0/8"]                                                 # 사내망 / VPN
default_certificate_arn     = "arn:aws:acm:ap-northeast-2:111122223333:certificate/xxxxxxxx" # *.internal.example.com
route53_zone_id             = "Z0123456789ABCDEFGHIJ"
base_domain                 = "internal.example.com"

# --- AMI 조회 ---
ami_owners      = ["self"]
ami_lookup_mode = "tag" # 다른 계정에서 공유받은 AMI 라면 "name"

# --- 앱 정의 ---
apps = {
  # 기본값을 거의 그대로 쓰는 앱
  api = {
    ami_name           = "api"
    app_port           = 8080
    health_check_path  = "/actuator/health"
    instance_type      = "m7g.large"
    min_size           = 2
    max_size           = 6
    scaling_cpu_target = 60
  }

  # 접근 대상을 좁히고, 인증서와 DNS 를 따로 쓰는 앱
  admin = {
    ami_name                   = "admin"
    app_port                   = 3000
    health_check_path          = "/healthz"
    instance_type              = "t3.small"
    allowed_cidr_blocks        = ["10.10.0.0/16"] # 사무실 대역만
    allowed_security_group_ids = ["sg-0bastion0000000000"]
    certificate_arn            = "arn:aws:acm:ap-northeast-2:111122223333:certificate/yyyyyyyy"
    dns_name                   = "admin.corp.example.com"
    min_size                   = 1
    max_size                   = 2
    desired_capacity           = 1
    min_healthy_percentage     = 100
    max_healthy_percentage     = 200
  }

  # 배치성 워커: Ubuntu 기반, 추가 IAM 권한
  worker = {
    ami_name                   = "worker"
    app_port                   = 9000
    health_check_path          = "/ping"
    root_device_name           = "/dev/sda1"
    root_volume_size           = 100
    additional_iam_policy_arns = ["arn:aws:iam::111122223333:policy/worker-s3-access"]
    enable_deletion_protection = false
  }
}
