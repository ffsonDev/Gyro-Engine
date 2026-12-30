## Bottom-sheet expression editor with a token catalog and inline autocomplete.
##
## The sheet is reparented to the tree root while open ([method _attach_top])
## so it covers the whole window regardless of which dock opened it, and moved
## back on close. Height adapts to orientation; the soft keyboard is accounted
## for by the sheet geometry, and the handle can be dragged down to dismiss.
##
## Text is returned raw through [signal accepted]; parsing into a value happens
## in [method GyroBlockEditor._parse_field].
class_name GyroExprEditor
extends Control

signal accepted(text: String)
signal functions_requested

const SNIPPETS_PATH := "user://gyro_expr_snippets.json"
## Above every dock, dialog and play strip.
const LAYER := 200
const MIN_SHEET_H := 168.0
## Drag distance past which releasing the handle closes the sheet.
const DISMISS_DRAG := 72.0
const HANDLE_H := 20.0

#region Token catalog

const CATEGORIES := [
	{"id": "funcs", "key": "expr_funcs"},
	{"id": "mine", "key": "expr_functions_mine"},
	{"id": "vars", "key": "expr_vars"},
	{"id": "params", "key": "expr_cat_params"},
	{"id": "payload", "key": "expr_cat_payload"},
	{"id": "objects", "key": "expr_cat_objects"},
	{"id": "ops", "key": "expr_logic"},
	{"id": "snips", "key": "expr_cat_snips"},
]

## [insert text, display label]. Inserts end with "(" so the caret lands inside
## the argument list; zero-arg functions insert the full call.
const FUNCS := [
	["min(", "min(a, b)"],
	["max(", "max(a, b)"],
	["abs(", "abs(a)"],
	["round(", "round(a)"],
	["floor(", "floor(a)"],
	["ceil(", "ceil(a)"],
	["sign(", "sign(a)"],
	["clamp(", "clamp(v, min, max)"],
	["sqrt(", "sqrt(a)"],
	["pow(", "pow(a, b)"],
	["lerp(", "lerp(a, b, t)"],
	["map(", "map(v, a1, a2, b1, b2)"],
	["rand(", "rand(a, b)"],
	["randi(", "randi(a, b)"],
	["chance(", "chance(p)"],
	["sin(", "sin(deg)"],
	["cos(", "cos(deg)"],
	["tan(", "tan(deg)"],
	["atan2(", "atan2(y, x)"],
	["pi()", "pi()"],
	["len(", "len(text)"],
	["num(", "num(value)"],
	["text(", "text(value)"],
	["text_round(", "text_round(v, digits)"],
	["upper(", "upper(text)"],
	["lower(", "lower(text)"],
	["contains(", "contains(text, part)"],
	["substr(", "substr(text, from, len)"],
	["time()", "time()"],
	["now()", "now()"],
	["screen_w()", "screen_w()"],
	["screen_h()", "screen_h()"],
	["design_w()", "design_w()"],
	["design_h()", "design_h()"],
	["center_x()", "center_x()"],
	["center_y()", "center_y()"],
	["offset_x()", "offset_x()"],
	["offset_y()", "offset_y()"],
	["pointer_x()", "pointer_x()"],
	["pointer_y()", "pointer_y()"],
	["obj_x(", "obj_x(name)"],
	["obj_y(", "obj_y(name)"],
	["obj_w(", "obj_w(name)"],
	["obj_h(", "obj_h(name)"],
	["obj_rot(", "obj_rot(name)"],
	["vel_x(", "vel_x(name)"],
	["vel_y(", "vel_y(name)"],
	["dist(", "dist(a, b)"],
	["angle_to(", "angle_to(a, b)"],
	["exists(", "exists(name)"],
]

## Keys the runtime actually puts into event payloads.
const PAYLOAD_KEYS := [
	"x", "y", "dx", "dy", "value", "name", "old", "new",
	"a", "b", "status", "body", "keycode", "type", "text",
	"button", "unicode", "error", "op", "path",
]

