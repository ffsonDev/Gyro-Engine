## One "when → if → do" rule: the top-level unit of visual logic.
##
## [member event_type] is a built-in event id or one of the named kinds
## ("custom" / "func"), which are addressed by [member event_name] instead.
## [EventSystem] indexes rules by [method fire_name], so named events must be
## unique across the whole project.
##
## Execution: filter → all conditions (AND) → actions in order, inside a
## [GyroSequence] so blocking actions can await.
class_name GyroEventRule
extends Resource

@export var event_type := "ready"
## Free-form editor comment; never affects execution.
@export var note := ""
## Name for "custom"/"func" events; empty for built-in kinds.
@export var event_name := ""
@export var conditions: Array[GyroCondition] = []
@export var actions: Array[GyroAction] = []
## Excluded from the event index while disabled.
@export var disabled := false
## Narrows the event by object / timer / variable name; the exact semantics
## per event live in [method EventSystem._filter_matches].
@export var event_filter := ""
## Editor canvas placement of the rule card.
@export var canvas_pos := Vector2.ZERO
## Distinguishes "never positioned" (auto-place on open) from an explicit (0,0).
@export var canvas_placed := false

#region Dispatch keys

## Named events carry their identity in [member event_name], not in the type.
func is_named() -> bool:
	return event_type == "custom" or event_type == "func"

## Key used by the event index and by EmitEvent lookups.
func fire_name() -> String:
	if is_named():
		return event_name
	return event_type

#endregion
