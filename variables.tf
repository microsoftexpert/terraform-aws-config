###############################################################################
# tf_mod_aws_config — variables
#
# Composite AWS Config module: the configuration recorder (keystone), its
# delivery channel, recorder status, Config rules, conformance packs, and an
# optional cross-account/region aggregator. Secure-by-default for the # (regulated data-privacy) baseline: record everything (incl. global resources),
# recording started, delivery encrypted with a caller-supplied CMK.
###############################################################################

# ---------------------------------------------------------------------------
# Configuration recorder (keystone) — aws_config_configuration_recorder.this
# ---------------------------------------------------------------------------

variable "name" {
 description = <<-EOT
 Name of the AWS Config configuration recorder. Config uses the recorder name
 as its id, and AWS allows exactly ONE recorder per account per Region.

 FORCE-NEW — changing the name destroys and recreates the recorder. Defaults
 to "default" (the AWS convention).
 EOT
 type = string
 default = "default"
}

variable "role_arn" {
 description = <<-EOT
 ARN of the IAM role AWS Config assumes to read resource configurations and
 write to the delivery channel. The role must trust config.amazonaws.com and
 carry the AWS managed AWS_ConfigRole policy (or equivalent). Wire from
 tf_mod_aws_iam_role, or supply the service-linked role ARN
 (arn:aws:iam::<acct>:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig).

 Passing this requires iam:PassRole on the Terraform identity.
 EOT
 type = string

 validation {
 condition = can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/", var.role_arn))
 error_message = "role_arn must be a valid IAM role ARN (arn:aws:iam::<account-id>:role/<name>)."
 }
}

variable "recording_group" {
 description = <<-EOT
 What the recorder captures. Secure default records ALL supported resource
 types including global resources (continuous configuration coverage).

 - all_supported: record every supported regional type
 (incl. future types). Default true.
 - include_global_resource_types: also record global resources (IAM, etc.).
 Requires all_supported = true. Default true.
 - resource_types: explicit allow-list; requires
 all_supported = false. Narrows the scope.
 - exclusion_by_resource_types: deny-list of types to exclude; requires
 recording_strategy.use_only =
 "EXCLUSION_BY_RESOURCE_TYPES".
 - recording_strategy.use_only: ALL_SUPPORTED_RESOURCE_TYPES |
 INCLUSION_BY_RESOURCE_TYPES |
 EXCLUSION_BY_RESOURCE_TYPES.
 EOT
 type = object({
 all_supported = optional(bool, true)
 include_global_resource_types = optional(bool, true)
 resource_types = optional(list(string))
 exclusion_by_resource_types = optional(object({
 resource_types = list(string)
 }))
 recording_strategy = optional(object({
 use_only = string
 }))
 })
 default = {}

 validation {
 condition = (var.recording_group.recording_strategy == null ? true: contains(["ALL_SUPPORTED_RESOURCE_TYPES", "INCLUSION_BY_RESOURCE_TYPES", "EXCLUSION_BY_RESOURCE_TYPES"],
 var.recording_group.recording_strategy.use_only))
 error_message = "recording_strategy.use_only must be one of: ALL_SUPPORTED_RESOURCE_TYPES, INCLUSION_BY_RESOURCE_TYPES, EXCLUSION_BY_RESOURCE_TYPES."
 }
}

variable "recording_mode" {
 description = <<-EOT
 Recording frequency for the recorder. Leave null for the AWS default of
 continuous recording (the secure baseline for change tracking).

 - recording_frequency: CONTINUOUS | DAILY (default cadence).
 - recording_mode_override: per-resource-type override of the frequency.
 - description: human note for the override.
 - resource_types: types the override applies to.
 - recording_frequency: CONTINUOUS | DAILY for those types.
 EOT
 type = object({
 recording_frequency = string
 recording_mode_override = optional(object({
 description = optional(string)
 resource_types = list(string)
 recording_frequency = string
 }))
 })
 default = null

 validation {
 condition = var.recording_mode == null ? true: contains(["CONTINUOUS", "DAILY"], var.recording_mode.recording_frequency)
 error_message = "recording_mode.recording_frequency must be CONTINUOUS or DAILY."
 }
}

# ---------------------------------------------------------------------------
# Delivery channel — aws_config_delivery_channel.this
# ---------------------------------------------------------------------------

variable "delivery_channel_name" {
 description = <<-EOT
 Name of the delivery channel. FORCE-NEW — changing it recreates the channel.
 Defaults to "default" (the AWS convention).
 EOT
 type = string
 default = "default"
}

