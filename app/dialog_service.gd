## Process-wide modal stack and dialog factory.
##
## Every open dialog/popup registers here so the app can close the top-most
## layer on back/Escape without knowing who opened it. Entries are pruned
## lazily: freed or invisible controls are dropped on the next query.
##
## The factory helpers ([method alert], [method confirm], [method prompt])
## create a dialog, mark it [member BaseDialog.free_on_close] and enqueue it,
## so one-shot dialogs clean themselves up. That flag is honored **only** in
## [_unregister] — a dialog that was never registered is not freed.
##
## The stack is static: one per process. Tests that open dialogs must clear it.
class_name DialogService
extends RefCounted

## Above docks, play strip and every screen overlay.
const LAYER := 200

## Entries: {"c": Control, "close": Callable}, innermost last.
static var _stack: Array = []
## Static signals do not exist in GDScript, so watchers are plain callables.
static var _watchers: Array[Callable] = []

static func watch(cb: Callable) -> void:
	if cb.is_valid() and not _watchers.has(cb):
		_watchers.append(cb)

static func unwatch(cb: Callable) -> void:
	_watchers.erase(cb)

static func _notify() -> void:
	for cb in _watchers.duplicate():
		if cb.is_valid():
			cb.call()
		else:
			_watchers.erase(cb)

#region Stack queries

static func is_open() -> bool:
	_prune()
	return not _stack.is_empty()

static func top() -> Control:
	_prune()
	if _stack.is_empty():
		return null
	return (_stack.back() as Dictionary).get("c") as Control

#endregion

#region Closing

## Closes the top-most *visible* layer; entries for hidden/freed controls are
## discarded along the way. Returns false when nothing was left to close.
static func close_top() -> bool:
	_prune()
	while not _stack.is_empty():
		var entry: Dictionary = _stack.pop_back()
		var c := entry.get("c") as Control
		if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
			continue
		var cb: Callable = entry.get("close", Callable())
		if cb.is_valid():
			cb.call()
		return true
	return false

## Iterates a copy: closers unregister themselves and mutate the stack.
static func close_all() -> void:
	for entry in _stack.duplicate():
		var c := (entry as Dictionary).get("c") as Control
		if c != null and is_instance_valid(c):
			var cb: Callable = (entry as Dictionary).get("close", Callable())
			if cb.is_valid():
				cb.call()
	_stack.clear()

#endregion

#region Factory helpers

## Parents the dialog and opens it.
## Note: [param parent] should be a full-rect screen — BaseDialog anchors itself
## to PRESET_FULL_RECT, so a small parent (e.g. a dock) confines the scrim.
## FIXME: an already-visible dialog is returned as-is and never registered,
## so back/Escape will not close it.
static func enqueue(dialog: Control, parent: Node = null) -> Control:
	if dialog == null:
		return null
	if dialog.visible:
		return dialog
	var target := parent
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		target = _root()
	if target == null:
		dialog.queue_free()
		return null
	if dialog.get_parent() == null:
		target.add_child(dialog)
	dialog.z_index = LAYER
	if dialog is BaseDialog:
		(dialog as BaseDialog).open()
	else:
		dialog.visible = true
	return dialog

static func alert(title: String, body: String, parent: Node = null) -> GyroDialog:
	var d := GyroDialog.new()
	d.setup(title, body, GyroLang.t("ok"), "")
	d.free_on_close = true
	enqueue(d, parent)
	return d

static func confirm(title: String, body: String, on_ok: Callable, ok_text := "", cancel_text := "", danger := false, parent: Node = null) -> GyroDialog:
	var d := GyroDialog.new()
	d.setup(title, body, ok_text, cancel_text, danger)
	d.free_on_close = true
	if on_ok.is_valid():
		d.confirmed.connect(on_ok)
	enqueue(d, parent)
	return d

static func prompt(title: String, initial := "", placeholder := "", on_ok := Callable(), parent: Node = null) -> GyroInputDialog:
	# The input dialog binds %Overlay/%Panel from its scene; .new() has none.
	var d := preload("res://ui/components/gyro_input_dialog.tscn").instantiate()
	d.setup(title, placeholder, initial)
	d.free_on_close = true
	if on_ok.is_valid():
		d.confirmed_text.connect(on_ok)
	enqueue(d, parent)
	return d

#endregion

#region Popup registration

## For non-BaseDialog overlays (palette choice menu, custom popups) that still
## need to participate in back/Escape handling.
static func register_popup(control: Control, closer: Callable) -> void:
	if control == null or not control.is_visible_in_tree():
		return
	_register(control, closer)

static func unregister_popup(control: Control) -> void:
	_unregister(control)

#endregion

#region Internals

## Re-registering moves the entry to the top (no duplicates).
static func _register(c: Control, closer: Callable) -> void:
	_unregister(c)
	_stack.append({"c": c, "close": closer})
	_notify()

## Also drops dead entries, and is the single place where free_on_close is
## honored — one-shot dialogs are freed here, not by BaseDialog.
static func _unregister(c: Control) -> void:
	for i in range(_stack.size() - 1, -1, -1):
		var entry: Dictionary = _stack[i]
		var node := entry.get("c") as Control
		if node == null or not is_instance_valid(node) or node == c:
			_stack.remove_at(i)
	if c != null and is_instance_valid(c) and c is BaseDialog and (c as BaseDialog).free_on_close:
		c.queue_free()
	_notify()

static func _root() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root
	return null

## Hidden entries are dropped too: a lingering invisible dialog would keep the
## canvas input gate and every touch scroller permanently disabled.
static func _prune() -> void:
	for i in range(_stack.size() - 1, -1, -1):
		var c := (_stack[i] as Dictionary).get("c") as Control
		if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
			_stack.remove_at(i)

#endregion
