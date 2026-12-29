## Shared UI helpers: scaling metrics, widget factories and input gestures.
##
## Scaling: [method init_scale] derives [member ui_scale] from the viewport,
## and every font/control size in the app goes through [method fs] / [method sz]
## so the whole editor adapts to phone and tablet sizes with one knob.
##
## Gestures: three attachers cover the interaction vocabulary —
## [method attach_tap] (tap that survives scrolling), [method attach_hold_drag]
## (long-press starts a drag) and [method attach_drag] (movement starts a drag).
## They communicate with row handlers through node metas so a drag never also
## fires the row's click action.
class_name GyroUI
extends RefCounted

const MIN_FONT_SIZE := 10
const MIN_CONTROL_SIZE := 26
const HOLD_DRAG_DELAY := 0.5

static var ui_scale := 1.0
static var viewport_size := Vector2(1280.0, 720.0)
## Set by the app shell; screens use it for animated transitions.
static var transition: ScreenTransition
## Legacy: glass styling now lives in DialogStyles.
static var _glass_style: StyleBoxFlat = null
static var _row_style_cache := {}
## Legacy: unused since docks build their own indent guides.
static var _guide_cache := {}

#region Scaling & metrics

## Reference design is 480x480; the clamp keeps text readable on tiny windows
## and prevents oversized controls on tablets.
static func init_scale(size: Vector2) -> void:
	viewport_size = size
	var base := Vector2(480.0, 480.0)
	ui_scale = clampf(minf(size.x / base.x, size.y / base.y), 0.85, 1.75)

static func fs(base: int) -> int:
	return maxi(MIN_FONT_SIZE, int(base * ui_scale))

static func sz(base: int) -> int:
	return maxi(MIN_CONTROL_SIZE, int(base * ui_scale))

static func dialog_width(base: int) -> int:
	return int(DialogLayout.width(float(base)))

#endregion

#region Dialog & style bridges

static func alert(root: Control, title_text: String, body_text: String) -> GyroDialog:
	return DialogService.alert(title_text, body_text, root)

static func center(dialog: Control) -> void:
	DialogLayout.center(dialog)

static func glass_panel_style() -> StyleBoxFlat:
	return DialogStyles.surface()

static func apply_glass_style(panel: PanelContainer) -> void:
	DialogStyles.apply_surface(panel)

#endregion

#region Node & resource helpers

## Detaches before freeing: a rebuild that runs in the same frame must not see
## the old children while they wait for queue_free.
static func clear_children(parent: Control) -> void:
	if parent == null:
		return
	var children := parent.get_children()
	for child in children:
		parent.remove_child(child)
		child.queue_free()

## Projects are JSON documents; everything else is a Godot resource.
static func save_resource(res: Resource, path: String) -> bool:
	if res == null:
		return false
	if path == "":
		return false
	if res.has_method("mark_modified"):
		res.mark_modified()
	if path.ends_with(".json"):
		return GyroProjectJSON.save_to_file(res as GyroProject, path)
	var err := ResourceSaver.save(res, path)
	if err != OK:
		return false
	return true

#endregion

#region Name validation

## Strips characters that are hostile to file systems and NodePaths, collapses
## repeated underscores and trims them from the edges.
static func sanitize_name(raw: String) -> String:
	var clean := raw.strip_edges()
	for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		clean = clean.replace(ch, "_")
	while clean.contains("__"):
		clean = clean.replace("__", "_")
	clean = clean.trim_prefix("_")
	clean = clean.trim_suffix("_")
	return clean

## Dots-only names are rejected too: they are valid strings but unusable as
## identifiers and confusing in the file tree.
static func is_bad_name(clean: String) -> bool:
	if clean == "":
		return true
	if clean.replace(".", "") == "":
		return true
	return false

#endregion

#region Icons & buttons

static func icon(path: String, size: int, mod: Color = Color.WHITE) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = load(path)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(size, size)
	rect.size = Vector2(size, size)
	rect.modulate = mod
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect

## Icon lives in a child TextureRect (not Button.icon) so it can be tinted and
## animated independently. [param pad] adds touch padding around the glyph.
static func icon_button(path: String, size: int, pad: int = 24) -> Button:
	var button := Button.new()
	button.flat = true
	button.custom_minimum_size = Vector2(size + pad, size + pad)
	var rect := TextureRect.new()
	rect.texture = load(path)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.anchor_left = 0.5
	rect.anchor_top = 0.5
	rect.anchor_right = 0.5
	rect.anchor_bottom = 0.5
	rect.offset_left = -float(size) / 2.0
	rect.offset_top = -float(size) / 2.0
	rect.offset_right = float(size) / 2.0
	rect.offset_bottom = float(size) / 2.0
	button.add_child(rect)
	# Press feedback dims the glyph; release restores it.
	button.button_down.connect(func():
		var tw := rect.create_tween()
		tw.tween_property(rect, "modulate", Color(0.55, 0.55, 0.55), DesignTokens.ANIM_FAST)
	)
	button.button_up.connect(func():
		var tw := rect.create_tween()
		tw.tween_property(rect, "modulate", Color.WHITE, DesignTokens.ANIM_FAST)
	)
	return button

