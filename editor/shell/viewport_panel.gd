## Editor viewport: hosts an edit-mode [GyroEventHost] and overlays all the
## scene-editing chrome (grid, design frame, gizmos, selection, info badge).
##
## The panel owns its own camera (pan/zoom) and pushes it into the host's
## Stage/StageUI in [_apply_view]; the camera state persists per scene via
## [member GyroScene.view_pan] / [member GyroScene.view_zoom].
## Input model: left-drag moves the picked node, drag on empty space or the
## middle button pans, wheel/pinch zooms, tap selects.
class_name GyroViewportPanel
extends Control

signal node_selected(node: GyroSceneNode)
## Emitted before the first position write of a gesture (drag start / anchor
## apply), so the shell snapshots the pre-edit state.
signal node_move_started(node: GyroSceneNode)
signal node_moved(node: GyroSceneNode)
signal tools_changed
signal view_changed
## Emitted whenever pan/zoom is stored into the scene (for save marking).
signal view_stored

const MIN_ZOOM := 0.15
const MAX_ZOOM := 6.0
const SNAP_STEPS := [8.0, 16.0, 32.0, 64.0]

var host: GyroEventHost
var project: GyroProject
var scene: GyroScene
var selected: GyroSceneNode
var zoom := 1.0
var pan := Vector2.ZERO
var snap_enabled := false
var snap_step := 8.0
var grid_enabled := true
var frame_enabled := true
var grid_base := 40.0
var _anchor_pop: PanelContainer
var _fitted := false
var _badge_font: Font
## Cached badge chrome: rounded stylebox + per-type icon texture.
var _badge_box: StyleBoxFlat
var _badge_icon_tex: Texture2D
var _badge_icon_key := ""
var _drag_node: CanvasItem
var _drag_data: GyroSceneNode
var _drag_parent_inv: Transform2D
var _drag_off := Vector2.ZERO
var _moved := false
var _panning := false
var _pan_last := Vector2.ZERO
var _touches := {}
var _pinch := 0.0
var _use_touch := false

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_use_touch = OS.get_name() == "Android" or OS.get_name() == "iOS"
	_badge_font = get_theme_default_font()
	_build_anchor_pop()
	resized.connect(_on_resized)

#region Tools (grid / frame / snap)

func set_grid(on: bool) -> void:
	grid_enabled = on
	queue_redraw()
	tools_changed.emit()

func set_frame(on: bool) -> void:
	frame_enabled = on
	queue_redraw()
	tools_changed.emit()

func set_snap(on: bool) -> void:
	snap_enabled = on
	tools_changed.emit()

func set_snap_step(v: float) -> void:
	snap_step = maxf(1.0, v)
	snap_enabled = true
	tools_changed.emit()

## Cycles 8 -> 16 -> 32 -> 64 -> off.
func cycle_snap() -> void:
	if not snap_enabled:
		snap_enabled = true
		snap_step = SNAP_STEPS[0]
	else:
		var i := SNAP_STEPS.find(snap_step)
		if i < 0 or i == SNAP_STEPS.size() - 1:
			snap_enabled = false
		else:
			snap_step = SNAP_STEPS[i + 1]
	tools_changed.emit()

func zoom_step(factor: float) -> void:
	_zoom_at(size * 0.5, zoom * factor)

#endregion

#region Anchor popup

func open_anchor_pop() -> void:
	if _anchor_pop.visible:
		_anchor_pop.visible = false
		return
	_anchor_pop.reset_size()
	_anchor_pop.position = Vector2(8, 8)
	_anchor_pop.visible = true

func _style_btn(b: Button, w: float, h := 40.0) -> void:
	b.custom_minimum_size = Vector2(w, h)
	b.focus_mode = Control.FOCUS_NONE
	var n := StyleBoxFlat.new()
	n.bg_color = DesignTokens.COLOR_SURFACE_1
	n.set_corner_radius_all(8)
	n.set_border_width_all(1)
	n.border_color = DesignTokens.COLOR_BORDER
	var hov := n.duplicate() as StyleBoxFlat
	hov.bg_color = DesignTokens.COLOR_SURFACE_2
	hov.border_color = DesignTokens.COLOR_TEXT_MUTED
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = DesignTokens.COLOR_SURFACE_2
	p.border_color = DesignTokens.COLOR_TEXT_SECONDARY
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_SECONDARY)
	b.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)

