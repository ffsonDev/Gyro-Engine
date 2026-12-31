## Widget factory for the dialog layer: surfaces, buttons, fields, labels,
## icons, section headers and block fields.
##
## Everything is styled in code (no theme resources), sized through
## [method GyroUI.sz] / [method GyroUI.fs] so the whole layer scales with the
## device. StyleBox templates are cached once and handed out as duplicates
## ([method _cached]) so callers can mutate their copy safely.
##
## Two button families:
## - dialog buttons ([method button]) — bordered, filled, for actions;
## - menu items ([method menu_item]) — flat rows, for context menus;
## - block fields ([method block_field]) — tinted from the owning block colour.
class_name DialogStyles
extends RefCounted

const RADIUS := 14
const PAD_H := 14.0
const PAD_V := 12.0
const SCRIM_ALPHA := 0.5
const STRONG_SCRIM_ALPHA := 0.7
const FIELD_H := 34.0
const CHEVRON_SIDE := 14

## StyleBox prototypes, built lazily and duplicated on every request.
static var _templates := {}

#region Surfaces

## Standard dialog panel: rounded, bordered, drop shadow.
static func panel() -> StyleBoxFlat:
	return _cached("panel", func():
		var s := StyleBoxFlat.new()
		s.bg_color = DesignTokens.PANEL_BG
		s.set_corner_radius_all(RADIUS)
		s.set_border_width_all(1)
		s.border_color = DesignTokens.PANEL_BORDER
		s.content_margin_left = PAD_H
		s.content_margin_right = PAD_H
		s.content_margin_top = PAD_V
		s.content_margin_bottom = PAD_V
		s.shadow_color = Color(0, 0, 0, 0.45)
		s.shadow_size = 12
		s.shadow_offset = Vector2(0, 4)
		return s)

## Heavier surface for sheets and full-screen pickers.
static func surface() -> StyleBoxFlat:
	return _cached("surface", func():
		var s := StyleBoxFlat.new()
		s.bg_color = DesignTokens.PANEL_BG
		s.set_corner_radius_all(DesignTokens.RADIUS_XL)
		s.set_border_width_all(2)
		s.border_color = DesignTokens.PANEL_BORDER
		s.content_margin_left = DesignTokens.SPACING_XL
		s.content_margin_right = DesignTokens.SPACING_XL
		s.content_margin_top = DesignTokens.SPACING_XL
		s.content_margin_bottom = DesignTokens.SPACING_XL
		return s)

## Compact panel for context menus (tight padding, deeper shadow).
static func menu_panel() -> StyleBoxFlat:
	return _cached("menu", func():
		var s := StyleBoxFlat.new()
		s.bg_color = DesignTokens.COLOR_SURFACE_1
		s.set_corner_radius_all(10)
		s.set_border_width_all(1)
		s.border_color = DesignTokens.COLOR_BORDER
		s.content_margin_left = 6
		s.content_margin_right = 6
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		s.shadow_color = Color(0, 0, 0, 0.55)
		s.shadow_size = 16
		s.shadow_offset = Vector2(0, 6)
		return s)

static func apply_surface(panel_node: PanelContainer) -> void:
	if panel_node != null:
		panel_node.add_theme_stylebox_override("panel", surface())

#endregion

#region Buttons

static func button(kind := "normal") -> Button:
	var b := Button.new()
	style_button(b, kind)
	return b

