## Data description of one scene node — not a live Godot node.
##
## [member type] selects the schema ([GyroNodeSchemas]) and the builder in
## [SceneInstantiator]; [member props] is a free-form dictionary interpreted by
## that builder (position, size, colour, texture, style keys, ...). Children
## form the tree that the scene dock renders and the instantiator walks.
##
## [member node_name] is the address blocks use, so it must stay unique inside
## the scene ([method GyroScene.unique_name] enforces that).
class_name GyroSceneNode
extends Resource

@export var id := ""
@export var node_name := ""
@export var type := "node2d"
@export var props: Dictionary = {}
@export var children: Array[GyroSceneNode] = []

#region Lookup

## Depth-first search that also matches this node, so calling it on the root
## can return the root itself.
func find_by_name(target: String) -> GyroSceneNode:
	if node_name == target:
		return self
	for child in children:
		if child == null:
			continue
		var found := child.find_by_name(target)
		if found != null:
			return found
	return null

## Accumulates names of this subtree into [param out] (used for uniqueness).
func collect_names(out: Array) -> void:
	if node_name != "":
		out.append(node_name)
	for child in children:
		if child != null:
			child.collect_names(out)

#endregion

#region Duplication

## Deep copy of the subtree. Ids and names are copied verbatim — the caller
## must reassign them (GyroScene._unique_names) before inserting the copy.
func duplicate_tree() -> GyroSceneNode:
	var copy := GyroSceneNode.new()
	copy.id = id
	copy.node_name = node_name
	copy.type = type
	copy.props = props.duplicate(true)
	for child in children:
		if child != null:
			copy.children.append(child.duplicate_tree())
	return copy

#endregion
