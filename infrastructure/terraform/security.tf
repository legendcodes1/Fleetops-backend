resource "aws_security_group" "fleetops" {
  for_each    = var.security_groups
  name        = each.value.name
  description = each.value.description
  vpc_id      = aws_vpc.fleetops.id
  tags        = each.value.tags
  # Never add inline ingress/egress here: preserve separate sgr rule ownership.
  lifecycle { prevent_destroy = true }
}

locals {
  rules = merge({}, [for group_key, group in var.security_groups : {
    for rule_key, rule in group.rules : "${group_key}/${rule_key}" => merge(rule, { group_key = group_key })
  }]...)
}

resource "aws_vpc_security_group_ingress_rule" "fleetops" {
  for_each                     = { for key, rule in local.rules : key => rule if rule.direction == "ingress" }
  security_group_id            = aws_security_group.fleetops[each.value.group_key].id
  ip_protocol                  = each.value.ip_protocol
  from_port                    = each.value.from_port
  to_port                      = each.value.to_port
  cidr_ipv4                    = each.value.peer_type == "ipv4" ? each.value.peer_value : null
  cidr_ipv6                    = each.value.peer_type == "ipv6" ? each.value.peer_value : null
  prefix_list_id               = each.value.peer_type == "prefix_list" ? each.value.peer_value : null
  referenced_security_group_id = each.value.peer_type == "ec2_group" ? aws_security_group.fleetops["ec2"].id : (each.value.peer_type == "rds_group" ? aws_security_group.fleetops["rds"].id : (each.value.peer_type == "security_group" ? each.value.peer_value : null))
  description                  = each.value.description
  tags                         = each.value.tags
  lifecycle { prevent_destroy = true }
}

resource "aws_vpc_security_group_egress_rule" "fleetops" {
  for_each                     = { for key, rule in local.rules : key => rule if rule.direction == "egress" }
  security_group_id            = aws_security_group.fleetops[each.value.group_key].id
  ip_protocol                  = each.value.ip_protocol
  from_port                    = each.value.from_port
  to_port                      = each.value.to_port
  cidr_ipv4                    = each.value.peer_type == "ipv4" ? each.value.peer_value : null
  cidr_ipv6                    = each.value.peer_type == "ipv6" ? each.value.peer_value : null
  prefix_list_id               = each.value.peer_type == "prefix_list" ? each.value.peer_value : null
  referenced_security_group_id = each.value.peer_type == "ec2_group" ? aws_security_group.fleetops["ec2"].id : (each.value.peer_type == "rds_group" ? aws_security_group.fleetops["rds"].id : (each.value.peer_type == "security_group" ? each.value.peer_value : null))
  description                  = each.value.description
  tags                         = each.value.tags
  lifecycle { prevent_destroy = true }
}
