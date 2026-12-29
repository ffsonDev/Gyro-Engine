## Author-side star list for palette entries.
##
## Keys are `"kind:type"` strings (see [method key_for]); storage is a plain
## JSON array in `user://`, shared by all projects on this machine — favorites
## are a personal preference, not project data.
##
## [method toggle] returns the NEW state so the caller can flip its icon
## without a second lookup.
class_name GyroFavorites
extends RefCounted

const PATH := "user://gyro_favorites.json"

static var _items: Array = []
static var _loaded := false

static func key_for(kind: String, type: String) -> String:
	return kind + ":" + type

static func list() -> Array:
	_load()
	return _items

static func has(kind: String, type: String) -> bool:
	_load()
	return _items.has(key_for(kind, type))

static func has_key(key: String) -> bool:
	_load()
	return _items.has(key)

static func toggle(kind: String, type: String) -> bool:
	_load()
	var key := key_for(kind, type)
	var on := false
	if _items.has(key):
		_items.erase(key)
	else:
		_items.append(key)
		on = true
	_save()
	return on

## Drops the cache and re-reads; called when the palette opens so stars made
## in another window/session show up immediately.
static func reload() -> void:
	_loaded = false
	_load()

## Duplicates are skipped on load, so a hand-edited file cannot produce two
## rows for the same block.
static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	_items.clear()
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Array:
		for item in parsed:
			var key := str(item)
			if key != "" and not _items.has(key):
				_items.append(key)

## Non-atomic on purpose: the file is tiny and a torn write only loses stars.
static func _save() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_items))
	f.close()
