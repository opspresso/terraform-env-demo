# private hosted zone 에 앱별 ALB alias record 생성
resource "aws_route53_record" "app" {
  for_each = local.apps_dns

  zone_id = var.route53_zone_id
  name    = each.value.dns_name
  type    = "A"

  alias {
    name                   = aws_lb.app[each.key].dns_name
    zone_id                = aws_lb.app[each.key].zone_id
    evaluate_target_health = true
  }
}