## Large icon-only button used by the home bottom bar.
static func bar_button(icon_path: String, callback: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(0, sz(72))
	var style := StyleBoxFlat.new()
	style.bg_color = DesignTokens.COLOR_SURFACE_1
	style.set_corner_radius_all(DesignTokens.RADIUS_LG)
	style.border_width_left = 1
	style.border_width_right = 1
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.border_color = DesignTokens.COLOR_BORDER
	button.add_theme_stylebox_override("normal", style)
	var hover := style.duplicate() as StyleBoxFlat
	hover.bg_color = DesignTokens.COLOR_SURFACE_2
	button.add_theme_stylebox_override("hover", hover)
	var pressed := style.duplicate() as StyleBoxFlat
	pressed.bg_color = DesignTokens.COLOR_ACCENT_SOFT
	pressed.border_color = DesignTokens.COLOR_ACCENT
	button.add_theme_stylebox_override("pressed", pressed)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button.add_child(row)
	row.add_child(icon(icon_path, fs(30)))
	button.pressed.connect(callback)
	return button

## Swaps the glyph of a button created by [method icon_button].
static func set_icon(button: Button, path: String) -> void:
	if button.get_child_count() > 0:
		var rect := button.get_child(0) as TextureRect
		if rect != null:
			rect.texture = load(path)

static func styled(button: Button, color: Color, radius: int = 12) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = color
	normal.set_corner_radius_all(radius)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = color.lightened(0.08)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = color.darkened(0.2)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)

#endregion

#region Input gestures

static func is_tap(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		return event.pressed
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	return false

## Tap that ignores drags (scrolling a list must not activate a row) and is
## suppressed when a long-press drag already consumed the gesture.
static func attach_tap(control: Control, on_tap: Callable, move_threshold := 24.0) -> void:
	var press_pos := Vector2()
	var moved := false
	control.gui_input.connect(func(event: InputEvent):
		if event is InputEventScreenTouch:
			if event.pressed:
				press_pos = event.position
				moved = false
			elif not moved:
				if control.get_meta("gyro_hold_fired", false):
					control.set_meta("gyro_hold_fired", false)
					return
				on_tap.call()
		elif event is InputEventScreenDrag:
			if (event.position - press_pos).length() > move_threshold:
				moved = true
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				press_pos = event.position
				moved = false
			elif not moved:
				if control.get_meta("gyro_hold_fired", false):
					control.set_meta("gyro_hold_fired", false)
					return
				on_tap.call()
	)

## Long-press drag. A monotonic token invalidates stale timers, movement past
## the threshold cancels the press (the user is scrolling), and a WeakRef keeps
## the callback safe if the control was freed by a rebuild.
static func attach_hold_drag(control: Control, on_start: Callable, delay := HOLD_DRAG_DELAY, move_threshold := 24.0) -> void:
	var state := {"active": false, "pos": Vector2.ZERO, "token": 0}
	var wr: WeakRef = weakref(control)
	control.gui_input.connect(func(event: InputEvent):
		var c := wr.get_ref() as Control
		if c == null or not is_instance_valid(c):
			return
		if event is InputEventScreenTouch:
			if event.pressed:
				state.active = true
				state.pos = event.position
				state.token += 1
				var token: int = state.token
				c.get_tree().create_timer(delay).timeout.connect(func():
					if token != state.token or not state.active:
						return
					var cc := wr.get_ref() as Control
					if cc == null or not is_instance_valid(cc):
						return
					state.active = false
					cc.set_meta("gyro_hold_fired", true)
					on_start.call()
				)
			else:
				state.active = false
		elif event is InputEventScreenDrag:
			if state.active and (event.position - state.pos).length() > move_threshold:
				state.active = false
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				state.active = true
				state.pos = event.position
				state.token += 1
				var token: int = state.token
				c.get_tree().create_timer(delay).timeout.connect(func():
					if token != state.token or not state.active:
						return
					var cc := wr.get_ref() as Control
					if cc == null or not is_instance_valid(cc):
						return
					state.active = false
					cc.set_meta("gyro_hold_fired", true)
					on_start.call()
				)
			else:
				state.active = false
		elif event is InputEventMouseMotion:
			if state.active and (event.position - state.pos).length() > move_threshold:
				state.active = false
	)

## Movement-armed drag: a plain click never captures the row. Row handlers read
## (and clear) the `gyro_drag_fired` meta to skip their click action.
static func attach_drag(control: Control, on_start: Callable, move_threshold := 24.0) -> void:
	var state := {"active": false, "started": false, "pos": Vector2.ZERO}
	var wr: WeakRef = weakref(control)
	control.gui_input.connect(func(event: InputEvent):
		var c := wr.get_ref() as Control
		if c == null or not is_instance_valid(c):
			return
		if event is InputEventScreenTouch:
			if event.pressed:
				state.active = true
				state.started = false
				state.pos = event.position
			else:
				state.active = false
		elif event is InputEventScreenDrag:
			if state.active and not state.started and (event.position - state.pos).length() > move_threshold:
				state.started = true
				state.active = false
				c.set_meta("gyro_drag_fired", true)
				on_start.call()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				state.active = true
				state.started = false
				state.pos = event.position
			else:
				state.active = false
		elif event is InputEventMouseMotion:
			if state.active and not state.started and (event.position - state.pos).length() > move_threshold:
				state.started = true
				state.active = false
				c.set_meta("gyro_drag_fired", true)
				on_start.call()
	)

#endregion

#region Layout helpers

## Cascading entrance for freshly built lists.
static func stagger_children(parent: Control, delay_per_item: float = 0.04) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var i := 0
	for child in parent.get_children():
		if child is Control:
			var c := child as Control
			c.modulate.a = 0.0
			c.scale = Vector2(0.95, 0.95)
			var tw := c.create_tween()
			tw.set_parallel(true)
			tw.tween_property(c, "modulate:a", 1.0, DesignTokens.ANIM_NORMAL).set_delay(float(i) * delay_per_item).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(c, "scale", Vector2.ONE, DesignTokens.ANIM_SLOW).set_delay(float(i) * delay_per_item).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			i += 1

## Replaces any previous background and keeps it first so content draws above.
static func apply_background(parent: Control) -> void:
	var old_bg := parent.get_node_or_null("Background")
	if old_bg != null:
		parent.remove_child(old_bg)
		old_bg.queue_free()
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.color = DesignTokens.COLOR_SURFACE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.z_index = -1
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bg)
	parent.move_child(bg, 0)

