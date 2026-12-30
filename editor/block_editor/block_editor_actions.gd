## Command handlers behind the block context menu and the variables dialog.
##
## Every mutating command follows the same order: push an undo snapshot,
## change the blueprint, mark it dirty, then refresh only the affected rule
## (or schedule a full diff for rule-level changes).
##
## Blocks nested in flow pockets are not in `rule.actions`: they live in the
## [FlowHandler] cache, so lookups fall back to searching those arrays and
## sync them back afterwards.
class_name BlockEditorActions
extends RefCounted

var editor: GyroBlockEditor
var state: BlockEditorState
var renderer: BlockRenderer
var drag_drop: DragDropController
var flow_handler: FlowHandler
var vars_dialog: VarsDialog
var undo_redo: UndoRedoManager
var save_mgr: SaveManager

func _init(ed: GyroBlockEditor, st: BlockEditorState, rnd: BlockRenderer, dd: DragDropController, fh: FlowHandler, vd: VarsDialog, ur: UndoRedoManager, sm: SaveManager) -> void:
	editor = ed
	state = st
	renderer = rnd
	drag_drop = dd
	flow_handler = fh
	vars_dialog = vd
	undo_redo = ur
	save_mgr = sm

#region Block commands

## Inserts a deep copy right after the original, in whichever array owns it —
## pockets are searched at any nesting depth.
func duplicate_target(t: Dictionary) -> void:
	if t.is_empty() or not state.allow_edits:
		return
	undo_redo.push_undo()
	var kind: String = str(t.get("kind", ""))
	var resource: Variant = t.get("resource", null)
	var rule: GyroEventRule = t.get("rule", null)
	if kind == "rule":
		var index := state.blueprint.rules.find(resource)
		var copy := (resource as GyroEventRule).duplicate(true) as GyroEventRule
		state.blueprint.rules.insert(index + 1, copy)
		editor._mark_dirty()
		editor._schedule_rebuild()
		return
	if rule == null:
		return
	if kind == "action":
		var idx := rule.actions.find(resource)
		if idx >= 0:
			rule.actions.insert(idx + 1, (resource as GyroAction).duplicate(true))
		else:
			var found := _locate_in_flow(rule.actions, resource)
			if not found.is_empty():
				(found.array as Array).insert(found.index + 1, (resource as GyroAction).duplicate(true))
	else:
		var ci := rule.conditions.find(resource)
		if ci >= 0:
			rule.conditions.insert(ci + 1, (resource as GyroCondition).duplicate(true))
	flow_handler.sync_all()
	editor._mark_dirty()
	editor.rebuild.rebuild_rule_only(rule)

## Depth-limited search for a resource inside nested flow pockets.
## Returns {"array", "index"} of the owning array, or {} when not found —
## callers must test is_empty(), never `!= null`.
func _locate_in_flow(arr: Array, resource: Variant) -> Dictionary:
	var stack: Array = [arr]
	var guard := 0
	while not stack.is_empty() and guard < 64:
		guard += 1
		var current := stack.pop_back() as Array
		for av in current:
			var a := av as GyroAction
			if a == null:
				continue
			var fa: Array = flow_handler.get_array(a)
			var fi := fa.find(resource)
			if fi >= 0:
				return {"array": fa, "index": fi}
			if not fa.is_empty():
				stack.append(fa)
	return {}

## Collapse/expand is view-only session state, so it is deliberately not
## undoable and does not mark the project dirty.
func toggle_hide_target(t: Dictionary) -> void:
	if t.is_empty():
		return
	var kind: String = str(t.get("kind", ""))
	var resource: Variant = t.get("resource", null)
	var rule: GyroEventRule = t.get("rule", null)
	if kind == "rule":
		state.rule_collapsed[resource] = not state.rule_collapsed.get(resource, false)
		editor._toggle_rule_collapse(resource)
	else:
		state.block_collapsed[resource] = not state.block_collapsed.get(resource, false)
		if rule != null:
			editor.rebuild.rebuild_rule_only(rule)

## `disabled` is persisted, so this one is undoable. Flow pockets are synced
## because nested children keep their flag inside the cached resources.
func toggle_disable_target(t: Dictionary) -> void:
	if t.is_empty() or not state.allow_edits:
		return
	undo_redo.push_undo()
	var kind: String = str(t.get("kind", ""))
	var resource: Variant = t.get("resource", null)
	resource.disabled = not bool(resource.get("disabled"))
	flow_handler.sync_all()
	editor._mark_dirty()
	if kind == "rule":
		editor._apply_rule_alpha(resource as GyroEventRule)
	else:
		editor._apply_block_alpha(resource)

