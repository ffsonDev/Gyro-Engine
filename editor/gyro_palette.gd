## Block palette drawer: categories on the left, block list on the right.
##
## Two gestures per item: a tap inserts the block ([signal item_down]), a long
## press starts a drag-and-drop placement ([signal item_drag_requested]).
## Both are cancelled by scrolling or by moving past [constant PRESS_MOVE_CANCEL].
##
## The "custom" category doubles as a manager: edit mode turns rows into
## edit buttons and reveals the import action. Modal sub-dialogs increment
## [_modal_depth], which gates the touch scrollers so they cannot steal input.
class_name GyroPalette
extends Control

signal item_down(item: Dictionary)
signal item_drag_requested(item: Dictionary, pos: Vector2)
signal create_block_confirmed(block_name: String, pack_name: String)
signal create_pack_confirmed(pack_name: String)
signal import_requested
signal edit_block_requested(block_id: String)
signal edit_pack_requested(pack_name: String)

const CATEGORY_ALL := "all"
const CATEGORY_FAVORITES := "favorites"
const CATEGORY_CUSTOM := "custom"
const LONG_PRESS_SEC := 0.35
## Movement that cancels a pending press (the user is scrolling, not tapping).
const PRESS_MOVE_CANCEL := 24.0
const ITEM_H := 52
const CAT_H := 44

## Resolves a block's color; supplied by the editor so custom blocks can use
## their own pack color.
var color_for: Callable
var project: GyroProject
var edit_mode := false
var search_edit: LineEdit
var _dim: ColorRect
var _drawer: PanelContainer
var _cat_col: PanelContainer
var _cat_scroll: ScrollContainer
var _cat_list: VBoxContainer
var _list_scroll: ScrollContainer
var _list: VBoxContainer
var _bottom: HBoxContainer
var _create_btn: Button
var _edit_btn: Button
var _import_btn: Button
var _choice_dim: ColorRect
var _choice_panel: PanelContainer
var _choice_box: VBoxContainer
var _name_dialog: Control = null
var _current_category := ""
## Press tracking for the tap / long-press / scroll arbitration.
var _down_button: Button = null
var _press_pos := Vector2.ZERO
var _press_active := false
var _long_fired := false
## Monotonic token so a stale long-press timer cannot fire on a new press.
var _press_token := 0
var _tw: Tween
## Number of open sub-dialogs; touch scrolling is disabled while > 0.
var _modal_depth := 0
var _drawer_w := 420.0
var _cat_w := 110.0
var _list_touch: GyroTouchScroll
var _cat_touch: GyroTouchScroll

#region Construction

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.45)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.gui_input.connect(func(e: InputEvent):
		if GyroUI.is_tap(e):
			close()
	)
	add_child(_dim)
	_drawer = PanelContainer.new()
	_drawer.clip_contents = true
	_drawer.add_theme_stylebox_override("panel", _drawer_style())
	add_child(_drawer)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 0)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer.add_child(body)
	_build_categories(body)
	_build_content(body)
	_build_choice()
	_list_touch = GyroTouchScroll.new()
	add_child(_list_touch)
	_list_touch.setup(_list_scroll)
	_list_touch.gate = func(): return _modal_depth == 0
	_cat_touch = GyroTouchScroll.new()
	add_child(_cat_touch)
	_cat_touch.setup(_cat_scroll)
	_cat_touch.gate = func(): return _modal_depth == 0
	GyroFavorites.reload()
	_layout()
	_rebuild_categories()
	apply_lang()
	visibility_changed.connect(_on_visibility)
	resized.connect(func():
		if visible:
			_layout()
	)

func _drawer_style() -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = DesignTokens.COLOR_SURFACE_1
	st.border_width_right = 1
	st.border_color = DesignTokens.COLOR_BORDER
	st.corner_radius_top_right = DesignTokens.RADIUS_LG
	st.corner_radius_bottom_right = DesignTokens.RADIUS_LG
	st.content_margin_left = 0
	st.content_margin_right = 0
	st.content_margin_top = 0
	st.content_margin_bottom = 0
	return st

