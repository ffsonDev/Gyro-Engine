## One-shot upgrade path from pre-scene projects.
##
## Old projects built their whole level at runtime from `ready` rules full of
## Create* blocks. This module converts the *static* part of those rules into
## a real [GyroScene]: creation blocks become nodes, AddToGroup becomes node
## nesting, and everything dynamic (expressions, `$var` refs, repeated names)
## stays as blocks.
##
## It also owns reference renaming ([method rename_node_refs]) so renaming a
## scene node keeps blocks, event filters and custom-block bodies consistent.
class_name GyroProjectMigrate
extends RefCounted

## Creation block -> forced node type; "" means "read the type from data".
const CREATE_TYPES := {
	"CreateObject": "",
	"CreateSprite": "sprite",
	"CreateText": "label",
	"CreateCircle": "circle",
	"CreateLine": "line",
	"CreateGroup": "group",
	"CreateSpriteAnim": "sprite_anim",
	"CreateParticles": "particles",
	"CreateInput": "input",
	"CreateSlider": "slider",
	"CreateToggle": "toggle",
}
## Values accepted from CreateObject's own "type" field.
const OBJECT_TYPES := ["rect", "sprite", "label", "circle"]
## Fields that describe the block, not the node.
const SKIP_KEYS := ["name", "type", "variable"]
## Action fields that hold a node reference and must follow renames.
const NODE_REF_KEYS := ["node", "target", "group", "widget"]
## Events whose filter names a node.
const NODE_FILTER_EVENTS := ["obj_touch_begin", "obj_touch_end", "collide", "collide_end", "widget_changed"]

#region Scene synthesis

## Builds a scene from migratable creation blocks and removes those blocks
## from their rules. Returns true when a scene was created (caller saves).
static func scenes_from_scripts(p: GyroProject) -> bool:
	if p == null:
		return false
	var counts := _creation_counts(p)
	var candidates: Array = []
	for s in p.scripts:
		if s == null or s.blueprint == null or s.disabled:
			continue
		for rule in s.blueprint.rules:
			if not _is_static_ready(rule):
				continue
			for action in rule.actions:
				if not _can_migrate(action, counts):
					continue
				candidates.append({"action": action, "rule": rule})
	if candidates.is_empty():
		return false
	var scene := GyroScene.new()
	scene.id = "main"
	scene.scene_name = "Main"
	scene.root.node_name = "Main"
	var by_name := {}
	for entry in candidates:
		var action: GyroAction = entry.action
		var node := _node_from_action(action)
		scene.root.children.append(node)
		by_name[node.node_name] = node
	_nest_groups(scene, by_name, p)
	# The migrated blocks have done their job at edit time; drop them.
	for entry in candidates:
		(entry.rule as GyroEventRule).actions.erase(entry.action)
	p.scenes.append(scene)
	p.main_scene = scene.id
	p.mark_merged_dirty()
	return true

## Only untouched, unnamed `ready` rules qualify as "level setup".
static func _is_static_ready(rule: GyroEventRule) -> bool:
	return rule != null and not rule.disabled and rule.event_type == "ready" and rule.event_name == ""

## A creation is migratable only when it is fully static and unique:
## dynamic values, variable bindings or repeated names mean runtime logic.
static func _can_migrate(action: GyroAction, counts: Dictionary) -> bool:
	if action == null or action.disabled:
		return false
	if not CREATE_TYPES.has(action.type):
		return false
	if str(action.data.get("variable", "")) != "":
		return false
	var raw := str(action.data.get("name", "")).strip_edges()
	if raw == "" or not _static_string(raw):
		return false
	if int(counts.get(_node_name(action), 0)) != 1:
		return false
	for key in action.data.keys():
		if not _static_value(action.data[key]):
			return false
	return true

#endregion

#region Node conversion

static func _node_name(action: GyroAction) -> String:
	return GyroEventRuntime.sanitize_node_name(str(action.data.get("name", "")))

## Forced type wins; CreateObject falls back to its own "type" field,
## defaulting to "rect" for unknown values.
static func _node_type(action: GyroAction) -> String:
	var forced := str(CREATE_TYPES.get(action.type, ""))
	if forced != "":
		return forced
	var raw := str(action.data.get("type", "rect"))
	return raw if OBJECT_TYPES.has(raw) else "rect"

## Copies every non-descriptor field into node props. Line endpoints are
## rebased to be relative to the node origin (that is how CreateLine stores them).
static func _node_from_action(action: GyroAction) -> GyroSceneNode:
	var node := GyroSceneNode.new()
	node.node_name = _node_name(action)
	node.id = "n_" + node.node_name
	node.type = _node_type(action)
	var props := {}
	for key in action.data.keys():
		if SKIP_KEYS.has(key):
			continue
		props[key] = action.data[key]
	if node.type == "line":
		props["x2"] = _num(props.get("x2", 0)) - _num(props.get("x", 0))
		props["y2"] = _num(props.get("y2", 0)) - _num(props.get("y", 0))
	node.props = props
	return node

#endregion

#region Reference renaming

