## Live game container: owns Stage (world nodes), StageUI (widgets), the
## [GyroEventRuntime], scene timers and anchor bookkeeping.
##
## Three usage modes:
## - edit: embedded in the editor viewport, logic and input muted;
## - embed: IDE play/test inside a panel, letterboxed via [member view_scale];
## - standalone: full-window player or hub test run.
##
## Input is translated into design-space events here; scaling follows the
## project stretch settings in [_update_layout].
class_name GyroEventHost
extends Control

@export var blueprint: GyroEventBlueprint
@export var scene: GyroScene
@export var edit_mode := false
@export var embed_mode := false
@export var blueprint_path := ""
@export var emit_ready_event := true
@export var emit_input_events := true
@export var emit_tap_events := true
@export var timer_configs: Array[GyroTimerConfig] = []
@export var emit_update_events := true

var runtime := GyroEventRuntime.new()
var project: GyroProject
var project_path := ""
var design_size := Vector2(480, 720)
var current_orientation := "portrait"
var stretch_aspect := "keep"
## Uniform (or per-axis for `ignore`) scale of the stage inside the window.
var view_scale := Vector2.ONE
## Visible area in design units; equals design_size only for `keep`.
var view_size := Vector2(480, 720)
## Letterbox offset of the stage inside the window.
var world_offset := Vector2.ZERO
var _last_touch_name := ""
var _app_paused := false
var _stage_ui: Control
var _stage: Node2D
## obj name -> anchor id; offsets stored separately so anchors survive moves.
var _anchors := {}
var _anchor_offsets := {}
var _last_vp_size := Vector2.ZERO
var _layout_active := false
var last_pointer := Vector2.ZERO

#region Anchor math

static func anchor_point(size: Vector2, anchor: String) -> Vector2:
	var hx := 0.5
	var hy := 0.5
	match anchor:
		"tl": hx = 0; hy = 0
		"tc": hx = 0.5; hy = 0
		"tr": hx = 1; hy = 0
		"ml": hx = 0; hy = 0.5
		"c": hx = 0.5; hy = 0.5
		"mr": hx = 1; hy = 0.5
		"bl": hx = 0; hy = 1
		"bc": hx = 0.5; hy = 1
		"br": hx = 1; hy = 1
		_: return size * 0.5
	return Vector2(size.x * hx, size.y * hy)

static func anchor_fraction(anchor: String) -> Vector2:
	match anchor:
		"tl": return Vector2(0.0, 0.0)
		"tc": return Vector2(0.5, 0.0)
		"tr": return Vector2(1.0, 0.0)
		"ml": return Vector2(0.0, 0.5)
		"c": return Vector2(0.5, 0.5)
		"mr": return Vector2(1.0, 0.5)
		"bl": return Vector2(0.0, 1.0)
		"bc": return Vector2(0.5, 1.0)
		"br": return Vector2(1.0, 1.0)
	return Vector2(0.5, 0.5)

func layout_size() -> Vector2:
	return size if embed_mode else get_viewport_rect().size

## Space anchors are resolved against: design rect in edit, visible rect
## in embed, window rect in standalone mode.
func anchor_space() -> Vector2:
	if edit_mode:
		return design_size
	if embed_mode:
		return view_size
	return get_viewport_rect().size

## Converts an anchor id into a local position for [param node], compensating
## for the node's own bbox so the anchored point lands exactly on the anchor.
func anchor_local(node: Node, anchor: String) -> Vector2:
	var box := node_bbox(node)
	var f := anchor_fraction(anchor)
	var pt := anchor_point(anchor_space(), anchor) - box.position - box.size * f
	if embed_mode or edit_mode:
		return pt
	var off := world_offset
	if node.get_parent() == _stage:
		off = _stage.position
	return pt - off

func register_anchor(obj_name: String, anchor: String) -> void:
	if anchor == "" or anchor == "free":
		_anchors.erase(obj_name)
		_anchor_offsets.erase(obj_name)
	else:
		_anchors[obj_name] = anchor

