# 앱마다 SG 2개
#   [허용 CIDR / SG / prefix list] --80,443--> [ALB SG] --app_port--> [Instance SG]
# 규칙은 rule 단위 리소스로 만들어, CIDR 하나를 추가해도 SG 전체가 교체되지 않게 한다.

locals {
  alb_ingress_cidr_rules = merge({}, [
    for k, a in local.apps : {
      for pair in setproduct(a.allowed_cidr_blocks, local.listener_ports[k]) :
      "${k}|${pair[0]}|${pair[1]}" => { app = k, cidr = pair[0], port = pair[1] }
    }
  ]...)

  alb_ingress_sg_rules = merge({}, [
    for k, a in local.apps : {
      for pair in setproduct(a.allowed_security_group_ids, local.listener_ports[k]) :
      "${k}|${pair[0]}|${pair[1]}" => { app = k, sg_id = pair[0], port = pair[1] }
    }
  ]...)

  alb_ingress_pl_rules = merge({}, [
    for k, a in local.apps : {
      for pair in setproduct(a.allowed_prefix_list_ids, local.listener_ports[k]) :
      "${k}|${pair[0]}|${pair[1]}" => { app = k, pl_id = pair[0], port = pair[1] }
    }
  ]...)

  instance_egress_rules = merge({}, [
    for k, a in local.apps : {
      for cidr in a.egress_cidr_blocks :
      "${k}|${cidr}" => { app = k, cidr = cidr }
    }
  ]...)
}

################################################################################
# ALB SG
################################################################################

resource "aws_security_group" "alb" {
  for_each = local.apps

  name        = "${each.value.name}-alb"
  description = "Internal ALB for ${each.key}"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${each.value.name}-alb"
    App  = each.key
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_cidr" {
  for_each = local.alb_ingress_cidr_rules

  security_group_id = aws_security_group.alb[each.value.app].id
  description       = "Allow ${each.value.port} from ${each.value.cidr}"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = each.value.cidr
}

resource "aws_vpc_security_group_ingress_rule" "alb_sg" {
  for_each = local.alb_ingress_sg_rules

  security_group_id            = aws_security_group.alb[each.value.app].id
  description                  = "Allow ${each.value.port} from ${each.value.sg_id}"
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  referenced_security_group_id = each.value.sg_id
}

resource "aws_vpc_security_group_ingress_rule" "alb_prefix_list" {
  for_each = local.alb_ingress_pl_rules

  security_group_id = aws_security_group.alb[each.value.app].id
  description       = "Allow ${each.value.port} from ${each.value.pl_id}"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  prefix_list_id    = each.value.pl_id
}

resource "aws_vpc_security_group_egress_rule" "alb_to_instance" {
  for_each = local.apps

  security_group_id            = aws_security_group.alb[each.key].id
  description                  = "To ${each.key} instances"
  ip_protocol                  = "tcp"
  from_port                    = each.value.app_port
  to_port                      = each.value.app_port
  referenced_security_group_id = aws_security_group.instance[each.key].id
}

################################################################################
# Instance SG
################################################################################

resource "aws_security_group" "instance" {
  for_each = local.apps

  name        = "${each.value.name}-instance"
  description = "Instances of ${each.key}"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${each.value.name}-instance"
    App  = each.key
  }
}

# 인스턴스는 자기 ALB 에서 오는 app_port 만 허용 (변수로 노출하지 않음)
resource "aws_vpc_security_group_ingress_rule" "instance_from_alb" {
  for_each = local.apps

  security_group_id            = aws_security_group.instance[each.key].id
  description                  = "From ${each.key} ALB"
  ip_protocol                  = "tcp"
  from_port                    = each.value.app_port
  to_port                      = each.value.app_port
  referenced_security_group_id = aws_security_group.alb[each.key].id
}

resource "aws_vpc_security_group_egress_rule" "instance" {
  for_each = local.instance_egress_rules

  security_group_id = aws_security_group.instance[each.value.app].id
  description       = "Egress to ${each.value.cidr}"
  ip_protocol       = "-1"
  cidr_ipv4         = each.value.cidr
}
