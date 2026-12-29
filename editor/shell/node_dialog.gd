## Node type picker for the scene dock.
##
## Types are grouped into collapsible sections (all expanded by default;
## collapsed ids live in `_collapsed` for the session only). Recently used
## types persist in [constant RECENT_PATH]. While a search query is active
## the tree flattens into a single list with the category as a tooltip.
##
## The dialog resizes itself around the Android soft keyboard: it measures
## content height manually and moves to the top placement when the keyboard
## is up, so the list never hides behind it.
class_name GyroNodeDialog
extends BaseDialog

signal type_selected(type: String)

const RECENT_PATH := "user://gyro_recent_nodes.json"
const RECENT_MAX := 6
const ROW_H := 40
const HEADER_H := 22
const GAP := 2.0
const MIN_LIST_H := 132.0
## Title + search + paddings reserved when computing the list height.
const CHROME_H := 116.0

var _search: LineEdit
var _list: VBoxContainer
var _scroll: ScrollContainer
var _recent: Array = []
## Section ids the user collapsed; absence means "expanded".
var _collapsed := {}
var _tw: Tween
var _kb := 0.0
var _vs := Vector2.ZERO
## Accumulated row heights: a ScrollContainer does not report content size,
## so the list height is measured while rows are built.
var _content_h := 0.0

#region Build & lifecycle

func _build() -> void:
	_base_width = 440.0
	set_process(false)
	var overlay := DialogStyles.scrim()
	add_child(overlay)
	var panel := PanelContainer.new()
	add_child(panel)
	_bind(overlay, panel)
	var box := DialogStyles.column()
	panel.add_child(box)
	box.add_child(_title_label(GyroLang.t("ed.create_node")))
	_search = DialogStyles.field()
	_search.placeholder_text = GyroLang.t("ed.search_node")
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String): _rebuild())
	box.add_child(_search)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_scroll.custom_minimum_size.y = MIN_LIST_H
	box.add_child(_scroll)
	_list = DialogStyles.column(int(GAP))
	_scroll.add_child(_list)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	# The search field must keep focus while the list is scrolled by touch.
	ts.allow_text_focus = true
	ts.setup(_scroll, [overlay])
	_load_recent()

func _open_content() -> void:
	_search.text = ""
	_rebuild()
	_kb = _keyboard_height()
	_vs = GyroUI.viewport_size
	_apply_layout(false)
	set_process(true)
	# On mobile, auto-focus would pop the keyboard before the user asks for it.
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		_search.grab_focus.call_deferred()

func _on_close() -> void:
	set_process(false)
	if _tw != null and _tw.is_valid():
		_tw.kill()
	if _search.has_focus():
		_search.release_focus()

#endregion

#region Keyboard-aware layout

## Godot exposes no keyboard signal, so the height is polled and the layout
## rebuilt only when it (or the viewport) actually changed.
func _process(_delta: float) -> void:
	if not is_open():
		return
	var kb := _keyboard_height()
	var vs := GyroUI.viewport_size
	if absf(kb - _kb) < 0.5 and vs == _vs:
		return
	_kb = kb
	_vs = vs
	_apply_layout(true)

## Converts physical keyboard pixels into viewport units — the window may be
## scaled by content_scale, so raw pixels would over-reserve space.
func _keyboard_height() -> float:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return 0.0
	var px := float(DisplayServer.virtual_keyboard_get_height())
	if px <= 0.0:
		return 0.0
	var win := get_window()
	var vp := get_viewport().get_visible_rect().size
	if win == null or win.size.y <= 0 or vp.y <= 0.0:
		return px
	return px * (vp.y / float(win.size.y))

func _max_list_height() -> float:
	var vs := GyroUI.viewport_size
	if _kb > 0.0:
		return maxf(MIN_LIST_H, vs.y - DialogLayout.top() - DialogLayout.MARGIN - _kb - CHROME_H)
	return maxf(MIN_LIST_H, vs.y - DialogLayout.MARGIN * 2.0 - CHROME_H)

