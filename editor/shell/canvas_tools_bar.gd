## Toolbar above the block canvas.
##
## Undo/redo are forwarded to the IDE screen (which owns both undo stacks);
## zoom and fit act directly on [GyroBlockCanvas]. The zoom readout follows
## [signal GyroBlockCanvas.view_changed], so pinch/wheel zoom stays in sync
## with the buttons.
class_name GyroCanvasToolsBar
extends PanelContainer

signal undo_requested
signal redo_requested

var _canvas: GyroBlockCanvas
var _zoom_label: Label
var _undo_btn: Button
var _redo_btn: Button

#region Construction

func _ready() -> void:
	custom_minimum_size = Vector2(0, GyroUI.sz(40))
	var st := StyleBoxFlat.new()
	st.bg_color = DesignTokens.COLOR_SURFACE_1
	st.border_width_bottom = 1
	st.border_color = DesignTokens.COLOR_BORDER
	st.content_margin_left = 6
	st.content_margin_right = 6
	st.content_margin_top = 3
	st.content_margin_bottom = 3
	add_theme_stylebox_override("panel", st)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	add_child(row)
	_undo_btn = _tool_btn("res://ui/icons/undo.svg", GyroLang.t("ed.undo"))
	_undo_btn.pressed.connect(func(): undo_requested.emit())
	row.add_child(_undo_btn)
	_redo_btn = _tool_btn("res://ui/icons/redo.svg", GyroLang.t("ed.redo"))
	_redo_btn.pressed.connect(func(): redo_requested.emit())
	row.add_child(_redo_btn)
	# Pushes the zoom group to the right edge; edit tools stay on the left.
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	var minus := _text_btn("−")
	minus.tooltip_text = GyroLang.t("ed.move_down")
	minus.pressed.connect(func():
		if _canvas != null:
			_canvas.zoom_step(1.0 / 1.25)
	)
	row.add_child(minus)
	_zoom_label = Label.new()
	_zoom_label.text = "100%"
	_zoom_label.custom_minimum_size = Vector2(46, 0)
	_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_zoom_label.add_theme_font_size_override("font_size", GyroUI.fs(12))
	_zoom_label.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_SECONDARY)
	_zoom_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_zoom_label)
	var plus := _text_btn("+")
	plus.tooltip_text = GyroLang.t("ed.move_up")
	plus.pressed.connect(func():
		if _canvas != null:
			_canvas.zoom_step(1.25)
	)
	row.add_child(plus)
	var fit := _tool_btn("res://ui/icons/fit_view.svg", GyroLang.t("ed.fit"))
	fit.pressed.connect(func():
		if _canvas != null:
			_canvas.fit_view()
	)
	row.add_child(fit)

#endregion

#region Binding & state

func setup(canvas: GyroBlockCanvas) -> void:
	_canvas = canvas
	_canvas.view_changed.connect(_refresh_zoom)
	_refresh_zoom()
	set_undo_state(false, false)

func _refresh_zoom() -> void:
	if _canvas != null and _zoom_label != null:
		_zoom_label.text = str(int(round(_canvas.zoom * 100.0))) + "%"

## Driven by the shell whenever either undo stack changes.
func set_undo_state(can_undo: bool, can_redo: bool) -> void:
	_set_enabled(_undo_btn, can_undo)
	_set_enabled(_redo_btn, can_redo)

## Disabled buttons are dimmed and show a forbidden cursor instead of
## silently swallowing clicks.
func _set_enabled(b: Button, on: bool) -> void:
	if b == null or not is_instance_valid(b):
		return
	b.disabled = not on
	b.modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.3)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if on else Control.CURSOR_FORBIDDEN

#endregion

#region Button factories

## Icon lives in a child TextureRect (not Button.icon) so it can be tinted
## independently of the button background.
func _tool_btn(path: String, tooltip: String) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tooltip
	var side := GyroUI.sz(34)
	b.custom_minimum_size = Vector2(side, side)
	var n := StyleBoxFlat.new()
	n.bg_color = DesignTokens.COLOR_SURFACE_1
	n.set_corner_radius_all(8)
	n.set_border_width_all(1)
	n.border_color = DesignTokens.COLOR_BORDER
	b.add_theme_stylebox_override("normal", n)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = DesignTokens.COLOR_SURFACE_2
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	# Reuse the normal box so a disabled tool keeps the flat toolbar look.
	b.add_theme_stylebox_override("disabled", n)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var rect := TextureRect.new()
	rect.texture = load(path)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate = DesignTokens.COLOR_TEXT_SECONDARY
	rect.set_anchors_preset(Control.PRESET_CENTER)
	var half := GyroUI.fs(16) * 0.5
	rect.offset_left = -half
	rect.offset_top = -half
	rect.offset_right = half
	rect.offset_bottom = half
	b.add_child(rect)
	return b

func _text_btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	var side := GyroUI.sz(34)
	b.custom_minimum_size = Vector2(side, side)
	b.add_theme_font_size_override("font_size", GyroUI.fs(16))
	b.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_SECONDARY)
	b.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
	var n := StyleBoxFlat.new()
	n.bg_color = DesignTokens.COLOR_SURFACE_1
	n.set_corner_radius_all(8)
	n.set_border_width_all(1)
	n.border_color = DesignTokens.COLOR_BORDER
	b.add_theme_stylebox_override("normal", n)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = DesignTokens.COLOR_SURFACE_2
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

#endregion
