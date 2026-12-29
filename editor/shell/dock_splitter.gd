## Draggable divider that resizes a neighbouring dock.
##
## The splitter owns no layout of its own: it drives the target control's
## minimum size along [member axis] and reports collapse state through
## [signal collapsed_changed]. Dragging below [member collapse_threshold]
## snaps the dock shut; a tap without movement toggles it. The expanded size
## is remembered in `_stored` so reopening restores the previous width/height.
class_name GyroDockSplitter
extends Control

signal collapsed_changed(collapsed: bool)

## Control being resized (usually a [GyroEditorDock]).
var target: Control
## "x" resizes width, "y" resizes height.
var axis := "x"
## Flips the drag direction for splitters placed after their target.
var invert := false
var use_pin := false
var min_value := 150.0
var max_value := 520.0
## Release below this size collapses the dock instead of leaving a sliver.
var collapse_threshold := 76.0
var collapsed := false
var line_thickness := 14.0
var handle_thickness := 18.0
var _dragging := false
## Distinguishes a tap (toggle) from a real resize on release.
var _moved := false
var _touch_index := -1
var _start := 0.0
var _start_value := 0.0
var _value := 0.0
## Requested size waiting for the next frame; -1 means "nothing pending".
var _pending := -1.0
## Last expanded size, restored when the dock is reopened.
var _stored := 0.0
var _hover := false
var _tw: Tween
var _pill: StyleBoxFlat
## ScrollContainers muted for the duration of a drag.
var _muted: Array = []

func _init(split_axis := "x", flip := false) -> void:
	axis = split_axis
	invert = flip
	mouse_filter = Control.MOUSE_FILTER_STOP
	if axis == "x":
		custom_minimum_size = Vector2(line_thickness, 0)
		size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		mouse_default_cursor_shape = Control.CURSOR_HSIZE
	else:
		custom_minimum_size = Vector2(0, line_thickness)
		size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_default_cursor_shape = Control.CURSOR_VSIZE

func _ready() -> void:
	# Processing is enabled only while dragging (see [_begin]).
	set_process(false)
	_pill = StyleBoxFlat.new()
	_pill.set_corner_radius_all(3)
	mouse_entered.connect(func():
		_hover = true
		queue_redraw()
	)
	mouse_exited.connect(func():
		_hover = false
		queue_redraw()
	)
	resized.connect(queue_redraw)
	queue_redraw()

#region Configuration

## Binds the splitter to a control. When the target is a [GyroEditorDock]
## whose own axis differs, the perpendicular dimension is pre-pinned so the
## dock keeps a sane size in the direction this splitter does not drive.
func configure(t: Control, min_v: float, max_v: float, pin := false, start_collapsed := false) -> void:
	target = t
	min_value = min_v
	max_value = max_v
	use_pin = pin
	var dock := t as GyroEditorDock
	if dock != null and dock.axis != axis:
		if dock.axis == "x":
			dock.custom_minimum_size.x = clampf(dock.expanded_size, 120.0, 360.0)
		else:
			dock.custom_minimum_size.y = clampf(dock.expanded_size, 80.0, 400.0)
	var initial := t.custom_minimum_size.x if axis == "x" else t.custom_minimum_size.y
	_stored = maxf(initial, min_v)
	if dock != null:
		dock.splitter = self
		if dock.axis == axis:
			_stored = maxf(dock.expanded_size, min_v)
		if not collapsed_changed.is_connected(dock._on_splitter_collapsed):
			collapsed_changed.connect(dock._on_splitter_collapsed)
	_value = _stored
	_update_handle()
	if start_collapsed:
		set_collapsed(true, false)

## Upper bound that still leaves every visible sibling its minimum size,
## so dragging can never squeeze the viewport below its usable area.
func _dynamic_max() -> float:
	var parent := get_parent() as Control
	if parent == null or target == null or not is_instance_valid(target):
		return max_value
	var total := parent.size.x if axis == "x" else parent.size.y
	var others := 0.0
	for c in parent.get_children():
		var cc := c as Control
		if cc == null or cc == target or cc == self or not cc.visible:
			continue
		var m := cc.get_combined_minimum_size()
		others += m.x if axis == "x" else m.y
	var thick := custom_minimum_size.x if axis == "x" else custom_minimum_size.y
	return maxf(min_value, minf(max_value, total - others - thick))

