class_name GyroListDialog
extends BaseDialog

signal item_selected(id: String)

const ROW_H := 46.0

var _items: Array = []
var _title_text := ""
var _query := ""
var _searchable := true
var _empty_text := ""
var _title: Label
var _search: LineEdit
var _scroll: ScrollContainer
var _list: VBoxContainer
## Last measured content height, re-clamped when the keyboard moves.
var _needed_h := 0.0

func _build() -> void:
	_base_width = 420.0
	keyboard_aware = true
	var overlay := DialogStyles.scrim()
	add_child(overlay)
	var panel := PanelContainer.new()
	add_child(panel)
	_bind(overlay, panel)
	var box := DialogStyles.column()
	panel.add_child(box)
	_title = _title_label()
	box.add_child(_title)
	_search = DialogStyles.field()
	_search.placeholder_text = GyroLang.t("search")
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(t: String):
		_query = t
		_rebuild())
	box.add_child(_search)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_scroll)
	_list = DialogStyles.column(4)
	_scroll.add_child(_list)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	ts.setup(_scroll, [overlay])
	var row := _button_row()
	box.add_child(row)
	var cancel := _button(GyroLang.t("cancel"))
	cancel.pressed.connect(close)
	row.add_child(cancel)


func setup(title: String, items: Array, searchable := true, empty_text := "") -> void:
	_title_text = title
	_items = items
	_searchable = searchable
	_empty_text = empty_text


func open(title := "", items: Array = [], searchable := true, empty_text := "") -> void:
	if title != "" or not items.is_empty():
		setup(title, items, searchable, empty_text)
	super.open()


func _open_content() -> void:
	_title.text = _title_text
	_query = ""
	_search.text = ""
	_search.visible = _searchable
	_rebuild()
	if _searchable:
		_search.grab_focus.call_deferred()


func _on_close() -> void:
	if _search.has_focus():
		_search.release_focus()


func _rebuild() -> void:
	GyroUI.clear_children(_list)
	var q := _query.strip_edges().to_lower()
	var count := 0
	for entry in _items:
		var item := entry as Dictionary
		var label := str(item.get("label", ""))
		if q != "" and not label.to_lower().contains(q):
			continue
		count += 1
		var id := str(item.get("id", label))
		var btn := _button(label, "normal")
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size.y = GyroUI.sz(int(ROW_H))
		btn.pressed.connect(func(): _pick(id))
		_list.add_child(btn)
	if count == 0:
		var hint := _body_label(_empty_text if _empty_text != "" else GyroLang.t("palette_no_blocks"))
		_list.add_child(hint)
	_needed_h = float(count) * GyroUI.sz(int(ROW_H)) + 8.0
	_fit_scroll(_scroll, _needed_h, 200.0)

func _keyboard_layout_changed(_kb_height: float) -> void:
	_fit_scroll(_scroll, _needed_h, 200.0)

func _pick(id: String) -> void:
	_result = "ok"
	close()
	item_selected.emit(id)
