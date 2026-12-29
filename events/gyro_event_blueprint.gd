## The logic document of one script: rules plus its storage and timers.
##
## Storage dictionaries are deliberately NOT exported: they hold arbitrary
## Variant values (numbers, strings, dictionaries, node references), so
## [GyroProjectJSON] serializes them explicitly instead of relying on
## ResourceSaver's typed round-trip.
##
## At runtime the project merges the blueprints of all enabled scripts into one
## instance — see [method GyroProject.merge_blueprints] for the collision rules.
class_name GyroEventBlueprint
extends Resource

@export var rules: Array[GyroEventRule] = []
## Live scalar storage behind `$var.*`.
var variables: Dictionary = {}
## Per-variable type hints ("table" marks entries that belong in [member tables]).
var variable_types: Dictionary = {}
## Dictionaries and int-keyed "arrays" behind the table blocks.
var tables: Dictionary = {}
@export var timers: Array[GyroTimerConfig] = []

#region Migration

## Upgrades the pre-split event format, where the event kind was stored in
## [member GyroEventRule.event_name] while `event_type` stayed "ready":
## - a built-in name becomes the event type;
## - "func_*" becomes a named function event;
## - anything else becomes a named custom event.
## Non-named kinds must not carry a name, so it is cleared.
## Returns true when anything changed, so the caller knows to save.
func migrate_event_names() -> bool:
	var changed := false
	for r in rules:
		if r == null:
			continue
		if r.event_type == "ready" and r.event_name != "":
			var old := r.event_name
			if GyroBlocks.BUILTIN_EVENTS.has(old):
				r.event_type = old
				r.event_name = ""
			elif old.begins_with("func_"):
				r.event_type = "func"
				r.event_name = old
			else:
				r.event_type = "custom"
				r.event_name = old
			changed = true
		elif not r.is_named() and r.event_name != "":
			r.event_name = ""
			changed = true
	return changed

#endregion