## Removing a rule also drops its wrapper and drag hit-targets; removing a
## block only rebuilds the owning rule. Pocket search is unbounded-depth.
func delete_target(t: Dictionary) -> void:
	if t.is_empty() or not state.allow_edits:
		return
	undo_redo.push_undo()
	var kind: String = str(t.get("kind", ""))
	var resource: Variant = t.get("resource", null)
	var rule: GyroEventRule = t.get("rule", null)
	if kind == "rule":
		state.blueprint.rules.erase(resource)
		editor._remove_rule_wrapper(resource)
		editor._mark_dirty()
		editor._schedule_rebuild()
		return
	if rule == null:
		return
	if kind == "action":
		var idx := rule.actions.find(resource)
		if idx >= 0:
			rule.actions.remove_at(idx)
		else:
			var found := _locate_in_flow(rule.actions, resource)
			if not found.is_empty():
				(found.array as Array).remove_at(found.index)
	else:
		var ci := rule.conditions.find(resource)
		if ci >= 0:
			rule.conditions.remove_at(ci)
	flow_handler.sync_all()
	editor._mark_dirty()
	editor.rebuild.rebuild_rule_only(rule)

#endregion

#region Variables & tables

## Moves the storage entry (value, type or table) and rewrites references in
## every action/condition of this script — including nested flow pockets and
## expression strings.
func rename_variable(old_name: String, new_name: String) -> void:
	if old_name == new_name or not state.allow_edits:
		return
	undo_redo.push_undo()
	if state.blueprint.variables.has(old_name):
		state.blueprint.variables[new_name] = state.blueprint.variables[old_name]
		state.blueprint.variables.erase(old_name)
	if state.blueprint.variable_types.has(old_name):
		state.blueprint.variable_types[new_name] = state.blueprint.variable_types[old_name]
		state.blueprint.variable_types.erase(old_name)
	if state.blueprint.tables.has(old_name):
		state.blueprint.tables[new_name] = state.blueprint.tables[old_name]
		state.blueprint.tables.erase(old_name)
	for rule_value in state.blueprint.rules:
		var rule := rule_value as GyroEventRule
		if rule == null:
			continue
		# var_changed filters and payloads also key off the variable name.
		if rule.event_type == "var_changed" and rule.event_filter == old_name:
			rule.event_filter = new_name
		if rule.event_name == old_name:
			rule.event_name = new_name
		if rule.note.contains("$var." + old_name):
			rule.note = rule.note.replace("$var." + old_name, "$var." + new_name)
		for action_value in rule.actions:
			var action := action_value as GyroAction
			if action == null:
				continue
			_rename_in_tree(action.data, old_name, new_name)
		for condition_value in rule.conditions:
			var condition := condition_value as GyroCondition
			if condition == null:
				continue
			_rename_in_tree(condition.data, old_name, new_name)
	for body in _custom_bodies():
		for av in body:
			var a := av as GyroAction
			if a != null:
				_rename_in_tree(a.data, old_name, new_name)
	flow_handler.clear()
	editor._mark_dirty()
	vars_dialog.rebuild()
	# Data changed but no rule was added/removed: force a signature diff so
	# every affected card re-renders immediately (no project reopen needed).
	editor.rebuild.rebuild_diff()

## Replaces the reference forms (`$var.name` and the bare name used by name
## fields) and recurses into flow pockets. Best-effort rewrite inside
## expressions: a match inside a string literal is rewritten too — accepted
## trade-off, false matches there are exceedingly rare in user blocks.
func _rename_in_tree(data: Dictionary, old_name: String, new_name: String) -> void:
	for key in data.keys():
		var value = data[key]
		if value is String:
			if value.contains("$var." + old_name):
				data[key] = value.replace("$var." + old_name, "$var." + new_name)
			elif value == old_name:
				data[key] = new_name
		elif value is Array:
			for entry in value:
				if entry is GyroAction:
					_rename_in_tree((entry as GyroAction).data, old_name, new_name)
				elif entry is Dictionary:
					var inner = (entry as Dictionary).get("data", {})
					if inner is Dictionary:
						_rename_in_tree(inner as Dictionary, old_name, new_name)

