# Future import runbook — not executed

**Blocked today:** AWS account verification, credentials, complete console
inventory and an approved state-storage decision. All commands below are future
operator instructions, not commands run during this implementation. Do not run
apply/destroy to adopt existing resources, and do not upgrade the AWS account to
follow this runbook.

## Preparation and order

1. Restore authorized access without changing resource identities. Use an approved
   external credential profile/temporary-session mechanism with sufficient read
   permissions for the resources. Do not put credentials in provider HCL/tfvars.
   Confirm the account/region independently; `allowed_account_ids` also guards the
   provider. No new IAM role or policy is needed merely to describe the configuration.
2. Finish [console inventory](CONSOLE_INVENTORY.md), all typed values and the
   address/ID worksheet. Confirm exact ownership and supported attributes. Never
   import one object at multiple addresses/states. Do not change stable map keys
   after importing without a reviewed state-move procedure.
3. Approve secure state location/access/backup/locking before any import. This root
   declares no remote backend or bucket. If a backend is selected, configure and
   review it separately before normal init; do not assume a bucket exists or create
   paid infrastructure as part of adoption. No remote state migration ran here.
4. From a protected working directory, use Terraform 1.17.3 and committed provider
   lock. Run normal init only after the backend decision. Coordinate a single
   operator and stable infrastructure; do not change EC2/RDS through another tool
   during inventory/import. Backup state after each batch and protect all exports.
5. Import in dependency order: VPC; subnets/IGW/route tables; explicit associations/
   routes; security groups/rules; IAM role/policies/profile; DB subnet group/RDS;
   EC2; log groups/SNS; alarms. Supply the complete ignored inventory to each command.
   CLI import records existing objects in state; it does not recreate them.

## Addresses and import IDs

These are the actual addresses declared in this root. Keys such as `public_a`,
`private_a`, `public/internet`, and `rds/from_api` are **examples of operator-chosen
logical keys**, not known AWS names/AZs. Substitute keys from your inventory.

| Terraform address | Existing import identifier |
| --- | --- |
| `aws_vpc.fleetops` | VPC ID `vpc-...` |
| `aws_subnet.fleetops["public_a"]` (repeat all keys) | Subnet ID `subnet-...` |
| `aws_internet_gateway.fleetops[0]` (only if present) | IGW ID `igw-...` |
| `aws_route_table.fleetops["public"]` (repeat tables, including main if modeled) | Route-table ID `rtb-...`; main designation remains unmanaged |
| `aws_route.fleetops["public/internet"]` (repeat non-local routes) | `rtb-ID_DESTINATION`, e.g. actual table + `_0.0.0.0/0`; use pinned provider docs for IPv6/prefix-list destinations |
| `aws_route_table_association.subnet["public_a"]` (explicit only) | `subnet-ID/rtb-ID`, not a guessed association; keep implicit-main membership out of this resource |
| `aws_security_group.fleetops["ec2"]`, `["rds"]` | Corresponding `sg-...` |
| `aws_vpc_security_group_ingress_rule.fleetops["rds/from_api"]` | Individual ingress `sgr-...` |
| `aws_vpc_security_group_egress_rule.fleetops["ec2/outbound"]` | Individual egress `sgr-...` |
| `aws_iam_role.monitoring` | Role **name** |
| `aws_iam_instance_profile.monitoring` | Instance-profile **name** |
| `aws_iam_role_policy_attachment.monitoring["ACTUAL_POLICY_ARN"]` | `ROLE_NAME/POLICY_ARN` |
| `aws_iam_role_policy.monitoring["INLINE_POLICY_NAME"]` | `ROLE_NAME:INLINE_POLICY_NAME` |
| `aws_db_subnet_group.database` | DB subnet-group **name** |
| `aws_db_instance.database` | DB **identifier**, not ARN or `db-...` resource ID |
| `aws_instance.api` | Instance ID `i-...` |
| `aws_cloudwatch_log_group.application["api"]`, `["nginx"]` | Exact log-group **name**, including leading slash if present |
| `aws_sns_topic.infrastructure` | Actual SNS topic **ARN** |
| `aws_cloudwatch_metric_alarm.infrastructure["memory"]`, `["disk"]` | Exact alarm **name** |

Use [pinned provider documentation](https://github.com/hashicorp/terraform-provider-aws/tree/v6.75.0/website/docs/r)
to confirm import formats. Modern `sgr-` resources are used; do not mix inline SG
rules/legacy aws_security_group_rule ownership. Standalone routes similarly must
not be mixed with inline route blocks. IAM attachments are not exclusive takeover
resources; existing external policy definitions are not rewritten.

Illustrative **Bash** commands only; replace every placeholder and repeat for the
complete worksheet. These are not executable inventory and have not been run:

```bash
cd infrastructure/terraform
terraform init -input=false -lockfile=readonly
terraform import -var-file=inventory.tfvars aws_vpc.fleetops vpc-ACTUAL
terraform import -var-file=inventory.tfvars 'aws_subnet.fleetops["public_a"]' subnet-ACTUAL
terraform import -var-file=inventory.tfvars 'aws_security_group.fleetops["ec2"]' sg-ACTUAL
terraform import -var-file=inventory.tfvars 'aws_vpc_security_group_ingress_rule.fleetops["rds/from_api"]' sgr-ACTUAL
terraform import -var-file=inventory.tfvars aws_db_instance.database ACTUAL_DB_IDENTIFIER
terraform import -var-file=inventory.tfvars aws_instance.api i-ACTUAL
```

Preserve quotes around for_each addresses. On Windows use a shell with correct
native argument quoting (PowerShell 7 or a reviewed Bash environment); do not
silently strip quoted keys. A missing import can otherwise lead to a create plan.

## Reconciliation before any future change

Only after every intended object has been imported, a future authorized operator
may inspect state and run a **review-only** plan:

```bash
mkdir -p plans
terraform state list
terraform plan -var-file=inventory.tfvars -out=plans/adoption.tfplan -detailed-exitcode
```

This plan has not been run here. Exit 0 is the required no-change goal; exit 2 means
differences, not approval. Exit 1 is an error (including guarded destruction).
Treat the plan as sensitive and never upload it to Git/ordinary CI artifacts.
Require **zero resource creates, updates, replaces and deletes**. Output-only
changes also need review; resolve configuration/state output bookkeeping separately
without using an infrastructure-changing apply as an adoption shortcut.

Investigate every diff: immutable AMI/name/DB collation, defaults/tags, retention,
policy JSON, generated-vs-actual IDs, unmodeled features and incomplete rule/route
ownership. Update the configuration to reflect the real system; recheck with no
AWS changes. If prevent_destroy blocks a replacement, do not disable it to make
the plan pass. Do not use `-target`, state removal, blanket ignore_changes, or
auto-approve to hide mismatches. Never taint/recreate a running instance or DB for
the purpose of importing it.

Import does not prove backups, alert delivery, metrics collection, host hardening
or a recoverable database. Validate those separately under authorized procedures.
Application releases stay on the existing SSH/systemd path; Terraform does not
apply production DB migrations or replace Nginx/systemd/CloudWatch host settings.