## Rewrites every node reference after a rename: event filters, action fields
## (including nested flow pockets), creation names, custom blocks and packs.
static func rename_node_refs(p: GyroProject, old_name: String, new_name: String) -> void:
	if p == null or old_name == "" or old_name == new_name:
		return
	for sv in p.scripts:
		var s := sv as GyroScript
		if s == null or s.blueprint == null:
			continue
		for rv in s.blueprint.rules:
			var r := rv as GyroEventRule
			if r == null:
				continue
			if NODE_FILTER_EVENTS.has(r.event_type) and r.event_filter == old_name:
				r.event_filter = new_name
			_rename_in_actions(r.actions, old_name, new_name)
	for bv in p.custom_blocks:
		if bv != null:
			_rename_in_actions((bv as GyroCustomBlock).body, old_name, new_name)
	for pkv in p.custom_packs:
		if pkv == null:
			continue
		for bv in (pkv as GyroCustomPack).blocks:
			if bv != null:
				_rename_in_actions(bv.body, old_name, new_name)
	p.mark_merged_dirty()

## Accepts both live GyroAction resources and raw dictionaries (flow pockets
## store dicts), and recurses into nested `blocks`.
static func _rename_in_actions(arr: Array, old_name: String, new_name: String) -> void:
	for v in arr:
		var t := ""
		var data: Dictionary = {}
		if v is GyroAction:
			t = (v as GyroAction).type
			data = (v as GyroAction).data
		elif v is Dictionary:
			t = str((v as Dictionary).get("type", ""))
			var inner = (v as Dictionary).get("data", {})
			data = inner if inner is Dictionary else {}
		else:
			continue
		for key in NODE_REF_KEYS:
			if str(data.get(key, "")) == old_name:
				data[key] = new_name
		if CREATE_TYPES.has(t) and str(data.get("name", "")) == old_name:
			data["name"] = new_name
		var nested = data.get("blocks", [])
		if nested is Array:
			_rename_in_actions(nested as Array, old_name, new_name)

#endregion

#region Counting & nesting

## How many times each node name is created anywhere (scripts + custom blocks).
## Names created more than once are respawn logic and must stay as blocks.
static func _creation_counts(p: GyroProject) -> Dictionary:
	var counts := {}
	for s in p.scripts:
		if s == null or s.blueprint == null:
			continue
		for rule in s.blueprint.rules:
			if rule != null:
				_count_actions(rule.actions, counts)
	for bv in p.custom_blocks:
		if bv != null:
			_count_actions((bv as GyroCustomBlock).body, counts)
	for pkv in p.custom_packs:
		if pkv == null:
			continue
		for bv in (pkv as GyroCustomPack).blocks:
			if bv != null:
				_count_actions(bv.body, counts)
	return counts

static func _count_actions(arr: Array, counts: Dictionary) -> void:
	for v in arr:
		var t := ""
		var data: Dictionary = {}
		if v is GyroAction:
			t = (v as GyroAction).type
			data = (v as GyroAction).data
		elif v is Dictionary:
			t = str((v as Dictionary).get("type", ""))
			var inner = (v as Dictionary).get("data", {})
			data = inner if inner is Dictionary else {}
		else:
			continue
		if CREATE_TYPES.has(t):
			var n := GyroEventRuntime.sanitize_node_name(str(data.get("name", "")))
			counts[n] = int(counts.get(n, 0)) + 1
		var nested = data.get("blocks", [])
		if nested is Array:
			_count_actions(nested as Array, counts)

## Turns AddToGroup blocks into real parent/child nesting. Positions are
## rebased into the group's local space; anchored nodes are skipped because
## screen-space anchors would fight the parent transform.
static func _nest_groups(scene: GyroScene, by_name: Dictionary, p: GyroProject) -> void:
	var to_erase: Array = []
	for s in p.scripts:
		if s == null or s.blueprint == null or s.disabled:
			continue
		for rule in s.blueprint.rules:
			if not _is_static_ready(rule):
				continue
			for action in rule.actions:
				if action == null or action.disabled or action.type != "AddToGroup":
					continue
				var child_name := GyroEventRuntime.sanitize_node_name(str(action.data.get("node", "")))
				var group_name := GyroEventRuntime.sanitize_node_name(str(action.data.get("group", "")))
				if not by_name.has(child_name) or not by_name.has(group_name):
					continue
				var child: GyroSceneNode = by_name[child_name]
				var group: GyroSceneNode = by_name[group_name]
				if child == group:
					continue
				if not scene.root.children.has(child) or not scene.root.children.has(group):
					continue
				if _anchored(child) or _anchored(group):
					continue
				scene.root.children.erase(child)
				group.children.append(child)
				child.props["x"] = _num(child.props.get("x", 0)) - _num(group.props.get("x", 0))
				child.props["y"] = _num(child.props.get("y", 0)) - _num(group.props.get("y", 0))
				to_erase.append({"rule": rule, "action": action})
	for e in to_erase:
		(e.rule as GyroEventRule).actions.erase(e.action)

static func _anchored(node: GyroSceneNode) -> bool:
	var a := str(node.props.get("anchor", "free"))
	return a != "" and a != "free"

#endregion

#region Static-value helpers

## No `$` references and no `=` expressions: only literals can be baked in.
static func _static_string(s: String) -> bool:
	return not s.contains("$") and not s.begins_with("=")

static func _static_value(v: Variant) -> bool:
	if v is String:
		return _static_string(v as String)
	return v is int or v is float or v is bool

static func _num(v: Variant) -> float:
	if v is int or v is float:
		return float(v)
	if v is bool:
		return 1.0 if v else 0.0
	return str(v).to_float()

#endregion