variable "s3_bucket_name" {
 description = <<-EOT
 Name (id) of the S3 bucket that receives Config configuration snapshots and
 history. The bucket policy must grant config.amazonaws.com s3:PutObject (with
 the bucket-owner-full-control ACL condition) and s3:GetBucketAcl. Wire from
 tf_mod_aws_s3_bucket. The bucket should live in the same Region as the recorder.
 EOT
 type = string
}

variable "s3_key_prefix" {
 description = "Optional key prefix within the delivery bucket for Config objects."
 type = string
 default = null
}

variable "s3_kms_key_arn" {
 description = <<-EOT
 ARN of a customer-managed KMS key used to encrypt objects AWS Config delivers
 to S3. Must be in the same Region as the destination bucket. Null relies on
 the bucket's own default encryption. Wire from tf_mod_aws_kms (arn output) to
 enforce a CMK over PII-bearing configuration data (secure baseline).
 EOT
 type = string
 default = null
}

variable "sns_topic_arn" {
 description = <<-EOT
 ARN of an SNS topic AWS Config publishes delivery notifications to. Null
 disables SNS notifications. Wire from an app-integration / SNS module.
 EOT
 type = string
 default = null
}

variable "delivery_frequency" {
 description = <<-EOT
 Frequency with which AWS Config delivers configuration snapshots, set in the
 snapshot_delivery_properties block. One of One_Hour, Three_Hours, Six_Hours,
 Twelve_Hours, TwentyFour_Hours. Defaults to TwentyFour_Hours. Null omits the
 snapshot_delivery_properties block entirely.
 EOT
 type = string
 default = "TwentyFour_Hours"

 validation {
 condition = var.delivery_frequency == null ? true: contains(["One_Hour", "Three_Hours", "Six_Hours", "Twelve_Hours", "TwentyFour_Hours"], var.delivery_frequency)
 error_message = "delivery_frequency must be one of One_Hour, Three_Hours, Six_Hours, Twelve_Hours, TwentyFour_Hours."
 }
}

# ---------------------------------------------------------------------------
# Recorder status — aws_config_configuration_recorder_status.this
# ---------------------------------------------------------------------------

variable "is_enabled" {
 description = <<-EOT
 Whether recording is started. Defaults to true (the secure baseline —
 continuous recording must be on for compliance evaluation). Set false only
 with a documented exception; rules and conformance packs require active
 recording to evaluate.
 EOT
 type = bool
 default = true
}

# ---------------------------------------------------------------------------
# Config rules — aws_config_config_rule.this (for_each)
# ---------------------------------------------------------------------------

variable "rules" {
 description = <<-EOT
 Map of AWS Config rules keyed by a stable name. Each entry is one
 aws_config_config_rule. Recording must be active before rules evaluate;
 the module orders rules after the recorder status.

 Per rule:
 - name: rule name; defaults to the map key.
 - description: human description.
 - input_parameters: JSON string of parameters passed to the rule.
 - maximum_execution_frequency: One_Hour | Three_Hours | Six_Hours |
 Twelve_Hours | TwentyFour_Hours (periodic rules).
 - evaluation_modes: list of DETECTIVE and/or PROACTIVE.
 - scope: narrow which resources trigger evaluation.
 - compliance_resource_id: single resource id (needs one resource type).
 - compliance_resource_types: list of resource types to evaluate.
 - tag_key / tag_value: evaluate only resources with this tag.
 - source: rule owner and identifier.
 - owner: AWS | CUSTOM_LAMBDA | CUSTOM_POLICY.
 - source_identifier: managed-rule id (e.g. ENCRYPTED_VOLUMES) for
 AWS, or the Lambda ARN for CUSTOM_LAMBDA.
 - source_detail: event/periodic trigger config (custom rules).
 - event_source: aws.config (the only valid value).
 - message_type: ConfigurationItemChangeNotification |
 OversizedConfigurationItemChangeNotification |
 ScheduledNotification.
 - maximum_execution_frequency: cadence for ScheduledNotification.
 - custom_policy_details: required when owner = CUSTOM_POLICY.
 - policy_runtime: e.g. guard-2.x.x.
 - policy_text: Guard policy body.
 - enable_debug_log_delivery: default false.
 - tags: per-rule tags, merged over module tags.
 EOT
 type = map(object({
 name = optional(string)
 description = optional(string)
 input_parameters = optional(string)
 maximum_execution_frequency = optional(string)
 evaluation_modes = optional(list(string))
 scope = optional(object({
 compliance_resource_id = optional(string)
 compliance_resource_types = optional(list(string))
 tag_key = optional(string)
 tag_value = optional(string)
 }))
 source = object({
 owner = string
 source_identifier = optional(string)
 source_detail = optional(list(object({
 event_source = optional(string, "aws.config")
 message_type = optional(string)
 maximum_execution_frequency = optional(string)
 })))
 custom_policy_details = optional(object({
 policy_runtime = string
 policy_text = string
 enable_debug_log_delivery = optional(bool, false)
 }))
 })
 tags = optional(map(string), {})
 }))
 default = {}

 validation {
 condition = alltrue([
 for r in var.rules: contains(["AWS", "CUSTOM_LAMBDA", "CUSTOM_POLICY"], r.source.owner)
 ])
 error_message = "Each rule's source.owner must be one of AWS, CUSTOM_LAMBDA, CUSTOM_POLICY."
 }

 validation {
 condition = alltrue([
 for r in var.rules: r.evaluation_modes == null ? true: alltrue([
 for m in r.evaluation_modes: contains(["DETECTIVE", "PROACTIVE"], m)
 ])
 ])
 error_message = "Each rule's evaluation_modes entries must be DETECTIVE or PROACTIVE."
 }
}

