## Virtual camera controller.
##
## Gyro scenes have no Camera2D node: the "camera" is emulated by moving and
## scaling the Stage itself. The look-at point comes from the last command
## (the three sources are mutually exclusive):
## 1. a scene node of type `camera_2d` — its settings live in `gyro_camera_*`
##    metas written by SceneInstantiator._make_camera;
## 2. [code]CameraFollow[/code] — tracks a node by name;
## 3. [code]SetCameraPosition[/code] — a manual point.
##
## Parallax layers get a per-frame compensation offset so they scroll slower
## (or stay glued to the screen) relative to the world.
class_name CameraSystem
extends GyroSystem

## Followed node name; "" disables follow mode.
var camera_follow := ""
## Follow smoothing; values <= 0 snap instantly.
var camera_smooth := 5.0
## node name -> parallax factor: 0 moves with the world, 1 stays on screen.
var parallax := {}
var _manual_pos := Vector2.ZERO
var _has_manual := false
## Smoothed look-at point in design coordinates.
var _design := Vector2.ZERO
var _node_camera: Node2D = null

func setup() -> void:
	if host != null:
		_design = host.design_size * 0.5

#region Node camera lookup

## Returns the first active scene camera node, or null. The result is cached
## until the cached node disappears or gets deactivated.
func _find_node_camera() -> Node2D:
	if _node_camera != null and is_instance_valid(_node_camera) and _node_camera.has_meta("gyro_camera"):
		if bool(_node_camera.get_meta("gyro_camera_active", true)):
			return _node_camera
		return null
	_node_camera = null
	var stage := runtime._get_stage()
	if stage == null:
		return null
	return _scan_camera(stage, 0)

## Recursive search; depth-capped so pathological trees cannot hang a frame.
func _scan_camera(node: Node, depth: int) -> Node2D:
	if depth > 20:
		return null
	for c in node.get_children():
		if c is Node2D and c.has_meta("gyro_camera") and bool(c.get_meta("gyro_camera_active", true)):
			_node_camera = c as Node2D
			return _node_camera
		var found := _scan_camera(c, depth + 1)
		if found != null:
			return found
	return null

#endregion

#region Per-frame update

## Recomputes the smoothed look-at point and applies it to the Stage
## transform; then shifts every parallax layer against the camera delta.
func step(delta: float) -> void:
	if host == null:
		return
	var stage := runtime._get_stage()
	if stage == null:
		return
	var center := host.design_size * 0.5
	var desired := center
	var smooth := camera_smooth
	var zoom := 1.0
	var limits := Rect2()
	var has_limits := false
	var cam := _find_node_camera()
	if cam != null:
		desired = cam.position + (cam.get_meta("gyro_camera_offset") as Vector2 if cam.has_meta("gyro_camera_offset") else Vector2.ZERO)
		zoom = float(cam.get_meta("gyro_camera_zoom", 1.0))
		smooth = float(cam.get_meta("gyro_camera_smooth", 5.0))
		if cam.has_meta("gyro_camera_limits"):
			limits = cam.get_meta("gyro_camera_limits") as Rect2
			has_limits = true
	elif camera_follow != "":
		var target := runtime._get_target_node(camera_follow) as Node2D
		if target != null:
			desired = target.position
	elif _has_manual:
		desired = _manual_pos
	if smooth <= 0.0:
		_design = desired
	else:
		_design = _design.lerp(desired, clampf(smooth * delta, 0.0, 1.0))
	if has_limits and limits.size.x > 0.0 and limits.size.y > 0.0:
		_design.x = clampf(_design.x, limits.position.x, limits.end.x)
		_design.y = clampf(_design.y, limits.position.y, limits.end.y)
	# FIXME: while any camera source is active the Stage transform is owned
	# here, which overrides the embed letterbox scale applied by
	# GyroEventHost._update_layout (IDE play). Standalone player mode is
	# unaffected because view_scale == ONE there.
	stage.scale = Vector2(zoom, zoom)
	stage.position = host.world_offset + (center - _design * zoom)
	# Parallax compensation: (1 - factor) of the camera delta, per axis.
	for key in parallax.keys():
		var layer := runtime._get_target_node(str(key)) as Node2D
		if layer != null:
			var f: Vector2 = parallax[key]
			layer.position = (_design - center) * (Vector2.ONE - f) * zoom

#endregion

#region Actions

func execute(action: GyroAction, payload: Dictionary) -> void:
	match action.type:
		"SetCameraPosition":
			# Manual mode cancels follow: the two sources are exclusive.
			camera_follow = ""
			_has_manual = true
			_manual_pos = Vector2(
				runtime._to_float(runtime._resolve_value(action.data.get("x", 0), payload)),
				runtime._to_float(runtime._resolve_value(action.data.get("y", 0), payload))
			)
		"CameraFollow":
			camera_follow = str(runtime._resolve_value(action.data.get("node", ""), payload))
			camera_smooth = runtime._to_float(runtime._resolve_value(action.data.get("smooth", 5), payload))
			_has_manual = false
		"SetParallax":
			var object_name := runtime._name_from_value(runtime._resolve_value(action.data.get("node", ""), payload))
			if object_name == "":
				return
			# Block UI uses percent; stored as 0..1 factors.
			parallax[object_name] = Vector2(
				clampf(runtime._to_float(runtime._resolve_value(action.data.get("x", 100), payload)), 0.0, 100.0) / 100.0,
				clampf(runtime._to_float(runtime._resolve_value(action.data.get("y", 100), payload)), 0.0, 100.0) / 100.0
			)

#endregion
