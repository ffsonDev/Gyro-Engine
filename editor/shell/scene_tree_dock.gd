## Scene hierarchy tree: selection, collapse, reparent drag & drop.
##
## Rows mirror the [GyroSceneNode] structure of the active scene. The scene
## root is always the first row and is protected (not draggable, not
## deletable). While the root has no type yet (freshly created scene), the
## dock renders a Godot-style "create root node" panel instead of the tree.
class_name GyroSceneTreeDock
extends GyroEditorDock

signal node_selected(node: GyroSceneNode)
signal node_activated(node: GyroSceneNode)
signal node_menu_requested(node: GyroSceneNode)
signal node_props_changed(node: GyroSceneNode)
## Pre-edit snapshot hook (quick-fix toggles write props directly).
signal node_props_about_to_change(node: GyroSceneNode)
signal node_reparent_requested(node: GyroSceneNode, parent: GyroSceneNode)
## Emitted by the empty-scene panel when the user picks a root type.
signal root_type_requested(type: String)

const ROW_H := 32.0
const CHEV_W := 22.0
const MENU_W := 24.0
const ICON_SIDE := 18.0
const INDENT := 12.0

var _scroll: ScrollContainer
var _list: VBoxContainer
var _touch: GyroTouchScroll
var _indicator: ColorRect
var _scene: GyroScene
var _selected: GyroSceneNode
## node id -> collapsed flag (session only).
var _collapsed := {}
var _rows: Array = []
var _last_tap: GyroSceneNode
var _last_tap_ms := 0
var _drag_node: GyroSceneNode
var _drag_panel: Control
var _drag_moved := false
var _press_pos := Vector2.ZERO
var _drop_target: GyroSceneNode
var _drop_valid := false
var _pointer := Vector2.ZERO
var _query := ""
var _search_dialog: GyroDockSearchDialog

const SCENE_ICON := ["res://ui/icons/layout.svg", Color(0.35, 0.82, 0.98)]

func _init() -> void:
	super(GyroLang.t("ed.scene"), "y", true, true, true)
	expanded_size = 220.0
	search_pressed.connect(_open_search)
	menu_pressed.connect(func():
		if _selected != null:
			node_menu_requested.emit(_selected)
	)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	_scroll.add_child(_list)
	_touch = GyroTouchScroll.new()
	add_child(_touch)
	_touch.setup(_scroll)
	_touch.gate = func(): return _drag_node == null
	_indicator = ColorRect.new()
	_indicator.color = Color(0.35, 0.82, 0.98, 0.9)
	_indicator.visible = false
	_indicator.z_index = 6
	_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_indicator)

func _host() -> Control:
	var n: Node = self
	var last: Control = self
	while n != null:
		if n is Control:
			last = n as Control
		n = n.get_parent()
	return last

func _open_search() -> void:
	if _search_dialog == null:
		_search_dialog = GyroDockSearchDialog.new()
		_host().add_child(_search_dialog)
		_search_dialog.z_index = 120
		_search_dialog.query_changed.connect(func(t: String):
			_query = t
			rebuild()
		)
	_search_dialog.open(GyroLang.t("search"), _query)

func set_scene(scene: GyroScene, selected: GyroSceneNode) -> void:
	_scene = scene
	_selected = selected
	rebuild()

#region Rebuild & rows

func rebuild() -> void:
	GyroUI.clear_children(_list)
	_rows.clear()
	_indicator.visible = false
	set_menu_enabled(_selected != null)
	if _scene == null or _scene.root == null:
		return
	# Untyped root: offer the root-type choice instead of the tree.
	if _scene.root.type == "":
		_root_choice()
		if _search_dialog != null and is_instance_valid(_search_dialog) and _search_dialog.visible:
			_search_dialog.set_count(0)
		return
	var q := _query.strip_edges().to_lower()
	var count := 0
	if q != "":
		var flat: Array = []
		_flatten(_scene.root, flat)
		for nv in flat:
			var n := nv as GyroSceneNode
			if n == null or not n.node_name.to_lower().contains(q):
				continue
			_build_row(n, 1)
			count += 1
		if count == 0:
			_hint(GyroLang.t("palette_no_blocks"))
	else:
		_build_row(_scene.root, 0)
		count += 1
		if not bool(_collapsed.get(_scene.root.id, false)):
			if _scene.root.children.is_empty():
				_hint(GyroLang.t("ed.empty_scene"))
			for child in _scene.root.children:
				count += _build_branch(child, 1)
	if _search_dialog != null and is_instance_valid(_search_dialog) and _search_dialog.visible:
		_search_dialog.set_count(count)

