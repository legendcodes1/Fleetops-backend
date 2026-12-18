variable "region" {
  description = "Existing AWS region; supplied FleetOps deployment is us-east-2."
  type        = string
  default     = "us-east-2"
}

variable "account_id" {
  description = "Actual 12-digit account ID; prevents use of another account after access is restored."
  type        = string
  nullable    = false
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Supply the actual AWS account ID from the console."
  }
}

variable "environment" {
  description = "Operator-selected environment label, used for identification only; does not add tags."
  type        = string
  nullable    = false
}

variable "vpc" {
  description = "Exact existing VPC attributes and tags. IPv6 must be inventoried, not assumed absent."
  type = object({
    cidr_block                           = string
    enable_dns_support                   = bool
    enable_dns_hostnames                 = bool
    enable_network_address_usage_metrics = bool
    instance_tenancy                     = string
    assign_generated_ipv6_cidr_block     = bool
    ipv6_cidr_block_network_border_group = string
    tags                                 = map(string)
  })
  nullable = false
}

variable "subnets" {
  description = "One stable logical key per actual subnet, with actual AZ/CIDRs and addressing flags. Null optional AWS attributes explicitly when not configured."
  type = map(object({
    classification                                 = string
    cidr_block                                     = string
    availability_zone                              = string
    map_public_ip_on_launch                        = bool
    assign_ipv6_address_on_creation                = bool
    ipv6_cidr_block                                = string
    private_dns_hostname_type_on_launch            = string
    enable_resource_name_dns_a_record_on_launch    = bool
    enable_resource_name_dns_aaaa_record_on_launch = bool
    explicit_route_table_key                       = string
    tags                                           = map(string)
  }))
  nullable = false
  validation {
    condition = (alltrue([for subnet in values(var.subnets) : contains(["public", "private"], subnet.classification)]) &&
      anytrue([for subnet in values(var.subnets) : subnet.classification == "public"]) &&
    anytrue([for subnet in values(var.subnets) : subnet.classification == "private"]))
    error_message = "Inventory at least one existing public and one existing private subnet. Classification does not itself change routing."
  }
}

variable "internet_gateway" {
  description = "Existing IGW tags, or explicit null only if confirmed absent. No gateway is assumed."
  type        = object({ tags = map(string) })
}

variable "route_tables" {
  description = "Existing route tables and non-local routes. Implicit AWS local routes must not be listed. External NAT/endpoints/etc are referenced by actual ID, not created."
  type = map(object({
    tags = map(string)
    routes = map(object({
      destination_ipv4 = string
      destination_ipv6 = string
      prefix_list_id   = string
      target_type      = string
      target_id        = string
    }))
  }))
  nullable = false
  validation {
    condition = alltrue(flatten([for table in values(var.route_tables) : [for route in values(table.routes) :
      contains(["internet_gateway", "gateway", "nat_gateway", "network_interface", "transit_gateway", "vpc_peering_connection", "vpc_endpoint", "egress_only_gateway"], route.target_type) &&
      length(compact([route.destination_ipv4, route.destination_ipv6, route.prefix_list_id])) == 1 &&
      !(route.target_type == "vpc_endpoint" && route.prefix_list_id != null)
    ]]))
    error_message = "Every non-local route needs one destination and a supported target; gateway endpoint/prefix-list associations require a separate resource."
  }
}

variable "security_groups" {
  description = "Exact EC2/RDS groups and individual sgr rules. No inline rules or guessed SSH/HTTPS/SQL CIDRs. Null peer_value for ec2_group/rds_group references."
  type = map(object({
    name        = string
    description = string
    tags        = map(string)
    rules = map(object({
      direction   = string
      ip_protocol = string
      from_port   = number
      to_port     = number
      peer_type   = string
      peer_value  = string
      description = string
      tags        = map(string)
    }))
  }))
  nullable = false
  validation {
    condition = toset(keys(var.security_groups)) == toset(["ec2", "rds"]) && alltrue(flatten([
      for group in values(var.security_groups) : [for rule in values(group.rules) :
        contains(["ingress", "egress"], rule.direction) && contains(["ipv4", "ipv6", "prefix_list", "security_group", "ec2_group", "rds_group"], rule.peer_type)
      ]
    ]))
    error_message = "Use ec2/rds group keys and inventory each rule's direction and peer type."
  }
  validation {
    condition = alltrue([for rule in try(values(var.security_groups["rds"].rules), []) :
      rule.direction != "ingress" || !contains(["0.0.0.0/0", "::/0"], coalesce(rule.peer_value, "not-a-cidr"))
    ])
    error_message = "Public-anywhere RDS ingress is not accepted; investigate existing exposure before adoption."
  }
}

