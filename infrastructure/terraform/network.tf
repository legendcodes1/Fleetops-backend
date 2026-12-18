resource "aws_vpc" "fleetops" {
  cidr_block                           = var.vpc.cidr_block
  enable_dns_support                   = var.vpc.enable_dns_support
  enable_dns_hostnames                 = var.vpc.enable_dns_hostnames
  enable_network_address_usage_metrics = var.vpc.enable_network_address_usage_metrics
  instance_tenancy                     = var.vpc.instance_tenancy
  assign_generated_ipv6_cidr_block     = var.vpc.assign_generated_ipv6_cidr_block
  ipv6_cidr_block_network_border_group = var.vpc.ipv6_cidr_block_network_border_group
  tags                                 = var.vpc.tags
  lifecycle { prevent_destroy = true }
}

resource "aws_subnet" "fleetops" {
  for_each                                       = var.subnets
  vpc_id                                         = aws_vpc.fleetops.id
  cidr_block                                     = each.value.cidr_block
  availability_zone                              = each.value.availability_zone
  map_public_ip_on_launch                        = each.value.map_public_ip_on_launch
  assign_ipv6_address_on_creation                = each.value.assign_ipv6_address_on_creation
  ipv6_cidr_block                                = each.value.ipv6_cidr_block
  private_dns_hostname_type_on_launch            = each.value.private_dns_hostname_type_on_launch
  enable_resource_name_dns_a_record_on_launch    = each.value.enable_resource_name_dns_a_record_on_launch
  enable_resource_name_dns_aaaa_record_on_launch = each.value.enable_resource_name_dns_aaaa_record_on_launch
  tags                                           = each.value.tags
  lifecycle { prevent_destroy = true }
}

resource "aws_internet_gateway" "fleetops" {
  count  = var.internet_gateway == null ? 0 : 1
  vpc_id = aws_vpc.fleetops.id
  tags   = var.internet_gateway.tags
  lifecycle { prevent_destroy = true }
}

resource "aws_route_table" "fleetops" {
  for_each = var.route_tables
  vpc_id   = aws_vpc.fleetops.id
  tags     = each.value.tags
  # Standalone routes only: do not mix inline routes with aws_route resources.
  lifecycle { prevent_destroy = true }
}

locals {
  routes = merge({}, [for table_key, table in var.route_tables : {
    for route_key, route in table.routes : "${table_key}/${route_key}" => merge(route, { table_key = table_key })
  }]...)
}

resource "aws_route" "fleetops" {
  for_each                    = local.routes
  route_table_id              = aws_route_table.fleetops[each.value.table_key].id
  destination_cidr_block      = each.value.destination_ipv4
  destination_ipv6_cidr_block = each.value.destination_ipv6
  destination_prefix_list_id  = each.value.prefix_list_id
  gateway_id                  = each.value.target_type == "internet_gateway" ? aws_internet_gateway.fleetops[0].id : (each.value.target_type == "gateway" ? each.value.target_id : null)
  nat_gateway_id              = each.value.target_type == "nat_gateway" ? each.value.target_id : null
  network_interface_id        = each.value.target_type == "network_interface" ? each.value.target_id : null
  transit_gateway_id          = each.value.target_type == "transit_gateway" ? each.value.target_id : null
  vpc_peering_connection_id   = each.value.target_type == "vpc_peering_connection" ? each.value.target_id : null
  vpc_endpoint_id             = each.value.target_type == "vpc_endpoint" ? each.value.target_id : null
  egress_only_gateway_id      = each.value.target_type == "egress_only_gateway" ? each.value.target_id : null
  lifecycle { prevent_destroy = true }
}

resource "aws_route_table_association" "subnet" {
  for_each       = { for key, subnet in var.subnets : key => subnet if subnet.explicit_route_table_key != null }
  subnet_id      = aws_subnet.fleetops[each.key].id
  route_table_id = aws_route_table.fleetops[each.value.explicit_route_table_key].id
  # Implicit main-table membership is intentionally not converted into an explicit association.
  lifecycle { prevent_destroy = true }
}
