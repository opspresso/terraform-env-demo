locals {
  region = "ap-northeast-2"

  tags = merge(var.tags, {
    Service     = var.service_name
    Environment = var.environment
    ManagedBy   = "terraform"
  })

  name_prefix = "${var.service_name}-${var.environment}"

  # 앱별 값에 기본값을 채운 최종 설정
  apps = {
    for k, a in var.apps : k => merge(a, {
      name     = "${local.name_prefix}-${k}"
      ami_name = coalesce(a.ami_name, k)

      allowed_cidr_blocks = a.allowed_cidr_blocks != null ? a.allowed_cidr_blocks : var.default_allowed_cidr_blocks
      certificate_arn     = a.certificate_arn != null ? a.certificate_arn : var.default_certificate_arn

      dns_name = a.dns_name != null ? a.dns_name : (
        var.base_domain != null ? "${k}.${var.base_domain}" : null
      )

      # 배포 기준값: app_versions > ami_id > ami_version
      version_ref = lookup(var.app_versions, k, a.ami_id != null ? a.ami_id : a.ami_version)
    })
  }

  # version_ref 가 "ami-" 로 시작하면 AMI ID 로 그대로 사용
  ami_ids_direct = {
    for k, a in local.apps : k => a.version_ref
    if can(regex("^ami-[0-9a-f]+$", a.version_ref))
  }

  # 그 외는 버전 문자열로 보고 data.aws_ami 로 조회
  apps_ami_lookup = {
    for k, a in local.apps : k => a
    if a.version_ref != null && !contains(keys(local.ami_ids_direct), k)
  }

  ami_ids = {
    for k, _ in local.apps : k => (
      contains(keys(local.ami_ids_direct), k)
      ? local.ami_ids_direct[k]
      : try(data.aws_ami.app[k].id, null)
    )
  }

  # HTTPS 를 쓰는 앱 (인증서가 있는 앱)
  apps_https = { for k, a in local.apps : k => a if a.certificate_arn != null }

  # ALB 가 여는 포트
  listener_ports = {
    for k, a in local.apps : k => a.certificate_arn != null ? [80, 443] : [80]
  }

  # DNS record 를 만들 앱
  apps_dns = {
    for k, a in local.apps : k => a
    if var.route53_zone_id != null && a.dns_name != null
  }

  # 오토스케일링 정책을 붙일 앱
  apps_scaling = { for k, a in local.apps : k => a if a.scaling_cpu_target != null }
}
