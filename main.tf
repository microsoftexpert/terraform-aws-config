###############################################################################
# tf_mod_aws_config — main
#
# Ordering (creation): recorder -> delivery channel -> recorder status ->
# rules / conformance packs. AWS Config requires a delivery channel before the
# recorder can be started, and an active recorder before rules/packs evaluate.
# Destroy reverses this (Terraform handles it from the depends_on graph).
#
# Tagging: only aws_config_config_rule and aws_config_configuration_aggregator
# are taggable. The recorder, delivery channel, and conformance packs accept no
# tags. Child collections merge module tags with per-item tags (item wins).
###############################################################################

# ---------------------------------------------------------------------------
# Configuration recorder (keystone) — one per account per Region
# ---------------------------------------------------------------------------

resource "aws_config_configuration_recorder" "this" {
 name = var.name
 role_arn = var.role_arn

 dynamic "recording_group" {
 for_each = var.recording_group != null ? [var.recording_group]: []
 content {
 all_supported = recording_group.value.all_supported
 include_global_resource_types = recording_group.value.include_global_resource_types
 resource_types = try(recording_group.value.resource_types, null)

 dynamic "exclusion_by_resource_types" {
 for_each = try(recording_group.value.exclusion_by_resource_types, null) != null ? [recording_group.value.exclusion_by_resource_types]: []
 content {
 resource_types = exclusion_by_resource_types.value.resource_types
 }
 }

 dynamic "recording_strategy" {
 for_each = try(recording_group.value.recording_strategy, null) != null ? [recording_group.value.recording_strategy]: []
 content {
 use_only = recording_strategy.value.use_only
 }
 }
 }
 }

 dynamic "recording_mode" {
 for_each = var.recording_mode != null ? [var.recording_mode]: []
 content {
 recording_frequency = recording_mode.value.recording_frequency

 dynamic "recording_mode_override" {
 for_each = try(recording_mode.value.recording_mode_override, null) != null ? [recording_mode.value.recording_mode_override]: []
 content {
 description = try(recording_mode_override.value.description, null)
 resource_types = recording_mode_override.value.resource_types
 recording_frequency = recording_mode_override.value.recording_frequency
 }
 }
 }
 }
}

# ---------------------------------------------------------------------------
# Delivery channel — requires the recorder to exist first
# ---------------------------------------------------------------------------

resource "aws_config_delivery_channel" "this" {
 name = var.delivery_channel_name
 s3_bucket_name = var.s3_bucket_name
 s3_key_prefix = var.s3_key_prefix
 s3_kms_key_arn = var.s3_kms_key_arn
 sns_topic_arn = var.sns_topic_arn

 dynamic "snapshot_delivery_properties" {
 for_each = var.delivery_frequency != null ? [var.delivery_frequency]: []
 content {
 delivery_frequency = snapshot_delivery_properties.value
 }
 }

 depends_on = [aws_config_configuration_recorder.this]
}

# ---------------------------------------------------------------------------
# Recorder status — starts/stops recording; needs the delivery channel
# ---------------------------------------------------------------------------

resource "aws_config_configuration_recorder_status" "this" {
 name = aws_config_configuration_recorder.this.name
 is_enabled = var.is_enabled

 depends_on = [aws_config_delivery_channel.this]
}

# ---------------------------------------------------------------------------
# Config rules — require active recording
# ---------------------------------------------------------------------------

resource "aws_config_config_rule" "this" {
 for_each = var.rules

 name = coalesce(each.value.name, each.key)
 description = each.value.description
 input_parameters = each.value.input_parameters
 maximum_execution_frequency = each.value.maximum_execution_frequency

 dynamic "evaluation_mode" {
 for_each = try(each.value.evaluation_modes, null) != null ? each.value.evaluation_modes: []
 content {
 mode = evaluation_mode.value
 }
 }

 dynamic "scope" {
 for_each = each.value.scope != null ? [each.value.scope]: []
 content {
 compliance_resource_id = try(scope.value.compliance_resource_id, null)
 compliance_resource_types = try(scope.value.compliance_resource_types, null)
 tag_key = try(scope.value.tag_key, null)
 tag_value = try(scope.value.tag_value, null)
 }
 }

 source {
 owner = each.value.source.owner
 source_identifier = try(each.value.source.source_identifier, null)

 dynamic "source_detail" {
 for_each = try(each.value.source.source_detail, null) != null ? each.value.source.source_detail: []
 content {
 event_source = try(source_detail.value.event_source, "aws.config")
 message_type = try(source_detail.value.message_type, null)
 maximum_execution_frequency = try(source_detail.value.maximum_execution_frequency, null)
 }
 }

 dynamic "custom_policy_details" {
 for_each = try(each.value.source.custom_policy_details, null) != null ? [each.value.source.custom_policy_details]: []
 content {
 policy_runtime = custom_policy_details.value.policy_runtime
 policy_text = custom_policy_details.value.policy_text
 enable_debug_log_delivery = try(custom_policy_details.value.enable_debug_log_delivery, false)
 }
 }
 }

 tags = merge(var.tags, try(each.value.tags, {}))

 depends_on = [aws_config_configuration_recorder_status.this]
}

# ---------------------------------------------------------------------------
# Conformance packs — require active recording; not taggable
# ---------------------------------------------------------------------------

resource "aws_config_conformance_pack" "this" {
 for_each = var.conformance_packs

 name = coalesce(each.value.name, each.key)
 template_body = each.value.template_body
 template_s3_uri = each.value.template_s3_uri
 delivery_s3_bucket = each.value.delivery_s3_bucket
 delivery_s3_key_prefix = each.value.delivery_s3_key_prefix

 dynamic "input_parameter" {
 for_each = each.value.input_parameters
 content {
 parameter_name = input_parameter.key
 parameter_value = input_parameter.value
 }
 }

 depends_on = [aws_config_configuration_recorder_status.this]
}

# ---------------------------------------------------------------------------
# Aggregator (optional) — cross-account / cross-region rollup
# ---------------------------------------------------------------------------

resource "aws_config_configuration_aggregator" "this" {
 for_each = var.aggregator != null ? { this = var.aggregator }: {}

 name = each.value.name

 dynamic "account_aggregation_source" {
 for_each = each.value.account_aggregation_source != null ? [each.value.account_aggregation_source]: []
 content {
 account_ids = account_aggregation_source.value.account_ids
 all_regions = account_aggregation_source.value.all_regions
 regions = try(account_aggregation_source.value.regions, null)
 }
 }

 dynamic "organization_aggregation_source" {
 for_each = each.value.organization_aggregation_source != null ? [each.value.organization_aggregation_source]: []
 content {
 role_arn = organization_aggregation_source.value.role_arn
 all_regions = organization_aggregation_source.value.all_regions
 regions = try(organization_aggregation_source.value.regions, null)
 }
 }

 tags = merge(var.tags, try(each.value.tags, {}))
}