func _build_anchor_pop() -> void:
	_anchor_pop = PanelContainer.new()
	_anchor_pop.visible = false
	_anchor_pop.z_index = 45
	var st := StyleBoxFlat.new()
	st.bg_color = DesignTokens.COLOR_SURFACE_1
	st.set_corner_radius_all(10)
	st.set_border_width_all(1)
	st.border_color = DesignTokens.COLOR_BORDER
	st.content_margin_left = 8
	st.content_margin_right = 8
	st.content_margin_top = 8
	st.content_margin_bottom = 8
	_anchor_pop.add_theme_stylebox_override("panel", st)
	add_child(_anchor_pop)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_anchor_pop.add_child(box)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	for a in ["tl", "tc", "tr", "ml", "c", "mr", "bl", "bc", "br"]:
		var key := str(a)
		var b := Button.new()
		b.text = key
		b.add_theme_font_size_override("font_size", GyroUI.fs(12))
		_style_btn(b, 40)
		b.pressed.connect(func(): _apply_anchor(key))
		grid.add_child(b)
	var free := Button.new()
	free.text = GyroLang.t("doc_anchors_free")
	free.add_theme_font_size_override("font_size", GyroUI.fs(12))
	_style_btn(free, 124)
	free.pressed.connect(func(): _apply_anchor("free"))
	box.add_child(free)

## Applies an anchor from the popup: stores the current position as the
## anchor offset so the node does not jump.
func apply_anchor_to(node: GyroSceneNode, anchor: String) -> void:
	_anchor_pop.visible = false
	if node == null or scene == null or host == null:
		return
	node_move_started.emit(node)
	var live := host.runtime._get_target_node(node.node_name)
	var current := Vector2.ZERO
	if live is Node2D:
		current = (live as Node2D).position
	elif live is Control:
		current = (live as Control).position
	node.props["anchor"] = anchor
	if anchor == "free":
		node.props["x"] = current.x
		node.props["y"] = current.y
	else:
		node.props["x"] = 0.0
		node.props["y"] = 0.0
	selected = node
	refresh_scene()
	node_moved.emit(node)

func _apply_anchor(anchor: String) -> void:
	apply_anchor_to(selected, anchor)

#endregion

#region Scene lifecycle & view state

func setup(proj: GyroProject, sc: GyroScene, path: String) -> void:
	project = proj
	scene = sc
	_fitted = false
	if host == null:
		host = GyroEventHost.new()
		host.edit_mode = true
		host.embed_mode = true
		host.process_mode = Node.PROCESS_MODE_PAUSABLE
		host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(host)
		move_child(host, 0)
	host.project = proj
	host.project_path = path
	host.scene = sc
	host.apply_project_display()
	host.blueprint = proj.merge_blueprints() if proj != null else GyroEventBlueprint.new()
	host.runtime.print_handler = func(m): GyroLogger.get_instance().log_info(str(m))
	if proj != null and proj.settings != null:
		host.set_orientation(proj.settings.orientation)
	_make_stage_transparent()
	_restore_view()
	call_deferred("_auto_fit")

## Edit mode must not swallow touches: the panel handles all input itself.
func _make_stage_transparent() -> void:
	if host == null:
		return
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ui := host.get_stage_ui()
	if ui != null:
		ui.mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_scene(sc: GyroScene) -> void:
	scene = sc
	if host != null:
		host.scene = sc
	refresh_scene()
	_restore_view()

## Full re-instantiation of the scene into the edit host.
func refresh_scene() -> void:
	if host == null or scene == null or not host.edit_mode:
		return
	host.clear_stage()
	SceneInstantiator.new(host.runtime).instantiate(scene)
	host.apply_edit_input_policy()
	_make_stage_transparent()
	_apply_view()

