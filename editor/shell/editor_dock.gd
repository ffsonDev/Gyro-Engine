## Base panel for every IDE dock: a header (title + optional search / add /
## menu buttons) and an empty [member body] container.
##
## Subclasses build their UI in `_init` right after `super()`, which is why
## the chrome is constructed in the constructor rather than in `_ready`.
## [member axis] tells the paired [GyroDockSplitter] which dimension it owns;
## the perpendicular one can still be pinned via [method pin_axis].
class_name GyroEditorDock
extends PanelContainer

signal add_pressed
signal search_pressed
signal menu_pressed
signal open_changed(is_open: bool)

var title_label: Label
var add_button: Button
var search_button: Button
var menu_button: Button
## Content container subclasses fill with their own controls.
var body: VBoxContainer
## "x" = side dock (width driven), "y" = stacked dock (height driven).
var axis := "x"
## Preferred size along [member axis]; read by the splitter on configure().
var expanded_size := 240.0
var splitter: GyroDockSplitter
var pinned := false
var pinned_size := 0.0
var _open := true

#region Construction

func _init(dock_title: String, dock_axis := "x", with_add := false, with_search := false, with_menu := false) -> void:
	axis = dock_axis
	clip_contents = true
	add_theme_stylebox_override("panel", _panel_style())
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 3)
	header.custom_minimum_size = Vector2(0, GyroUI.sz(32))
	root.add_child(header)
	title_label = Label.new()
	title_label.text = dock_title
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.add_theme_font_size_override("font_size", GyroUI.fs(13))
	title_label.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	# The title must not swallow clicks meant for the header buttons.
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(title_label)
	if with_search:
		search_button = GyroUI.icon_button("res://ui/icons/search.svg", GyroUI.fs(15), 8)
		search_button.custom_minimum_size = Vector2(30, 30)
		search_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		search_button.pressed.connect(func(): search_pressed.emit())
		header.add_child(search_button)
	if with_add:
		add_button = GyroUI.icon_button("res://ui/icons/plus.svg", GyroUI.fs(15), 8)
		add_button.custom_minimum_size = Vector2(30, 30)
		add_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_button.pressed.connect(func(): add_pressed.emit())
		header.add_child(add_button)
	if with_menu:
		menu_button = GyroUI.icon_button("res://ui/icons/more.svg", GyroUI.fs(15), 8)
		menu_button.custom_minimum_size = Vector2(30, 30)
		menu_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		menu_button.pressed.connect(func(): menu_pressed.emit())
		header.add_child(menu_button)
	body = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	root.add_child(body)
	if axis == "x":
		custom_minimum_size = Vector2(expanded_size, 0)
		size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	else:
		size_flags_vertical = Control.SIZE_EXPAND_FILL
	set_menu_enabled(false)

## The header "more" needs a selection. It is disabled, not hidden, so the
## header never reflows when the selection changes.
func set_menu_enabled(on: bool) -> void:
	if menu_button == null or not is_instance_valid(menu_button):
		return
	menu_button.disabled = not on
	menu_button.modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.28)
	menu_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if on else Control.CURSOR_FORBIDDEN

#endregion

#region Open state

func _on_splitter_collapsed(is_collapsed: bool) -> void:
	_open = not is_collapsed
	open_changed.emit(_open)

## The splitter is the source of truth once it exists; `_open` is only a
## fallback for docks that were never wired to one.
func is_open() -> bool:
	if splitter != null and is_instance_valid(splitter):
		return not splitter.collapsed
	return _open

func set_open(on: bool, animate := true) -> void:
	_open = on
	if splitter != null and is_instance_valid(splitter):
		splitter.set_collapsed(not on, animate)
		return
	visible = on

#endregion

#region Sizing

## Fixes the size along the dock's own axis. Vertical docks switch to
## SHRINK_BEGIN so the container stops stretching them back.
func pin_size(value: float) -> void:
	if axis == "y":
		pinned = true
		pinned_size = value
		size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		custom_minimum_size.y = value
	else:
		custom_minimum_size.x = value

## Cross-axis case: a splitter may drive the dimension the dock does not own
## (e.g. a vertical splitter stacked above a horizontal dock).
func pin_axis(value: float, split_axis: String) -> void:
	if split_axis == axis:
		pin_size(value)
		return
	if split_axis == "x":
		custom_minimum_size.x = value
	else:
		size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		custom_minimum_size.y = value

#endregion

#region Style

func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = DesignTokens.COLOR_SURFACE_1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = DesignTokens.COLOR_BORDER
	style.content_margin_left = 6
	style.content_margin_right = 5
	style.content_margin_top = 2
	style.content_margin_bottom = 4
	return style

#endregion