func _build_categories(body: HBoxContainer) -> void:
	_cat_col = PanelContainer.new()
	_cat_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cat_col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var st := StyleBoxFlat.new()
	st.bg_color = DesignTokens.COLOR_SURFACE
	st.border_width_right = 1
	st.border_color = DesignTokens.COLOR_BORDER
	st.content_margin_left = 5
	st.content_margin_right = 5
	st.content_margin_top = 6
	st.content_margin_bottom = 6
	_cat_col.add_theme_stylebox_override("panel", st)
	body.add_child(_cat_col)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cat_col.add_child(box)
	var cap := Label.new()
	cap.text = GyroLang.t("palette_categories")
	cap.clip_text = true
	cap.custom_minimum_size = Vector2(0, GyroUI.sz(20))
	cap.add_theme_font_size_override("font_size", GyroUI.fs(11))
	cap.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(cap)
	_cat_scroll = ScrollContainer.new()
	_cat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cat_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_cat_scroll)
	_cat_list = VBoxContainer.new()
	_cat_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cat_list.add_theme_constant_override("separation", 2)
	_cat_scroll.add_child(_cat_list)

func _build_content(body: HBoxContainer) -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(col)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(margin)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(inner)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	inner.add_child(top)
	search_edit = DialogStyles.field()
	search_edit.placeholder_text = GyroLang.t("search")
	search_edit.clear_button_enabled = true
	search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_edit.custom_minimum_size = Vector2(0, GyroUI.sz(36))
	search_edit.add_theme_font_size_override("font_size", GyroUI.fs(14))
	search_edit.text_changed.connect(func(t: String): _rebuild_list(t))
	top.add_child(search_edit)
	var close_btn := GyroUI.icon_button("res://ui/icons/close.svg", GyroUI.fs(16), 8)
	close_btn.custom_minimum_size = Vector2(GyroUI.sz(34), GyroUI.sz(34))
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_btn.tooltip_text = GyroLang.t("close")
	close_btn.pressed.connect(close)
	top.add_child(close_btn)
	_list_scroll = ScrollContainer.new()
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inner.add_child(_list_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	_list_scroll.add_child(_list)
	# Management row is only relevant for the custom-blocks category.
	_bottom = HBoxContainer.new()
	_bottom.add_theme_constant_override("separation", 4)
	_bottom.visible = false
	inner.add_child(_bottom)
	_create_btn = Button.new()
	_create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_create_btn.clip_text = true
	DialogStyles.style_button(_create_btn, "primary")
	_create_btn.custom_minimum_size.y = GyroUI.sz(40)
	_create_btn.add_theme_font_size_override("font_size", GyroUI.fs(13))
	_create_btn.pressed.connect(_open_create_choice)
	_bottom.add_child(_create_btn)
	_edit_btn = Button.new()
	_edit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit_btn.clip_text = true
	DialogStyles.style_button(_edit_btn)
	_edit_btn.custom_minimum_size.y = GyroUI.sz(40)
	_edit_btn.add_theme_font_size_override("font_size", GyroUI.fs(13))
	_edit_btn.pressed.connect(func():
		edit_mode = not edit_mode
		_rebuild_list(search_edit.text)
	)
	_bottom.add_child(_edit_btn)
	_import_btn = Button.new()
	_import_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_import_btn.clip_text = true
	_import_btn.visible = false
	DialogStyles.style_button(_import_btn)
	_import_btn.custom_minimum_size.y = GyroUI.sz(40)
	_import_btn.add_theme_font_size_override("font_size", GyroUI.fs(13))
	_import_btn.pressed.connect(func(): import_requested.emit())
	_bottom.add_child(_import_btn)

func _build_choice() -> void:
	_choice_dim = ColorRect.new()
	_choice_dim.color = Color(0, 0, 0, 0.5)
	_choice_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choice_dim.visible = false
	_choice_dim.z_index = 30
	_choice_dim.gui_input.connect(func(e: InputEvent):
		if GyroUI.is_tap(e):
			_close_choice()
	)
	add_child(_choice_dim)
	_choice_panel = PanelContainer.new()
	DialogStyles.apply_surface(_choice_panel)
	_choice_panel.visible = false
	_choice_panel.z_index = 31
	add_child(_choice_panel)
	_choice_box = VBoxContainer.new()
	_choice_box.add_theme_constant_override("separation", 6)
	_choice_panel.add_child(_choice_box)

#endregion

#region Layout & visibility

## Drawer width adapts to orientation; the category column narrows on small
## drawers so the block list keeps a usable width.
func _layout() -> void:
	var vs := GyroUI.viewport_size
	var landscape := vs.x > vs.y
	if landscape:
		_drawer_w = floor(minf(420.0, vs.x * 0.46))
	else:
		_drawer_w = floor(minf(360.0, vs.x - 24.0))
	_cat_w = 110.0 if _drawer_w >= 340.0 else 92.0
	_drawer.anchor_left = 0.0
	_drawer.anchor_top = 0.0
	_drawer.anchor_right = 0.0
	_drawer.anchor_bottom = 1.0
	_drawer.grow_horizontal = Control.GROW_DIRECTION_END
	_drawer.grow_vertical = Control.GROW_DIRECTION_BOTH
	_drawer.offset_left = 0.0
	_drawer.offset_top = 8.0
	_drawer.offset_right = _drawer_w
	_drawer.offset_bottom = -8.0
	_cat_col.custom_minimum_size.x = _cat_w

func _on_visibility() -> void:
	if visible:
		_layout()
		_rebuild_categories()
		_rebuild_list(search_edit.text)
		_play_in()
	else:
		_reset()

func _play_in() -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_dim.color.a = 0.0
	_drawer.position.x = -_drawer_w
	_tw = create_tween()
	_tw.set_parallel(true)
	_tw.tween_property(_dim, "color:a", 0.45, DesignTokens.ANIM_NORMAL)
	_tw.tween_property(_drawer, "position:x", 0.0, DesignTokens.ANIM_SLOW).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## Hiding must also drop any pending press and sub-dialog, otherwise the next
## open would inherit a half-finished gesture.
func _reset() -> void:
	_close_choice()
	if _name_dialog != null and is_instance_valid(_name_dialog) and _name_dialog.visible:
		_name_dialog.visible = false
	_press_active = false
	_long_fired = false
	_down_button = null
	edit_mode = false
	_current_category = ""
	if search_edit != null:
		search_edit.text = ""

func close() -> void:
	visible = false

func refresh() -> void:
	GyroFavorites.reload()
	_rebuild_categories()
	_rebuild_list(search_edit.text if search_edit != null else "")

func apply_lang() -> void:
	if search_edit != null:
		search_edit.placeholder_text = GyroLang.t("search")
	if _create_btn != null:
		_create_btn.text = GyroLang.t("custom_create")
	if _import_btn != null:
		_import_btn.text = GyroLang.t("custom_import_pack")
	_rebuild_categories()
	_rebuild_list(search_edit.text if search_edit != null else "")

## A scroll gesture that started on a button must not leave it dimmed.
func _process(_delta: float) -> void:
	if not visible:
		return
	if (_list_touch != null and _list_touch.dragged) or (_cat_touch != null and _cat_touch.dragged):
		_release_down()

func _release_down() -> void:
	if _down_button != null and is_instance_valid(_down_button):
		_down_button.modulate.a = 1.0
	_down_button = null
	_press_active = false

#endregion

#region Categories

func _rebuild_categories() -> void:
	if _cat_list == null:
		return
	GyroUI.clear_children(_cat_list)
	_add_category(CATEGORY_ALL, GyroLang.t("palette_all_blocks"))
	_add_category(CATEGORY_FAVORITES, GyroLang.t("palette_favorites"))
	_add_category(CATEGORY_CUSTOM, GyroLang.t("palette_custom_blocks"))
	for section in GyroBlocks.palette_sections():
		var title := str(section.title)
		_add_category(title, title)

func _add_category(category_id: String, label: String) -> void:
	var btn := Button.new()
	btn.text = label
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, GyroUI.sz(CAT_H))
	btn.add_theme_font_size_override("font_size", GyroUI.fs(13))
	var selected := _current_category == category_id
	var st := StyleBoxFlat.new()
	st.bg_color = DesignTokens.COLOR_ACCENT_SOFT if selected else Color(0, 0, 0, 0)
	st.set_corner_radius_all(DesignTokens.RADIUS_SM)
	st.content_margin_left = 7
	st.content_margin_right = 4
	if selected:
		st.border_width_left = 2
		st.border_color = DesignTokens.COLOR_TEXT_PRIMARY
	btn.add_theme_stylebox_override("normal", st)
	var hover := st.duplicate() as StyleBoxFlat
	hover.bg_color = DesignTokens.COLOR_SURFACE_2
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY if selected else DesignTokens.COLOR_TEXT_SECONDARY)
	btn.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
	btn.pressed.connect(func():
		if _current_category == category_id:
			return
		_current_category = category_id
		_rebuild_categories()
		_rebuild_list(search_edit.text)
		_list_scroll.scroll_vertical = 0
	)
	_cat_list.add_child(btn)