func set_selected(node: GyroSceneNode) -> void:
	selected = node
	queue_redraw()

func set_play_mode(on: bool) -> void:
	_anchor_pop.visible = false
	if host != null:
		host.edit_mode = not on
	_make_stage_transparent()
	_apply_view()

func _auto_fit() -> void:
	if _fitted or host == null:
		return
	if size.x < 200.0 or size.y < 160.0:
		return
	_fitted = true
	fit_view()

func fit_view() -> void:
	if host == null:
		return
	var ds := host.design_size
	var avail := Vector2(maxf(80.0, size.x - 70.0), maxf(80.0, size.y - 60.0))
	zoom = clampf(minf(avail.x / ds.x, avail.y / ds.y), MIN_ZOOM, MAX_ZOOM)
	pan = (size - ds * zoom) * 0.5
	_apply_view()
	_store_view()

func _store_view() -> void:
	if scene == null:
		return
	scene.view_pan = pan
	scene.view_zoom = zoom
	view_stored.emit()

## Restores the per-scene camera; a non-default view disables auto-fit so the
## user's framing survives reopens and test runs.
func _restore_view() -> void:
	if scene == null:
		return
	pan = scene.view_pan
	zoom = clampf(scene.view_zoom, MIN_ZOOM, MAX_ZOOM)
	if pan != Vector2.ZERO or absf(zoom - 1.0) > 0.001:
		_fitted = true
	_apply_view()

func _on_resized() -> void:
	_auto_fit()
	_apply_view()

## Pushes the panel camera into the host stage (edit) or defers to the host's
## own letterbox layout (play).
func _apply_view() -> void:
	if host == null or not is_instance_valid(host):
		return
	host.position = Vector2.ZERO
	host.size = size
	host.refresh_layout()
	var st := host.get_stage()
	var ui := host.get_stage_ui()
	if host.edit_mode:
		if st != null:
			st.position = pan
			st.scale = Vector2(zoom, zoom)
		if ui != null:
			ui.position = pan
			ui.scale = Vector2(zoom, zoom)
			ui.size = host.design_size
	else:
		if st != null:
			st.position = host.world_offset
			st.scale = host.view_scale
		if ui != null:
			ui.position = host.world_offset
			ui.scale = host.view_scale
			ui.size = host.view_size
	view_changed.emit()
	queue_redraw()

func _zoom_at(local_pos: Vector2, value: float) -> void:
	var before := (local_pos - pan) / zoom
	zoom = clampf(value, MIN_ZOOM, MAX_ZOOM)
	pan = local_pos - before * zoom
	_apply_view()
	_store_view()

## Safety net: if the stage transform drifts from the panel camera (e.g. after
## a host layout pass), re-apply it; also ends drags when the button is gone.
func _process(_delta: float) -> void:
	if host == null or not is_instance_valid(host):
		return
	if host.edit_mode:
		var st := host.get_stage()
		if st != null and (st.position != pan or st.scale != Vector2(zoom, zoom)):
			_apply_view()
	if (_drag_node != null or _panning) and _touches.is_empty():
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			_end_drag()
			_panning = false

#endregion

#region Picking & node drag

## Selection rect in node-local space; zero-size nodes (markers, cameras)
## fall back to a 28x28 hitbox so they stay clickable.
func _local_rect(node: CanvasItem) -> Rect2:
	var box := host.node_bbox(node)
	if box.size.x <= 0.5 and box.size.y <= 0.5:
		return Rect2(-14, -14, 28, 28)
	# +2px margin so the outline sits just outside the visual.
	return box.grow(2.0)

func _candidates() -> Array:
	var out: Array = []
	if host == null:
		return out
	var st := host.get_stage()
	if st != null:
		_collect(st, out)
	var ui := host.get_stage_ui()
	if ui != null:
		for c in ui.get_children():
			if c is CanvasItem and (c as CanvasItem).visible:
				out.append(c)
	return out

func _collect(parent: Node, out: Array) -> void:
	for c in parent.get_children():
		if c is CanvasItem and (c as CanvasItem).visible and str(c.name) != "PhysicsBody":
			out.append(c)
			_collect(c, out)