## Binary operators insert with surrounding spaces; labels stay compact.
const OPS := [
	[" == ", "=="], [" != ", "!="], [" < ", "<"], [" <= ", "<="],
	[" > ", ">"], [" >= ", ">="], [" + ", "+"], [" - ", "-"],
	[" * ", "*"], [" / ", "/"], [" % ", "%"],
	[" and ", "and"], [" or ", "or"], ["not ", "not"],
	[" && ", "&&"], [" || ", "||"], ["!", "!"],
	["(", "("], [")", ")"], [", ", ","],
	["true", "true"], ["false", "false"],
]

const SNIPPETS := [
	"clamp($var.hp, 0, 100)",
	"rand(0, 100)",
	"randi(1, 6)",
	"dist(\"player\", \"enemy\")",
	"lerp(0, 100, 0.5)",
	"map($var.hp, 0, 100, 0, 1)",
	"text_round($var.score / 3, 1)",
	"round($var.score / 10) * 10",
	"obj_x(\"player\") + 50",
	"$payload.x",
	"$var.hp > 0 and $var.hp < 100",
	"exists(\"boss\")",
]

#endregion

var _var_names: Array = []
var _param_names: Array = []
var _object_names: Array = []
var _user_snippets: Array = []
var _category := "funcs"
var _query := ""
## True while the close animation runs; guards input and re-entrancy.
var _closing := false
## Original parent, restored by [_detach_top].
var _home: Node = null
var _scrim: ColorRect
var _sheet: PanelContainer
var _handle: Control
var _pill: ColorRect
var _title: Label
var _edit: LineEdit
var _auto_scroll: ScrollContainer
var _auto_row: HBoxContainer
var _chip_scroll: ScrollContainer
var _chips: HBoxContainer
var _head_row: HBoxContainer
var _head_label: Label
var _head_action: Button
var _search: LineEdit
var _list_scroll: ScrollContainer
var _list: VBoxContainer
var _ok: Button
var _cancel: Button
var _full := Vector2(480, 720)
var _portrait := true
var _sheet_h := 0.0
## Current slide offset: 0 = fully open, _sheet_h = fully hidden.
var _slide := 0.0
var _tw: Tween
var _drag_active := false
var _drag_start := 0.0
var _drag_base := 0.0
var _touch_index := -1

#region Construction & styling

func _ready() -> void:
	visible = false
	z_index = LAYER
	# Must stay interactive while the IDE pauses the tree during play.
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(false)
	_home = get_parent()
	_load_snippets()
	_build()
	apply_lang()

