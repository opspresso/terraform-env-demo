################################################################################
# Launch Template
# AMI 가 바뀌면 새 버전이 만들어지고, ASG 가 latest_version 을 참조하므로
# instance_refresh 가 자동으로 rolling 교체를 시작한다.
################################################################################

resource "aws_launch_template" "app" {
  for_each = local.apps

  name                   = each.value.name
  image_id               = local.ami_ids[each.key]
  instance_type          = each.value.instance_type
  update_default_version = true
  vpc_security_group_ids = [aws_security_group.instance[each.key].id]
  user_data              = each.value.user_data != null ? base64encode(each.value.user_data) : null

  iam_instance_profile {
    name = local.instance_profile_names[each.key]
  }

  # IMDSv2 강제 (고정)
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  monitoring {
    enabled = each.value.detailed_monitoring
  }

  block_device_mappings {
    device_name = each.value.root_device_name

    ebs {
      volume_size           = each.value.root_volume_size
      volume_type           = each.value.root_volume_type
      encrypted             = true # 고정
      kms_key_id            = var.ebs_kms_key_id
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags = merge(var.tags, {
      Name        = each.value.name
      App         = each.key
      AppVersion  = coalesce(each.value.version_ref, "unknown")
      Service     = var.service_name
      Environment = var.environment
    })
  }

  tag_specifications {
    resource_type = "volume"
    tags = merge(var.tags, {
      Name        = each.value.name
      App         = each.key
      Service     = var.service_name
      Environment = var.environment
    })
  }

  tags = {
    Name       = each.value.name
    App        = each.key
    AppVersion = coalesce(each.value.version_ref, "unknown")
  }

  lifecycle {
    precondition {
      condition     = local.ami_ids[each.key] != null
      error_message = "앱 ${each.key}: AMI 를 결정할 수 없습니다. apps.${each.key}.ami_id / ami_version 또는 app_versions[\"${each.key}\"] 를 지정하세요."
    }
  }
}

################################################################################
# Auto Scaling Group
################################################################################

resource "aws_autoscaling_group" "app" {
  for_each = local.apps

  name                      = each.value.name
  min_size                  = each.value.min_size
  max_size                  = each.value.max_size
  desired_capacity          = each.value.desired_capacity
  vpc_zone_identifier       = var.instance_subnet_ids
  target_group_arns         = [aws_lb_target_group.app[each.key].arn]
  health_check_type         = "ELB" # 고정
  health_check_grace_period = each.value.health_check_grace_period
  termination_policies      = each.value.termination_policies

  enabled_metrics = [
    "GroupMinSize",
    "GroupMaxSize",
    "GroupDesiredCapacity",
    "GroupInServiceInstances",
    "GroupPendingInstances",
    "GroupTerminatingInstances",
    "GroupTotalInstances",
  ]

  launch_template {
    id = aws_launch_template.app[each.key].id
    # $Latest 대신 명시적 버전 번호 사용: 변경이 plan 에 드러나고 auto_rollback 이 동작함
    version = aws_launch_template.app[each.key].latest_version
  }

  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = each.value.min_healthy_percentage
      max_healthy_percentage = each.value.max_healthy_percentage
      instance_warmup        = each.value.instance_warmup
      auto_rollback          = each.value.auto_rollback
      skip_matching          = true
    }
  }

  tag {
    key                 = "Name"
    value               = each.value.name
    propagate_at_launch = false # 인스턴스 태그는 launch template 에서 붙임
  }

  tag {
    key                 = "App"
    value               = each.key
    propagate_at_launch = false
  }

  dynamic "tag" {
    for_each = merge(var.tags, {
      Service     = var.service_name
      Environment = var.environment
    })

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = false
    }
  }
}

################################################################################
# 오토스케일링 (CPU target tracking, 선택)
################################################################################

resource "aws_autoscaling_policy" "cpu" {
  for_each = local.apps_scaling

  name                   = "${each.value.name}-cpu"
  autoscaling_group_name = aws_autoscaling_group.app[each.key].name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = each.value.scaling_cpu_target
  }
}