## Re-clamps after a window/container resize (called by the IDE on `resized`).
func clamp_now() -> void:
	if target == null or not is_instance_valid(target) or collapsed:
		return
	var cur := _current_size()
	var dm := _dynamic_max()
	if cur > dm + 0.5:
		_stored = dm
		_apply_size_raw(dm)

#endregion

#region Collapse & sizing

## Animates to zero (collapse) or back to the stored size (expand).
## Visibility is flipped only after the tween so the dock does not pop.
func set_collapsed(on: bool, animate := true) -> void:
	if target == null or not is_instance_valid(target):
		return
	var from := _current_size()
	var changed := collapsed != on
	collapsed = on
	if changed:
		collapsed_changed.emit(on)
	var to := 0.0
	if not on:
		to = clampf(maxf(_stored, min_value), min_value, _dynamic_max())
	target.visible = true
	if animate and is_inside_tree():
		_animate_size(from, to)
		if _tw != null and _tw.is_valid():
			_tw.tween_callback(func():
				if is_instance_valid(target):
					target.visible = not on
			)
	else:
		_kill_tw()
		_apply_size_raw(to)
		target.visible = not on
	_update_handle()

func _kill_tw() -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = null

func _animate_size(from: float, to: float) -> void:
	_kill_tw()
	_tw = create_tween()
	_tw.tween_method(_apply_size_raw, from, to, DesignTokens.ANIM_NORMAL).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _current_size() -> float:
	if target == null or not is_instance_valid(target):
		return 0.0
	return target.size.x if axis == "x" else target.size.y

## Writes the size without touching visibility or collapse state.
## Docks route through pin_axis so their size flags stay consistent.
func _apply_size_raw(v: float) -> void:
	_value = v
	if target == null or not is_instance_valid(target):
		return
	var dock := target as GyroEditorDock
	if dock != null:
		dock.pin_axis(v, axis)
	elif axis == "x":
		if absf(target.custom_minimum_size.x - v) > 0.01:
			target.custom_minimum_size.x = v
	elif absf(target.custom_minimum_size.y - v) > 0.01:
		target.custom_minimum_size.y = v

## Live resize during a drag: also derives collapse state from the size.
func _apply_now(v: float) -> void:
	_apply_size_raw(v)
	if not is_instance_valid(target):
		return
	var vis := v > 0.5
	if target.visible != vis:
		target.visible = vis
	var should := v <= 4.0
	if should != collapsed:
		collapsed = should
		collapsed_changed.emit(collapsed)
	if not _dragging:
		_update_handle()

## A collapsed splitter gets a slightly thicker grab handle.
func _update_handle() -> void:
	var t := handle_thickness if collapsed else line_thickness
	if axis == "x":
		if absf(custom_minimum_size.x - t) > 0.01:
			custom_minimum_size.x = t
	else:
		if absf(custom_minimum_size.y - t) > 0.01:
			custom_minimum_size.y = t
	queue_redraw()

#endregion

#region Scroll muting

## While resizing, touch-scroll inertia inside the dock fights the drag.
## GyroTouchScroll checks this meta flag and stays idle until it is cleared.
func _collect_scrollers(node: Node) -> void:
	for c in node.get_children():
		if c is ScrollContainer:
			_muted.append(c)
		_collect_scrollers(c)

func _mute_scrollers(on: bool) -> void:
	if on:
		_muted.clear()
		if target != null and is_instance_valid(target):
			_collect_scrollers(target)
		for s in _muted:
			if is_instance_valid(s):
				(s as ScrollContainer).set_meta("gyro_layout_blocked", true)
	else:
		for s in _muted:
			if is_instance_valid(s):
				(s as ScrollContainer).set_meta("gyro_layout_blocked", false)
		_muted.clear()

#endregion

#region Drag handling

## Widened hit area: the visible line is thin, fingers need a bigger target.
func _has_point(point: Vector2) -> bool:
	var pad := 6.0
	if axis == "x":
		return point.x >= -pad and point.x <= size.x + pad and point.y >= -4.0 and point.y <= size.y + 4.0
	return point.y >= -pad and point.y <= size.y + pad and point.x >= -4.0 and point.x <= size.x + 4.0

