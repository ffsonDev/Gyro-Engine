## One user-defined block.
##
## Referenced from blueprints as `custom:<block_id>`, so [member block_id] is
## the stable key (renaming [member block_name] never breaks usages).
## [member fields] is an untyped array of dictionaries
## `{key, label, pick, default}` — untyped because it round-trips through the
## registry's JSON; on import every entry is sanitized and its `pick` is
## forced into [constant GyroCustomRegistry.ALLOWED_PICKS].
##
## [member body] is the action list executed when the block runs; it goes
## through the normal sequence machinery with the field values bound as
## `$param.*`.
class_name GyroCustomBlock
extends Resource

@export var block_id := ""
@export var block_name := ""
@export var author := ""
@export var color := Color(0.55, 0.40, 0.60)
@export var fields: Array = []
@export var body: Array[GyroAction] = []

## Adapts the field dictionaries into the `[key, label, pick]` triples the
## built-in renderer expects, so custom blocks reuse the whole field pipeline.
func renderer_schema() -> Array:
	var out: Array = []
	for f in fields:
		out.append([str(f.get("key", "")), str(f.get("label", "")), str(f.get("pick", ""))])
	return out
