resource "aws_iam_role" "monitoring" {
  name                 = var.iam.role_name
  path                 = var.iam.role_path
  description          = var.iam.role_description
  max_session_duration = var.iam.max_session_duration
  assume_role_policy   = var.iam.assume_role_policy
  permissions_boundary = var.iam.permissions_boundary
  tags                 = var.iam.role_tags
  lifecycle { prevent_destroy = true }
}

resource "aws_iam_instance_profile" "monitoring" {
  name = var.iam.instance_profile_name
  path = var.iam.instance_profile_path
  role = aws_iam_role.monitoring.name
  tags = var.iam.instance_profile_tags
  lifecycle { prevent_destroy = true }
}

resource "aws_iam_role_policy_attachment" "monitoring" {
  for_each   = var.iam.managed_policy_arns
  role       = aws_iam_role.monitoring.name
  policy_arn = each.value
  lifecycle { prevent_destroy = true }
}

resource "aws_iam_role_policy" "monitoring" {
  for_each = var.iam.inline_policies
  name     = each.key
  role     = aws_iam_role.monitoring.name
  policy   = each.value
  lifecycle { prevent_destroy = true }
}