func _apply_layout(animate: bool) -> void:
	_placement = DialogLayout.Placement.TOP if _kb > 0.0 else DialogLayout.Placement.CENTER
	var target := clampf(_content_h, MIN_LIST_H, _max_list_height())
	if _tw != null and _tw.is_valid():
		_tw.kill()
	if animate and is_open():
		_tw = create_tween()
		# Keeps resizing smooth even when the editor paused the tree.
		_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_tw.tween_property(_scroll, "custom_minimum_size:y", target, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		_scroll.custom_minimum_size.y = target
	relayout()

#endregion

#region List rendering

func _rebuild() -> void:
	GyroUI.clear_children(_list)
	_content_h = 0.0
	var q := _search.text.strip_edges().to_lower()
	var count := 0
	if q == "":
		count += _recent_section()
		for section in GyroNodeSchemas.NODE_SECTIONS:
			var d := section as Dictionary
			var sid := str(d.get("id", ""))
			var open := not _collapsed.has(sid)
			var header := DialogStyles.section_header(GyroLang.t(str(d.get("title", ""))), open, 0)
			header.pressed.connect(func():
				if _collapsed.has(sid):
					_collapsed.erase(sid)
				else:
					_collapsed[sid] = true
				_rebuild()
			)
			_list.add_child(header)
			_content_h += float(GyroUI.sz(30)) + GAP
			if not open:
				continue
			for tv in (d.get("types", []) as Array):
				_row(str(tv), 0, "")
				count += 1
	else:
		# Search mode: flat results, category moved into the tooltip.
		for type in GyroNodeSchemas.all_types():
			var t := str(type)
			var label := GyroNodeSchemas.type_name(t)
			if not label.to_lower().contains(q) and not t.contains(q):
				continue
			_row(t, 0, GyroNodeSchemas.category_of(t))
			count += 1
	if count == 0:
		_list.add_child(_body_label(GyroLang.t("palette_no_blocks")))
		_content_h += float(GyroUI.sz(ROW_H)) + GAP
	_scroll.scroll_vertical = 0
	if is_open():
		_apply_layout(true)

## Recent entries are filtered against the live schema so removed node types
## silently disappear instead of rendering dead rows.
func _recent_section() -> int:
	if _recent.is_empty():
		return 0
	var valid := GyroNodeSchemas.all_types()
	var shown := 0
	for type in _recent:
		if valid.has(str(type)):
			shown += 1
	if shown == 0:
		return 0
	_header(GyroLang.t("ed.recent_nodes"), 0)
	for type in _recent:
		var t := str(type)
		if valid.has(t):
			_row(t, 1, "")
	return shown

func _header(text: String, depth: int) -> void:
	var label := DialogStyles.caption(text)
	label.custom_minimum_size = Vector2(depth * 16, GyroUI.sz(HEADER_H))
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_list.add_child(label)
	_content_h += float(GyroUI.sz(HEADER_H)) + GAP

func _row(type: String, depth: int, subtitle: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.custom_minimum_size.y = GyroUI.sz(ROW_H)
	_list.add_child(row)
	if depth > 0:
		var indent := Control.new()
		indent.custom_minimum_size = Vector2(depth * 16, 0)
		indent.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(indent)
	var icon_data := GyroNodeSchemas.icon_for(type)
	var icon := GyroUI.icon(str(icon_data[0]), 16, icon_data[1])
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var btn := _button(GyroNodeSchemas.type_name(type))
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size.y = GyroUI.sz(ROW_H)
	if subtitle != "":
		btn.tooltip_text = subtitle
	btn.pressed.connect(func(): _pick(type))
	row.add_child(btn)
	_content_h += float(GyroUI.sz(ROW_H)) + GAP

## Closes before emitting so the receiver can open another dialog without
## fighting this one for the DialogService stack.
func _pick(type: String) -> void:
	_recent.erase(type)
	_recent.push_front(type)
	while _recent.size() > RECENT_MAX:
		_recent.pop_back()
	_save_recent()
	_result = "ok"
	close()
	type_selected.emit(type)

#endregion

#region Recent persistence

func _load_recent() -> void:
	_recent.clear()
	if not FileAccess.file_exists(RECENT_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECENT_PATH))
	if parsed is Array:
		for item in parsed:
			_recent.append(str(item))

func _save_recent() -> void:
	var f := FileAccess.open(RECENT_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_recent))
	f.close()

#endregion
