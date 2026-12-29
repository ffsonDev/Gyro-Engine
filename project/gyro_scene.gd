## A named scene: one node tree plus the editor camera state.
##
## The root is a real node (instantiated by [SceneInstantiator]) and is
## protected by construction: it has no parent, so delete / duplicate /
## reparent all refuse it. Names are unique across the whole tree because
## blocks address nodes by name, not by path.
##
## [member view_pan] / [member view_zoom] are editor-only and persisted so the
## framing survives closing the project and running a test.
class_name GyroScene
extends Resource

@export var id := ""
@export var scene_name := "Main"
@export var root: GyroSceneNode
@export var view_pan := Vector2.ZERO
@export var view_zoom := 1.0

func _init() -> void:
	if root == null:
		root = GyroSceneNode.new()
		root.type = "node2d"
		root.node_name = "Main"
		root.id = "n_Main"

#region Lookup & names

## Matches the root as well as any descendant.
func find_node(target: String) -> GyroSceneNode:
	if root == null:
		return null
	if root.node_name == target:
		return root
	for child in root.children:
		if child == null:
			continue
		var found := child.find_by_name(target)
		if found != null:
			return found
	return null

## Includes the root name, so new nodes can never shadow it.
func node_names() -> Array:
	var out: Array = []
	if root != null:
		out.append(root.node_name)
		for child in root.children:
			if child != null:
				child.collect_names(out)
	return out

## Returns null for the root (and for foreign nodes) — this is what makes the
## root undeletable and unduplicable.
func parent_of(target: GyroSceneNode) -> GyroSceneNode:
	if root == null or target == null:
		return null
	return _search_parent(root, target)

func _search_parent(current: GyroSceneNode, target: GyroSceneNode) -> GyroSceneNode:
	for c in current.children:
		if c == null:
			continue
		if c == target:
			return current
		var found := _search_parent(c, target)
		if found != null:
			return found
	return null

## Appends "_2", "_3", ... until the name is free in this scene.
func unique_name(base: String) -> String:
	var used := node_names()
	var candidate := base
	var i := 2
	while used.has(candidate):
		candidate = base + "_" + str(i)
		i += 1
	return candidate

## Cycle guard used before reparenting and by the scene dock's drop test.
func is_descendant(candidate: GyroSceneNode, ancestor: GyroSceneNode) -> bool:
	if candidate == null or ancestor == null:
		return false
	for c in ancestor.children:
		if c == candidate:
			return true
		if is_descendant(candidate, c):
			return true
	return false

#endregion

#region Tree mutations

func remove_node(target: GyroSceneNode) -> bool:
	var p := parent_of(target)
	if p == null:
		return false
	p.children.erase(target)
	return true

## Renaming also rewrites the id, which is derived from the name.
## Callers must additionally rewrite block references (GyroProjectMigrate).
func rename_node(target: GyroSceneNode, new_name: String) -> bool:
	if target == null:
		return false
	var clean := GyroEventRuntime.sanitize_node_name(new_name)
	if clean == "" or clean == target.node_name:
		return false
	if node_names().has(clean):
		return false
	target.node_name = clean
	target.id = "n_" + clean
	return true

## Moves a node under a new parent and rewrites its position as parent-local.
## The anchor is cleared because anchors are screen-space and would fight the
## new parent transform. Root, self, descendants and same-parent are refused.
func reparent_node(target: GyroSceneNode, new_parent: GyroSceneNode, local_pos: Vector2) -> bool:
	if target == null or new_parent == null or target == root or target == new_parent:
		return false
	if is_descendant(new_parent, target):
		return false
	var parent := parent_of(target)
	if parent == null or parent == new_parent:
		return false
	parent.children.erase(target)
	new_parent.children.append(target)
	target.props["x"] = local_pos.x
	target.props["y"] = local_pos.y
	target.props["anchor"] = "free"
	return true

#endregion

#region Containers & duplication

## Node types allowed as reparent targets in the editor.
func container_nodes() -> Array:
	var out: Array = []
	_collect_containers(root, out)
	return out

func _collect_containers(node: GyroSceneNode, out: Array) -> void:
	if node == null:
		return
	if node.type in ["node2d", "group", "control", "parallax_background", "rigid_body", "static_body", "area", "marker"]:
		out.append(node)
	for c in node.children:
		_collect_containers(c, out)

## Inserts the copy right after the original in the same parent.
## Returns null for the root (no parent).
func duplicate_node(target: GyroSceneNode) -> GyroSceneNode:
	var parent := parent_of(target)
	if parent == null:
		return null
	var copy := target.duplicate_tree()
	_unique_names(copy, node_names())
	parent.children.insert(parent.children.find(target) + 1, copy)
	return copy

## Renames the copied subtree against already-used names, updating ids too.
## `used` grows as we go so siblings inside the copy cannot collide either.
func _unique_names(node: GyroSceneNode, used: Array) -> void:
	var base := node.node_name
	var candidate := base
	var i := 2
	while used.has(candidate):
		candidate = base + "_" + str(i)
		i += 1
	node.node_name = candidate
	node.id = "n_" + candidate
	used.append(candidate)
	for c in node.children:
		if c != null:
			_unique_names(c, used)

#endregion
