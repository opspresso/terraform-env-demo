# 버전 문자열로 Packer AMI 조회
#   ami_lookup_mode = "tag"  : tag:Name / tag:Version (AMI 소유 계정에서만 동작, 공유된 AMI 는 tag 가 보이지 않음)
#   ami_lookup_mode = "name" : AMI 이름 "<ami_name>-<version>*"
data "aws_ami" "app" {
  for_each = local.apps_ami_lookup

  most_recent = true
  owners      = var.ami_owners

  dynamic "filter" {
    for_each = var.ami_lookup_mode == "tag" ? {
      "tag:Name"    = each.value.ami_name
      "tag:Version" = each.value.version_ref
      } : {
      "name" = "${each.value.ami_name}-${each.value.version_ref}*"
    }

    content {
      name   = filter.key
      values = [filter.value]
    }
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}
