class_name GyroFab
extends Control
## Вертикальный FAB слева сверху: главная кнопка + плавно выезжающие пункты.

signal item_pressed(id: String)

const PANEL_W := 52.0
const MAIN_SIZE := 44.0
const ITEM_SIZE := 38.0
const GAP := 5.0
const MARGIN := 10.0

var _bg: PanelContainer
var _main: Button
var _status: Label
var _scrim: ColorRect
var _items := {}
var _order: Array[String] = []
var _extras: Array[Control] = []
var _open := false
var _tw: Tween

func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	offset_left = MARGIN
	offset_right = MARGIN + PANEL_W
	offset_top = MARGIN
	offset_bottom = MARGIN + _closed_h()
	z_index = 40
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS

	_scrim = ColorRect.new()
	_scrim.color = Color(0, 0, 0, 0)
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_scrim.visible = false
	_scrim.z_index = z_index - 1
	_scrim.process_mode = Node.PROCESS_MODE_ALWAYS
	_scrim.gui_input.connect(func(e: InputEvent):
		if GyroUI.is_tap(e):
			close_menu()
	)
	get_parent().add_child.call_deferred(_scrim)

	_bg = PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.10, 0.11, 0.14, 0.92)
	st.set_corner_radius_all(DesignTokens.RADIUS_FULL)
	st.set_border_width_all(1)
	st.border_color = DesignTokens.COLOR_BORDER
	st.content_margin_left = 0
	st.content_margin_right = 0
	st.content_margin_top = 0
	st.content_margin_bottom = 0
	_bg.add_theme_stylebox_override("panel", st)
	_bg.position = Vector2.ZERO
	_bg.size = Vector2(PANEL_W, _closed_h())
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)

	_main = _make_btn("res://ui/icons/burger.svg", MAIN_SIZE)
	_main.position = Vector2((PANEL_W - MAIN_SIZE) * 0.5, GAP)
	_main.pressed.connect(toggle_menu)
	add_child(_main)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", GyroUI.fs(10))
	_status.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_SECONDARY)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_status.size = Vector2(48, 18)
	_status.position = Vector2(PANEL_W + 6, GAP + (MAIN_SIZE - 18) * 0.5)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_status)

func add_item(id: String, icon_path: String, tooltip := "") -> Button:
	var b := _make_btn(icon_path, ITEM_SIZE)
	b.tooltip_text = tooltip
	b.position = Vector2((PANEL_W - ITEM_SIZE) * 0.5, _item_y(_order.size()))
	b.scale = Vector2.ZERO
	b.modulate.a = 0.0
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.pressed.connect(func(): item_pressed.emit(id))
	add_child(b)
	var badge := Label.new()
	badge.add_theme_font_size_override("font_size", GyroUI.fs(9))
	badge.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(0, 0, 0, 0.6)
	bs.set_corner_radius_all(6)
	bs.content_margin_left = 2
	bs.content_margin_right = 2
	badge.add_theme_stylebox_override("normal", bs)
	badge.position = Vector2(ITEM_SIZE - 19, ITEM_SIZE - 13)
	badge.visible = false
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(badge)
	_items[id] = {"btn": b, "badge": badge, "active": false}
	_order.append(id)
	_expand_hit_rect()
	return b

func add_extra(c: Control) -> void:
	c.visible = false
	c.position = Vector2(4, _item_y(_order.size()) + float(_extras.size()) * 40.0)
	add_child(c)
	_extras.append(c)
	_expand_hit_rect()

## Rect самого FAB должен покрывать раскрытый стек, иначе Godot
## не отдаёт пунктам клики (hit-test обрезается по rect родителя).
func _expand_hit_rect() -> void:
	offset_bottom = MARGIN + _open_h()

func set_active(id: String, on: bool) -> void:
	if not _items.has(id):
		return
	_items[id].active = on
	var b: Button = _items[id].btn
	var n := b.get_theme_stylebox("normal") as StyleBoxFlat
	if n != null:
		n.bg_color = Color(1, 1, 1, 0.18) if on else Color(0.16, 0.18, 0.22, 0.95)
		n.border_color = DesignTokens.COLOR_TEXT_SECONDARY if on else DesignTokens.COLOR_BORDER
	var rect := b.get_child(0) as TextureRect
	if rect != null:
		rect.modulate = Color.WHITE if on else DesignTokens.COLOR_TEXT_SECONDARY