func unregister_anchor(obj_name: String) -> void:
	_anchors.erase(obj_name)
	_anchor_offsets.erase(obj_name)

func set_anchor_offset(obj_name: String, offset: Vector2) -> void:
	if _anchors.has(obj_name):
		_anchor_offsets[obj_name] = offset

func anchor_point_local(size: Vector2, anchor: String) -> Vector2:
	return anchor_point(size, anchor) - world_offset

## Public entry point: re-pins anchors using the current anchor space.
## Called by [SceneInstantiator] right after the scene tree is (re)built,
## so anchored nodes land correctly on first instantiation too.
func reapply_anchors() -> void:
	_reapply_anchors(anchor_space())

## Re-pins every registered anchor after a resize/orientation change.
func _reapply_anchors(_size: Vector2) -> void:
	for name in _anchors.keys():
		var node := runtime._get_target_node(str(name))
		if node == null:
			continue
		node.position = anchor_local(node, str(_anchors.get(name, "c"))) + _anchor_offsets.get(name, Vector2.ZERO)
		if runtime.object_system != null:
			runtime.object_system.update_aabb(node)

#endregion

#region Layout & orientation

func apply_project_display() -> void:
	if project != null and project.settings != null:
		var s := project.settings
		design_size = Vector2(maxi(64, s.design_width), maxi(64, s.design_height))
		stretch_aspect = s.stretch_aspect
		current_orientation = s.orientation
		view_size = design_size
		view_scale = Vector2.ONE

## Recomputes stage scale/offset for the current window and stretch mode.
## `keep` letterboxes (world_offset centers the design rect); other modes
## grow the visible design area instead.
func _update_layout() -> void:
	if not is_inside_tree():
		return
	var vs := get_viewport_rect().size
	if embed_mode:
		var parent_control := get_parent() as Control
		if parent_control != null and parent_control.size != Vector2.ZERO:
			vs = parent_control.size
		position = Vector2.ZERO
		size = vs
		var bg := get_node_or_null(NodePath("GyroBackground")) as ColorRect
		if bg != null:
			bg.position = Vector2.ZERO
			bg.size = vs
		var base := design_size
		var sx := vs.x / maxf(1.0, base.x)
		var sy := vs.y / maxf(1.0, base.y)
		match stretch_aspect:
			"ignore":
				view_scale = Vector2(sx, sy)
			"keep_width":
				view_scale = Vector2(sx, sx)
			"keep_height":
				view_scale = Vector2(sy, sy)
			_:
				var k := minf(sx, sy)
				view_scale = Vector2(k, k)
		if stretch_aspect == "keep":
			view_size = base
			world_offset = (vs - base * view_scale) * 0.5
		else:
			view_size = Vector2(vs.x / maxf(0.0001, view_scale.x), vs.y / maxf(0.0001, view_scale.y))
			world_offset = Vector2.ZERO
	else:
		view_scale = Vector2.ONE
		view_size = vs
		world_offset = Vector2.ZERO
	if _stage != null:
		_stage.position = world_offset
		_stage.scale = view_scale
	if _stage_ui != null:
		_stage_ui.position = world_offset
		_stage_ui.scale = view_scale
		_stage_ui.size = view_size

func set_orientation(mode: String) -> void:
	current_orientation = mode
	if project != null and project.settings != null:
		design_size = project.settings.design_size()
		stretch_aspect = project.settings.stretch_aspect
	if not is_inside_tree():
		return
	_update_layout()
	_reapply_anchors(anchor_space())

## Window/screen coords -> design coords.
## TODO: embed mode ignores view_scale and the host offset inside the IDE,
## so panel-play touch coords drift; standalone player mode is exact.
func screen_to_design(pos: Vector2) -> Vector2:
	return pos - stage_shift()

