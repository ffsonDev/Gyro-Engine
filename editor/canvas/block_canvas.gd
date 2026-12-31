## Free-form canvas for the block editor.
##
## Wraps a legacy [GyroBlockEditor] instance (its chrome is hidden) and
## re-parents rule cards into a pannable/zoomable world. Rule cards are
## dragged as whole cards here; action/condition blocks keep the embedded
## editor's [DragDropController] logic, with edge-pan autoscroll supplied by
## this canvas.
class_name GyroBlockCanvas
extends Control

signal changed
signal undo_point
signal create_block_requested(block_name: String, pack_name: String)
signal create_pack_requested(pack_name: String)
signal import_pack_requested
signal edit_block_requested(block_id: String)
signal edit_pack_requested(pack_name: String)
signal back_requested
signal functions_requested
signal view_changed

const MIN_ZOOM := 0.4
const MAX_ZOOM := 2.0
## Rule card width in canvas units.
const CARD_W := 420.0
## Auto-placement grid for rules that were never positioned.
const COL_W := 460.0
const ROW_H := 340.0
const COLS := 3
## Screen-edge zone that pans the canvas while dragging.
const EDGE_ZONE := 64.0
const EDGE_SPEED := 360.0
const GRID_STEP := 40.0
const BTN_H := 38.0
const PLUS_SIDE := 46.0

var project: GyroProject
var active_script: GyroScript
var project_path := ""
var pan := Vector2.ZERO
var zoom := 1.0
var selected_rule: GyroEventRule
var _editor: GyroBlockEditor
var _world: Control
var _grid: DotGrid
## Invisible ScrollContainer used by DragDropController as its clamp rect.
var _bounds: ScrollContainer
var _fab: HBoxContainer
## rule -> adopted card wrapper currently living in [_world].
var _adopted := {}
## True while a rule card drag is owned by this canvas (editor paused).
var _took := false
var _drag_seen := false
var _rule_drag: GyroEventRule
var _rule_off := Vector2.ZERO
var _panning := false
var _pan_last := Vector2.ZERO
var _touches := {}
var _pinch := 0.0
var _use_touch := false
## Drop position reserved for the next palette insert.
var _pending_pos := Vector2.ZERO
var _pending_valid := false

#region Helpers

## Column-major auto placement for rules without a saved canvas position.
static func auto_place(index: int) -> Vector2:
	return Vector2(40.0 + float(index % COLS) * COL_W, 40.0 + float(index / COLS) * ROW_H)

static func clamp_zoom(value: float) -> float:
	return clampf(value, MIN_ZOOM, MAX_ZOOM)

## Global screen point -> canvas-local coordinates.
func _canvas_point(gp: Vector2) -> Vector2:
	return (gp - global_position - pan) / zoom

#endregion

#region Setup & chrome

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_use_touch = OS.get_name() == "Android" or OS.get_name() == "iOS"
	_grid = DotGrid.new()
	_grid.step = GRID_STEP
	add_child(_grid)
	_bounds = ScrollContainer.new()
	_bounds.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bounds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bounds.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_bounds.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_bounds)
	_world = Control.new()
	_world.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_world)
	_editor = preload("res://editor/gyro_block_editor.tscn").instantiate()
	_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_editor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_editor)
	_editor.back_pressed.connect(func(): back_requested.emit())
	_editor.expr_editor.functions_requested.connect(func(): functions_requested.emit())
	_editor.save_mgr.save_performed.connect(func(): changed.emit())
	_editor.drag_drop.scroll = _bounds
	# The embedded editor's autoscroll would fight a disabled ScrollContainer,
	# so panning near screen edges is delegated to this canvas.
	_editor.drag_drop.autoscroll_fn = func(d: float): _edge_pan(d)
	_editor.drag_drop.drop_applied.connect(_on_drop_applied)
	_editor.menus.palette.create_block_confirmed.connect(func(a, b): create_block_requested.emit(a, b))
	_editor.menus.palette.create_pack_confirmed.connect(func(a): create_pack_requested.emit(a))
	_editor.menus.palette.import_requested.connect(func(): import_pack_requested.emit())
	_editor.menus.palette.edit_block_requested.connect(func(a): edit_block_requested.emit(a))
	_editor.menus.palette.edit_pack_requested.connect(func(a): edit_pack_requested.emit(a))
	# The drop indicator must live on the canvas, above the world layer.
	if _editor.drop_indicator != null and _editor.drop_indicator.get_parent() != null:
		_editor.drop_indicator.get_parent().remove_child(_editor.drop_indicator)
	add_child(_editor.drop_indicator)
	_build_fab()
	if _editor.menus != null and _editor.menus.palette != null:
		_editor.menus.palette.visibility_changed.connect(_sync_palette_fab)
	# Any modal (node dialog, search, vars...) hides the palette FAB.
	DialogService.watch(_sync_palette_fab)
	tree_exiting.connect(func(): DialogService.unwatch(_sync_palette_fab))
	_sync_palette_fab()
	resized.connect(_on_resized)
	_apply_transform()

