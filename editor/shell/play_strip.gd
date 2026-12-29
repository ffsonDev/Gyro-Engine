## Pull-down debug strip shown while the IDE runs a play session.
##
## Only the small marker is interactive: the rest of the control ignores the
## mouse so touches fall through to the game underneath. A tap toggles the
## bar, a vertical drag opens/closes it.
##
## Everything here uses PROCESS_MODE_ALWAYS and TWEEN_PAUSE_PROCESS because
## the tree is paused while the game is paused — the strip must stay usable.
class_name GyroPlayStrip
extends Control

signal peek_requested
signal pause_requested
signal stop_requested

var _marker: ColorRect
var _bar: PanelContainer
var _title: Label
var _pause_btn: Button
var _open := false
## Y coordinate where the current marker gesture started.
var _drag_start := 0.0
var _tw: Tween

const BAR_H := 40.0
const MARKER_W := 56.0
const MARKER_H := 7.0

#region Construction

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	offset_left = 0
	offset_right = 0
	offset_top = 0
	# Reserve room for both the bar and the marker below it.
	offset_bottom = BAR_H + MARKER_H + 8
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 200
	_bar = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.08, 0.10, 0.94)
	style.border_width_bottom = 1
	style.border_color = DesignTokens.COLOR_BORDER
	style.content_margin_left = 10
	style.content_margin_right = 10
	_bar.add_theme_stylebox_override("panel", style)
	_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_bar.offset_bottom = BAR_H
	# Starts hidden above the top edge; set_open() slides it in.
	_bar.position.y = -BAR_H
	add_child(_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_bar.add_child(row)
	_title = Label.new()
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", GyroUI.fs(15))
	row.add_child(_title)
	var eye := GyroUI.icon_button("res://ui/icons/eye.svg", GyroUI.fs(18), 8)
	eye.process_mode = Node.PROCESS_MODE_ALWAYS
	eye.pressed.connect(func(): peek_requested.emit())
	row.add_child(eye)
	_pause_btn = GyroUI.icon_button("res://ui/icons/pause.svg", GyroUI.fs(18), 8)
	_pause_btn.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_btn.pressed.connect(func(): pause_requested.emit())
	row.add_child(_pause_btn)
	var stop := GyroUI.icon_button("res://ui/icons/stop.svg", GyroUI.fs(18), 8)
	stop.process_mode = Node.PROCESS_MODE_ALWAYS
	stop.pressed.connect(func(): stop_requested.emit())
	row.add_child(stop)
	_marker = ColorRect.new()
	_marker.color = Color(1, 1, 1, 0.28)
	_marker.custom_minimum_size = Vector2(MARKER_W, MARKER_H)
	_marker.size = Vector2(MARKER_W, MARKER_H)
	_marker.mouse_filter = Control.MOUSE_FILTER_STOP
	_marker.process_mode = Node.PROCESS_MODE_ALWAYS
	_marker.gui_input.connect(_on_marker_input)
	add_child(_marker)
	resized.connect(_place_marker)
	_place_marker()

#endregion

#region Public state

func set_title(text: String) -> void:
	_title.text = text + "  [DEBUG RUN]"

## Pause is shown as a highlighted background on the pause button.
func set_paused(on: bool) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = DesignTokens.COLOR_ACCENT_SOFT if on else Color(0, 0, 0, 0)
	style.set_corner_radius_all(DesignTokens.RADIUS_SM)
	_pause_btn.add_theme_stylebox_override("normal", style)

func set_open(on: bool, animate := true) -> void:
	_open = on
	if _tw != null and _tw.is_valid():
		_tw.kill()
	var target := 0.0 if on else -BAR_H
	if animate:
		_tw = create_tween()
		# Keeps the slide animating while the game tree is paused.
		_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_tw.tween_property(_bar, "position:y", target, DesignTokens.ANIM_NORMAL).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		_bar.position.y = target
	_place_marker()

## Marker sits under the bar when open, at the very top when closed.
func _place_marker() -> void:
	_marker.position = Vector2((size.x - MARKER_W) * 0.5, BAR_H if _open else 2.0)

#endregion

#region Marker gesture

## Release: a short movement is a tap (toggle), a longer one is a directional
## open/close. Drag: reacts past a larger threshold to avoid jitter.
func _on_marker_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event.pressed:
			_drag_start = event.position.y
		else:
			var delta: int = event.position.y - _drag_start
			if absf(delta) < 8.0:
				set_open(not _open)
			elif delta > 12.0:
				set_open(true)
			elif delta < -12.0:
				set_open(false)
	elif event is InputEventScreenDrag or event is InputEventMouseMotion:
		var delta: int = event.position.y - _drag_start
		if delta > 16.0 and not _open:
			set_open(true)
		elif delta < -16.0 and _open:
			set_open(false)

#endregion