## Kinds: "normal" (surface), "primary" (outlined, transparent), "danger" (red).
## Note: this resets custom_minimum_size to the standard height — callers that
## need a taller button must set it *after* styling.
static func style_button(b: Button, kind := "normal") -> void:
	if b == null:
		return
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.custom_minimum_size = Vector2(0, GyroUI.sz(40))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", GyroUI.fs(14))
	var n := _button_box(kind)
	var h := n.duplicate() as StyleBoxFlat
	var p := n.duplicate() as StyleBoxFlat
	match kind:
		"primary":
			h.bg_color = Color(1, 1, 1, 0.06)
			h.border_color = DesignTokens.COLOR_TEXT_SECONDARY
			p.bg_color = Color(1, 1, 1, 0.10)
			p.border_color = DesignTokens.COLOR_TEXT_SECONDARY
		"danger":
			h.bg_color = DesignTokens.COLOR_ERROR.lightened(0.08)
			h.border_color = h.bg_color
			p.bg_color = DesignTokens.COLOR_ERROR.darkened(0.14)
			p.border_color = p.bg_color
		_:
			h.bg_color = DesignTokens.COLOR_SURFACE_2
			p.bg_color = DesignTokens.COLOR_SURFACE_2.darkened(0.08)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	# Disabled keeps the normal look; callers dim via modulate instead.
	b.add_theme_stylebox_override("disabled", n)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	match kind:
		"danger":
			for key in ["font_color", "font_hover_color", "font_pressed_color"]:
				b.add_theme_color_override(key, Color.WHITE)
		"primary":
			b.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
			b.add_theme_color_override("font_hover_color", Color.WHITE)
			b.add_theme_color_override("font_pressed_color", Color.WHITE)
		_:
			b.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_SECONDARY)
			b.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
			b.add_theme_color_override("font_pressed_color", DesignTokens.COLOR_TEXT_PRIMARY)

## Flat left-aligned row for context menus: borders stripped, hover fills.
static func menu_item(text: String, kind := "normal") -> Button:
	var b := button(kind)
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, GyroUI.sz(42))
	var n := b.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
	n.bg_color = Color(0, 0, 0, 0)
	n.border_width_left = 0
	n.border_width_right = 0
	n.border_width_top = 0
	n.border_width_bottom = 0
	n.content_margin_left = 10
	n.content_margin_right = 10
	b.add_theme_stylebox_override("normal", n)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = DesignTokens.COLOR_SURFACE_2
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	if kind == "danger":
		b.add_theme_color_override("font_color", DesignTokens.COLOR_ERROR)
		b.add_theme_color_override("font_hover_color", DesignTokens.COLOR_ERROR)
	return b

static func _button_box(kind: String) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.set_corner_radius_all(10)
	s.set_border_width_all(1)
	s.content_margin_left = 12
	s.content_margin_right = 12
	match kind:
		"primary":
			s.bg_color = Color(0, 0, 0, 0)
			s.border_color = DesignTokens.COLOR_TEXT_MUTED
		"danger":
			s.bg_color = DesignTokens.COLOR_ERROR
			s.border_color = DesignTokens.COLOR_ERROR
		_:
			s.bg_color = DesignTokens.COLOR_SURFACE_1
			s.border_color = DesignTokens.COLOR_BORDER
	return s

#endregion

#region Fields

static func field() -> LineEdit:
	var e := LineEdit.new()
	style_field(e)
	return e

## Focus is signalled by a lighter border, not by a glow — keeps the flat look.
static func style_field(e: LineEdit) -> void:
	if e == null:
		return
	e.custom_minimum_size = Vector2(0, GyroUI.sz(38))
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	e.add_theme_stylebox_override("focus", f)
	e.add_theme_stylebox_override("hover", n)
	e.add_theme_stylebox_override("read_only", n)
	e.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
	e.add_theme_color_override("font_placeholder_color", DesignTokens.COLOR_TEXT_MUTED)
	e.add_theme_color_override("caret_color", DesignTokens.COLOR_TEXT_PRIMARY)

#endregion

#region Text & layout

static func title(text := "") -> Label:
	var l := Label.new()
	l.text = text
	style_title(l)
	return l

static func style_title(l: Label) -> void:
	if l == null:
		return
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_font_size_override("font_size", GyroUI.fs(17))
	l.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)

static func body(text := "") -> Label:
	var l := Label.new()
	l.text = text
	style_body(l)
	return l

static func style_body(l: Label) -> void:
	if l == null:
		return
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", GyroUI.fs(14))
	l.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_SECONDARY)

