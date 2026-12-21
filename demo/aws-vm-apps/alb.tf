################################################################################
# Internal ALB (앱별)
################################################################################

resource "aws_lb" "app" {
  for_each = local.apps

  name               = each.value.name
  internal           = true # 사내 서비스: 고정
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb[each.key].id]
  subnets            = var.alb_subnet_ids

  idle_timeout               = each.value.idle_timeout
  enable_deletion_protection = each.value.enable_deletion_protection
  drop_invalid_header_fields = true

  dynamic "access_logs" {
    for_each = each.value.access_logs_bucket != null ? [1] : []

    content {
      bucket  = each.value.access_logs_bucket
      prefix  = each.value.name
      enabled = true
    }
  }

  tags = {
    Name = each.value.name
    App  = each.key
  }

  lifecycle {
    precondition {
      condition     = length(each.value.name) <= 32
      error_message = "ALB 이름(${each.value.name})이 32자를 넘습니다. service_name, environment, 앱 key 를 줄이세요."
    }
  }
}

################################################################################
# Target Group
# name_prefix + create_before_destroy: 포트/프로토콜 변경 시 새 TG 를 먼저 만들고 교체
################################################################################

resource "aws_lb_target_group" "app" {
  for_each = local.apps

  name_prefix          = substr(replace(each.key, "-", ""), 0, 6)
  port                 = each.value.app_port
  protocol             = each.value.app_protocol
  vpc_id               = var.vpc_id
  target_type          = "instance"
  deregistration_delay = each.value.deregistration_delay

  health_check {
    enabled             = true
    path                = each.value.health_check_path
    protocol            = each.value.app_protocol
    port                = "traffic-port"
    matcher             = each.value.health_check_matcher
    interval            = each.value.health_check_interval
    timeout             = each.value.health_check_timeout
    healthy_threshold   = each.value.healthy_threshold
    unhealthy_threshold = each.value.unhealthy_threshold
  }

  tags = {
    Name = each.value.name
    App  = each.key
  }

  lifecycle {
    create_before_destroy = true
  }
}

################################################################################
# Listener
#   인증서 있음: 443 HTTPS forward + 80 -> 443 redirect
#   인증서 없음: 80 HTTP forward
################################################################################

resource "aws_lb_listener" "http" {
  for_each = local.apps

  load_balancer_arn = aws_lb.app[each.key].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = each.value.certificate_arn != null ? "redirect" : "forward"
    target_group_arn = each.value.certificate_arn != null ? null : aws_lb_target_group.app[each.key].arn

    dynamic "redirect" {
      for_each = each.value.certificate_arn != null ? [1] : []

      content {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }

  tags = { App = each.key }
}

resource "aws_lb_listener" "https" {
  for_each = local.apps_https

  load_balancer_arn = aws_lb.app[each.key].arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = each.value.ssl_policy
  certificate_arn   = each.value.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app[each.key].arn
  }

  tags = { App = each.key }
}