## Cached prototype, returned as a copy so callers can mutate it freely.
static func row_style(selected: bool, with_shadow: bool = false) -> StyleBoxFlat:
	var key := "sel_%s_sh_%s" % [str(selected), str(with_shadow)]
	if _row_style_cache.has(key):
		return (_row_style_cache[key] as StyleBoxFlat).duplicate() as StyleBoxFlat
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(DesignTokens.RADIUS_LG)
	style.border_width_left = 1
	style.border_width_right = 1
	style.border_width_top = 1
	style.border_width_bottom = 1
	if selected:
		style.bg_color = DesignTokens.COLOR_ACCENT_SOFT
		style.border_color = DesignTokens.COLOR_BORDER
	else:
		style.bg_color = DesignTokens.COLOR_SURFACE_1
		style.border_color = DesignTokens.COLOR_BORDER
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	if with_shadow:
		style.shadow_offset = Vector2(0, 3)
	_row_style_cache[key] = style
	return style.duplicate() as StyleBoxFlat

## Legacy indent guide.
## FIXME: the line relies on anchors inside a container child, which does not
## stretch reliably; the scene/files docks now build their own guides with
## explicit position/size. Kept only for older callers.
static func make_guide(depth: int, row_height: int, _with_stub: bool = false) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	for i in depth:
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(14, row_height)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var vline := ColorRect.new()
		vline.color = Color(1, 1, 1, 0.07)
		vline.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vline.anchor_top = 0.0
		vline.anchor_bottom = 1.0
		vline.anchor_left = 0.0
		vline.anchor_right = 0.0
		vline.offset_left = 6.0
		vline.offset_right = 7.0
		slot.add_child(vline)
		box.add_child(slot)
	return box

#endregion

#region Orientation

## Applies the OS orientation and then notifies every live host: each one has
## to recompute its letterbox layout and re-pin anchors for the new aspect.
static func set_orientation(mode: String) -> void:
	match mode:
		"landscape":
			DisplayServer.screen_set_orientation(DisplayServer.SCREEN_LANDSCAPE)
		"portrait":
			DisplayServer.screen_set_orientation(DisplayServer.SCREEN_PORTRAIT)
		"sensor_landscape":
			DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE)
		"sensor_portrait":
			DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_PORTRAIT)
		_:
			DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR)
	var tree := Engine.get_main_loop()
	if tree == null:
		return
	_notify_hosts_recursive(tree.root, mode)

static func _notify_hosts_recursive(node: Node, mode: String) -> void:
	if node == null:
		return
	if node is GyroEventHost and node.has_method("set_orientation"):
		node.set_orientation(mode)
	for child in node.get_children():
		_notify_hosts_recursive(child, mode)

#endregion