func _build_fab() -> void:
	_fab = HBoxContainer.new()
	_fab.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_fab.offset_left = 16
	_fab.offset_top = -(PLUS_SIDE + 16)
	_fab.offset_right = 16 + PLUS_SIDE
	_fab.offset_bottom = -16
	_fab.z_index = 40
	add_child(_fab)
	var add := _icon_button("res://ui/icons/plus.svg", PLUS_SIDE)
	add.tooltip_text = GyroLang.t("palette")
	add.pressed.connect(_open_palette)
	_fab.add_child(add)

func _icon_button(path: String, side: float) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(side, side)
	b.icon = load(path)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", int(side * 0.42))
	var n := StyleBoxFlat.new()
	n.bg_color = DesignTokens.COLOR_SURFACE_1
	n.set_corner_radius_all(10)
	n.set_border_width_all(1)
	n.border_color = DesignTokens.COLOR_BORDER
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = DesignTokens.COLOR_SURFACE_2
	h.border_color = DesignTokens.COLOR_TEXT_MUTED
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = DesignTokens.COLOR_SURFACE_2
	p.border_color = DesignTokens.COLOR_TEXT_SECONDARY
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("icon_normal_color", DesignTokens.COLOR_TEXT_SECONDARY)
	b.add_theme_color_override("icon_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
	b.add_theme_color_override("icon_pressed_color", DesignTokens.COLOR_TEXT_PRIMARY)
	return b

## Binds the canvas to a script and restores its saved view. `$param` names
## for custom-block body tabs are derived from the block definition.
func setup(proj: GyroProject, scr: GyroScript, path: String) -> void:
	project = proj
	active_script = scr
	project_path = path
	if scr == null:
		return
	pan = scr.canvas_pan
	zoom = clamp_zoom(scr.canvas_zoom)
	selected_rule = null
	var params: Array = []
	var sid := str(scr.get_meta("gyro_custom_block_id", ""))
	if sid != "":
		var def := GyroCustomRegistry.find_block(proj, sid)
		if def != null:
			for f in def.fields:
				params.append(str(f.get("key", "")))
	_editor.open_script(proj, scr, path, params)
	_editor.menus.target_rule = null
	call_deferred("_adopt")

## Full rebuild from the script blueprint (used after undo/restore).
func refresh() -> void:
	if _editor == null or active_script == null:
		return
	_editor.state.blueprint = active_script.blueprint
	_editor.flow_handler.clear()
	_editor.rebuild.rebuild()
	call_deferred("_adopt")

func blueprint() -> GyroEventBlueprint:
	return active_script.blueprint if active_script != null else null

func flush_save() -> void:
	if _editor != null:
		_editor.flush_save()

func undo_manager() -> UndoRedoManager:
	return _editor.undo_redo if _editor != null else null

func undo() -> void:
	var ur := undo_manager()
	if ur != null:
		ur.undo()

func redo() -> void:
	var ur := undo_manager()
	if ur != null:
		ur.redo()

func refresh_palette() -> void:
	if _editor != null and _editor.menus != null and _editor.menus.palette != null:
		_editor.menus.palette.project = project
		_editor.menus.palette.refresh()

func apply_lang() -> void:
	if _editor != null:
		_editor.apply_lang()
	if _fab != null and is_instance_valid(_fab) and _fab.get_child_count() > 0:
		var add := _fab.get_child(0) as Button
		if add != null:
			add.tooltip_text = GyroLang.t("palette")

func is_expr_open() -> bool:
	return _editor != null and _editor.expr_editor != null and _editor.expr_editor.visible

func close_expr() -> void:
	if is_expr_open():
		_editor.expr_editor.close()

func _on_resized() -> void:
	_grid.queue_redraw()
	queue_redraw()

func _open_palette() -> void:
	_pending_pos = _canvas_point(global_position + size * 0.5)
	_pending_valid = true
	_editor.state.project = project
	_editor.menus.target_rule = selected_rule
	_editor.menus.palette.project = project
	_editor.menus.palette.apply_lang()
	_editor.menus.palette.visible = true
	_sync_palette_fab()

func _sync_palette_fab() -> void:
	if _fab == null or not is_instance_valid(_fab):
		return
	var open := _editor != null and _editor.menus != null and _editor.menus.palette != null and _editor.menus.palette.visible
	_fab.visible = not open and not DialogService.is_open()

#endregion

#region View (pan / zoom / persist)

func _apply_transform() -> void:
	_world.position = pan
	_world.scale = Vector2(zoom, zoom)
	_grid.pan = pan
	_grid.zoom = zoom
	_grid.queue_redraw()
	if _editor != null and _editor.drag_drop != null:
		_editor.drag_drop.invalidate_rects()
	queue_redraw()
	view_changed.emit()

func zoom_step(factor: float) -> void:
	_zoom_at(global_position + size * 0.5, zoom * factor)

func _zoom_at(screen_pos: Vector2, value: float) -> void:
	var local := screen_pos - global_position
	var before := (local - pan) / zoom
	zoom = clamp_zoom(value)
	pan = local - before * zoom
	_apply_transform()
	_store_view()

func fit_view() -> void:
	if _adopted.is_empty():
		pan = Vector2.ZERO
		zoom = 1.0
		_apply_transform()
		_store_view()
		return
	var rect := Rect2()
	var first := true
	for rule in _adopted:
		var w := _adopted[rule] as Control
		if not is_instance_valid(w):
			continue
		var r := Rect2((rule as GyroEventRule).canvas_pos, w.size)
		rect = r if first else rect.merge(r)
		first = false
	if first:
		return
	zoom = clamp_zoom(minf((size.x - 60.0) / maxf(rect.size.x, 1.0), (size.y - 110.0) / maxf(rect.size.y, 1.0)))
	pan = (size - rect.size * zoom) * 0.5 - rect.position * zoom
	_apply_transform()
	_store_view()

## Persists the view into the script resource and marks the project dirty.
func _store_view() -> void:
	if active_script != null:
		active_script.canvas_pan = pan
		active_script.canvas_zoom = zoom
		changed.emit()

#endregion

#region Adopt & card layout

## True when the embedded editor produced wrappers this canvas has not
## re-parented yet (rebuild happened behind our back).
func _needs_adopt() -> bool:
	var dd := _editor.drag_drop
	if dd.rule_wrappers.size() != _adopted.size():
		return true
	for rule in _adopted:
		var w = _adopted[rule]
		if not is_instance_valid(w) or dd.rule_wrappers.get(rule) != w:
			return true
	return false

## Moves rule wrappers from the editor's hidden list into the canvas world,
## assigning auto positions to rules that were never placed.
func _adopt() -> void:
	if _editor == null or _editor.drag_drop == null:
		return
	var dd := _editor.drag_drop
	var keep := {}
	for rule in dd.rule_wrappers.keys():
		var w = dd.rule_wrappers[rule]
		if is_instance_valid(w):
			keep[w] = true
	for child in _world.get_children():
		if not keep.has(child):
			_world.remove_child(child)
			child.queue_free()
	_adopted.clear()
	var index := 0
	for rule in dd.rule_wrappers.keys():
		var w := dd.rule_wrappers[rule] as Control
		if not is_instance_valid(w):
			continue
		var r := rule as GyroEventRule
		if r == null:
			continue
		if not r.canvas_placed:
			r.canvas_pos = _pending_pos if _pending_valid else auto_place(index)
			_pending_valid = false
			r.canvas_placed = true
		if w.get_parent() != _world:
			if w.get_parent() != null:
				w.get_parent().remove_child(w)
			_world.add_child(w)
		w.custom_minimum_size = Vector2(CARD_W, 0)
		w.position = r.canvas_pos
		w.reset_size()
		_adopted[r] = w
		index += 1
	if selected_rule != null and not _adopted.has(selected_rule):
		selected_rule = null
	_editor.menus.target_rule = selected_rule
	dd.invalidate_rects()
	_apply_transform()

## Cards size to content vertically but keep the fixed width.
func _sync_card_sizes() -> void:
	for rule in _adopted.keys().duplicate():
		var w = _adopted.get(rule, null)
		if w == null or not is_instance_valid(w):
			_adopted.erase(rule)
			continue
		var wc := w as Control
		var m := wc.get_combined_minimum_size()
		if absf(wc.size.x - CARD_W) > 0.5 or absf(wc.size.y - m.y) > 0.5:
			wc.size = Vector2(CARD_W, m.y)
	queue_redraw()

func _card_rect(w: Control) -> Rect2:
	var t := w.get_global_transform()
	return Rect2(t.origin, w.size * t.get_scale())

func _rule_at(pos: Vector2) -> GyroEventRule:
	var best: GyroEventRule = null
	for rule in _adopted:
		var w := _adopted[rule] as Control
		if is_instance_valid(w) and _card_rect(w).has_point(pos):
			best = rule
	return best

func select_rule(rule: GyroEventRule) -> void:
	if selected_rule == rule:
		return
	selected_rule = rule
	if _editor != null and _editor.menus != null:
		_editor.menus.target_rule = rule
	queue_redraw()

#endregion

#region Drag bridge & edge pan

func _on_drop_applied(_drop: Dictionary) -> void:
	if _took:
		return
	call_deferred("_adopt")
	changed.emit()

## Pans the canvas when the pointer sits in a screen-edge zone; used both by
## rule-card drags and by DragDropController.autoscroll_fn.
func _edge_pan(delta: float) -> void:
	var p := get_global_mouse_position()
	var r := get_global_rect()
	var v := Vector2.ZERO
	if p.x < r.position.x + EDGE_ZONE:
		v.x = 1.0
	elif p.x > r.end.x - EDGE_ZONE:
		v.x = -1.0
	if p.y < r.position.y + EDGE_ZONE:
		v.y = 1.0
	elif p.y > r.end.y - EDGE_ZONE:
		v.y = -1.0
	if v == Vector2.ZERO:
		return
	pan += v * EDGE_SPEED * delta
	_apply_transform()
	_store_view()

func _finish_drag() -> void:
	var dd := _editor.drag_drop
	if dd.dragging:
		dd.current_drop = {}
		dd.finish_drag()
	_took = false
	_rule_drag = null
	_drag_seen = false
	_editor.process_mode = Node.PROCESS_MODE_INHERIT
	changed.emit()
	call_deferred("_adopt")

## Drives rule-card drags: on first drag frame the canvas takes ownership
## (disabling the editor's own processing) and moves the card with the pointer.
func _process(delta: float) -> void:
	if _editor == null or _editor.drag_drop == null:
		return
	if DialogService.is_open():
		return
	var dd := _editor.drag_drop
	if dd.dragging and not _drag_seen:
		_drag_seen = true
		_took = dd.drag_kind == "rule"
		if _took:
			_editor.undo_redo.push_undo()
			_rule_drag = dd.drag_resource as GyroEventRule
			_editor.process_mode = Node.PROCESS_MODE_DISABLED
			var w := _adopted.get(_rule_drag, null) as Control
			if is_instance_valid(w):
				_rule_off = _canvas_point(get_global_mouse_position()) - w.position
			select_rule(_rule_drag)
	if dd.dragging and _took:
		var w := _adopted.get(_rule_drag, null) as Control
		if is_instance_valid(w):
			w.position = _canvas_point(get_global_mouse_position()) - _rule_off
			_rule_drag.canvas_pos = w.position
			_rule_drag.canvas_placed = true
		_edge_pan(delta)
		queue_redraw()
	if not dd.dragging and _drag_seen:
		_drag_seen = false
		_took = false
		_rule_drag = null
		_editor.process_mode = Node.PROCESS_MODE_INHERIT
		changed.emit()
		call_deferred("_adopt")
	# Safety net: pointer released outside any input path we handle.
	if (_took or dd.dragging) and _touches.is_empty() and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_finish_drag()
		return
	if _panning and not _use_touch and _touches.is_empty():
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			_panning = false
	_sync_card_sizes()
	if _needs_adopt():
		call_deferred("_adopt")

#endregion

#region Input (pan / pinch / select)

## True when the point lands on any overlay UI (palette, dialogs, FAB...),
## in which case canvas gestures must not start.
func _over_popups(pos: Vector2) -> bool:
	if _fab != null and is_instance_valid(_fab) and _fab.visible and _fab.get_global_rect().has_point(pos):
		return true
	var m := _editor.menus
	if m.palette.visible and m.palette.get_global_rect().has_point(pos):
		return true
	if _editor.expr_editor.visible and _editor.expr_editor.get_global_rect().has_point(pos):
		return true
	if m._event_popup.visible and m._event_popup.get_global_rect().has_point(pos):
		return true
	if m.color_picker_overlay.visible and m.color_picker_overlay.get_global_rect().has_point(pos):
		return true
	if _editor.vars_dialog != null and _editor.vars_dialog.is_open():
		return true
	if _editor._menu_overlay != null and is_instance_valid(_editor._menu_overlay) and _editor._menu_overlay.visible:
		return true
	if _editor.doc_screen != null and _editor.doc_screen.visible:
		return true
	return false

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _editor == null:
		return
	# A modal owns the pointer: never start a pan/pinch behind it.
	if DialogService.is_open():
		return
	if event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed:
		_touches.erase((event as InputEventScreenTouch).index)
		if _touches.size() < 2:
			_pinch = 0.0
			if _touches.size() == 1:
				_pan_last = (_touches.values()[0] as Vector2)
				_panning = true
		if _touches.is_empty():
			_panning = false
		if _took:
			_finish_drag()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
		var rel := event as InputEventMouseButton
		if rel.button_index == MOUSE_BUTTON_LEFT or rel.button_index == MOUSE_BUTTON_MIDDLE:
			if _took:
				_finish_drag()
				get_viewport().set_input_as_handled()
				return
			if _panning:
				_panning = false
				get_viewport().set_input_as_handled()
		return
	if _took or _editor.drag_drop.dragging:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if not get_global_rect().has_point(st.position) or _over_popups(st.position):
			return
		_touches[st.index] = st.position
		if _touches.size() == 1:
			var hit := _rule_at(st.position)
			if hit != null:
				select_rule(hit)
				return
			_panning = true
			_pan_last = st.position
			select_rule(null)
			return
		if _touches.size() == 2:
			_panning = false
			var pts := _touches.values()
			_pinch = (pts[0] as Vector2).distance_to(pts[1] as Vector2)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if _touches.has(sd.index):
			_touches[sd.index] = sd.position
		if _touches.size() >= 2:
			var pts := _touches.values()
			var d := (pts[0] as Vector2).distance_to(pts[1] as Vector2)
			if _pinch > 0.0:
				_zoom_at(((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5, zoom * (d / _pinch))
			_pinch = d
			get_viewport().set_input_as_handled()
			return
		if _panning:
			pan += sd.position - _pan_last
			_pan_last = sd.position
			_apply_transform()
			_store_view()
			get_viewport().set_input_as_handled()
		return
	if _use_touch:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not get_global_rect().has_point(mb.position) or _over_popups(mb.position):
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(mb.position, zoom * 1.15)
			get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(mb.position, zoom / 1.15)
			get_viewport().set_input_as_handled()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT and mb.button_index != MOUSE_BUTTON_MIDDLE:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var hit := _rule_at(mb.position)
			if hit != null:
				select_rule(hit)
				return
		_panning = true
		_pan_last = mb.position
		select_rule(null)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and _panning:
		var mm := event as InputEventMouseMotion
		if _over_popups(mm.position):
			_panning = false
			return
		pan += mm.position - _pan_last
		_pan_last = mm.position
		_apply_transform()
		_store_view()
		get_viewport().set_input_as_handled()

#endregion

#region Draw

## Selection outline around the active rule card.
func _draw() -> void:
	if selected_rule == null:
		return
	var w := _adopted.get(selected_rule, null) as Control
	if not is_instance_valid(w):
		return
	var r := _card_rect(w).grow(4.0)
	r.position -= global_position
	draw_rect(r, Color(1, 1, 1, 0.22), false, 1.0)

#endregion

## Infinite dot grid rendered in canvas space; adapts its step to the zoom so
## dots never get denser than ~22 screen pixels.
class DotGrid extends Control:
	var pan := Vector2.ZERO
	var zoom := 1.0
	var step := 40.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), DesignTokens.COLOR_SURFACE)
		var s := step * zoom
		while s < 22.0:
			s *= 4.0
		var ix0 := int(floor(-pan.x / s))
		var ix1 := int(ceil((size.x - pan.x) / s))
		var iy0 := int(floor(-pan.y / s))
		var iy1 := int(ceil((size.y - pan.y) / s))
		var minor := Color(1, 1, 1, 0.05)
		var major := Color(1, 1, 1, 0.10)
		for iy in range(iy0, iy1 + 1):
			var y := pan.y + float(iy) * s
			for ix in range(ix0, ix1 + 1):
				var x := pan.x + float(ix) * s
				var big := (ix % 4 == 0) and (iy % 4 == 0)
				var d := 2.0 if big else 1.5
				draw_rect(Rect2(Vector2(x - d * 0.5, y - d * 0.5), Vector2(d, d)), major if big else minor)
		var axis := Color(1, 1, 1, 0.07)
		if pan.x >= 0.0 and pan.x <= size.x:
			draw_rect(Rect2(Vector2(pan.x, 0), Vector2(1, size.y)), axis)
		if pan.y >= 0.0 and pan.y <= size.y:
			draw_rect(Rect2(Vector2(0, pan.y), Vector2(size.x, 1)), axis)
