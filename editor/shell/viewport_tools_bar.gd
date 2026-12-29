## Toolbar above the scene viewport.
##
## View toggles (grid, design frame, snap) and the anchor popup are forwarded
## to [GyroViewportPanel]; undo/redo go to the IDE screen. Toggle highlighting
## is refreshed from [signal GyroViewportPanel.tools_changed], zoom readout
## from [signal GyroViewportPanel.view_changed].
class_name GyroViewportToolsBar
extends PanelContainer

signal undo_requested
signal redo_requested

var _vp: GyroViewportPanel
var _undo_btn: Button
var _redo_btn: Button
var _anchors_btn: Button
var _grid_btn: Button
var _frame_btn: Button
var _snap_btn: Button
## Small corner badge showing the active snap step in pixels.
var _snap_badge: Label
var _zoom_label: Label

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
	_anchors_btn = _tool_btn("res://ui/icons/layout.svg", GyroLang.t("ed.anchors"))
	_anchors_btn.pressed.connect(func():
		if _vp != null:
			_vp.open_anchor_pop()
	)
	row.add_child(_anchors_btn)
	_grid_btn = _tool_btn("res://ui/icons/grid.svg", GyroLang.t("ed.grid"))
	_grid_btn.pressed.connect(func():
		if _vp != null:
			_vp.set_grid(not _vp.grid_enabled)
	)
	row.add_child(_grid_btn)
	_frame_btn = _tool_btn("res://ui/icons/frame.svg", GyroLang.t("ed.frame"))
	_frame_btn.pressed.connect(func():
		if _vp != null:
			_vp.set_frame(not _vp.frame_enabled)
	)
	row.add_child(_frame_btn)
	_snap_btn = _tool_btn("res://ui/icons/magnet.svg", GyroLang.t("ed.snap"))
	_snap_btn.pressed.connect(func():
		if _vp != null:
			_vp.cycle_snap()
	)
	row.add_child(_snap_btn)
	_snap_badge = Label.new()
	_snap_badge.add_theme_font_size_override("font_size", GyroUI.fs(9))
	_snap_badge.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
	_snap_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(0, 0, 0, 0.65)
	bs.set_corner_radius_all(6)
	bs.content_margin_left = 3
	bs.content_margin_right = 3
	_snap_badge.add_theme_stylebox_override("normal", bs)
	# Anchored inside the snap button, so it never affects the row layout.
	_snap_badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_snap_badge.offset_left = -24
	_snap_badge.offset_top = -15
	_snap_badge.offset_right = -1
	_snap_badge.offset_bottom = -1
	_snap_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_snap_badge.visible = false
	_snap_btn.add_child(_snap_badge)
	# View tools on the left, zoom group pinned to the right.
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	var minus := _text_btn("−")
	minus.pressed.connect(func():
		if _vp != null:
			_vp.zoom_step(1.0 / 1.25)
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
	plus.pressed.connect(func():
		if _vp != null:
			_vp.zoom_step(1.25)
	)
	row.add_child(plus)
	var fit := _tool_btn("res://ui/icons/fit_view.svg", GyroLang.t("ed.fit"))
	fit.pressed.connect(func():
		if _vp != null:
			_vp.fit_view()
	)
	row.add_child(fit)

#endregion

#region Binding & state

func setup(vp: GyroViewportPanel) -> void:
	_vp = vp
	_vp.tools_changed.connect(_refresh)
	_vp.view_changed.connect(_refresh_zoom)
	_refresh()
	_refresh_zoom()
	set_undo_state(false, false)

func _refresh() -> void:
	if _vp == null:
		return
	_set_active(_grid_btn, _vp.grid_enabled)
	_set_active(_frame_btn, _vp.frame_enabled)
	_set_active(_snap_btn, _vp.snap_enabled)
	_snap_badge.visible = _vp.snap_enabled
	_snap_badge.text = str(int(_vp.snap_step))

func _refresh_zoom() -> void:
	if _vp != null:
		_zoom_label.text = str(int(round(_vp.zoom * 100.0))) + "%"

## Driven by the shell whenever the scene undo stack changes.
func set_undo_state(can_undo: bool, can_redo: bool) -> void:
	_set_enabled(_undo_btn, can_undo)
	_set_enabled(_redo_btn, can_redo)

func _set_enabled(b: Button, on: bool) -> void:
	if b == null or not is_instance_valid(b):
		return
	b.disabled = not on
	b.modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.3)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if on else Control.CURSOR_FORBIDDEN

## Mutates the button's own normal StyleBox in place (each button owns its
## instance) and tints the child icon, so no style rebuild is needed.
func _set_active(b: Button, on: bool) -> void:
	var n := b.get_theme_stylebox("normal") as StyleBoxFlat
	if n != null:
		n.bg_color = DesignTokens.COLOR_ACCENT_SOFT if on else DesignTokens.COLOR_SURFACE_1
		n.border_color = DesignTokens.COLOR_TEXT_SECONDARY if on else DesignTokens.COLOR_BORDER
	var rect := b.get_child(0) as TextureRect
	if rect != null:
		rect.modulate = Color.WHITE if on else DesignTokens.COLOR_TEXT_SECONDARY

#endregion

#region Button factories

## Icon lives in a child TextureRect so [_set_active] can tint it without
## touching the button background.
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
	# Shares the normal box: disabled tools keep the flat toolbar look and
	# follow any later highlight change made by _set_active.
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