#endregion

#region Item list

func _section_header(text: String) -> void:
	var header := Label.new()
	header.text = text
	header.clip_text = true
	header.custom_minimum_size = Vector2(0, GyroUI.sz(22))
	header.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", GyroUI.fs(12))
	header.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_child(header)

func _empty_hint(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", GyroUI.fs(13))
	label.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	_list.add_child(label)

func _rebuild_list(query: String) -> void:
	if _list == null:
		return
	GyroUI.clear_children(_list)
	_edit_btn.text = GyroLang.t("custom_done") if edit_mode else GyroLang.t("custom_edit")
	_import_btn.visible = edit_mode
	_create_btn.visible = not edit_mode
	_bottom.visible = _current_category == CATEGORY_CUSTOM
	var q := query.strip_edges().to_lower()
	if _current_category == CATEGORY_ALL:
		_rebuild_all_blocks(q)
		return
	if _current_category == CATEGORY_FAVORITES:
		_rebuild_favorites(q)
		return
	if _current_category == CATEGORY_CUSTOM:
		_rebuild_custom(q)
		return
	var found := false
	for section in GyroBlocks.palette_sections():
		var section_title := str(section.title)
		if _current_category != "" and _current_category != section_title:
			continue
		var visible_items: Array = []
		for item in section.items:
			if q == "" or str(item.name).to_lower().contains(q):
				visible_items.append(item)
		if visible_items.is_empty():
			continue
		found = true
		_section_header(section_title)
		for item in visible_items:
			_list.add_child(_make_item_button(item))
	if not found:
		_empty_hint(GyroLang.t("palette_no_blocks"))

## "All" merges built-in sections with project blocks and packs.
func _rebuild_all_blocks(q: String) -> void:
	var found := false
	for section in GyroBlocks.palette_sections():
		var visible_items: Array = []
		for item in section.items:
			if q == "" or str(item.name).to_lower().contains(q):
				visible_items.append(item)
		if visible_items.is_empty():
			continue
		found = true
		_section_header(str(section.title))
		for item in visible_items:
			_list.add_child(_make_item_button(item))
	for g in _custom_groups(q):
		found = true
		_section_header(str(g.title))
		for item in g.items:
			_list.add_child(_make_item_button(item))
	if not found:
		_empty_hint(GyroLang.t("palette_no_blocks"))

## Stars are resolved against both built-in palette sections and project
## blocks/packs; the query filter is applied before rendering.
func _rebuild_favorites(q: String) -> void:
	var favorites := GyroFavorites.list()
	if favorites.is_empty():
		_empty_hint(GyroLang.t("palette_favorites_empty"))
		return
	var matched: Array = []
	for section in GyroBlocks.palette_sections():
		for item in section.items:
			if not favorites.has(_fav_key(item)):
				continue
			if q != "" and not str(item.name).to_lower().contains(q):
				continue
			matched.append(item)
	for item in _custom_items(q):
		if not favorites.has(_fav_key(item)):
			continue
		matched.append(item)
	if matched.is_empty():
		_empty_hint(GyroLang.t("palette_no_blocks"))
		return
	for item in matched:
		_list.add_child(_make_item_button(item))

#endregion

#region Custom blocks & packs

## Groups project blocks under "my blocks" plus one group per pack. Empty packs
## still show when no query is active so they can be managed.
func _custom_groups(q: String) -> Array:
	var groups: Array = []
	if project == null:
		return groups
	var mine: Array = []
	for bv in project.custom_blocks:
		var b := bv as GyroCustomBlock
		if b != null and (q == "" or b.block_name.to_lower().contains(q)):
			mine.append({"kind": "custom", "type": b.block_id, "name": b.block_name})
	if not mine.is_empty():
		groups.append({"title": GyroLang.t("custom_my_blocks"), "pack": null, "items": mine})
	for pkv in project.custom_packs:
		var pk := pkv as GyroCustomPack
		if pk == null:
			continue
		var items: Array = []
		for bv in pk.blocks:
			var b := bv as GyroCustomBlock
			if b != null and (q == "" or b.block_name.to_lower().contains(q)):
				items.append({"kind": "custom", "type": b.block_id, "name": b.block_name})
		if not items.is_empty() or q == "":
			groups.append({"title": pk.pack_name, "pack": pk, "items": items})
	return groups

func _custom_items(q: String) -> Array:
	var out: Array = []
	for g in _custom_groups(q):
		for item in g.items:
			out.append(item)
	return out

## In edit mode pack headers become buttons (open pack editor) and rows become
## edit buttons instead of insertable blocks.
func _rebuild_custom(q: String) -> void:
	var groups := _custom_groups(q)
	for g in groups:
		if edit_mode and g.pack != null:
			var pack_name := str((g.pack as GyroCustomPack).pack_name)
			var hbtn := Button.new()
			hbtn.text = str(g.title)
			hbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			hbtn.clip_text = true
			hbtn.custom_minimum_size = Vector2(0, GyroUI.sz(38))
			DialogStyles.style_button(hbtn)
			hbtn.add_theme_font_size_override("font_size", GyroUI.fs(13))
			hbtn.pressed.connect(func():
				if _touch_scrolled():
					return
				edit_pack_requested.emit(pack_name)
			)
			_list.add_child(hbtn)
		else:
			_section_header(str(g.title))
		for item in g.items:
			if edit_mode:
				_list.add_child(_make_edit_row(item))
			else:
				_list.add_child(_make_item_button(item))
	if groups.is_empty():
		_empty_hint(GyroLang.t("custom_no_packs"))

#endregion

#region Item buttons & gestures

## Guards every row action: a tap that ended a scroll must not activate.
func _touch_scrolled() -> bool:
	return _list_touch != null and _list_touch.dragged

func _make_edit_row(item: Dictionary) -> Button:
	var btn := Button.new()
	btn.text = str(item.name)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.custom_minimum_size = Vector2(0, GyroUI.sz(ITEM_H))
	DialogStyles.style_button(btn)
	btn.add_theme_font_size_override("font_size", GyroUI.fs(14))
	var block_id := str(item.type)
	btn.pressed.connect(func():
		if _touch_scrolled():
			return
		edit_block_requested.emit(block_id)
	)
	return btn

## Tap inserts, long press drags. The timer is invalidated by a token so a
## released or moved press can never trigger a late drag; a WeakRef keeps the
## callback safe if the list was rebuilt meanwhile.
func _make_item_button(item: Dictionary) -> Button:
	var button := Button.new()
	button.text = str(item.name)
	button.custom_minimum_size = Vector2(0, GyroUI.sz(ITEM_H))
	button.add_theme_font_size_override("font_size", GyroUI.fs(14))
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	button.focus_mode = Control.FOCUS_NONE
	var style := StyleBoxFlat.new()
	style.bg_color = _color_for(item)
	style.set_corner_radius_all(DesignTokens.RADIUS_SM)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	var hover := style.duplicate() as StyleBoxFlat
	hover.bg_color = style.bg_color.lightened(0.1)
	var pressed := style.duplicate() as StyleBoxFlat
	pressed.bg_color = style.bg_color.darkened(0.18)
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", style)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.button_down.connect(func():
		_down_button = button
		button.modulate.a = 0.75
		_press_pos = button.get_global_mouse_position()
		_press_active = true
		_long_fired = false
		_press_token += 1
		var token := _press_token
		var wr: WeakRef = weakref(button)
		get_tree().create_timer(LONG_PRESS_SEC).timeout.connect(func():
			if token != _press_token or not _press_active:
				return
			var b := wr.get_ref() as Button
			if b == null or not is_instance_valid(b):
				return
			_press_active = false
			_long_fired = true
			b.modulate.a = 1.0
			if _down_button == b:
				_down_button = null
			if OS.get_name() == "Android" or OS.get_name() == "iOS":
				Input.vibrate_handheld(25)
			item_drag_requested.emit(item, b.get_global_mouse_position())
		)
	)
	button.button_up.connect(_release_down)
	button.gui_input.connect(func(event: InputEvent):
		if not _press_active:
			return
		if event is InputEventScreenDrag or event is InputEventMouseMotion:
			if (button.get_global_mouse_position() - _press_pos).length() > PRESS_MOVE_CANCEL:
				_press_active = false
		elif event is InputEventScreenTouch or event is InputEventMouseButton:
			if not event.pressed:
				_press_active = false
	)
	button.pressed.connect(func():
		_press_active = false
		# The long press already handled this gesture.
		if _long_fired:
			_long_fired = false
			return
		if _touch_scrolled():
			return
		item_down.emit(item)
	)
	return button