## Topmost pickable scene node under a global point. Locked nodes and the
## scene root are skipped (the root is selected via the dock only).
func _pick(global_pos: Vector2) -> Dictionary:
	var best: CanvasItem = null
	var best_data: GyroSceneNode = null
	var best_z := -100000
	if scene == null:
		return {"node": null, "data": null}
	for cv in _candidates():
		var ci := cv as CanvasItem
		var data := scene.find_node(str(ci.name))
		if data == null or data == scene.root or bool(data.props.get("locked", false)):
			continue
		var lp := ci.get_global_transform().affine_inverse() * global_pos
		if not _local_rect(ci).has_point(lp):
			continue
		var z := ci.z_index
		if z >= best_z:
			best_z = z
			best = ci
			best_data = data
	return {"node": best, "data": best_data}

func _end_drag() -> void:
	if _drag_node != null and _moved and _drag_data != null:
		node_moved.emit(_drag_data)
	_drag_node = null
	_drag_data = null
	_moved = false
	queue_redraw()

func _ev_global(event: InputEvent) -> Vector2:
	var p := Vector2.ZERO
	if event is InputEventMouse:
		p = (event as InputEventMouse).position
	elif event is InputEventScreenTouch:
		p = (event as InputEventScreenTouch).position
	elif event is InputEventScreenDrag:
		p = (event as InputEventScreenDrag).position
	return get_global_transform() * p

func _gui_input(event: InputEvent) -> void:
	if host == null or not host.edit_mode:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		var gp := _ev_global(st)
		if not st.pressed:
			_touches.erase(st.index)
			if _touches.size() < 2:
				_pinch = 0.0
			if _touches.is_empty():
				_panning = false
				_end_drag()
				accept_event()
				return
			# One finger left after a pinch: re-anchor panning to it so the
			# view does not "shoot" towards the surviving finger.
			_panning = true
			_pan_last = gp
			accept_event()
			return
		_touches[st.index] = gp
		if _touches.size() == 1:
			_begin_at(gp)
			accept_event()
			return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		var gp := _ev_global(sd)
		if _touches.has(sd.index):
			_touches[sd.index] = gp
		if _touches.size() >= 2:
			var pts := _touches.values()
			var d := (pts[0] as Vector2).distance_to(pts[1] as Vector2)
			if _pinch > 0.0:
				var mid := ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
				_zoom_at(get_global_transform().affine_inverse() * mid, zoom * (d / _pinch))
			_pinch = d
			accept_event()
			return
		_move_at(gp)
		accept_event()
		return
	if _use_touch:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var gp := _ev_global(mb)
		if not mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_MIDDLE:
				_panning = false
				_end_drag()
				accept_event()
				return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(mb.position, zoom * 1.15)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(mb.position, zoom / 1.15)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = true
			_pan_last = gp
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_begin_at(gp)
			accept_event()
			return
	if event is InputEventMouseMotion:
		_move_at(_ev_global(event))

func _begin_at(global_pos: Vector2) -> void:
	_anchor_pop.visible = false
	var hit := _pick(global_pos)
	_drag_node = hit.get("node", null)
	_drag_data = hit.get("data", null)
	_moved = false
	selected = _drag_data
	node_selected.emit(selected)
	if _drag_data != null:
		node_move_started.emit(_drag_data)
	if _drag_node != null:
		if _drag_data != null:
			node_move_started.emit(_drag_data)
		# Drag in parent space so nested nodes keep their relative offset.
		var parent := _drag_node.get_parent() as CanvasItem
		if parent != null:
			_drag_parent_inv = parent.get_global_transform().affine_inverse()
		_drag_off = _drag_parent_inv * global_pos - _drag_node.position
		_panning = false
	else:
		_panning = true
		_pan_last = global_pos
	queue_redraw()