## Names are capped at 32 chars and normalized to identifier-safe form so
## they can be used in `$var.*` references without escaping.
func add_variable(var_name: String) -> void:
	var raw := var_name.strip_edges()
	if raw.length() > 32:
		raw = raw.substr(0, 32)
	var clean := GyroUI.sanitize_name(raw).replace(" ", "_")
	if GyroUI.is_bad_name(clean):
		GyroUI.alert(editor, GyroLang.t("error"), GyroLang.t("enter_correct_variable"))
		return
	if state.blueprint.variables.has(clean):
		GyroUI.alert(editor, GyroLang.t("error"), GyroLang.t("variable_exists") % clean)
		return
	undo_redo.push_undo()
	state.blueprint.variables[clean] = null
	editor._mark_dirty()
	vars_dialog.rebuild()

## Removes the variable and blanks every reference to it in block fields so
## no dangling `$var.<name>` survives; rules filter/name references too.
func remove_variable(var_name: String) -> void:
	if var_name == "" or not state.allow_edits:
		return
	undo_redo.push_undo()
	_scrub_var_refs(var_name)
	state.blueprint.variables.erase(var_name)
	flow_handler.clear()
	editor._mark_dirty()
	vars_dialog.rebuild()
	editor.rebuild.rebuild_diff()

func remove_table(table_name: String) -> void:
	if table_name == "" or not state.allow_edits:
		return
	undo_redo.push_undo()
	_scrub_table_refs(table_name)
	state.blueprint.tables.erase(table_name)
	flow_handler.clear()
	editor._mark_dirty()
	vars_dialog.rebuild()
	editor.rebuild.rebuild_diff()

## Fields referencing the variable are cleared (never left half-renamed).
func _scrub_var_refs(var_name: String) -> void:
	if var_name == "":
		return
	for rule_value in state.blueprint.rules:
		var rule := rule_value as GyroEventRule
		if rule == null:
			continue
		if rule.event_type == "var_changed" and rule.event_filter == var_name:
			rule.event_filter = ""
		if rule.note.contains("$var." + var_name):
			rule.note = rule.note.replace("$var." + var_name, "")
		for av in rule.actions:
			var a := av as GyroAction
			if a != null:
				_scrub_data(a.data, "$var." + var_name, var_name)
		for cv in rule.conditions:
			var c := cv as GyroCondition
			if c != null:
				_scrub_data(c.data, "$var." + var_name, var_name)
	for body in _custom_bodies():
		for av in body:
			var a := av as GyroAction
			if a != null:
				_scrub_data(a.data, "$var." + var_name, var_name)

func _scrub_table_refs(table_name: String) -> void:
	if table_name == "":
		return
	for rule_value in state.blueprint.rules:
		var rule := rule_value as GyroEventRule
		if rule == null:
			continue
		for av in rule.actions:
			var a := av as GyroAction
			if a != null:
				_scrub_data(a.data, table_name, "")
	for body in _custom_bodies():
		for av in body:
			var a := av as GyroAction
			if a != null:
				_scrub_data(a.data, table_name, "")

func _scrub_data(data: Dictionary, ref: String, bare: String) -> void:
	for key in data.keys():
		var v = data[key]
		if v is String:
			var s := v as String
			if s.contains(ref):
				data[key] = ""
			elif bare != "" and s == bare:
				data[key] = ""
		elif v is Array:
			for entry in v:
				if entry is GyroAction:
					_scrub_data((entry as GyroAction).data, ref, bare)
				elif entry is Dictionary:
					var inner = (entry as Dictionary).get("data", {})
					if inner is Dictionary:
						_scrub_data(inner as Dictionary, ref, bare)

func add_table(table_name: String) -> void:
	var raw := table_name.strip_edges()
	if raw.length() > 32:
		raw = raw.substr(0, 32)
	var clean := GyroUI.sanitize_name(raw).replace(" ", "_")
	if GyroUI.is_bad_name(clean):
		GyroUI.alert(editor, GyroLang.t("error"), GyroLang.t("enter_correct_variable"))
		return
	if state.blueprint.tables.has(clean):
		GyroUI.alert(editor, GyroLang.t("error"), GyroLang.t("variable_exists") % clean)
		return
	undo_redo.push_undo()
	state.blueprint.tables[clean] = {}
	editor._mark_dirty()
	vars_dialog.rebuild()

#endregion

## Bodies of all custom blocks (project-level + every pack): references in
## them must follow renames and scrubs just like script rules do.
func _custom_bodies() -> Array:
	var out: Array = []
	if state.project == null:
		return out
	for bv in state.project.custom_blocks:
		var b := bv as GyroCustomBlock
		if b != null:
			out.append(b.body)
	for pkv in state.project.custom_packs:
		var pk := pkv as GyroCustomPack
		if pk == null:
			continue
		for bv in pk.blocks:
			var b := bv as GyroCustomBlock
			if b != null:
				out.append(b.body)
	return out