static func caption(text := "") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", GyroUI.fs(12))
	l.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func column(separation := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", separation)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return v

## Full-rect input-stopping scrim laid behind the panel.
static func scrim(alpha := SCRIM_ALPHA) -> ColorRect:
	var c := ColorRect.new()
	c.color = Color(0, 0, 0, alpha)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	return c

#endregion

#region Icons & chevrons

## Icon lives in a child TextureRect so it can be tinted independently of the
## button background. Hover-only feedback (no pressed state).
static func icon_button(path: String, icon_side := 16, hit := 32) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(hit, hit)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var rect := _icon_rect(path, icon_side, DesignTokens.COLOR_TEXT_SECONDARY)
	b.add_child(rect)
	b.mouse_entered.connect(func(): rect.modulate = DesignTokens.COLOR_TEXT_PRIMARY)
	b.mouse_exited.connect(func(): rect.modulate = DesignTokens.COLOR_TEXT_SECONDARY)
	return b

## Down = expanded, right (rotated -90°) = collapsed.
static func chevron(open: bool, side := CHEVRON_SIDE, hit := Vector2(28, 40)) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = hit
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	var rect := _icon_rect("res://ui/icons/chevron_down.svg", side, DesignTokens.COLOR_TEXT_SECONDARY)
	rect.rotation = 0.0 if open else -PI * 0.5
	b.add_child(rect)
	# Stored so the state can flip without rebuilding the row.
	b.set_meta("chevron_rect", rect)
	b.mouse_entered.connect(func(): rect.modulate = DesignTokens.COLOR_TEXT_PRIMARY)
	b.mouse_exited.connect(func(): rect.modulate = DesignTokens.COLOR_TEXT_SECONDARY)
	return b

static func set_chevron(b: Button, open: bool) -> void:
	if b == null or not b.has_meta("chevron_rect"):
		return
	var rect := b.get_meta("chevron_rect") as TextureRect
	if rect != null and is_instance_valid(rect):
		rect.rotation = 0.0 if open else -PI * 0.5

## Centred, non-interactive glyph; pivot at its centre so rotation is in place.
static func _icon_rect(path: String, side: int, tint: Color) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = load(path)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate = tint
	rect.set_anchors_preset(Control.PRESET_CENTER)
	rect.offset_left = -side * 0.5
	rect.offset_top = -side * 0.5
	rect.offset_right = side * 0.5
	rect.offset_bottom = side * 0.5
	rect.pivot_offset = Vector2(side * 0.5, side * 0.5)
	return rect

#endregion

#region Section headers

## Collapsible group header used by the inspector, node dialog and block cards.
## [param depth] indents nested groups. The whole row is one button; children
## ignore the mouse so taps always reach it.
static func section_header(text: String, open: bool, depth := 0) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, GyroUI.sz(30))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0, 0, 0, 0.14)
	n.set_corner_radius_all(7)
	n.content_margin_left = 6 + depth * 12
	b.add_theme_stylebox_override("normal", n)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(0, 0, 0, 0.24)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 6 + depth * 12
	row.offset_right = -6
	row.add_theme_constant_override("separation", 5)
	b.add_child(row)
	var chev := _icon_rect("res://ui/icons/chevron_down.svg", 14, Color(1, 1, 1, 0.8))
	chev.rotation = 0.0 if open else -PI * 0.5
	chev.custom_minimum_size = Vector2(16, 16)
	chev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Anchors are overridden by the HBox; kept only so the glyph has a sane
	# size before the container lays it out.
	chev.set_anchors_preset(Control.PRESET_TOP_LEFT)
	chev.offset_left = 0
	chev.offset_top = 0
	chev.offset_right = 16
	chev.offset_bottom = 16
	chev.pivot_offset = Vector2(8, 8)
	row.add_child(chev)
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_size_override("font_size", GyroUI.fs(12))
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.4))
	label.add_theme_constant_override("outline_size", 2)
	row.add_child(label)
	b.set_meta("chevron_rect", chev)
	return b

#endregion

#region Block fields

