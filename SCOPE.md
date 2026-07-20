# terraform-aws-config — SCOPE

Composite module for AWS Config: the configuration recorder, its delivery channel, recorder
status, Config rules, an optional conformance pack, and an optional cross-account/region
aggregator. A single module call stands up continuous configuration recording and compliance
evaluation aligned with the Casey's (NPI / GLBA / FCA) baseline. **AWS Config allows exactly one
configuration recorder per Region per account.**

- **Module type:** Composite
- **Primary resource (keystone):** `aws_config_configuration_recorder.this`

## In-scope resources

The module manages **all** of the following (allow-list):

- `aws_config_configuration_recorder` — keystone (the recorder; one per Region)
- `aws_config_configuration_recorder_status` — starts/stops recording
- `aws_config_delivery_channel` — delivers snapshots/history to an S3 bucket (+ optional SNS)
- `aws_config_config_rule` — managed/custom compliance rules (`map(object(...))`, `for_each`)
- `aws_config_conformance_pack` — optional packaged rule set (`map(object(...))`, `for_each`)
- `aws_config_configuration_aggregator` — optional org/multi-account aggregator

## Out-of-scope resources (consumed by reference)

Referenced by `arn`/`name`, never created here:

- Delivery S3 bucket (with the Config bucket policy) — `s3_bucket_name` (from `terraform-aws-s3-bucket`)
- KMS CMK encrypting the delivery bucket — `kms_key_arn` (from `terraform-aws-kms`)
- Config service IAM role / SLR — `role_arn` (from `terraform-aws-iam-role`) or the SLR
- SNS topic for delivery notifications — `sns_topic_arn` (app integration module)
- Lambda functions backing custom Config rules — by `arn`

## Consumes

| Input | Type | Source module |
|---|---|---|
| `s3_bucket_name` | `string` (bucket id) | `terraform-aws-s3-bucket` |
| `s3_kms_key_arn` | `string` (KMS key ARN) | `terraform-aws-kms` |
| `role_arn` | `string` (IAM role ARN) | `terraform-aws-iam-role` (or use the SLR) |
| `sns_topic_arn` | `string` (SNS topic ARN) | app integration module |
| `rules[*].source.lambda_arn` | `string` (Lambda ARN) | custom-rule Lambda module |

## Required IAM permissions

Least-privilege actions the Terraform identity needs:

| Action | Required for |
|---|---|
| `config:PutConfigurationRecorder`, `config:DeleteConfigurationRecorder`, `config:DescribeConfigurationRecorders` | Recorder lifecycle |
| `config:StartConfigurationRecorder`, `config:StopConfigurationRecorder`, `config:DescribeConfigurationRecorderStatus` | Recorder status |
| `config:PutDeliveryChannel`, `config:DeleteDeliveryChannel`, `config:DescribeDeliveryChannels` | Delivery channel |
| `config:PutConfigRule`, `config:DeleteConfigRule`, `config:DescribeConfigRules` | Config rules |
| `config:PutConformancePack`, `config:DeleteConformancePack`, `config:DescribeConformancePacks` | Conformance packs |
| `config:PutConfigurationAggregator`, `config:DeleteConfigurationAggregator` | Aggregator |
| `config:TagResource`, `config:UntagResource`, `config:ListTagsForResource` | Tagging |
| `iam:PassRole` (on the Config recorder role) | **Required** — passes `role_arn` to the recorder |
| `iam:CreateServiceLinkedRole` (for `config.amazonaws.com`) | SLR auto-creation if not supplying a custom role |
| `s3:PutObject` / `s3:GetBucketAcl` (granted to Config on the bucket, not the TF identity) | Delivery to S3 |

`iam:PassRole` is **explicitly required** — the recorder needs an IAM role with the AWS
managed `AWS_ConfigRole` policy (or the SLR) to read resource configurations.

## AWS Prerequisites

- **Service-linked role:** AWS Config uses `AWSServiceRoleForConfig` (auto-created via
  `iam:CreateServiceLinkedRole`) unless you supply a custom recorder `role_arn`.