## Godot-like empty-state panel for scenes without a root type yet.
func _root_choice() -> void:
	var cap := DialogStyles.caption(GyroLang.t("ed.create_root"))
	cap.custom_minimum_size = Vector2(0, ROW_H)
	cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_list.add_child(cap)
	for entry in [["node2d", "ed.root_2d"], ["control", "ed.root_ui"], ["group", "ed.root_group"]]:
		var b := DialogStyles.menu_item(GyroLang.t(str(entry[1])))
		b.pressed.connect(func(): root_type_requested.emit(str(entry[0])))
		_list.add_child(b)
	var other := DialogStyles.menu_item(GyroLang.t("ed.root_other"))
	other.pressed.connect(func(): add_pressed.emit())
	_list.add_child(other)

func _hint(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", GyroUI.fs(12))
	l.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	l.custom_minimum_size = Vector2(0, ROW_H)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_list.add_child(l)

func _flatten(node: GyroSceneNode, out: Array) -> void:
	out.append(node)
	for c in node.children:
		if c == null:
			continue
		out.append(c)
		_flatten(c, out)

func _build_branch(node: GyroSceneNode, depth: int) -> int:
	if node == null:
		return 0
	_build_row(node, depth)
	var count := 1
	if node.children.is_empty():
		return count
	if bool(_collapsed.get(node.id, false)):
		return count
	for c in node.children:
		count += _build_branch(c, depth + 1)
	return count

## Vertical indent guides aligned under the parent chevron column.
func _guide(depth: int) -> Control:
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	for i in depth:
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(CHEV_W, ROW_H)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var v := ColorRect.new()
		v.color = Color(1, 1, 1, 0.14)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.position = Vector2(CHEV_W * 0.5 - 0.5, 0.0)
		v.size = Vector2(1.0, ROW_H)
		slot.add_child(v)
		box.add_child(slot)
	return box

func _type_icon(kind: String) -> Control:
	var entry: Array = SCENE_ICON if kind == "scene" else GyroNodeSchemas.icon_for(kind)
	var rect := GyroUI.icon(str(entry[0]), int(ICON_SIDE), entry[1])
	rect.custom_minimum_size = Vector2(ICON_SIDE, ICON_SIDE)
	return rect

func _icon_rect(path: String, side: int, tint: Color) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = load(path)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate = tint
	rect.set_anchors_preset(Control.PRESET_CENTER)
	rect.offset_left = -side * 0.5
	rect.offset_top = -side * 0.5
	rect.offset_right = side * 0.5
	rect.offset_bottom = side * 0.5
	return rect

func _build_row(node: GyroSceneNode, depth: int) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 1)
	row.custom_minimum_size = Vector2(0, ROW_H)
	_list.add_child(row)
	if depth > 1:
		row.add_child(_guide(depth - 1))
	if node.children.is_empty():
		var pad := Control.new()
		pad.custom_minimum_size = Vector2(CHEV_W, 0)
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(pad)
	else:
		var open := not bool(_collapsed.get(node.id, false))
		var arrow := DialogStyles.chevron(open, 15, Vector2(CHEV_W, ROW_H))
		arrow.pressed.connect(func():
			_collapsed[node.id] = open
			rebuild()
		)
		row.add_child(arrow)
	row.add_child(_type_icon(node.type))
	var sel := node == _selected
	var hidden := not _to_bool(node.props.get("visible", true))
	var locked := _to_bool(node.props.get("locked", false))
	var btn := Button.new()
	btn.text = node.node_name
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, ROW_H)
	btn.add_theme_font_size_override("font_size", GyroUI.fs(13))
	btn.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY if sel else DesignTokens.COLOR_TEXT_SECONDARY)
	btn.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
	var st := StyleBoxFlat.new()
	st.bg_color = DesignTokens.COLOR_ACCENT_SOFT if sel else Color(0, 0, 0, 0)
	st.set_corner_radius_all(5)
	st.content_margin_left = 3
	btn.add_theme_stylebox_override("normal", st)
	btn.add_theme_stylebox_override("hover", st)
	btn.add_theme_stylebox_override("pressed", st)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.modulate.a = 0.5 if hidden else 1.0
	btn.pressed.connect(func(): _on_tapped(node, btn))
	btn.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			_selected = node
			set_menu_enabled(true)
			node_menu_requested.emit(node)
	)
	GyroUI.attach_drag(btn, func(): _start_drag(node, row), 24.0)
	row.add_child(btn)
	# Quick-fix toggles for hidden/locked nodes (one tap to undo the state).
	if hidden:
		row.add_child(_mini_toggle("res://ui/icons/eye_off.svg", func():
			node_props_about_to_change.emit(node)
			node.props["visible"] = true
			node_props_changed.emit(node)
			rebuild()
		))
	if locked:
		row.add_child(_mini_toggle("res://ui/icons/lock.svg", func():
			node_props_about_to_change.emit(node)
			node.props["locked"] = false
			node_props_changed.emit(node)
			rebuild()
		))
	_rows.append({"node": node, "control": row})

