## Generic context menu rendered as a dialog.
##
## Items are dictionaries: `{"id", "label", "kind"}` plus `{"sep": true}` for
## separators; `kind` drives the row style ("danger" for destructive entries).
## The row list is rebuilt on every open, so callers may pass a fresh array
## each time. Selecting an item marks the run accepted, closes and emits
## [signal item_pressed] with the item id (the channel callers actually use).
class_name GyroMenuDialog
extends BaseDialog

signal item_pressed(id: String)

var _title_text := ""
var _items: Array = []
var _box: VBoxContainer

#region Build & open

## Compact menu chrome: narrow panel, tight rows, no title padding beyond
## the optional header label.
func _build() -> void:
	_base_width = 300.0
	_placement = DialogLayout.Placement.CENTER
	z_index = 92
	var overlay := DialogStyles.scrim()
	add_child(overlay)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", DialogStyles.menu_panel())
	add_child(panel)
	_bind(overlay, panel)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 2)
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(_box)

func open_menu(title: String, items: Array) -> void:
	_title_text = title
	_items = items
	super.open()

func _open_content() -> void:
	GyroUI.clear_children(_box)
	if _title_text != "":
		_box.add_child(_title_label(_title_text))
	for entry in _items:
		var it := entry as Dictionary
		if bool(it.get("sep", false)):
			var sep := HSeparator.new()
			sep.add_theme_constant_override("separation", 4)
			_box.add_child(sep)
			continue
		var kind := str(it.get("kind", "normal"))
		var b := DialogStyles.menu_item(str(it.get("label", "")), kind)
		var id := str(it.get("id", ""))
		b.pressed.connect(func():
			_result = "ok"
			close()
			item_pressed.emit(id)
		)
		_box.add_child(b)

#endregion
