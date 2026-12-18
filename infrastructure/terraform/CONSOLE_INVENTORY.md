# Missing console inventory

Only the architecture facts in README are known. **No real IDs, CIDRs, names,
sizes, policy bodies or alarm dimensions have been inferred.** Collect the following
when account verification permits console access. Store it privately in ignored
`inventory.tfvars` / `private/`, not this document. Do not collect passwords,
access keys, connection strings, private keys or certificate contents.

The authoritative input field/type list is [variables.tf](variables.tf). Every
field must be accounted for, including explicit null/empty only when confirmed.

| AWS console location | Exact information still needed |
| --- | --- |
| Account menu and region selector | Actual 12-digit account ID and confirmation that the resources are in us-east-2. Choose an environment label separately; it is not automatically an AWS tag. |
| VPC → Your VPCs → Details / Actions → Edit VPC settings / Tags | VPC ID, primary IPv4 CIDR, DNS resolution/hostnames, network-address-usage metrics, tenancy, generated IPv6 state/border group and user tags. Record secondary CIDRs/IPAM/BYOIPv6, DHCP options, NACLs, endpoints/flow logs as scope exceptions, not guessed absences. |
| VPC → Subnets → Details / Route table / Tags | Every relevant subnet ID, IPv4/IPv6 CIDR, actual AZ, public-IP auto-assign, IPv6 auto-assign, private DNS hostname type and resource-name A/AAAA flags, tags, effective route table and whether its association is explicit or implicit-main. Classify public/private from actual routes, not the Name tag alone. |
| VPC → Internet gateways | Existing IGW ID, attached VPC, tags, or confirmation absent. Do not create one merely because a subnet has public-IP auto-assign enabled. |
| VPC → Route tables → Routes / Subnet associations | Each route-table ID/tags, main designation, every explicit subnet association (subnet/route table IDs and association ID for audit), all non-local route destination IPv4/IPv6/prefix list and precise target type/ID. Do not list implicit local routes. Record NAT/EIP/endpoint/peering/transit resources as external dependencies. Gateway endpoint associations/unsupported routing need scope extension before adoption. |
| EC2 → Security groups → Details / Inbound / Outbound / Tags | Actual EC2/RDS group IDs, exact names/descriptions/VPC, user tags and each individual sgr ID, direction, protocol, from/to ports, one peer CIDR/SG/prefix list, description and rule tags. Inventory all rules and memberships; do not assume SSH source, HTTPS ports, outbound-anywhere or DB port/source. For protocol -1 use null ports when absent. RDS anywhere-ingress is rejected for review, not silently removed. |
| EC2 → Instances → Details / Networking / Security / Monitoring | Instance ID, actual Ubuntu 24.04 AMI ID/name/owner/platform, t3.micro confirmation, subnet key/AZ, key-pair name or confirmed null, primary private IP, actual public-IP association, all security groups, source/destination check, EBS optimization, detailed monitoring, API termination-protection state and profile name. Record EIP/extra ENIs/volumes/ASG or launch-template dependencies separately. |
| EC2 → Instance → Actions → Instance settings → Modify metadata options | IMDSv2 required confirmation, endpoint state, response hop limit and metadata-tags state. Do not infer these from the monitoring role. |
| EC2 → Instance → Storage / Volumes → Details / Tags | Root device/volume ID (audit), type, GiB, IOPS/throughput when configured, encryption/KMS selection, delete-on-termination and volume tags. Secondary volumes remain externally managed and need inventory; do not detach/recreate them. |
| IAM → Roles → actual role → Trust relationships / Permissions / Tags | Role name/path/description, full exact trust JSON, max-session duration, permissions-boundary ARN or null, tags, each attached policy ARN and complete JSON for each inline policy. Determine actual CloudWatch/log/KMS permissions; do not assume CloudWatchAgentServerPolicy or grant AdministratorAccess. |
| IAM / EC2 instance-profile details | Exact instance-profile name, path, role membership and tags. A role name and profile name can differ; IAM console role/profile links may need IAM read API confirmation if the UI omits a field. No IAM mutation is required for collection. |
| RDS → Databases → instance → Configuration / Connectivity & security / Maintenance & backups / Tags | DB identifier (not db resource ID), SQL Server Express engine/precise version/license model, instance class, port, allocated/max storage/type/IOPS/throughput, encryption/KMS, single/Multi-AZ and AZ, private/public flag, subnet-group name, all VPC SGs, parameter/option-group names, collation/character-set and timezone. Copy backup retention/window, maintenance window, minor upgrades, deletion protection, snapshot-tag copying, enhanced-monitoring interval/role, Performance Insights state/KMS/retention, log exports and tags. Do not retrieve/change master credentials. |
| RDS → Subnet groups | Exact name/description/tags and every member subnet/AZ. Map members to inventoried private subnet keys; do not invent a second AZ or relabel a public subnet to bypass validation. If the real group is mixed, stop and review the discrepancy. |
| CloudWatch → Logs → Log groups → API and Nginx → Details / Tags | Exact two names, retention (0 only for Never expire), KMS key ARN or null, log-group class and tags. Identify existing subscriptions/resource policies/other advanced settings as unmodeled dependencies. No log streams are to be deleted or recreated. |
| CloudWatch → Metrics → All metrics → custom namespace | Exact memory/disk namespace, metric names, unit/statistic and complete dimension names/values used by each actual series (InstanceId, ImageId, host, path, device, fstype, etc only if really present). Confirm data is currently published. Do not assume CWAgent, mount /, particular filesystem/device or aggregation. |
| CloudWatch → Alarms → each alarm → Details / Actions / Tags | Exact name/description, 85/80 threshold confirmation, comparison operator, metric namespace/name/dimensions, statistic or extended statistic (one only), unit/null, period, evaluation periods, datapoints-to-alarm, missing-data behavior, action enablement, all alarm/OK/insufficient-data action ARNs and tags. Metric-math/composite/multiple-series or additional alarms need model extension, not coercion into this single-metric pair. |
| SNS → Topics → infrastructure topic → Details / Encryption / Access policy / Tags | ARN for import; exact name/display name/type, KMS selection/null, complete topic policy and tags. Compare every alarm action ARN with the real topic ARN. Record any non-default advanced topic settings for model extension. |
| SNS → topic → Subscriptions | Privately record confirmed/pending status, protocols and endpoints to verify notifications. Subscriptions are intentionally not managed or recreated; no verification email or test message is sent by this configuration. |

The console cannot establish host-only facts: CloudWatch Agent configuration,
application/agent log paths, append/aggregation dimensions, Nginx HTTPS, systemd
hardening, rsyslog and current key/certificate paths require a separate approved
host review. Do not read/export secret values into Terraform. This task did not
access EC2 or change any of those files/services.

Before importing, produce a complete address-to-existing-ID worksheet using the
[import table](IMPORT.md). Confirm there are no required resources already owned
by another Terraform state/stack. Inventory unsupported attributes and dependencies
before a plan; the current scaffold must not be used to erase them through defaults.
