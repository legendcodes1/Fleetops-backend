# FleetOps existing-infrastructure adoption

This is an **import-first configuration**, prepared without AWS credentials or
console access on 2026-12-18. It is not a new-environment deployment template.
No plan, import, apply, destroy, state migration, AWS resource operation or account
upgrade has been executed. Missing settings are required inputs, not guessed
defaults. Validation success does not mean this configuration matches AWS yet.

## Known architecture and scope

The supplied facts represented here are region `us-east-2`, custom VPC with public
and private subnets, Ubuntu 24.04 EC2 `t3.micro`, private RDS SQL Server Express,
EC2/RDS security groups, an EC2 monitoring role, required IMDSv2, CloudWatch API/
Nginx log groups, infrastructure SNS topic and memory/disk alarms at **85/80**.

| File | Responsibility |
| --- | --- |
| `versions.tf`, `.terraform-version`, `.terraform.lock.hcl` | Exact Terraform 1.17.3 / AWS provider 6.75.0 pins and signed Windows/Linux provider checksums |
| `providers.tf` | Region and required account-ID allowlist; external credential chain only |
| `variables.tf` | Complete typed inventory contract; required unknown values and safety validation |
| `network.tf` | VPC/subnets, confirmed IGW, actual route tables/non-local routes/explicit subnet associations |
| `security.tf` | EC2/RDS groups and individual modern `sgr-` ingress/egress rules |
| `iam.tf` | Existing monitoring role/profile and actual policy attachments/inline policies |
| `compute.tf` | Existing AMI/EC2/root volume and required IMDSv2 |
| `database.tf` | Existing private `sqlserver-ex` instance/subnet group; credentials left unmanaged |
| `monitoring.tf` | Existing log groups, SNS topic and exact single-metric alarm settings |
| `outputs.tf` | Resource identifiers only; no credentials, connection strings or database endpoint |

Custom memory/disk metric **collection remains in the existing CloudWatch Agent**.
Terraform does not create metric samples or install/reconfigure the agent. Exact
namespace/metric/dimensions are required alarm inputs; `CWAgent`, a `/` mount,
60-second periods, retention, names or alarm actions are not assumed.

Nginx HTTPS, systemd hardening, SSH/SCP deployment, application files, production
configuration, credentials, Data Protection certificates/keys, rsyslog and host
agent configuration are not provisioned or changed. There is no user-data payload,
remote/local-exec provisioner, SSM association, OIDC role, key pair or private key.
EC2 user data and non-root EBS device settings are explicitly ignored for adoption;
they remain externally managed rather than being overwritten by this scaffold.

Ancillary resources are not invented: NAT gateways, EIPs, endpoints, NACLs, DHCP
options, secondary CIDRs/IPAM, DNS, KMS keys, custom DB parameter/option groups,
extra ENIs/volumes, SNS subscriptions and log subscriptions remain outside this
initial ownership scope. Actual route targets and DB/KMS/policy selections can
reference existing external IDs. If inventory reveals unsupported routing/IPv6,
metric-math alarms or extra features, extend/review the model before adoption.
Gateway endpoint/prefix-list associations require their dedicated resource, not
an invented standalone `aws_route` entry. Main-route-table designation and implicit
subnet membership are not changed.

## Fill inventory before any AWS-backed operation

See [the exact console checklist](CONSOLE_INVENTORY.md). Copy
`inventory.tfvars.example` to ignored `inventory.tfvars`, then fill the **complete
nested types in variables.tf** from actual observations. The example's nulls are
intentionally incomplete and will fail required-input validation. They are not
defaults to deploy. Unknown is not equivalent to false, zero, an empty collection,
or null. Use null only when an optional AWS attribute is confirmed not configured.

Use stable logical map keys such as `public_a`/`private_a` chosen from inventory;
they are Terraform addresses, not guessed AZs. Rename keys only with reviewed
state address moves after import. Subnet `classification` documents real routing;
it does not make a subnet public/private. Explicit route-table keys are null for
implicit main-table membership. Do not include implicit AWS `local` routes.

Copy user-defined tags exactly and exclude reserved `aws:` tags. No provider
default tags or generated names are applied. Existing managed IAM policies are
referenced, not rewritten. Trust/topic/inline policies need complete actual JSON,
not an example permission grant. Do not provide an RDS password, master username,
connection string, SSH private key or certificate. Password/username and existing
Secrets Manager password arrangements are deliberately excluded from management.

## Destruction and change safeguards

