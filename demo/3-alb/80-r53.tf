data "aws_route53_zone" "this" {
  for_each = var.domains

  name = each.key
}

resource "aws_route53_record" "public" {
  for_each = local.public_records

  zone_id = data.aws_route53_zone.this[each.value].zone_id
  name    = each.key
  type    = "A"

  alias {
    zone_id                = aws_lb.public.zone_id
    name                   = aws_lb.public.dns_name
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "internal" {
  for_each = local.internal_records

  zone_id = data.aws_route53_zone.this[each.value].zone_id
  name    = each.key
  type    = "A"

  alias {
    zone_id                = aws_lb.internal.zone_id
    name                   = aws_lb.internal.dns_name
    evaluate_target_health = false
  }
}