## Value button inside a block card, tinted from the block colour so it reads
## as part of the block. [param adornment] reserves right-side space and draws
## the affordance: "chevron" (list), "swatch" (colour), "expr" (expression).
static func block_field(text: String, adornment := "none", block_color := Color(0.2, 0.2, 0.24)) -> Button:
	var b := Button.new()
	b.flat = false
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, GyroUI.sz(int(FIELD_H)))
	b.clip_contents = true
	var n := StyleBoxFlat.new()
	n.bg_color = block_color.darkened(0.22)
	n.set_corner_radius_all(8)
	n.set_border_width_all(1)
	n.border_color = block_color.darkened(0.42)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = block_color.darkened(0.12)
	h.border_color = block_color.darkened(0.32)
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = block_color.darkened(0.32)
	p.border_color = block_color.darkened(0.5)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("focus", n)
	b.add_theme_stylebox_override("disabled", n)
	# "expr" no longer reserves space: the value gets the full width.
	var reserve := 28.0 if adornment in ["chevron", "swatch"] else 0.0
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", GyroUI.fs(15))
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	label.add_theme_constant_override("outline_size", 2)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.offset_left = 9
	label.offset_right = -(9 + reserve)
	b.add_child(label)
	match adornment:
		"chevron":
			var chev := _icon_rect("res://ui/icons/chevron_down.svg", 13, Color(1, 1, 1, 0.72))
			chev.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
			chev.offset_left = -22
			chev.offset_right = -9
			chev.offset_top = -6.5
			chev.offset_bottom = 6.5
			b.add_child(chev)
		"swatch":
			var sw := PanelContainer.new()
			sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color.WHITE
			sb.set_corner_radius_all(3)
			sb.set_border_width_all(1)
			sb.border_color = block_color.darkened(0.5)
			sw.add_theme_stylebox_override("panel", sb)
			sw.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
			sw.offset_left = -25
			sw.offset_right = -9
			sw.offset_top = -8
			sw.offset_bottom = 8
			b.add_child(sw)
			b.set_meta("gyro_swatch", sw)
	return b

## Live colour preview: mutates the swatch's own stylebox in place.
## Non-hex values fall back to a translucent placeholder.
static func set_block_swatch(b: Button, raw: String) -> void:
	if b == null or not b.has_meta("gyro_swatch"):
		return
	var sw := b.get_meta("gyro_swatch") as PanelContainer
	if sw == null or not is_instance_valid(sw):
		return
	var sb := sw.get_theme_stylebox("panel") as StyleBoxFlat
	if sb == null:
		return
	var hex := raw.strip_edges()
	sb.bg_color = Color(hex) if hex.begins_with("#") else Color(1, 1, 1, 0.25)

#endregion

#region Value fields (inspector / settings forms)

## Every editable property is a button that opens a dialog. Adornments:
## "chevron" (list), "swatch" (colour), "toggle" (bool, toggles in place).
## An empty value renders the localized "pick" placeholder in muted colour so
## a field is never a blank rectangle.
static func value_field(text: String, adornment := "none") -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, GyroUI.sz(40))
	b.clip_contents = true
	var n := StyleBoxFlat.new()
	# Same resting fill as DialogStyles.field() — the inspector filter input.
	n.bg_color = DesignTokens.COLOR_SURFACE
	n.set_corner_radius_all(10)
	n.set_border_width_all(1)
	n.border_color = DesignTokens.COLOR_BORDER
	var h := n.duplicate() as StyleBoxFlat
	h.border_color = DesignTokens.COLOR_TEXT_MUTED
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = DesignTokens.COLOR_SURFACE_1
	p.border_color = DesignTokens.COLOR_TEXT_SECONDARY
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("disabled", n)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var reserve := 0.0
	match adornment:
		"chevron": reserve = 26.0
		"swatch": reserve = 32.0
		"toggle": reserve = 22.0
	var label := Label.new()
	label.name = "ValueLabel"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", GyroUI.fs(15))
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.offset_left = 11
	label.offset_right = -(11 + reserve)
	b.add_child(label)
	# Meta first: survives any node-name mangling done by add_child.
	b.set_meta("gyro_value_label", label)
	match adornment:
		"chevron":
			var chev := _icon_rect("res://ui/icons/chevron_down.svg", 13, DesignTokens.COLOR_TEXT_MUTED)
			chev.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
			chev.offset_left = -22
			chev.offset_right = -9
			chev.offset_top = -6.5
			chev.offset_bottom = 6.5
			b.add_child(chev)
		"swatch":
			var sw := PanelContainer.new()
			sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color.WHITE
			sb.set_corner_radius_all(4)
			sb.set_border_width_all(1)
			sb.border_color = DesignTokens.COLOR_BORDER
			sw.add_theme_stylebox_override("panel", sb)
			sw.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
			sw.offset_left = -29
			sw.offset_right = -11
			sw.offset_top = -9
			sw.offset_bottom = 9
			b.add_child(sw)
			b.set_meta("gyro_swatch", sw)
		"toggle":
			var dot := PanelContainer.new()
			dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var db := StyleBoxFlat.new()
			db.bg_color = DesignTokens.COLOR_TEXT_MUTED
			db.set_corner_radius_all(999)
			dot.add_theme_stylebox_override("panel", db)
			dot.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
			dot.offset_left = -23
			dot.offset_right = -11
			dot.offset_top = -6
			dot.offset_bottom = 6
			b.add_child(dot)
			b.set_meta("gyro_toggle", dot)
	set_value_text(b, text)
	return b