- **Delivery S3 bucket (mandatory):** Config requires an S3 bucket for the delivery channel,
  with a bucket policy granting `config.amazonaws.com` `s3:PutObject` (with the
  `bucket-owner-full-control` ACL condition) and `s3:GetBucketAcl`. Wire `s3_bucket_name` from
  `terraform-aws-s3-bucket`. See docs.aws.amazon.com/config/latest/developerguide/s3-bucket-policy.html.
- **One recorder per Region:** AWS Config allows exactly **one configuration recorder per
  account per Region**. Creating a second in the same Region fails — design accordingly.
- **Recorder before rules:** Config rules and conformance packs require recording to be active;
  the module orders `recorder → delivery channel → status → rules`.
- **Aggregator (optional):** organization aggregation requires AWS Organizations (all-features)
  and a delegated administrator or the management account, plus an IAM role Config assumes to
  read Organization details.
- **Quotas** ([Service Limits for AWS Config](https://docs.aws.amazon.com/config/latest/developerguide/configlimits.html)):
  - **1,000** Config rules per Region per account — **not adjustable** (rules inside conformance
    packs count toward this limit).
  - **50** conformance packs per account; **130** rules per conformance pack — **not adjustable**.
  - **50** tags per resource — not adjustable.
  - **50** configuration aggregators per account (adjustable); up to **10,000** accounts per aggregator.
- **Regional service.** AWS Config is regional (no us-east-1 global constraint). Enable
  `include_global_resource_types` in **one** Region only to avoid duplicate global-resource recording.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | Recorder name (Config uses the name as its id) | references / audit |
| `recorder_name` | Configuration recorder name | CLI / audit |
| `arn` | Primary ARN — aggregator ARN fallback (the recorder exposes no ARN); else `null` | governance |
| `delivery_channel_id` | Delivery channel name | audit |
| `rule_arns` | Map of Config rule ARNs | dashboards / audit |
| `aggregator_arn` | Aggregator ARN (when configured) | org compliance views |
| `tags_all` | All tags incl. provider `default_tags` | governance/audit |

## Provider gotchas

- **One recorder per Region (hard limit).** Do not instantiate this module twice in the same
  account+Region; the second `aws_config_configuration_recorder` will fail.
- **`iam:PassRole` needed** to attach the recorder role; the role must trust `config.amazonaws.com`.
- **Ordering / eventual consistency.** The delivery channel must exist before the recorder can
  be started; rules require an active recorder. Destroy ordering reverses this — stop the
  recorder before deleting the delivery channel.
- **`recording_group` is mutable** (can switch all-resources vs a resource-type list) but a
  recorder name change is FORCE-NEW.
- **`tags` vs `tags_all`.** `var.tags` flows to taggable Config resources (rules, conformance
  packs, aggregator); the recorder/delivery channel themselves are not taggable. `tags_all` is
  the computed merge over provider `default_tags` (resource tags win). `default_tags` is the
  caller's concern.

## Secure-by-default decisions

| Posture | Default | Opt-out |
|---|---|---|
| Recording scope | record **all** supported resource types incl. global resources | narrow via `recording_group` |
| Recorder status | started (`is_enabled = true`) | leave stopped (discouraged) |
| Delivery encryption | delivery bucket is SSE-KMS (wire `s3_kms_key_arn`) | rely on bucket default |
| Baseline rules | recommends Casey's/CIS-aligned managed rules (e.g. encrypted-volumes, s3-public-read-prohibited) | caller selects rules |
| Delivery frequency | `TwentyFour_Hours` snapshot by default | tune `delivery_frequency` |

## Design decisions

- One composite owns the recorder, delivery channel, status, rules, conformance pack, and
  aggregator so a single call yields continuous recording **and** compliance evaluation,
  correctly ordered.
- The delivery S3 bucket and recorder IAM role are deliberately **out of scope** (referenced by
  name/ARN) — they are shared, long-lived governance resources owned by `terraform-aws-s3-bucket`
  and `terraform-aws-iam-role`, keeping this module's blast radius to the Config service plane.
- Rules, conformance packs, and the aggregator are **optional** (`map(object(...))` / nullable)
  and rendered via `for_each` / `dynamic` blocks.