func stage_shift() -> Vector2:
	if _stage != null:
		return _stage.position
	return world_offset

func _on_vp_size_changed() -> void:
	if not is_inside_tree():
		return
	var new_size := get_viewport_rect().size
	if _last_vp_size == new_size:
		return
	_last_vp_size = new_size
	_update_layout()
	_reapply_anchors(anchor_space())

func refresh_layout() -> void:
	_update_layout()

#endregion

#region Lifecycle

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if project_path == "" and project != null:
		project_path = project.resource_path
	apply_project_display()
	_load_blueprint()
	runtime.host = self
	if blueprint == null:
		blueprint = GyroEventBlueprint.new()
	if scene == null and project != null:
		scene = project.get_main_scene()
	runtime.setup(blueprint, scene)
	# Capability probes: skip emitting events nobody listens to.
	emit_update_events = runtime.has_event("update")
	emit_input_events = runtime.has_event("input") or runtime.has_event("tap")
	if edit_mode:
		emit_update_events = false
		emit_input_events = false
		emit_tap_events = false
	else:
		_setup_timers()
	var bg := ColorRect.new()
	bg.name = "GyroBackground"
	bg.color = _clear_color()
	bg.visible = not edit_mode
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_stage = Node2D.new()
	_stage.name = "Stage"
	add_child(_stage)
	_stage_ui = Control.new()
	_stage_ui.name = "StageUI"
	_stage_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage_ui.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_stage_ui)
	_stage_ui.process_mode = Node.PROCESS_MODE_INHERIT
	_update_layout()
	if scene != null:
		SceneInstantiator.new(runtime).instantiate(scene)
	if edit_mode:
		apply_edit_input_policy()
	if emit_ready_event and not edit_mode:
		emit_event("ready", {})
	var logger := GyroLogger.get_instance()
	logger.enable()
	if project != null and project.settings != null:
		logger.log_info("Project started: " + project.settings.app_name)
	else:
		logger.log_info("Project started")
	_last_vp_size = get_viewport_rect().size
	_update_layout()
	_update_layout.call_deferred()
	if not get_viewport().size_changed.is_connected(_on_vp_size_changed):
		get_viewport().size_changed.connect(_on_vp_size_changed)

func _exit_tree() -> void:
	var logger := GyroLogger.get_instance()
	logger.disable()
	runtime.shutdown()
	runtime.host = null
	if runtime.object_system != null:
		runtime.object_system.clear_pool()

## Full logic restart without recreating the host: used by the IDE when
## switching edit <-> play. `run_logic = false` returns to edit state.
func restart_runtime(run_logic: bool) -> void:
	runtime.shutdown()
	stop_all_timers()
	clear_stage()
	apply_project_display()
	runtime = GyroEventRuntime.new()
	runtime.host = self
	if blueprint == null:
		blueprint = GyroEventBlueprint.new()
	runtime.setup(blueprint, scene)
	emit_update_events = run_logic and runtime.has_event("update")
	emit_input_events = run_logic and (runtime.has_event("input") or runtime.has_event("tap"))
	emit_tap_events = run_logic and runtime.has_event("tap")
	if run_logic:
		_setup_timers()
	if scene != null:
		SceneInstantiator.new(runtime).instantiate(scene)
	if not run_logic:
		apply_edit_input_policy()
	if run_logic and emit_ready_event:
		emit_event("ready", {})
	refresh_layout()

func _clear_color() -> Color:
	if project != null and project.settings != null:
		return Color(project.settings.clear_color)
	return Color.BLACK

#endregion

#region Input & events

func emit_event(type: String, payload: Dictionary) -> void:
	var logger := GyroLogger.get_instance()
	logger.log_debug("Event: " + type)
	runtime.emit_event(type, payload)

