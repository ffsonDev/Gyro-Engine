## One executable block instance inside a rule (or inside a flow pocket).
##
## [member type] is either a built-in action id from
## [constant GyroBlocks.ACTION_SCHEMAS] or "custom:<block_id>" resolved through
## [GyroCustomRegistry]. [member data] holds field values keyed by the schema,
## and for flow blocks also the nested `blocks` array.
##
## Nested blocks stay plain dictionaries so the project serializes cleanly;
## [FlowHandler] materializes them into resources for editing and syncs back.
class_name GyroAction
extends Resource

@export var type := ""
## Field values + `blocks` for flow actions. Old key names are upgraded by
## [method GyroBlocks.normalize_action_data] on load.
@export var data: Dictionary = {}
## Skipped at runtime, shown dimmed in the editor (not deleted).
@export var disabled := false
