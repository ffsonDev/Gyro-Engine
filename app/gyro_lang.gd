## Process-wide localisation table.
##
## Strings live in `res://lang/<DisplayName>.json` as flat key -> text maps.
## [method t] returns the key itself when a translation is missing, which both
## makes gaps visible in the UI and lets callers detect absence by comparing
## the result with the key (see [method GyroBlocks.action_name]).
##
## All state is static: one language for the whole app, including editor and
## running game. Tests that switch languages must restore it afterwards.
class_name GyroLang
extends RefCounted

## Active language code ("ru" / "en").
static var lang := "ru"
static var strings: Dictionary = {}
static var is_loaded := false
## Screens register here to re-apply texts on a language switch.
static var _lang_changed_callbacks: Array[Callable] = []

## Code -> file base name (files are named in their own language).
const LANG_FILES := {
	"ru": "Русский",
	"en": "English",
}

#region Change notifications

static func add_lang_changed_callback(callback: Callable) -> void:
	if not _lang_changed_callbacks.has(callback):
		_lang_changed_callbacks.append(callback)

static func remove_lang_changed_callback(callback: Callable) -> void:
	_lang_changed_callbacks.erase(callback)

## Iterates a copy because callbacks may unregister themselves; dead callables
## (freed owners) are pruned instead of being invoked.
static func _notify_lang_changed() -> void:
	for cb in _lang_changed_callbacks.duplicate():
		if cb.is_valid():
			cb.call()
		else:
			_lang_changed_callbacks.erase(cb)

#endregion

#region Loading & lookup

## Reads the JSON table. A missing file or parse error falls back to Russian
## and rewrites [member lang] so the app never ends up with an empty table.
static func load_lang() -> void:
	var file_name: String = LANG_FILES.get(lang, "Русский")
	var path := "res://lang/%s.json" % file_name
	if not FileAccess.file_exists(path):
		path = "res://lang/Русский.json"
		lang = "ru"
	var file := FileAccess.open(path, FileAccess.READ)
	if file:
		var json_text := file.get_as_text()
		var json := JSON.new()
		var err := json.parse(json_text)
		if err == OK and json.data is Dictionary:
			strings = json.data
		else:
			push_error("GyroLang: JSON parse error in %s" % path)
			strings = {}
	else:
		push_error("GyroLang: Cannot open %s" % path)
		strings = {}
	is_loaded = true

## Lazy-loads on first use, so early UI construction needs no explicit init.
static func t(key: String) -> String:
	if not is_loaded:
		load_lang()
	var val = strings.get(key, null)
	if val is String:
		return val
	return key

## Accepts both codes and display names: older settings stored the display name.
static func set_language(new_lang: String) -> void:
	if new_lang == "Русский":
		new_lang = "ru"
	elif new_lang == "English":
		new_lang = "en"
	if lang != new_lang:
		lang = new_lang
		is_loaded = false
		load_lang()
		_notify_lang_changed()

#endregion