func _build() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(0, 0, 0, 0)
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_scrim.gui_input.connect(func(e: InputEvent):
		if GyroUI.is_tap(e):
			close()
	)
	add_child(_scrim)
	_sheet = PanelContainer.new()
	_sheet.clip_contents = true
	_sheet.add_theme_stylebox_override("panel", _sheet_style())
	add_child(_sheet)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sheet.add_child(root)
	_handle = Control.new()
	_handle.custom_minimum_size = Vector2(0, GyroUI.sz(int(HANDLE_H)))
	_handle.mouse_filter = Control.MOUSE_FILTER_STOP
	_handle.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	_handle.gui_input.connect(_on_handle_input)
	root.add_child(_handle)
	_pill = ColorRect.new()
	_pill.color = Color(1, 1, 1, 0.22)
	_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill.set_anchors_preset(Control.PRESET_CENTER)
	_pill.offset_left = -26
	_pill.offset_right = 26
	_pill.offset_top = -2
	_pill.offset_bottom = 2
	_handle.add_child(_pill)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	root.add_child(head)
	_title = Label.new()
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.add_theme_font_size_override("font_size", GyroUI.fs(17))
	_title.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
	head.add_child(_title)
	var close_btn := GyroUI.icon_button("res://ui/icons/close.svg", GyroUI.fs(16), 14)
	close_btn.pressed.connect(close)
	head.add_child(close_btn)
	_edit = _field()
	_edit.custom_minimum_size = Vector2(0, GyroUI.sz(48))
	_edit.add_theme_font_size_override("font_size", GyroUI.fs(18))
	_edit.clear_button_enabled = true
	_edit.text_changed.connect(func(_t: String): _refresh_autocomplete())
	_edit.text_submitted.connect(func(_t: String): _accept())
	root.add_child(_edit)
	_auto_scroll = ScrollContainer.new()
	_auto_scroll.custom_minimum_size = Vector2(0, GyroUI.sz(36))
	_auto_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_auto_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_auto_scroll.visible = false
	root.add_child(_auto_scroll)
	_auto_row = HBoxContainer.new()
	_auto_row.add_theme_constant_override("separation", 4)
	_auto_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_auto_scroll.add_child(_auto_row)
	var auto_touch := GyroTouchScroll.new()
	add_child(auto_touch)
	auto_touch.horizontal = true
	auto_touch.setup(_auto_scroll)
	_chip_scroll = ScrollContainer.new()
	_chip_scroll.custom_minimum_size = Vector2(0, GyroUI.sz(38))
	_chip_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_chip_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(_chip_scroll)
	_chips = HBoxContainer.new()
	_chips.add_theme_constant_override("separation", 4)
	_chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chip_scroll.add_child(_chips)
	var chip_touch := GyroTouchScroll.new()
	add_child(chip_touch)
	chip_touch.horizontal = true
	chip_touch.setup(_chip_scroll)
	_head_row = HBoxContainer.new()
	_head_row.add_theme_constant_override("separation", 6)
	root.add_child(_head_row)
	_head_label = _caption()
	_head_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_head_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_head_row.add_child(_head_label)
	_head_action = _button()
	_head_action.size_flags_horizontal = Control.SIZE_SHRINK_END
	_head_action.custom_minimum_size = Vector2(GyroUI.sz(124), GyroUI.sz(30))
	_head_action.add_theme_font_size_override("font_size", GyroUI.fs(12))
	_head_action.pressed.connect(_on_head_action)
	_head_row.add_child(_head_action)
	_search = _field()
	_search.clear_button_enabled = true
	_search.custom_minimum_size = Vector2(0, GyroUI.sz(34))
	_search.add_theme_font_size_override("font_size", GyroUI.fs(13))
	_search.text_changed.connect(func(t: String):
		_query = t.strip_edges().to_lower()
		_rebuild_list()
	)
	root.add_child(_search)
	_list_scroll = ScrollContainer.new()
	_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_scroll.custom_minimum_size = Vector2.ZERO
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(_list_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 3)
	_list_scroll.add_child(_list)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	ts.set("allow_text_focus", true)
	ts.setup(_list_scroll)
	# Inert while hidden or animating out, so it never steals the closing tap.
	ts.gate = func(): return visible and not _closing
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	root.add_child(bottom)
	_cancel = _button()
	_cancel.custom_minimum_size = Vector2(0, GyroUI.sz(44))
	_cancel.pressed.connect(close)
	bottom.add_child(_cancel)
	_ok = _button(true)
	_ok.custom_minimum_size = Vector2(0, GyroUI.sz(44))
	_ok.pressed.connect(_accept)
	bottom.add_child(_ok)

func _sheet_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = DesignTokens.PANEL_BG
	s.corner_radius_top_left = DesignTokens.RADIUS_XL
	s.corner_radius_top_right = DesignTokens.RADIUS_XL
	s.border_width_top = 1
	s.border_width_left = 1
	s.border_width_right = 1
	s.border_color = DesignTokens.PANEL_BORDER
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 4
	s.content_margin_bottom = 10
	s.shadow_color = Color(0, 0, 0, 0.6)
	s.shadow_size = 24
	s.shadow_offset = Vector2(0, -6)
	return s

## TODO: local styling duplicates DialogStyles.field(); unify when the sheet
## is migrated to the shared dialog styles.
func _field() -> LineEdit:
	var e := LineEdit.new()
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.custom_minimum_size = Vector2(0, GyroUI.sz(38))
	e.add_theme_font_size_override("font_size", GyroUI.fs(15))
	var n := StyleBoxFlat.new()
	n.bg_color = DesignTokens.COLOR_SURFACE
	n.set_corner_radius_all(10)
	n.set_border_width_all(1)
	n.border_color = DesignTokens.COLOR_BORDER
	n.content_margin_left = 10
	n.content_margin_right = 10
	var f := n.duplicate() as StyleBoxFlat
	f.border_color = DesignTokens.COLOR_TEXT_SECONDARY
	e.add_theme_stylebox_override("normal", n)
	e.add_theme_stylebox_override("hover", n)
	e.add_theme_stylebox_override("focus", f)
	e.add_theme_stylebox_override("read_only", n)
	e.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
	e.add_theme_color_override("font_placeholder_color", DesignTokens.COLOR_TEXT_MUTED)
	e.add_theme_color_override("caret_color", DesignTokens.COLOR_TEXT_PRIMARY)
	return e

