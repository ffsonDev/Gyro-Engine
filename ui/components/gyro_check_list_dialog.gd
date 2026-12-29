class_name GyroCheckListDialog
extends BaseDialog

signal selection_changed(keys: Array)

var _title_text := ""
var _items: Array = []
var _checked := {}
var _title: Label
var _scroll: ScrollContainer
var _list: VBoxContainer


func _build() -> void:
	_base_width = 460.0
	var overlay := DialogStyles.scrim()
	add_child(overlay)
	var panel := PanelContainer.new()
	add_child(panel)
	_bind(overlay, panel)
	var box := DialogStyles.column()
	panel.add_child(box)
	_title = _title_label()
	box.add_child(_title)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_scroll)
	_list = DialogStyles.column(6)
	_scroll.add_child(_list)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	ts.setup(_scroll, [overlay])
	var row := _button_row()
	box.add_child(row)
	var cancel := _button(GyroLang.t("cancel"))
	cancel.pressed.connect(close)
	row.add_child(cancel)
	var ok := _button(GyroLang.t("ok"), "primary")
	ok.pressed.connect(_apply)
	row.add_child(ok)


func setup(title: String, items: Array, checked: Array) -> void:
	_title_text = title
	_items = items
	_checked.clear()
	for key in checked:
		_checked[str(key)] = true


func open(title := "", items: Array = [], checked: Array = []) -> void:
	if title != "":
		setup(title, items, checked)
	super.open()


func _open_content() -> void:
	_title.text = _title_text
	GyroUI.clear_children(_list)
	for entry in _items:
		var key := str(entry)
		var cb := CheckBox.new()
		cb.text = key.replace("android.permission.", "")
		cb.button_pressed = _checked.has(key)
		cb.custom_minimum_size = Vector2(0, GyroUI.sz(40))
		cb.toggled.connect(func(on: bool):
			if on:
				_checked[key] = true
			else:
				_checked.erase(key))
		_list.add_child(cb)
	_fit_scroll(_scroll, float(_items.size()) * GyroUI.sz(40), 200.0)


func _apply() -> void:
	var keys: Array = []
	for entry in _items:
		var key := str(entry)
		if _checked.has(key):
			keys.append(key)
	_result = "ok"
	close()
	selection_changed.emit(keys)