func _fav_key(item: Dictionary) -> String:
	return str(item.kind) + ":" + str(item.type)

func _color_for(item: Dictionary) -> Color:
	if color_for.is_valid():
		return color_for.call(str(item.kind), str(item.type))
	if item.kind == "event":
		return GyroBlocks.COLOR_EVENT
	if item.kind == "condition":
		return GyroBlocks.CONDITION_COLORS.get(item.type, Color(0.45, 0.5, 0.3))
	return GyroBlocks.ACTION_COLORS.get(item.type, Color(0.5, 0.5, 0.5))

#endregion

#region Choice modal & create flows

## Registers with DialogService so Escape/back closes it, and bumps the modal
## depth so the drawer's touch scrollers stay inert behind it.
func _open_choice(title: String, options: Array) -> void:
	GyroUI.clear_children(_choice_box)
	DialogLayout.place(_choice_panel, 320)
	_choice_box.add_child(DialogStyles.title(title))
	for option in options:
		var entry := option as Dictionary
		var cb: Callable = entry.cb
		var btn := DialogStyles.menu_item(str(entry.label))
		btn.pressed.connect(func():
			_close_choice()
			if cb.is_valid():
				cb.call()
		)
		_choice_box.add_child(btn)
	if not _choice_panel.visible:
		_modal_depth += 1
	_choice_dim.visible = true
	_choice_panel.visible = true
	DialogService.register_popup(_choice_panel, _close_choice)

