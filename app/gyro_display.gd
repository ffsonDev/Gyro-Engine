## Applies project display & runtime settings to the engine.
##
## Two usage modes:
## - [method apply_project] — persistent application (app start, settings
##   change): window scale/aspect, fps/physics/vsync/volume and orientation;
## - [method push_runtime] / [method pop_runtime] — a temporary override for
##   an IDE play session. push snapshots the current engine state once, so a
##   nested push never clobbers the editor's own values; pop restores them.
##
## Volume is applied to the master audio bus (index 0); silence is encoded as
## -80 dB because 0 dB would mean "full volume".
class_name GyroDisplay
extends RefCounted

## Snapshot of engine state taken by the first [method push_runtime].
static var _saved := {}

## True while a play-session override is active (editor chrome uses this).
static func is_overridden() -> bool:
	return not _saved.is_empty()

#region Window & scale

static func aspect_constant(value: String) -> int:
	match value:
		"ignore": return Window.CONTENT_SCALE_ASPECT_IGNORE
		"keep_width": return Window.CONTENT_SCALE_ASPECT_KEEP_WIDTH
		"keep_height": return Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
		"expand": return Window.CONTENT_SCALE_ASPECT_EXPAND
		_: return Window.CONTENT_SCALE_ASPECT_KEEP

static func _window() -> Window:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root
	return null

## Re-derives [member GyroUI.ui_scale] from the real window size; called after
## every scale/aspect change so editor metrics follow the new letterbox.
static func _refresh_ui_scale() -> void:
	var win := _window()
	if win != null:
		GyroUI.init_scale(win.get_visible_rect().size)

## The stretch pipeline supports canvas_items only (see GyroProjectJSON).
static func _apply_window(s: GyroProjectSettings) -> void:
	var win := _window()
	if win == null:
		return
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = aspect_constant(s.stretch_aspect)
	win.content_scale_size = Vector2i(s.design_size())
	win.content_scale_factor = clampf(s.stretch_scale, 0.25, 4.0)

#endregion

#region Runtime settings

static func _apply_runtime(s: GyroProjectSettings) -> void:
	Engine.max_fps = maxi(0, s.fps_target)
	Engine.physics_ticks_per_second = clampi(s.physics_ticks, 20, 240)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if s.vsync else DisplayServer.VSYNC_DISABLED)
	var v := clampf(s.default_volume, 0.0, 1.0)
	AudioServer.set_bus_volume_db(0, -80.0 if v <= 0.0 else linear_to_db(v))

## Full application: window + runtime + orientation + UI scale.
static func apply_project(s: GyroProjectSettings) -> void:
	if s == null:
		return
	_apply_window(s)
	_apply_runtime(s)
	GyroUI.set_orientation(s.orientation)
	_refresh_ui_scale()

#endregion

#region Play-session override

## Snapshots engine state on the FIRST push only, so stopping a run always
## returns the editor to its pre-play values even after several runs.
static func push_runtime(s: GyroProjectSettings) -> void:
	if s == null:
		return
	var win := _window()
	if _saved.is_empty():
		_saved = {
			"fps": Engine.max_fps,
			"ticks": Engine.physics_ticks_per_second,
			"vsync": DisplayServer.window_get_vsync_mode(),
			"volume": AudioServer.get_bus_volume_db(0),
			"mode": win.content_scale_mode if win != null else 0,
			"aspect": win.content_scale_aspect if win != null else 0,
			"size": win.content_scale_size if win != null else Vector2i(480, 480),
			"factor": win.content_scale_factor if win != null else 1.0,
		}
	_apply_window(s)
	_apply_runtime(s)
	_refresh_ui_scale()

static func pop_runtime() -> void:
	if _saved.is_empty():
		return
	Engine.max_fps = int(_saved.fps)
	Engine.physics_ticks_per_second = int(_saved.ticks)
	DisplayServer.window_set_vsync_mode(int(_saved.vsync))
	AudioServer.set_bus_volume_db(0, float(_saved.volume))
	var win := _window()
	if win != null:
		win.content_scale_mode = int(_saved.mode)
		win.content_scale_aspect = int(_saved.aspect)
		win.content_scale_size = _saved.size
		win.content_scale_factor = float(_saved.factor)
	_saved.clear()
	_refresh_ui_scale()

#endregion