func _mini_toggle(path: String, cb: Callable) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(18, ROW_H)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_child(_icon_rect(path, 11, DesignTokens.COLOR_WARNING))
	b.pressed.connect(cb)
	return b

func _to_bool(v: Variant) -> bool:
	if v is bool:
		return v
	return str(v).to_lower() == "true" or str(v) == "1"

func _on_tapped(node: GyroSceneNode, btn: Button) -> void:
	if btn.get_meta("gyro_drag_fired", false):
		btn.set_meta("gyro_drag_fired", false)
		return
	if _drag_node != null:
		return
	var now := Time.get_ticks_msec()
	_selected = node
	# Double tap also opens the inspector for the node.
	if _last_tap == node and now - _last_tap_ms < 400:
		_last_tap = null
		node_activated.emit(node)
		rebuild()
		return
	_last_tap = node
	_last_tap_ms = now
	node_selected.emit(node)
	rebuild()

#endregion

#region Drag & drop (reparent)

func _start_drag(node: GyroSceneNode, panel: Control) -> void:
	# The root cannot be reparented or reordered.
	if node == null or _scene == null or node == _scene.root:
		return
	_drag_node = node
	_drag_panel = panel
	_drag_moved = false
	_press_pos = _pointer
	_drop_valid = false
	_drop_target = null
	panel.modulate.a = 0.5
	_update_drop()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
		_pointer = event.position
		var released := false
		if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
			released = (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
		elif event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed:
			released = true
		if released and _drag_node != null:
			_finish_drag()
			return
	if _drag_node != null:
		if not _drag_moved and (_pointer - _press_pos).length() > 24.0:
			_drag_moved = true
		_autoscroll_list()
		_update_drop()

## Keeps the drop indicator fresh every frame (touch events can be sparse).
func _process(_delta: float) -> void:
	if _drag_node != null:
		_update_drop()

func _autoscroll_list() -> void:
	var r := _scroll.get_global_rect()
	var zone := 56.0
	var step := 0.0
	if _pointer.y < r.position.y + zone:
		step = -14.0
	elif _pointer.y > r.end.y - zone:
		step = 14.0
	if step != 0.0:
		var max_v := _scroll.get_v_scroll_bar().max_value
		_scroll.scroll_vertical = int(clampf(_scroll.scroll_vertical + step, 0.0, max_v))

func _update_drop() -> void:
	_drop_valid = false
	_drop_target = null
	_indicator.visible = false
	if not _drag_moved or _drag_node == null:
		return
	for entry in _rows:
		var c := entry.control as Control
		if not is_instance_valid(c):
			continue
		if not c.get_global_rect().has_point(_pointer):
			continue
		var target := entry.node as GyroSceneNode
		# Dropping onto self hides the indicator...
		if target == null or target == _drag_node:
			return
		# ...and onto own descendants it is forbidden (cycle guard).
		if _scene.is_descendant(target, _drag_node):
			return
		_drop_target = target
		_drop_valid = true
		var r := c.get_global_rect()
		_indicator.visible = true
		_indicator.global_position = Vector2(r.position.x, r.end.y - 2)
		_indicator.size = Vector2(r.size.x, 2)
		return
	_drop_to_root()

## Empty space inside the list means "reparent to scene root".
func _drop_to_root() -> void:
	if _scene == null or _scene.root == null:
		return
	var sr := _scroll.get_global_rect()
	if not sr.has_point(_pointer):
		return
	if _scene.parent_of(_drag_node) == _scene.root:
		return
	_drop_target = _scene.root
	_drop_valid = true
	var y := sr.position.y + 2.0
	if _list.get_child_count() > 0:
		var last := _list.get_child(_list.get_child_count() - 1) as Control
		if is_instance_valid(last):
			y = minf(last.get_global_rect().end.y, sr.end.y - 2.0)
	_indicator.visible = true
	_indicator.global_position = Vector2(sr.position.x + 2.0, y)
	_indicator.size = Vector2(maxf(8.0, sr.size.x - 4.0), 2)

func _finish_drag() -> void:
	var node := _drag_node
	var target := _drop_target
	var valid := _drop_valid
	_drag_node = null
	_drag_moved = false
	_drop_target = null
	_drop_valid = false
	_indicator.visible = false
	if is_instance_valid(_drag_panel):
		_drag_panel.modulate.a = 1.0
	_drag_panel = null
	if node == null:
		return
	if valid and target != null:
		# Auto-expand the new parent so the moved node stays visible.
		_collapsed[target.id] = false
		node_reparent_requested.emit(node, target)
		return

#endregion
