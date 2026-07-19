###############################################################################
# tf_mod_aws_config — outputs
#
# The keystone aws_config_configuration_recorder exposes no ARN attribute (Config
# uses the recorder NAME as its id). The primary `arn` therefore falls back to the
# aggregator ARN where one is configured; otherwise it is null. Per-collection ARN
# maps are emitted for rules and conformance packs.
###############################################################################

# --- Primary identity --------------------------------------------------------

output "id" {
 description = "The id of the configuration recorder (Config uses the recorder name as its id)."
 value = aws_config_configuration_recorder.this.id
}

output "arn" {
 description = <<-EOT
 Primary ARN for the module. The configuration recorder exposes no ARN, so this
 falls back to the aggregator ARN when an aggregator is configured, otherwise
 null. See rule_arns / conformance_pack_arns for the taggable child ARNs.
 EOT
 value = try(one([for a in aws_config_configuration_aggregator.this: a.arn]), null)
}

output "recorder_name" {
 description = "Name of the AWS Config configuration recorder."
 value = aws_config_configuration_recorder.this.name
}

output "recorder_id" {
 description = "Id of the configuration recorder (same as the recorder name)."
 value = aws_config_configuration_recorder.this.id
}

output "role_arn" {
 description = "ARN of the IAM role the recorder assumes to read configurations and write to the delivery channel."
 value = aws_config_configuration_recorder.this.role_arn
}

# --- Recording state ---------------------------------------------------------

output "recording_enabled" {
 description = "Whether the configuration recorder is started (recording)."
 value = aws_config_configuration_recorder_status.this.is_enabled
}

# --- Delivery channel --------------------------------------------------------

output "delivery_channel_id" {
 description = "Id (name) of the AWS Config delivery channel."
 value = aws_config_delivery_channel.this.id
}

output "delivery_channel_name" {
 description = "Name of the AWS Config delivery channel."
 value = aws_config_delivery_channel.this.name
}

# --- Config rules ------------------------------------------------------------

output "rule_ids" {
 description = "Map of rule key => Config rule id (rule_id)."
 value = { for k, r in aws_config_config_rule.this: k => r.rule_id }
}

output "rule_arns" {
 description = "Map of rule key => Config rule ARN (cross-resource reference type)."
 value = { for k, r in aws_config_config_rule.this: k => r.arn }
}

output "rule_tags_all" {
 description = "Map of rule key => all tags on the rule, including provider default_tags."
 value = { for k, r in aws_config_config_rule.this: k => r.tags_all }
}

# --- Conformance packs -------------------------------------------------------

output "conformance_pack_arns" {
 description = "Map of conformance-pack key => conformance pack ARN."
 value = { for k, p in aws_config_conformance_pack.this: k => p.arn }
}

# --- Aggregator --------------------------------------------------------------

output "aggregator_arn" {
 description = "ARN of the configuration aggregator (null when no aggregator is configured)."
 value = try(one([for a in aws_config_configuration_aggregator.this: a.arn]), null)
}

output "aggregator_id" {
 description = "Id of the configuration aggregator (null when no aggregator is configured)."
 value = try(one([for a in aws_config_configuration_aggregator.this: a.id]), null)
}

# --- Tags --------------------------------------------------------------------

output "tags_all" {
 description = <<-EOT
 All tags (incl. provider default_tags) on the single taggable keystone-adjacent
 resource — the aggregator — when configured; otherwise null. The recorder and
 delivery channel are not taggable. See rule_tags_all for per-rule merged tags.
 EOT
 value = try(one([for a in aws_config_configuration_aggregator.this: a.tags_all]), null)
}