func _button(primary := false) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, GyroUI.sz(40))
	b.add_theme_font_size_override("font_size", GyroUI.fs(14))
	var n := StyleBoxFlat.new()
	n.set_corner_radius_all(10)
	n.set_border_width_all(1)
	n.content_margin_left = 12
	n.content_margin_right = 12
	if primary:
		n.bg_color = Color(0, 0, 0, 0)
		n.border_color = DesignTokens.COLOR_TEXT_MUTED
	else:
		n.bg_color = DesignTokens.COLOR_SURFACE_1
		n.border_color = DesignTokens.COLOR_BORDER
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(1, 1, 1, 0.06) if primary else DesignTokens.COLOR_SURFACE_2
	h.border_color = DesignTokens.COLOR_TEXT_SECONDARY if primary else DesignTokens.COLOR_BORDER
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = Color(1, 1, 1, 0.10) if primary else DesignTokens.COLOR_SURFACE_2.darkened(0.08)
	p.border_color = h.border_color
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("disabled", n)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY if primary else DesignTokens.COLOR_TEXT_SECONDARY)
	b.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
	b.add_theme_color_override("font_pressed_color", DesignTokens.COLOR_TEXT_PRIMARY)
	return b

func _caption() -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", GyroUI.fs(12))
	l.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

#endregion

#region Top-level reparenting

## Moves the sheet to the window root so no dock clipping or z-order can hide
## it. The original parent is remembered for [_detach_top].
func _attach_top() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var root := tree.root
	if get_parent() != root:
		if _home == null or not is_instance_valid(_home):
			_home = get_parent()
		if _home != null:
			_home.remove_child(self)
		root.add_child(self)
	z_index = LAYER
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _detach_top() -> void:
	if _home == null or not is_instance_valid(_home):
		return
	if get_parent() == _home:
		return
	var p := get_parent()
	if p != null:
		p.remove_child(self)
	_home.add_child(self)
	z_index = 60

#endregion

#region Open / close

## A second open while visible (and not closing) is ignored, so double
## invocations do not restart the slide animation.
func open(initial: String, var_names: Array, param_names: Array = [], object_names: Array = []) -> void:
	if visible and not _closing:
		return
	_var_names = var_names.duplicate()
	_param_names = param_names.duplicate()
	_object_names = object_names.duplicate()
	_closing = false
	_category = "funcs"
	_query = ""
	_search.text = ""
	_edit.text = initial
	_edit.caret_column = initial.length()
	_load_snippets()
	_attach_top()
	_full = get_viewport().get_visible_rect().size
	if _full.x <= 0.0 or _full.y <= 0.0:
		_full = GyroUI.viewport_size
	_portrait = _full.y >= _full.x
	_sheet_h = _target_height()
	_slide = _sheet_h
	visible = true
	_apply_geometry()
	_rebuild_chips()
	_rebuild_list()
	_refresh_autocomplete()
	_kill_tw()
	_scrim.color.a = 0.0
	_tw = create_tween()
	# Animates even when the editor paused the tree.
	_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tw.set_parallel(true)
	_tw.tween_method(_set_slide, _sheet_h, 0.0, DesignTokens.ANIM_SLOW).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tw.tween_property(_scrim, "color:a", 0.5, DesignTokens.ANIM_NORMAL)
	set_process(true)
	# On mobile, auto-focus would raise the keyboard before the user asks.
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		_focus_edit.call_deferred()