func _move_at(global_pos: Vector2) -> void:
	if _drag_node != null and is_instance_valid(_drag_node):
		var target := _drag_parent_inv * global_pos - _drag_off
		if snap_enabled:
			target = Vector2(roundf(target.x / snap_step) * snap_step, roundf(target.y / snap_step) * snap_step)
		_drag_node.position = target
		if _drag_data != null:
			# The scene data is the source of truth; the live node is a preview.
			_drag_data.props["x"] = target.x
			_drag_data.props["y"] = target.y
			_drag_data.props["anchor"] = "free"
			host.unregister_anchor(_drag_data.node_name)
		if host.runtime.object_system != null:
			host.runtime.object_system.update_aabb(_drag_node)
		_moved = true
		queue_redraw()
	elif _panning:
		pan += global_pos - _pan_last
		_pan_last = global_pos
		_apply_view()
		_store_view()

#endregion

#region Drawing

## Keeps the on-screen grid step inside a readable pixel range.
func _grid_screen_step() -> float:
	var s := grid_base * zoom
	while s < 22.0:
		s *= 5.0
	while s > 150.0:
		s /= 5.0
	return s

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), DesignTokens.COLOR_SURFACE)
	if host == null or not host.edit_mode:
		return
	if grid_enabled:
		_draw_grid()
	if frame_enabled:
		_draw_frame()
	_draw_gizmos()
	_draw_selection()

func _draw_gizmos() -> void:
	if scene == null or scene.root == null:
		return
	_gizmo_walk(scene.root)

## Invisible node types get editor-only gizmos so they stay selectable.
func _gizmo_walk(n: GyroSceneNode) -> void:
	if n == null:
		return
	if n.type in ["marker", "ray_cast", "camera_2d", "light2d"]:
		var live := host.runtime._get_target_node(n.node_name) as Node2D
		if live != null:
			_draw_node_gizmo(n, live)
	for c in n.children:
		_gizmo_walk(c)

func _draw_node_gizmo(n: GyroSceneNode, live: Node2D) -> void:
	var t := live.get_global_transform()
	var origin := t.origin - global_position
	var sc := t.get_scale().x
	match n.type:
		"marker":
			var c := Color(0.95, 0.62, 0.25, 0.9)
			var r := 8.0 * sc
			draw_line(origin - Vector2(r, 0), origin + Vector2(r, 0), c, 1.5)
			draw_line(origin - Vector2(0, r), origin + Vector2(0, r), c, 1.5)
			draw_arc(origin, r * 0.6, 0, TAU, 16, c, 1.0)
		"ray_cast":
			var target := t * Vector2(float(n.props.get("target_x", 0)), float(n.props.get("target_y", 100))) - global_position
			var ray := live.get_node_or_null(NodePath("RayCast")) as RayCast2D
			var hit := ray != null and ray.is_colliding()
			var c := Color(0.45, 0.85, 0.45, 0.9) if hit else Color(0.6, 0.65, 0.7, 0.7)
			draw_line(origin, target, c, 1.5)
			draw_circle(target, 3.0 * sc, c)
		"camera_2d":
			var z := maxf(0.05, float(n.props.get("zoom", 1.0)))
			var view := host.design_size / z * sc
			var r := Rect2(origin - view * 0.5, view)
			_dash_rect(r, Color(0.35, 0.82, 0.98, 0.8))
			if _badge_font != null:
				draw_string(_badge_font, r.position + Vector2(2, -4), "Camera2D", HORIZONTAL_ALIGNMENT_LEFT, -1, GyroUI.fs(10), Color(0.35, 0.82, 0.98, 0.9))
		"light2d":
			# Dashed radius circle, slightly darker than white.
			var lr := maxf(8.0, float(n.props.get("radius", 200))) * sc
			_dash_circle(origin, lr, Color(1, 1, 1, 0.45))
			draw_line(origin - Vector2(4, 0) * sc, origin + Vector2(4, 0) * sc, Color(1, 1, 1, 0.35), 1.0)
			draw_line(origin - Vector2(0, 4) * sc, origin + Vector2(0, 4) * sc, Color(1, 1, 1, 0.35), 1.0)

