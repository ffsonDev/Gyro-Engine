## Rule indexer and event dispatcher.
##
## Rules are bucketed by fire name at [method setup]; emitting an event runs
## every matching rule (filter + conditions) in its own [GyroSequence].
## Safety nets: recursion depth limit and a single `tap` per frame (touch and
## mouse can both produce one).
class_name EventSystem
extends GyroSystem

## event name -> Array[GyroEventRule]
var _rules_by_event := {}
var emit_depth := 0
var max_emit_depth := 32
var _logger := GyroLogger.get_instance()
## Process-frame stamp used to deduplicate `tap`.
var _tap_last_frame := -1

func setup() -> void:
	_rebuild_index()

func _log(msg: String) -> void:
	_logger.log_info(msg)
	if OS.is_debug_build():
		print(msg)

#region Index & emit

func _rebuild_index() -> void:
	_rules_by_event.clear()
	if runtime.blueprint == null:
		return
	for rule_value in runtime.blueprint.rules:
		var rule := rule_value as GyroEventRule
		if rule == null or rule.disabled:
			continue
		var name := rule.fire_name()
		if not _rules_by_event.has(name):
			_rules_by_event[name] = []
		_rules_by_event[name].append(rule)

func has_event(event_name: String) -> bool:
	return _rules_by_event.has(event_name)

## Fires an event: filter -> conditions -> sequence per rule.
## Depth guard turns runaway EmitEvent chains into a logged error.
func emit_event(event_name: String, payload: Dictionary) -> void:
	if runtime == null or runtime._shutdown or runtime.blueprint == null:
		return
	if emit_depth >= max_emit_depth:
		runtime._debug("Event depth limit: " + event_name)
		return
	if event_name == "tap":
		var frame := Engine.get_process_frames()
		if _tap_last_frame == frame:
			return
		_tap_last_frame = frame
	emit_depth += 1
	var list: Array = _rules_by_event.get(event_name, [])
	for rule_value in list:
		var rule := rule_value as GyroEventRule
		if rule == null:
			continue
		if not _filter_matches(rule, event_name, payload):
			continue
		if _check_conditions(rule.conditions, payload):
			runtime.start_sequence(rule.actions, payload)
	emit_depth -= 1

#endregion

#region Filters & conditions

## Per-event name filtering: timers/widgets match by `name`, touches by
## `node`, collisions match either side of the pair.
func _filter_matches(rule: GyroEventRule, event_name: String, payload: Dictionary) -> bool:
	var f := str(rule.event_filter).strip_edges()
	if f == "":
		return true
	match event_name:
		"timer", "var_changed", "widget_changed":
			return str(payload.get("name", "")) == f
		"obj_touch_begin", "obj_touch_end":
			return str(payload.get("node", "")) == f
		"collide", "collide_end":
			return str(payload.get("a", "")) == f or str(payload.get("b", "")) == f
	return true

## All conditions act as logical AND; disabled ones are skipped.
func _check_conditions(conditions: Array, payload: Dictionary) -> bool:
	for condition_value in conditions:
		var condition := condition_value as GyroCondition
		if condition == null or condition.disabled:
			continue
		if not _check_condition(condition, payload):
			return false
	return true

func _check_condition(condition: GyroCondition, payload: Dictionary) -> bool:
	match condition.type:
		"Always":
			return true
		"VariableEquals":
			var variable_name := str(condition.data.get("name", ""))
			var expected = condition.data.get("value", null)
			# FIXME: `expected` is compared as-is; `$var.*` references are not
			# resolved here yet (tracked as skipped test P1).
			return _values_equal(runtime.variables.get(variable_name, null), expected)
		"VariableGreaterThan":
			var variable_name := str(condition.data.get("name", ""))
			var expected := runtime._to_float(condition.data.get("value", 0.0))
			return runtime._to_float(runtime.variables.get(variable_name, 0.0)) > expected
		"PayloadEquals":
			var key := str(condition.data.get("key", ""))
			var expected = condition.data.get("value", null)
			return _values_equal(payload.get(key, null), expected)
		"PayloadGreaterThan":
			var key := str(condition.data.get("key", ""))
			var expected := runtime._to_float(condition.data.get("value", 0.0))
			return runtime._to_float(payload.get(key, 0.0)) > expected
	return false

## Loose equality: same-type compare first, then string form, then numeric.
func _values_equal(a: Variant, b: Variant) -> bool:
	if a == null and b == null:
		return true
	if a == null or b == null:
		return false
	if typeof(a) == typeof(b):
		return a == b
	if a is String or b is String:
		return str(a) == str(b)
	return runtime._to_float(a) == runtime._to_float(b)

#endregion

#region Flow execution

## Synchronous runner for nested blocks (used by If/Repeat outside a
## coroutine). Blocking children degrade here: see the FIXME on
## Wait/WaitUntil in [GyroEventRuntime.execute_action].
func _execute_flow_blocks(action: GyroAction, payload: Dictionary) -> void:
	var blocks = action.data.get("blocks", [])
	if not (blocks is Array):
		return
	for b in (blocks as Array):
		var bd := b as Dictionary
		if bd.is_empty():
			continue
		var child := GyroAction.new()
		child.type = str(bd.get("type", ""))
		child.data = (bd.get("data", {}) as Dictionary).duplicate(true)
		child.disabled = bool(bd.get("disabled", false))
		if child.disabled:
			continue
		runtime.execute_action(child, payload)

#endregion