func close() -> void:
	if not visible or _closing:
		return
	_closing = true
	_drag_active = false
	_touch_index = -1
	set_process(false)
	if _edit.has_focus():
		_edit.release_focus()
	_kill_tw()
	_tw = create_tween()
	_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tw.set_parallel(true)
	_tw.tween_method(_set_slide, _slide, _sheet_h + 32.0, DesignTokens.ANIM_NORMAL).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tw.tween_property(_scrim, "color:a", 0.0, DesignTokens.ANIM_NORMAL)
	_tw.set_parallel(false)
	_tw.tween_callback(func():
		visible = false
		_closing = false
		_slide = 0.0
		_detach_top()
	)

func apply_lang() -> void:
	if _list == null:
		return
	_title.text = GyroLang.t("expr_title")
	_edit.placeholder_text = GyroLang.t("expr_placeholder")
	_search.placeholder_text = GyroLang.t("expr_search_tokens")
	_cancel.text = GyroLang.t("cancel")
	_ok.text = GyroLang.t("ok")
	_rebuild_chips()
	_rebuild_list()

## Closes first so the receiver may open another picker without a stack clash.
func _accept() -> void:
	var text := _edit.text
	close()
	accepted.emit(text)

func _focus_edit() -> void:
	if visible and not _closing:
		_edit.grab_focus()
		_edit.caret_column = _edit.text.length()

func _kill_tw() -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = null

#endregion

#region Geometry & orientation

func _set_slide(v: float) -> void:
	_slide = v
	_apply_geometry()

## Manual offsets (not anchors) so the slide animation is a single float.
## Compact heights hide the handle/search to keep the token list usable.
func _apply_geometry() -> void:
	_sheet.anchor_left = 0.0
	_sheet.anchor_top = 0.0
	_sheet.anchor_right = 0.0
	_sheet.anchor_bottom = 0.0
	_sheet.grow_horizontal = Control.GROW_DIRECTION_END
	_sheet.grow_vertical = Control.GROW_DIRECTION_END
	_sheet.offset_left = 0.0
	_sheet.offset_right = _full.x
	_sheet.offset_top = _full.y - _sheet_h + _slide
	_sheet.offset_bottom = _full.y + _slide
	var compact := _sheet_h < 300.0
	_handle.visible = not compact
	_search.visible = not compact
	_head_row.visible = not compact or _category == "mine" or _category == "snips"

func _target_height() -> float:
	var want := _full.y * (0.66 if _portrait else 0.84)
	return clampf(want, MIN_SHEET_H, maxf(MIN_SHEET_H, _full.y - 10.0))

## Only orientation flips are handled here; a same-orientation resize keeps the
## previous height until the next open().
func _process(_delta: float) -> void:
	if not visible or _closing or _drag_active:
		return
	var vs := get_viewport().get_visible_rect().size
	if vs.x <= 0.0 or vs.y <= 0.0:
		return
	var portrait := vs.y >= vs.x
	if portrait == _portrait:
		return
	_full = vs
	_portrait = portrait
	_sheet_h = _target_height()
	_slide = 0.0
	_apply_geometry()

#endregion

#region Handle drag

func _on_handle_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_begin_drag(st.position.y, st.index)
		elif st.index == _touch_index:
			_end_drag()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_begin_drag(mb.global_position.y, -1)
		else:
			_end_drag()

func _begin_drag(y: float, index: int) -> void:
	_kill_tw()
	_drag_active = true
	_touch_index = index
	_drag_start = y
	_drag_base = _slide
	_pill.color = Color(1, 1, 1, 0.45)

## Past the dismiss threshold the sheet closes; otherwise it springs back.
func _end_drag() -> void:
	if not _drag_active:
		return
	_drag_active = false
	_touch_index = -1
	_pill.color = Color(1, 1, 1, 0.22)
	if _slide > DISMISS_DRAG:
		close()
		return
	_kill_tw()
	_tw = create_tween()
	_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tw.tween_method(_set_slide, _slide, 0.0, DesignTokens.ANIM_NORMAL).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## Continues the drag outside the handle; only downward motion is allowed.