func _dash_circle(center: Vector2, r: float, c: Color) -> void:
	if r <= 1.0:
		return
	var dash := 6.0
	var gap := 5.0
	var total := TAU * r
	var t := 0.0
	while t < total:
		var t2 := minf(t + dash, total)
		draw_arc(center, r, t / r, t2 / r, 3, c, 1.0)
		t = t2 + gap

func _draw_grid() -> void:
	var s := _grid_screen_step()
	var unit := s / zoom
	var minor := Color(1, 1, 1, 0.045)
	var major := Color(1, 1, 1, 0.10)
	var ix0 := int(floor(-pan.x / s))
	var ix1 := int(ceil((size.x - pan.x) / s))
	var iy0 := int(floor(-pan.y / s))
	var iy1 := int(ceil((size.y - pan.y) / s))
	var fs := GyroUI.fs(10)
	for ix in range(ix0, ix1 + 1):
		var x := pan.x + float(ix) * s
		var big := ix % 5 == 0
		draw_line(Vector2(x, 0), Vector2(x, size.y), major if big else minor, 1.0)
		if big and _badge_font != null:
			draw_string(_badge_font, Vector2(x + 3, size.y - 5), str(int(round(float(ix) * unit))), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.22))
	for iy in range(iy0, iy1 + 1):
		var y := pan.y + float(iy) * s
		var big2 := iy % 5 == 0
		draw_line(Vector2(0, y), Vector2(size.x, y), major if big2 else minor, 1.0)
		if big2 and _badge_font != null:
			draw_string(_badge_font, Vector2(4, y - 3), str(int(round(float(iy) * unit))), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.22))
	# World axes, dimmed.
	draw_line(Vector2(pan.x, 0), Vector2(pan.x, size.y), Color(0.35, 0.72, 0.95, 0.30), 1.0)
	draw_line(Vector2(0, pan.y), Vector2(size.x, pan.y), Color(0.95, 0.45, 0.45, 0.26), 1.0)

## Dashed design-resolution frame with a size label.
func _draw_frame() -> void:
	var r := Rect2(pan, host.design_size * zoom)
	_dash_rect(r, Color(1, 1, 1, 0.34))
	if _badge_font != null:
		var label := str(int(host.design_size.x)) + " × " + str(int(host.design_size.y))
		draw_string(_badge_font, r.position + Vector2(2, -6), label, HORIZONTAL_ALIGNMENT_LEFT, -1, GyroUI.fs(11), Color(1, 1, 1, 0.42))

func _dash_rect(r: Rect2, c: Color) -> void:
	var dash := 7.0
	var gap := 5.0
	var edges := [
		[r.position, Vector2(r.end.x, r.position.y)],
		[Vector2(r.end.x, r.position.y), r.end],
		[r.end, Vector2(r.position.x, r.end.y)],
		[Vector2(r.position.x, r.end.y), r.position],
	]
	for e in edges:
		var a: Vector2 = e[0]
		var b: Vector2 = e[1]
		var len := a.distance_to(b)
		if len <= 0.0:
			continue
		var dir := (b - a) / len
		var t := 0.0
		while t < len:
			var t2 := minf(t + dash, len)
			draw_line(a + dir * t, a + dir * t2, c, 1.0)
			t = t2 + gap

#endregion

#region Selection overlay & badge

func _draw_selection() -> void:
	if selected == null or host == null:
		return
	var node: CanvasItem = null
	for cv in _candidates():
		if str((cv as CanvasItem).name) == selected.node_name:
			node = cv
			break
	if node == null:
		return
	var t := node.get_global_transform()
	var lr := _local_rect(node)
	var pts := PackedVector2Array([
		t * lr.position - global_position,
		t * Vector2(lr.end.x, lr.position.y) - global_position,
		t * lr.end - global_position,
		t * Vector2(lr.position.x, lr.end.y) - global_position,
	])
	var locked := bool(selected.props.get("locked", false))
	var accent := Color(0.95, 0.62, 0.25, 0.9) if locked else Color(0.35, 0.82, 0.98, 0.95)
	for i in 4:
		draw_line(pts[i], pts[(i + 1) % 4], accent, 1.6)
	for p in pts:
		draw_rect(Rect2(p - Vector2(2.5, 2.5), Vector2(5, 5)), accent)
	var origin := t.origin - global_position
	draw_line(origin - Vector2(5, 0), origin + Vector2(5, 0), accent, 1.0)
	draw_line(origin - Vector2(0, 5), origin + Vector2(0, 5), accent, 1.0)
	if _badge_font != null:
		var b := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			b = b.expand(p)
		_draw_badge(b, node, accent)

