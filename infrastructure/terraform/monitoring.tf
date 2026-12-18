resource "aws_cloudwatch_log_group" "application" {
  for_each          = var.log_groups
  name              = each.value.name
  retention_in_days = each.value.retention_in_days
  kms_key_id        = each.value.kms_key_id
  log_group_class   = each.value.log_group_class
  tags              = each.value.tags
  lifecycle { prevent_destroy = true }
}

resource "aws_sns_topic" "infrastructure" {
  name              = var.sns.name
  display_name      = var.sns.display_name
  fifo_topic        = var.sns.fifo_topic
  kms_master_key_id = var.sns.kms_master_key_id
  policy            = var.sns.policy
  tags              = var.sns.tags
  lifecycle { prevent_destroy = true }
}

resource "aws_cloudwatch_metric_alarm" "infrastructure" {
  for_each                  = var.alarms
  alarm_name                = each.value.alarm_name
  alarm_description         = each.value.alarm_description
  namespace                 = each.value.namespace
  metric_name               = each.value.metric_name
  statistic                 = each.value.statistic
  extended_statistic        = each.value.extended_statistic
  unit                      = each.value.unit
  dimensions                = each.value.dimensions
  period                    = each.value.period
  evaluation_periods        = each.value.evaluation_periods
  datapoints_to_alarm       = each.value.datapoints_to_alarm
  comparison_operator       = each.value.comparison_operator
  threshold                 = each.key == "memory" ? 85 : 80
  treat_missing_data        = each.value.treat_missing_data
  actions_enabled           = each.value.actions_enabled
  alarm_actions             = each.value.alarm_actions
  ok_actions                = each.value.ok_actions
  insufficient_data_actions = each.value.insufficient_data_actions
  tags                      = each.value.tags
  depends_on                = [aws_sns_topic.infrastructure]
  lifecycle { prevent_destroy = true }
}