func _input(event: InputEvent) -> void:
	if not _drag_active:
		return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _touch_index:
			_set_slide(maxf(0.0, _drag_base + sd.position.y - _drag_start))
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _touch_index < 0:
		_set_slide(maxf(0.0, _drag_base + (event as InputEventMouseMotion).global_position.y - _drag_start))
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if not st.pressed and st.index == _touch_index:
			_end_drag()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _touch_index < 0:
			_end_drag()
			get_viewport().set_input_as_handled()

func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or _closing or not event.pressed:
		return
	if event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

#endregion

#region Categories & token list

func _rebuild_chips() -> void:
	GyroUI.clear_children(_chips)
	for entry in CATEGORIES:
		var d := entry as Dictionary
		var id := str(d.id)
		var b := Button.new()
		b.text = GyroLang.t(str(d.key))
		b.focus_mode = Control.FOCUS_NONE
		b.flat = true
		b.custom_minimum_size = Vector2(0, GyroUI.sz(32))
		b.add_theme_font_size_override("font_size", GyroUI.fs(13))
		var n := StyleBoxFlat.new()
		n.set_corner_radius_all(DesignTokens.RADIUS_FULL)
		n.set_border_width_all(1)
		n.content_margin_left = 12
		n.content_margin_right = 12
		var active := _category == id
		n.bg_color = DesignTokens.COLOR_ACCENT_SOFT if active else DesignTokens.COLOR_SURFACE_1
		n.border_color = DesignTokens.COLOR_TEXT_SECONDARY if active else DesignTokens.COLOR_BORDER
		b.add_theme_stylebox_override("normal", n)
		var h := n.duplicate() as StyleBoxFlat
		h.bg_color = DesignTokens.COLOR_SURFACE_2
		b.add_theme_stylebox_override("hover", h)
		b.add_theme_stylebox_override("pressed", h)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY if active else DesignTokens.COLOR_TEXT_SECONDARY)
		b.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
		b.pressed.connect(func():
			if _category == id:
				return
			_category = id
			_rebuild_chips()
			_rebuild_list()
			_list_scroll.scroll_vertical = 0
		)
		_chips.add_child(b)

## Context action in the list header: manage functions, or save the current
## expression as a user snippet.
func _on_head_action() -> void:
	if _category == "mine":
		functions_requested.emit()
		return
	if _category == "snips":
		var text := _edit.text.strip_edges()
		if text == "" or _user_snippets.has(text):
			return
		_user_snippets.append(text)
		_save_snippets()
		_rebuild_list()

func _rebuild_list() -> void:
	GyroUI.clear_children(_list)
	var count := 0
	for entry in _rows_for_category():
		var d := entry as Dictionary
		var label := str(d.label)
		var hint := str(d.hint)
		if _query != "" and not label.to_lower().contains(_query) and not hint.to_lower().contains(_query):
			continue
		count += 1
		_list.add_child(_token_row(str(d.insert), label, hint, bool(d.get("del", false))))
	if count == 0:
		_list.add_child(_empty_block())
	_update_head(count)
	_apply_geometry()

func _update_head(count: int) -> void:
	var title := ""
	for entry in CATEGORIES:
		var d := entry as Dictionary
		if str(d.id) == _category:
			title = GyroLang.t(str(d.key))
	_head_label.text = title + "  ·  " + str(count)
	_head_action.visible = false
	if _category == "mine":
		_head_action.visible = true
		_head_action.text = GyroLang.t("expr_manage_functions")
	elif _category == "snips":
		_head_action.visible = true
		_head_action.text = GyroLang.t("expr_save_snippet")
		_head_action.disabled = _edit.text.strip_edges() == ""