func _process(delta: float) -> void:
	if edit_mode:
		return
	if _app_paused:
		# FIXME: edit mode returns above without consuming the flag, so the
		# first play frame after a background pause emits a spurious resume.
		_app_paused = false
		emit_event("app_resumed", {})
	runtime.step_physics(delta)
	if emit_update_events:
		emit_event("update", {"delta": delta})

func _input(event: InputEvent) -> void:
	if edit_mode:
		return
	if get_meta("gyro_layout_active", false):
		return
	if event is InputEventMouseMotion:
		last_pointer = event.position
		return
	if event is InputEventKey:
		if emit_input_events:
			_emit_input_event(event)
		return
	if event is InputEventScreenDrag:
		last_pointer = event.position
		runtime.move_grab(screen_to_design(event.position))
		if runtime.has_event("drag"):
			var dpos := screen_to_design(event.position)
			emit_event("drag", {"x": dpos.x, "y": dpos.y, "dx": event.relative.x, "dy": event.relative.y})
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		var pressed := false
		var pos := Vector2.ZERO
		if event is InputEventScreenTouch:
			var touch := event as InputEventScreenTouch
			pressed = touch.pressed
			pos = touch.position
		else:
			var mouse := event as InputEventMouseButton
			if mouse.button_index != MOUSE_BUTTON_LEFT:
				return
			pressed = mouse.pressed
			pos = mouse.position
		last_pointer = pos
		if not pressed:
			runtime.release_grab()
			if _last_touch_name != "":
				var dpos := screen_to_design(pos)
				emit_event("obj_touch_end", {"node": _last_touch_name, "x": dpos.x, "y": dpos.y})
				_last_touch_name = ""
			return
		if _is_ui_click(pos):
			return
		var dpos := screen_to_design(pos)
		# Draggable grab wins over plain touch events.
		if runtime.try_grab(dpos):
			return
		var touched := _top_object_at(dpos)
		if touched != "":
			_last_touch_name = touched
			if runtime.has_event("obj_touch_begin"):
				emit_event("obj_touch_begin", {"node": touched, "x": dpos.x, "y": dpos.y})
		if emit_input_events:
			_emit_input_event(event)
		if emit_tap_events:
			_emit_tap_event(event)

## Widgets swallow touches so game logic never sees UI clicks.
func _is_ui_click(pos: Vector2) -> bool:
	if _stage_ui == null or not is_instance_valid(_stage_ui):
		return false
	for child in _stage_ui.get_children():
		if child is Control and is_instance_valid(child):
			var control := child as Control
			if control.visible and control.get_global_rect().has_point(pos):
				return true
	return false

## Topmost pickable object under a design-space point (z_index tie-break:
## later siblings win on equal z).
func _top_object_at(design_pos: Vector2) -> String:
	if _stage == null:
		return ""
	var scene_pos := design_pos + _stage.position
	var best_z := -9999
	var best_name := ""
	for ov in ObjectUtils.collect_objects(_stage):
		var node := ov as Node2D
		if node == null or not node.visible or node.name == "GameCamera":
			continue
		if node.has_meta("gyro_scene_root"):
			continue
		var aabb := runtime.object_system.get_aabb(node)
		if aabb.has_point(scene_pos):
			if node.z_index >= best_z:
				best_z = node.z_index
				best_name = node.name
	return best_name