Every resource block has `prevent_destroy = true`, including EC2, DB, network,
security rules, IAM, alarms, topic and retained logs. It blocks Terraform destroy/
replacement while the configuration remains present. It does **not** protect
against AWS-console deletion, removal of a resource block, state manipulation or
in-place changes such as reducing log retention or altering a security rule.

Native EC2 termination protection and RDS deletion-protection values must be
copied from the console; they are not presumed enabled or silently changed during
adoption. Consider separately authorized hardening later if they are off. RDS
major-version upgrades/immediate changes are not enabled; final snapshots are not
skipped. Any future decommission needs a separate reviewed snapshot/backup plan
and deliberate code changes. No final snapshot name is invented here.

The **first post-import plan must have zero creates, updates, replacements and
deletes**. Missing imports can propose new resources even with prevent_destroy.
Wrong AMI, immutable DB attributes, tags/defaults or incomplete inventory can cause
drift. Stop and reconcile the source to actual infrastructure; do not apply to
make AWS match an incomplete example. Do not weaken guards or hide all differences
with `ignore_changes = all`.

## State, secrets and tooling

There is no guessed backend or newly provisioned state bucket. Without a backend
block Terraform would use local state for future state operations. Before import,
decide and approve state storage/ownership, encryption, access, locking and backup.
Until then use no state-writing commands. A temporary local state would need a
private directory, encrypted disk and protected backups; never share it through
Git or CI artifacts. Selecting/migrating a remote backend is separate authorized
work and must not assume IAM/account capabilities are available.

State and saved plans can expose sensitive attributes even if values are marked
sensitive. Git/Docker ignore rules and the repository safety scan exclude state,
provider caches, real tfvars/JSON, common plans, backend files and Terraform CLI
credentials. Put private exports in ignored `private/`, plans in ignored `plans/`
and state exports in ignored `state/`. Nonstandard output names must also be kept
outside Git. Commit `.terraform.lock.hcl` and the null-only example; do not commit
`.terraform/`, real inventory, state or plan output. No Terraform output/artifact
is uploaded by CI.

Use official releases/registry and review pinned tool/provider updates manually.
The CLI distribution was checked against the official SHA256 list; provider
initialization/locking verified HashiCorp signatures/checksums. The vendor's
[December 17 incident update](https://discuss.hashicorp.com/t/hcsec-2026-64-security-update-regarding-hashicorp-ci-systems-updated-december-17-2026/78844)
was reviewed; versions remain pinned rather than automatically upgraded. No HCP
Terraform service or credentials are used. Check current advisories before future
credentialed use/upgrades; checksum/signature checks are not a broader security audit.

## Credential-free checks and CI

From the repository root, with Terraform 1.17.3 installed:

```bash
terraform -chdir=infrastructure/terraform fmt -recursive
terraform -chdir=infrastructure/terraform fmt -check -recursive
terraform -chdir=infrastructure/terraform init -backend=false -input=false -lockfile=readonly
terraform -chdir=infrastructure/terraform validate -no-color
```

The separate `terraform` GitHub Actions job performs format checking,
backend-disabled init using the committed lock and validation. It uses read-only
repository access and pinned setup/checkout actions, no AWS credentials or role,
and disables metadata/profile lookup paths. Existing backend verification and
deployment-script checks remain. A failed Terraform job makes the workflow fail;
the SSH deployer already requires a successful whole workflow before accepting an
artifact. No plan/apply/import/destroy or state upload is present in CI.

Local results on 2026-12-18:

- `terraform fmt -recursive` and `fmt -check -recursive`: passed.
- `terraform init -backend=false -input=false`: passed, signed AWS provider 6.75.0.
- `terraform validate -no-color`: passed with no AWS credentials.
- `terraform providers lock -platform=windows_amd64 -platform=linux_amd64`: passed;
  both platforms recorded in the dependency lock file.

This verifies syntax/provider schema/internal consistency, **not** account access,
real variable values, SQL edition availability in that account, resource identity,
metric delivery, IAM sufficiency, billing or a no-change AWS plan. Account
verification/credentials and console inventory remain blockers to adoption.

Follow [the future import runbook](IMPORT.md) only when access is restored and
state handling is approved. No resource recreation or production provisioning is
needed to import existing objects.

References: [Terraform validation](https://developer.hashicorp.com/terraform/cli/commands/validate),
[lifecycle safeguards](https://developer.hashicorp.com/terraform/language/meta-arguments/lifecycle),
[import guidance](https://developer.hashicorp.com/terraform/language/import), and
[AWS provider 6.75 documentation](https://registry.terraform.io/providers/hashicorp/aws/6.75.0/docs).