func _begin(pos: Vector2, touch_index: int) -> void:
	if target == null or not is_instance_valid(target):
		return
	_kill_tw()
	_dragging = true
	_moved = false
	_touch_index = touch_index
	_start = pos.x if axis == "x" else pos.y
	_value = 0.0 if collapsed else _current_size()
	_start_value = _value
	_pending = -1.0
	_mute_scrollers(true)
	set_process(true)
	queue_redraw()

## Only records the requested size; the actual relayout happens once per
## frame in [_flush] because container re-layout is expensive.
func _drive_to(pos: Vector2) -> void:
	var cur := pos.x if axis == "x" else pos.y
	var delta := (cur - _start) * (-1.0 if invert else 1.0)
	if absf(delta) > 4.0:
		_moved = true
	_pending = clampf(_start_value + delta, 0.0, _dynamic_max())

func _flush() -> void:
	if _pending < 0.0:
		return
	var v := _pending
	_pending = -1.0
	if absf(v - _value) < 0.25:
		return
	_apply_now(v)

func _process(_delta: float) -> void:
	_flush()

## Tap toggles collapse; a short drag snaps shut; otherwise the size sticks.
func _finish() -> void:
	if not _dragging:
		return
	_flush()
	_dragging = false
	_touch_index = -1
	set_process(false)
	_mute_scrollers(false)
	if not _moved:
		set_collapsed(not collapsed, true)
	elif _value < collapse_threshold:
		_stored = clampf(maxf(_start_value, min_value), min_value, _dynamic_max())
		set_collapsed(true, true)
	else:
		var to := clampf(maxf(_value, min_value), min_value, _dynamic_max())
		_stored = to
		_animate_size(_value, to)
	_update_handle()
	queue_redraw()

## FIXME: touch start comes from _gui_input (local coords) while drag updates
## in [_input] use viewport coords, so the first delta jumps when the splitter
## is not at the origin. The mouse path uses global_position consistently.
func _gui_input(event: InputEvent) -> void:
	if target == null or not is_instance_valid(target):
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and not _dragging:
			_begin(st.position, st.index)
			accept_event()
		elif not st.pressed and _dragging and st.index == _touch_index:
			_finish()
			accept_event()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed and not _dragging:
			_begin(mb.global_position, -1)
			accept_event()
		elif not mb.pressed and _dragging:
			_finish()
			accept_event()

## Continues the drag outside the handle: once grabbed, the pointer may leave
## the 14px strip and the resize must keep following it.
func _input(event: InputEvent) -> void:
	if not _dragging:
		return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _touch_index:
			_drive_to(sd.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if not st.pressed and st.index == _touch_index:
			_finish()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if _touch_index < 0:
			_drive_to((event as InputEventMouseMotion).global_position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _touch_index < 0:
			_finish()
			get_viewport().set_input_as_handled()

#endregion

#region Drawing

## Hairline track plus a rounded pill whose opacity encodes the state:
## idle < hover < collapsed < dragging.
func _draw() -> void:
	if _pill == null:
		_pill = StyleBoxFlat.new()
		_pill.set_corner_radius_all(3)
	var a := 0.20
	if _dragging:
		a = 0.72
	elif _hover:
		a = 0.42
	if collapsed:
		a = maxf(a, 0.32)
	_pill.bg_color = Color(1, 1, 1, a)
	var track := Color(1, 1, 1, 0.10 if _dragging else (0.09 if _hover else 0.05))
	if axis == "x":
		draw_rect(Rect2(Vector2((size.x - 1.0) * 0.5, 0), Vector2(1, size.y)), track)
		var h := minf(56.0, maxf(28.0, size.y * 0.22))
		draw_style_box(_pill, Rect2(Vector2((size.x - 5.0) * 0.5, (size.y - h) * 0.5), Vector2(5, h)))
	else:
		draw_rect(Rect2(Vector2(0, (size.y - 1.0) * 0.5), Vector2(size.x, 1)), track)
		var w := minf(56.0, maxf(28.0, size.x * 0.22))
		draw_style_box(_pill, Rect2(Vector2((size.x - w) * 0.5, (size.y - 5.0) * 0.5), Vector2(w, 5)))

#endregion
