# iam_instance_profile_name 을 지정하지 않은 앱은 앱별 role / instance profile 을 생성
# 기본 정책: SSM Session Manager 접속 + CloudWatch Agent

locals {
  apps_create_iam = { for k, a in local.apps : k => a if a.iam_instance_profile_name == null }

  default_instance_policy_arns = [
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/CloudWatchAgentServerPolicy",
  ]

  instance_role_policies = merge({}, [
    for k, a in local.apps_create_iam : {
      for p in distinct(concat(local.default_instance_policy_arns, a.additional_iam_policy_arns)) :
      "${k}|${p}" => { app = k, policy_arn = p }
    }
  ]...)

  instance_profile_names = {
    for k, a in local.apps : k => (
      a.iam_instance_profile_name != null
      ? a.iam_instance_profile_name
      : aws_iam_instance_profile.app[k].name
    )
  }
}

data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app" {
  for_each = local.apps_create_iam

  name               = "${each.value.name}-ec2"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json

  tags = { App = each.key }
}

resource "aws_iam_role_policy_attachment" "app" {
  for_each = local.instance_role_policies

  role       = aws_iam_role.app[each.value.app].name
  policy_arn = each.value.policy_arn
}

resource "aws_iam_instance_profile" "app" {
  for_each = local.apps_create_iam

  name = "${each.value.name}-ec2"
  role = aws_iam_role.app[each.key].name

  tags = { App = each.key }
}