# ---------------------------------------------------------------------------
# Conformance packs — aws_config_conformance_pack.this (for_each)
# ---------------------------------------------------------------------------

variable "conformance_packs" {
 description = <<-EOT
 Map of AWS Config conformance packs keyed by a stable name. Each entry is one
 aws_config_conformance_pack (a packaged collection of rules + remediations).
 Recording must be active before a pack deploys. Conformance packs are NOT
 taggable.

 Per pack:
 - name: pack name; defaults to the map key. FORCE-NEW.
 - template_body: full pack template (YAML/JSON); required if
 template_s3_uri is not set. No drift detection.
 - template_s3_uri: s3://bucket/key of the template; required if
 template_body is not set. Must be in the same
 Region. No drift detection.
 - delivery_s3_bucket: bucket where Config stores pack artifacts.
 - delivery_s3_key_prefix: key prefix within that bucket.
 - input_parameters: map of parameter name => value for the template.
 EOT
 type = map(object({
 name = optional(string)
 template_body = optional(string)
 template_s3_uri = optional(string)
 delivery_s3_bucket = optional(string)
 delivery_s3_key_prefix = optional(string)
 input_parameters = optional(map(string), {})
 }))
 default = {}

 validation {
 condition = alltrue([
 for p in var.conformance_packs:
 (p.template_body != null) != (p.template_s3_uri != null)
 ])
 error_message = "Each conformance pack must set exactly one of template_body or template_s3_uri."
 }
}

# ---------------------------------------------------------------------------
# Aggregator (optional) — aws_config_configuration_aggregator.this
# ---------------------------------------------------------------------------

variable "aggregator" {
 description = <<-EOT
 Optional cross-account / cross-region configuration aggregator. Null disables
 it. Provide exactly one of account_aggregation_source (explicit account list)
 or organization_aggregation_source (whole AWS Organization).

 - name: aggregator name.
 - account_aggregation_source: aggregate specific accounts.
 - account_ids: 12-digit account IDs to aggregate.
 - all_regions: aggregate all current+future regions.
 - regions: explicit region list (if not all_regions).
 - organization_aggregation_source: aggregate an entire AWS Organization.
 - role_arn: IAM role to read Organization details.
 - all_regions: aggregate all current+future regions
 (default true).
 - regions: explicit region list (if not all_regions).
 - tags: per-aggregator tags, merged over module tags.
 EOT
 type = object({
 name = string
 account_aggregation_source = optional(object({
 account_ids = list(string)
 all_regions = optional(bool, false)
 regions = optional(list(string))
 }))
 organization_aggregation_source = optional(object({
 role_arn = string
 all_regions = optional(bool, true)
 regions = optional(list(string))
 }))
 tags = optional(map(string), {})
 })
 default = null

 validation {
 condition = var.aggregator == null ? true: ((var.aggregator.account_aggregation_source != null) != (var.aggregator.organization_aggregation_source != null))
 error_message = "aggregator must set exactly one of account_aggregation_source or organization_aggregation_source."
 }
}

# ---------------------------------------------------------------------------
# Universal tail: tags, then timeouts
# ---------------------------------------------------------------------------

variable "tags" {
 description = <<-EOT
 A map of tags to assign to all taggable resources created by this module
 (Config rules and the aggregator; the recorder, delivery channel, and
 conformance packs are not taggable). These merge with provider-level
 default_tags; resource tags win on key conflict. The computed tags_all
 outputs reflect the merged set.
 EOT
 type = map(string)
 default = {}
}

# Note: no `timeouts` variable — none of the AWS Config resources managed by this
# module (recorder, delivery channel, recorder status, config rule, conformance
# pack, aggregator) expose a timeouts block in the aws provider.