func _close_choice() -> void:
	if _choice_panel == null or not _choice_panel.visible:
		return
	_choice_dim.visible = false
	_choice_panel.visible = false
	_modal_depth = maxi(0, _modal_depth - 1)
	DialogService.unregister_popup(_choice_panel)

func _open_create_choice() -> void:
	_open_choice(GyroLang.t("custom_create"), [
		{"label": GyroLang.t("custom_block_choice"), "cb": func(): _create_block_flow()},
		{"label": GyroLang.t("custom_pack_choice"), "cb": func(): _create_pack_flow()},
	])

## A new block may go into a pack; with no packs it lands in "my blocks".
func _create_block_flow() -> void:
	_ask_name(GyroLang.t("custom_block_choice"), func(block_name: String):
		if project != null and not project.custom_packs.is_empty():
			_open_pack_choice(func(pack_name: String):
				create_block_confirmed.emit(block_name, pack_name)
			)
		else:
			create_block_confirmed.emit(block_name, "")
	)

func _create_pack_flow() -> void:
	_ask_name(GyroLang.t("custom_pack_choice"), func(pack_name: String):
		create_pack_confirmed.emit(pack_name)
	)

func _open_pack_choice(on_pick: Callable) -> void:
	var options: Array = [{"label": GyroLang.t("custom_my_blocks"), "cb": func(): on_pick.call("")}]
	if project != null:
		for pkv in project.custom_packs:
			var pk := pkv as GyroCustomPack
			if pk == null:
				continue
			var pack_name := pk.pack_name
			options.append({"label": pack_name, "cb": func(): on_pick.call(pack_name)})
	_open_choice(GyroLang.t("custom_packs"), options)

## Modal depth is released on visibility change, so cancelling also unblocks
## the touch scrollers.
func _ask_name(title: String, on_ok: Callable) -> void:
	var dialog := preload("res://ui/components/gyro_input_dialog.tscn").instantiate()
	add_child(dialog)
	dialog.z_index = 40
	_name_dialog = dialog
	_modal_depth += 1
	dialog.setup(title, GyroLang.t("name_placeholder"), "")
	dialog.open()
	dialog.confirmed_text.connect(func(text: String):
		var clean := GyroUI.sanitize_name(text)
		if GyroUI.is_bad_name(clean):
			return
		if on_ok.is_valid():
			on_ok.call(clean)
	)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			_modal_depth = maxi(0, _modal_depth - 1)
			if _name_dialog == dialog:
				_name_dialog = null
			dialog.queue_free()
	)

#endregion

#region Misc

func _is_favorite(item: Dictionary) -> bool:
	return GyroFavorites.has_key(_fav_key(item))

## Escape closes the top-most layer first: choice modal, then the drawer.
func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.pressed:
		return
	if event.keycode == KEY_ESCAPE:
		if _choice_panel.visible:
			_close_choice()
		else:
			close()
		get_viewport().set_input_as_handled()

#endregion