## Builds the row model for the active category. Object names insert as quoted
## strings because the expression parser expects string literals for names.
func _rows_for_category() -> Array:
	var out: Array = []
	match _category:
		"funcs":
			for f in FUNCS:
				var pair := f as Array
				out.append({"insert": str(pair[0]), "label": str(pair[1]), "hint": GyroLang.t("expr_tag_builtin")})
		"mine":
			for v in GyroFunctions.items():
				var fn := v as GyroCustomFunction
				if fn == null:
					continue
				var params := ", ".join(fn.params.map(func(x): return str(x)))
				out.append({"insert": fn.func_name + "(", "label": fn.func_name + "(" + params + ")", "hint": GyroLang.t("expr_tag_mine")})
		"vars":
			for n in _var_names:
				out.append({"insert": "$var." + str(n), "label": "$var." + str(n), "hint": GyroLang.t("expr_vars")})
		"params":
			for n in _param_names:
				out.append({"insert": "$param." + str(n), "label": "$param." + str(n), "hint": GyroLang.t("expr_cat_params")})
		"payload":
			for n in PAYLOAD_KEYS:
				out.append({"insert": "$payload." + str(n), "label": "$payload." + str(n), "hint": GyroLang.t("expr_cat_payload")})
		"objects":
			for n in _object_names:
				out.append({"insert": "\"" + str(n) + "\"", "label": str(n), "hint": GyroLang.t("expr_cat_objects")})
		"ops":
			for o in OPS:
				var pair2 := o as Array
				out.append({"insert": str(pair2[0]), "label": str(pair2[1]), "hint": GyroLang.t("expr_logic")})
		"snips":
			for s in SNIPPETS:
				out.append({"insert": str(s), "label": str(s), "hint": GyroLang.t("expr_tag_snippet")})
			for s2 in _user_snippets:
				out.append({"insert": str(s2), "label": str(s2), "hint": GyroLang.t("expr_tag_mine_snippet"), "del": true})
	return out

func _empty_block() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var key := "expr_no_tokens"
	match _category:
		"vars": key = "expr_no_vars"
		"params": key = "expr_no_params"
		"objects": key = "expr_no_objects"
		"snips": key = "expr_no_snippets"
		"mine": key = "expr_no_mine"
	var hint := Label.new()
	hint.text = GyroLang.t(key)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.add_theme_font_size_override("font_size", GyroUI.fs(14))
	hint.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_SECONDARY)
	box.add_child(hint)
	if _category == "mine":
		var create := _button(true)
		create.text = GyroLang.t("expr_create_function")
		create.pressed.connect(func(): functions_requested.emit())
		box.add_child(create)
	return box

## Two-line row (token + origin tag). Labels ignore the mouse so the whole
## button area stays clickable.
func _token_row(insert: String, label: String, hint: String, deletable: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.clip_contents = true
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, GyroUI.sz(46))
	var n := StyleBoxFlat.new()
	n.bg_color = DesignTokens.COLOR_SURFACE_1
	n.set_corner_radius_all(9)
	n.set_border_width_all(1)
	n.border_color = DesignTokens.COLOR_BORDER
	b.add_theme_stylebox_override("normal", n)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = DesignTokens.COLOR_SURFACE_2
	h.border_color = DesignTokens.COLOR_TEXT_MUTED
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(func(): _insert(insert))
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 0)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 10
	box.offset_right = -8
	box.offset_top = 3
	box.offset_bottom = -3
	b.add_child(box)
	var l1 := Label.new()
	l1.text = label
	l1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l1.clip_text = true
	l1.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l1.add_theme_font_size_override("font_size", GyroUI.fs(14))
	l1.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
	box.add_child(l1)
	var l2 := Label.new()
	l2.text = hint
	l2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l2.clip_text = true
	l2.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l2.add_theme_font_size_override("font_size", GyroUI.fs(11))
	l2.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	box.add_child(l2)
	row.add_child(b)
	if deletable:
		var del := GyroUI.icon_button("res://ui/icons/trash.svg", GyroUI.fs(14), 16)
		del.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		del.pressed.connect(func():
			_user_snippets.erase(insert)
			_save_snippets()
			_rebuild_list()
		)
		row.add_child(del)
	return row

## Inserts at the caret and keeps focus so typing can continue immediately.
func _insert(token: String) -> void:
	var text := _edit.text
	var col := clampi(_edit.caret_column, 0, text.length())
	_edit.text = text.substr(0, col) + token + text.substr(col)
	_edit.caret_column = col + token.length()
	_edit.grab_focus()
	_refresh_autocomplete()
	if _category == "snips":
		_head_action.disabled = _edit.text.strip_edges() == ""

