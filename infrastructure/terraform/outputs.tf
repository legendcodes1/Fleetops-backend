output "environment" {
  description = "Operator label; no implicit environment tags are applied."
  value       = var.environment
}

output "resource_ids" {
  description = "Adopted resource identifiers only; no credentials, DB endpoint, user data or host configuration."
  value = {
    vpc                 = aws_vpc.fleetops.id
    subnets             = { for key, subnet in aws_subnet.fleetops : key => subnet.id }
    instance            = aws_instance.api.id
    database_identifier = aws_db_instance.database.identifier
    security_groups     = { for key, group in aws_security_group.fleetops : key => group.id }
    log_groups          = { for key, group in aws_cloudwatch_log_group.application : key => group.name }
    alarms              = { for key, alarm in aws_cloudwatch_metric_alarm.infrastructure : key => alarm.alarm_name }
    alert_topic         = aws_sns_topic.infrastructure.arn
  }
}