func _emit_input_event(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed:
			emit_event("input", {"type": "key", "keycode": key.keycode, "unicode": key.unicode, "text": key.as_text()})
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed:
			var dpos := screen_to_design(mouse.position)
			emit_event("input", {"type": "mouse_button", "button": mouse.button_index, "x": dpos.x, "y": dpos.y})
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			var dpos := screen_to_design(touch.position)
			emit_event("input", {"type": "touch", "x": dpos.x, "y": dpos.y})

func _emit_tap_event(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			var dpos := screen_to_design(touch.position)
			emit_event("tap", {"x": dpos.x, "y": dpos.y})
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			var dpos := screen_to_design(mouse.position)
			emit_event("tap", {"x": dpos.x, "y": dpos.y})

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_app_paused = true
		emit_event("app_paused", {})

#endregion

#region Stage, editing & timers

## Drops every live node and pool entry; called before re-instantiation.
func clear_stage() -> void:
	_anchors.clear()
	_anchor_offsets.clear()
	if _stage != null:
		for c in _stage.get_children():
			_stage.remove_child(c)
			c.queue_free()
	if _stage_ui != null:
		for c in _stage_ui.get_children():
			_stage_ui.remove_child(c)
			c.queue_free()
	if runtime.object_system != null:
		runtime.object_system.clear_pool()
	runtime.invalidate_node_cache()

## Edit mode makes widgets inert so the viewport can pick and drag them.
func apply_edit_input_policy() -> void:
	if _stage_ui == null:
		return
	for c in _stage_ui.get_children():
		if c is Control:
			var ctrl := c as Control
			ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ctrl.focus_mode = Control.FOCUS_NONE

func set_layout_mode(on: bool) -> void:
	_layout_active = on
	get_tree().paused = on

func node_bbox(node: Node) -> Rect2:
	if node is Control:
		return Rect2(Vector2.ZERO, (node as Control).size)
	var visual := ObjectUtils.get_visual(node)
	if visual == null:
		return Rect2()
	var b := ObjectUtils.get_visual_bounds(visual)
	return Rect2(b.get("origin", Vector2.ZERO), b.get("size", Vector2.ZERO))

func stop_all_timers() -> void:
	for c in get_children():
		if c is Timer and c.has_meta("gyro_timer_name"):
			(c as Timer).stop()
			c.queue_free()

func add_timer(timer_name: String, wait_time: float, one_shot: bool, autostart: bool) -> void:
	if timer_name == "":
		return
	var timer := Timer.new()
	timer.wait_time = wait_time
	timer.one_shot = one_shot
	timer.set_meta("gyro_timer_name", timer_name)
	timer.timeout.connect(_on_timer_timeout.bind(timer_name))
	add_child(timer)
	if autostart:
		timer.start()

## Restart-with-same-name semantics: starting an existing timer replaces it.
func start_timer(timer_name: String, wait_time: float, one_shot: bool) -> void:
	stop_timer(timer_name)
	add_timer(timer_name, wait_time, one_shot, true)

func stop_timer(timer_name: String) -> void:
	for child in get_children():
		var timer := child as Timer
		if timer != null and timer.has_meta("gyro_timer_name") and str(timer.get_meta("gyro_timer_name")) == timer_name:
			timer.stop()
			timer.queue_free()

## Merges host-level timer configs with blueprint timers; blueprint wins on
## name collisions by insertion order (first registered stays).
func _setup_timers() -> void:
	var added: Dictionary = {}
	for config_value in timer_configs:
		var config := config_value as GyroTimerConfig
		if config == null or config.timer_name == "":
			continue
		if added.has(config.timer_name):
			continue
		added[config.timer_name] = true
		add_timer(config.timer_name, config.wait_time, config.one_shot, config.autostart)
	if blueprint != null:
		for config_value in blueprint.timers:
			var config := config_value as GyroTimerConfig
			if config == null or config.timer_name == "":
				continue
			if added.has(config.timer_name):
				continue
			added[config.timer_name] = true
			add_timer(config.timer_name, config.wait_time, config.one_shot, config.autostart)

func _on_timer_timeout(timer_name: String) -> void:
	runtime.on_timer_fired(timer_name)
	emit_event("timer", {"name": timer_name})

func _load_blueprint() -> void:
	if blueprint_path == "":
		return
	if not ResourceLoader.exists(blueprint_path):
		return
	var loaded := ResourceLoader.load(blueprint_path)
	if loaded is GyroEventBlueprint:
		blueprint = loaded

func get_stage() -> Node2D:
	return _stage

func get_stage_ui() -> Control:
	return _stage_ui

#endregion