func _replace_token(start: int, end: int, token: String) -> void:
	var text := _edit.text
	_edit.text = text.substr(0, start) + token + text.substr(end)
	_edit.caret_column = start + token.length()
	_edit.grab_focus()
	_refresh_autocomplete()

#endregion

#region Autocomplete

## Reference characters include `$`/`@` prefixes and the dot separator.
func _is_token_char(ch: String) -> bool:
	return (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "." or ch == "$" or ch == "@"

## Returns the reference token under the caret, or {} when not on a `$`/`@` run.
func _active_token() -> Dictionary:
	var text := _edit.text
	var caret := clampi(_edit.caret_column, 0, text.length())
	var i := caret
	while i > 0 and _is_token_char(text[i - 1]):
		i -= 1
	var raw := text.substr(i, caret - i)
	if raw == "":
		return {}
	if raw[0] != "$" and raw[0] != "@":
		return {}
	return {"start": i, "end": caret, "raw": raw}

## `@` is a shorthand for `$param.`; a bare `$` offers the three namespaces.
func _suggestions(raw: String) -> Array:
	var out: Array = []
	if raw == "$":
		return ["$var.", "$payload.", "$param."]
	if raw.begins_with("@"):
		var q0 := raw.substr(1).to_lower()
		for n in _param_names:
			var s0 := str(n)
			if q0 == "" or s0.to_lower().contains(q0):
				out.append("$param." + s0)
		return out
	if raw.begins_with("$var."):
		var q1 := raw.substr(5).to_lower()
		for n in _var_names:
			var s1 := str(n)
			if q1 == "" or s1.to_lower().contains(q1):
				out.append("$var." + s1)
		return out
	if raw.begins_with("$param."):
		var q2 := raw.substr(7).to_lower()
		for n in _param_names:
			var s2 := str(n)
			if q2 == "" or s2.to_lower().contains(q2):
				out.append("$param." + s2)
		return out
	if raw.begins_with("$payload."):
		var q3 := raw.substr(9).to_lower()
		for n in PAYLOAD_KEYS:
			var s3 := str(n)
			if q3 == "" or s3.contains(q3):
				out.append("$payload." + s3)
		return out
	for full in ["$var.", "$payload.", "$param."]:
		if full.begins_with(raw):
			out.append(full)
	return out

func _refresh_autocomplete() -> void:
	GyroUI.clear_children(_auto_row)
	var token := _active_token()
	if token.is_empty():
		_auto_scroll.visible = false
		return
	var list := _suggestions(str(token.raw))
	if list.is_empty():
		_auto_scroll.visible = false
		return
	var start := int(token.start)
	var end := int(token.end)
	for s in list:
		var value := str(s)
		var b := Button.new()
		b.text = value
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, GyroUI.sz(30))
		b.add_theme_font_size_override("font_size", GyroUI.fs(13))
		var n := StyleBoxFlat.new()
		n.bg_color = DesignTokens.COLOR_SURFACE_2
		n.set_corner_radius_all(DesignTokens.RADIUS_FULL)
		n.set_border_width_all(1)
		n.border_color = DesignTokens.COLOR_TEXT_MUTED
		n.content_margin_left = 12
		n.content_margin_right = 12
		b.add_theme_stylebox_override("normal", n)
		var h := n.duplicate() as StyleBoxFlat
		h.bg_color = DesignTokens.COLOR_ACCENT_SOFT
		h.border_color = DesignTokens.COLOR_TEXT_PRIMARY
		b.add_theme_stylebox_override("hover", h)
		b.add_theme_stylebox_override("pressed", h)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
		b.pressed.connect(func(): _replace_token(start, end, value))
		_auto_row.add_child(b)
	_auto_scroll.visible = true
	_auto_scroll.scroll_horizontal = 0

#endregion

#region Snippet persistence

func _load_snippets() -> void:
	_user_snippets.clear()
	var f := FileAccess.open(SNIPPETS_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Array:
		for item in parsed:
			var s := str(item)
			if s != "" and not _user_snippets.has(s):
				_user_snippets.append(s)

func _save_snippets() -> void:
	var f := FileAccess.open(SNIPPETS_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_user_snippets))
	f.close()

#endregion
