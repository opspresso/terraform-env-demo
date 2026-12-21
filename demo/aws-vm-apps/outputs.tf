output "apps" {
  description = "앱별 주요 리소스 정보"
  value = {
    for k, a in local.apps : k => {
      version_ref             = a.version_ref
      ami_id                  = local.ami_ids[k]
      launch_template_id      = aws_launch_template.app[k].id
      launch_template_version = aws_launch_template.app[k].latest_version
      asg_name                = aws_autoscaling_group.app[k].name
      alb_arn                 = aws_lb.app[k].arn
      alb_dns_name            = aws_lb.app[k].dns_name
      target_group_arn        = aws_lb_target_group.app[k].arn
      alb_security_group_id   = aws_security_group.alb[k].id
      instance_sg_id          = aws_security_group.instance[k].id
      url = (
        contains(keys(local.apps_dns), k)
        ? "${a.certificate_arn != null ? "https" : "http"}://${a.dns_name}"
        : "${a.certificate_arn != null ? "https" : "http"}://${aws_lb.app[k].dns_name}"
      )
    }
  }
}

output "asg_names" {
  description = "앱별 ASG 이름 (CI 에서 instance refresh 상태 확인용)"
  value       = { for k, v in aws_autoscaling_group.app : k => v.name }
}
