## Bridge between nested block storage and live [GyroAction] instances.
##
## Flow blocks (If / Repeat / ForEachTable / LoopRange / Parallel) keep their
## children as plain dictionaries in `action.data["blocks"]` so the project
## serialises cleanly. The editor needs real resources to render and drag them,
## so this handler materialises each pocket once and caches the array.
##
## The cache returns the *same* Array instance every call — drag-and-drop and
## the renderer mutate it in place, then [method sync] writes it back to dicts.
class_name FlowHandler
extends RefCounted

## flow action -> Array[GyroAction] of its children.
var _cache := {}

## Materialises (or returns the cached) children of a flow action.
func get_array(action: GyroAction) -> Array:
	if _cache.has(action):
		return _cache[action]
	var arr: Array = []
	var blocks = action.data.get("blocks", [])
	if blocks is Array:
		for b in (blocks as Array):
			var bd := b as Dictionary
			if bd.is_empty():
				continue
			var child := GyroAction.new()
			child.type = str(bd.get("type", ""))
			child.data = (bd.get("data", {}) as Dictionary).duplicate(true)
			child.disabled = bool(bd.get("disabled", false))
			arr.append(child)
	_cache[action] = arr
	return arr

## Writes one pocket back into `action.data`. Nested pockets survive because
## their own data dictionaries already contain the synced "blocks" arrays.
func sync(action: GyroAction) -> void:
	var arr: Array = _cache.get(action, [])
	var blocks: Array = []
	for c in arr:
		var child := c as GyroAction
		if child == null:
			continue
		blocks.append({"type": child.type, "data": child.data.duplicate(true), "disabled": child.disabled})
	action.data["blocks"] = blocks

## Called before saving or snapshotting so no pocket edit is lost.
func sync_all() -> void:
	for key in _cache.keys():
		sync(key)

## Dropped on script switch / full rebuild; arrays are re-materialised lazily.
func clear() -> void:
	_cache.clear()