func set_badge(id: String, text: String) -> void:
	if _items.has(id):
		var badge: Label = _items[id].badge
		badge.text = text
		badge.visible = text != ""

func set_status(text: String) -> void:
	_status.text = text

func is_open() -> bool:
	return _open

func toggle_menu() -> void:
	if _open: close_menu()
	else: open_menu()

func open_menu() -> void:
	if _open:
		return
	_open = true
	_scrim.visible = true
	for id in _order:
		_items[id].btn.mouse_filter = Control.MOUSE_FILTER_STOP
	for c in _extras:
		c.visible = true
	_kill()
	_tw = create_tween()
	_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tw.set_parallel(true)
	_tw.tween_property(_scrim, "color:a", 0.35, 0.18)
	_tw.tween_property(_bg, "size:y", _open_h(), 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tw.tween_property(_main, "rotation", PI * 0.5, 0.2)
	for i in _order.size():
		var b: Button = _items[_order[i]].btn
		var d := 0.05 + float(i) * 0.04
		_tw.tween_property(b, "scale", Vector2.ONE, 0.22).set_delay(d).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_tw.tween_property(b, "modulate:a", 1.0, 0.15).set_delay(d)

func close_menu() -> void:
	if not _open:
		return
	_open = false
	_kill()
	_tw = create_tween()
	_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tw.set_parallel(true)
	_tw.tween_property(_scrim, "color:a", 0.0, 0.15)
	_tw.tween_property(_bg, "size:y", _closed_h(), 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tw.tween_property(_main, "rotation", 0.0, 0.2)
	for i in _order.size():
		var b: Button = _items[_order[_order.size() - 1 - i]].btn
		var d := float(i) * 0.03
		_tw.tween_property(b, "scale", Vector2.ZERO, 0.15).set_delay(d).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		_tw.tween_property(b, "modulate:a", 0.0, 0.12).set_delay(d)
	_tw.chain().tween_callback(func():
		_scrim.visible = false
		for id in _order:
			_items[id].btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for c in _extras:
			c.visible = false
	)

func set_fab_visible(on: bool) -> void:
	visible = on
	if not on:
		_kill()
		_open = false
		_scrim.visible = false
		_main.rotation = 0.0
		_bg.size = Vector2(PANEL_W, _closed_h())
		for id in _order:
			var b: Button = _items[id].btn
			b.scale = Vector2.ZERO
			b.modulate.a = 0.0
			b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for c in _extras:
			c.visible = false

func _make_btn(icon_path: String, side: float) -> Button:
	var b := Button.new()
	b.size = Vector2(side, side)
	b.custom_minimum_size = Vector2(side, side)
	b.pivot_offset = Vector2(side, side) * 0.5
	b.focus_mode = Control.FOCUS_NONE
	var rect := TextureRect.new()
	rect.texture = load(icon_path)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate = DesignTokens.COLOR_TEXT_SECONDARY
	rect.set_anchors_preset(Control.PRESET_CENTER)
	var half := side * 0.28
	rect.offset_left = -half
	rect.offset_top = -half
	rect.offset_right = half
	rect.offset_bottom = half
	b.add_child(rect)
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.16, 0.18, 0.22, 0.95)
	n.set_corner_radius_all(DesignTokens.RADIUS_FULL)
	n.set_border_width_all(1)
	n.border_color = DesignTokens.COLOR_BORDER
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(0.22, 0.25, 0.30, 0.98)
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = Color(0.10, 0.11, 0.14, 0.98)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.process_mode = Node.PROCESS_MODE_ALWAYS
	return b

func _item_y(i: int) -> float:
	return GAP + MAIN_SIZE + GAP + float(i) * (ITEM_SIZE + GAP)

func _closed_h() -> float:
	return GAP + MAIN_SIZE + GAP

func _open_h() -> float:
	var h := _item_y(_order.size())
	for c in _extras:
		h += maxf(c.custom_minimum_size.y, c.size.y) + GAP
	return h + GAP

func _kill() -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = null