## Resolves the value label by meta, then by name, then by first Label child.
static func _value_label(b: Button) -> Label:
	if b == null or not is_instance_valid(b):
		return null
	if b.has_meta("gyro_value_label"):
		var m := b.get_meta("gyro_value_label") as Label
		if m != null and is_instance_valid(m):
			return m
	var by_name := b.get_node_or_null("ValueLabel") as Label
	if by_name != null:
		return by_name
	for c in b.get_children():
		if c is Label:
			return c as Label
	return null

static func set_value_text(b: Button, text: String) -> void:
	var l := _value_label(b)
	if l == null:
		return
	var empty := text.strip_edges() == ""
	l.text = GyroLang.t("pick") if empty else text
	l.add_theme_color_override("font_color",
		DesignTokens.COLOR_TEXT_MUTED if empty else DesignTokens.COLOR_TEXT_PRIMARY)

static func set_value_swatch(b: Button, raw: String) -> void:
	set_block_swatch(b, raw)

static func set_value_toggle(b: Button, on: bool) -> void:
	set_value_text(b, GyroLang.t("value_on") if on else GyroLang.t("value_off"))
	if b == null or not b.has_meta("gyro_toggle"):
		return
	var dot := b.get_meta("gyro_toggle") as PanelContainer
	if dot == null or not is_instance_valid(dot):
		return
	var sb := dot.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.bg_color = DesignTokens.COLOR_TEXT_PRIMARY if on else DesignTokens.COLOR_TEXT_MUTED

#endregion

#region Misc

## Measured wrapped height, used to size scroll areas to their content.
static func text_height(label: Label, width: float) -> float:
	if label == null:
		return 0.0
	var font := label.get_theme_font("font")
	if font == null:
		return GyroUI.fs(14) * 2.0
	var fs := label.get_theme_font_size("font_size")
	return font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, maxf(40.0, width), fs).y

static func progress(bar: ProgressBar) -> void:
	if bar == null:
		return
	bar.custom_minimum_size = Vector2(0, GyroUI.sz(28))
	var fill := StyleBoxFlat.new()
	fill.bg_color = DesignTokens.COLOR_SURFACE_2
	fill.set_corner_radius_all(DesignTokens.RADIUS_FULL)
	var bg := StyleBoxFlat.new()
	bg.bg_color = DesignTokens.COLOR_SURFACE
	bg.set_corner_radius_all(DesignTokens.RADIUS_FULL)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", bg)

## Build-once, hand-out-copies: callers may mutate the result without
## affecting other widgets.
static func _cached(key: String, factory: Callable) -> StyleBoxFlat:
	if not _templates.has(key):
		_templates[key] = factory.call()
	return (_templates[key] as StyleBoxFlat).duplicate() as StyleBoxFlat

#endregion