## Rounded info badge under the selection: type icon, name, position and the
## true node size (raw bbox, not the grown selection rect).
func _draw_badge(bounds: Rect2, node: CanvasItem, accent: Color) -> void:
	var fs2 := GyroUI.fs(11)
	var pad_x := 8.0
	var pad_y := 5.0
	var icon_side := float(GyroUI.fs(14))
	var icon_gap := 6.0
	var seg_gap := 6.0
	var icon_data: Array = GyroNodeSchemas.icon_for(selected.type)
	var icon_path := str(icon_data[0])
	if _badge_icon_key != icon_path:
		_badge_icon_key = icon_path
		_badge_icon_tex = load(icon_path) if ResourceLoader.exists(icon_path) else null
	var has_icon := _badge_icon_tex != null
	var raw := host.node_bbox(node)
	var has_size := raw.size.x > 0.5 or raw.size.y > 0.5
	var segs: Array = [
		{"text": selected.node_name, "color": DesignTokens.COLOR_TEXT_PRIMARY},
		{"text": "%s, %s" % [_fmt(node.position.x), _fmt(node.position.y)], "color": DesignTokens.COLOR_TEXT_MUTED},
	]
	if has_size:
		segs.append({"text": "%d×%d" % [int(round(raw.size.x)), int(round(raw.size.y))], "color": DesignTokens.COLOR_TEXT_SECONDARY})
	var text_w := 0.0
	for i in segs.size():
		text_w += _badge_font.get_string_size(str(segs[i].text), HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
		if i < segs.size() - 1:
			text_w += seg_gap
	var w := text_w + pad_x * 2.0 + (icon_side + icon_gap if has_icon else 0.0)
	var h := maxf(icon_side, float(fs2)) + pad_y * 2.0
	var pos := Vector2(bounds.position.x, bounds.end.y + 6.0)
	# Clamp inside the panel so the badge never leaves the viewport.
	pos.x = clampf(pos.x, 4.0, maxf(4.0, size.x - w - 4.0))
	pos.y = clampf(pos.y, 4.0, maxf(4.0, size.y - h - 4.0))
	if _badge_box == null:
		_badge_box = StyleBoxFlat.new()
		_badge_box.set_corner_radius_all(8)
		_badge_box.bg_color = Color(DesignTokens.COLOR_SURFACE_1.r, DesignTokens.COLOR_SURFACE_1.g, DesignTokens.COLOR_SURFACE_1.b, 0.95)
		_badge_box.set_border_width_all(1)
	_badge_box.border_color = Color(accent.r, accent.g, accent.b, 0.55)
	draw_style_box(_badge_box, Rect2(pos, Vector2(w, h)))
	var cx := pos.x + pad_x
	var cy := pos.y + h * 0.5
	if has_icon:
		draw_texture_rect(_badge_icon_tex, Rect2(cx, cy - icon_side * 0.5, icon_side, icon_side), false, icon_data[1])
		cx += icon_side + icon_gap
	var baseline := cy + fs2 * 0.35
	for i in segs.size():
		var s: Dictionary = segs[i]
		draw_string(_badge_font, Vector2(cx, baseline), str(s.text), HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, s.color)
		cx += _badge_font.get_string_size(str(s.text), HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x + seg_gap

## Compact number formatting: ints stay ints, floats keep at most 2 digits.
func _fmt(v: float) -> String:
	if v == floorf(v):
		return str(int(v))
	var r := roundf(v * 100.0) / 100.0
	if r == floorf(r):
		return str(int(r))
	var s := "%.2f" % r
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	return s.trim_suffix(".")

#endregion