variable "ec2" {
  description = "Exact existing Ubuntu 24.04 t3.micro configuration. AMI is pinned to the existing ID; no latest-image lookup, key-pair creation or bootstrap."
  type = object({
    ami_id                        = string
    instance_type                 = string
    subnet_key                    = string
    key_name                      = string
    associate_public_ip_address   = bool
    private_ip                    = string
    source_dest_check             = bool
    ebs_optimized                 = bool
    monitoring                    = bool
    disable_api_termination       = bool
    additional_security_group_ids = list(string)
    http_endpoint                 = string
    http_put_response_hop_limit   = number
    instance_metadata_tags        = string
    root_volume = object({
      volume_type           = string
      volume_size           = number
      encrypted             = bool
      kms_key_id            = string
      delete_on_termination = bool
      iops                  = number
      throughput            = number
      tags                  = map(string)
    })
    tags = map(string)
  })
  nullable = false
  validation {
    condition     = var.ec2.instance_type == "t3.micro" && can(regex("^ami-[0-9a-f]+$", var.ec2.ami_id))
    error_message = "Mirror the supplied t3.micro and its actual existing Ubuntu AMI ID; do not choose a new image."
  }
}

variable "iam" {
  description = "Exact EC2 CloudWatch role/profile, trust JSON, attached policy ARNs and inline policy JSON. No policy permissions are guessed."
  type = object({
    role_name             = string
    role_path             = string
    role_description      = string
    max_session_duration  = number
    assume_role_policy    = string
    permissions_boundary  = string
    role_tags             = map(string)
    instance_profile_name = string
    instance_profile_path = string
    instance_profile_tags = map(string)
    managed_policy_arns   = set(string)
    inline_policies       = map(string)
  })
  nullable = false
  validation {
    condition     = can(jsondecode(var.iam.assume_role_policy)) && alltrue([for policy in values(var.iam.inline_policies) : can(jsondecode(policy))])
    error_message = "Copy complete valid trust/inline policy JSON from IAM; do not guess monitoring permissions."
  }
}

variable "db_subnet_group" {
  description = "Actual DB subnet group and all its member subnet keys (not an invented AZ count)."
  type = object({
    name        = string
    description = string
    subnet_keys = set(string)
    tags        = map(string)
  })
  nullable = false
}

variable "rds" {
  description = "Existing private SQL Server Express attributes. Credentials/password management are deliberately not configured. Explicit null means an attribute is confirmed not configured."
  type = object({
    identifier                            = string
    instance_class                        = string
    engine_version                        = string
    license_model                         = string
    port                                  = number
    allocated_storage                     = number
    max_allocated_storage                 = number
    storage_type                          = string
    iops                                  = number
    storage_throughput                    = number
    storage_encrypted                     = bool
    kms_key_id                            = string
    multi_az                              = bool
    availability_zone                     = string
    parameter_group_name                  = string
    option_group_name                     = string
    backup_retention_period               = number
    backup_window                         = string
    maintenance_window                    = string
    auto_minor_version_upgrade            = bool
    deletion_protection                   = bool
    copy_tags_to_snapshot                 = bool
    monitoring_interval                   = number
    monitoring_role_arn                   = string
    performance_insights_enabled          = bool
    performance_insights_kms_key_id       = string
    performance_insights_retention_period = number
    enabled_cloudwatch_logs_exports       = set(string)
    additional_security_group_ids         = list(string)
    character_set_name                    = string
    timezone                              = string
    tags                                  = map(string)
  })
  nullable = false
}

variable "log_groups" {
  description = "Actual API and Nginx log groups; retention 0 only if confirmed Never expire. No log-agent config is changed."
  type = map(object({
    name              = string
    retention_in_days = number
    kms_key_id        = string
    log_group_class   = string
    tags              = map(string)
  }))
  nullable = false
  validation {
    condition     = toset(keys(var.log_groups)) == toset(["api", "nginx"])
    error_message = "Inventory the existing api and nginx log groups."
  }
}

variable "sns" {
  description = "Existing infrastructure alert topic settings and complete access-policy JSON; subscriptions remain outside this initial scope."
  type = object({
    name              = string
    display_name      = string
    fifo_topic        = bool
    kms_master_key_id = string
    policy            = string
    tags              = map(string)
  })
  nullable = false
  validation {
    condition     = can(jsondecode(var.sns.policy))
    error_message = "Copy the existing SNS topic access policy as valid JSON."
  }
}

variable "alarms" {
  description = "Exact existing memory/disk alarm statistics, dimensions and action ARNs. Known thresholds remain 85/80 percent."
  type = map(object({
    alarm_name                = string
    alarm_description         = string
    namespace                 = string
    metric_name               = string
    statistic                 = string
    extended_statistic        = string
    unit                      = string
    dimensions                = map(string)
    period                    = number
    evaluation_periods        = number
    datapoints_to_alarm       = number
    comparison_operator       = string
    treat_missing_data        = string
    actions_enabled           = bool
    alarm_actions             = list(string)
    ok_actions                = list(string)
    insufficient_data_actions = list(string)
    tags                      = map(string)
  }))
  nullable = false
  validation {
    condition     = toset(keys(var.alarms)) == toset(["memory", "disk"])
    error_message = "Inventory the memory and disk alarms. Additional alarms require explicit scope review."
  }
}
