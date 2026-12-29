## Builds the visual tree of a script: rule cards, data blocks, field rows,
## collapsible sections and flow pockets.
##
## The renderer owns no data — it reads [GyroEventRule] / [GyroAction] resources
## and writes back through the `set_callback` closures it creates per block.
## All user intent leaves as signals; [GyroBlockEditor] and its menus handle it.
##
## Caches here are identity maps keyed by resource instances:
## - [_block_panels] / [_field_nodes] for live lookups after edits;
## - [_block_parent] / [_block_children] for dim propagation and the
##   drag-and-drop cycle guard (a block must not drop into its own subtree).
class_name BlockRenderer
extends RefCounted

signal event_name_changed(rule: GyroEventRule, text: String)
signal note_changed(rule: GyroEventRule, text: String)
signal remove_rule_requested(rule: GyroEventRule)
signal copy_rule_requested(rule: GyroEventRule)
signal collapse_rule_requested(rule: GyroEventRule)
signal remove_action_requested(rule: GyroEventRule, action: GyroAction)
signal copy_action_requested(rule: GyroEventRule, action: GyroAction)
signal remove_condition_requested(rule: GyroEventRule, condition: GyroCondition)
signal copy_condition_requested(rule: GyroEventRule, condition: GyroCondition)
signal field_focus_entered()
signal block_collapse_requested(resource: Variant)
signal expr_pick_requested(set_callback: Callable, key: String, button: Button)
signal var_pick_requested(set_callback: Callable, key: String, button: Button, resource: Variant)
signal table_pick_requested(set_callback: Callable, key: String, button: Button)
signal obj_pick_requested(set_callback: Callable, key: String, button: Button)
signal asset_pick_requested(set_callback: Callable, key: String, button: Button, kind: String)
signal event_pick_requested(set_callback: Callable, key: String, button: Button)
signal block_menu_requested(kind: String, resource: Variant, rule: GyroEventRule)
signal color_pick_requested(set_callback: Callable, key: String, button: Button, initial_color: String)
signal style_pick_requested(set_callback: Callable, key: String, button: Button)
signal prop_pick_requested(set_callback: Callable, key: String, button: Button)

var _rule_titles := {}
var _name_edits := {}
var editor: GyroBlockEditor
var flow_handler: FlowHandler
## resource -> {field key: Button}, for [method update_field_value].
var _field_nodes := {}
var _block_panels := {}
var _block_rules := {}
## child resource -> owning flow action; used by dim walk and cycle guard.
var _block_parent := {}
var _block_children := {}
## StyleBoxFlat instances are shared per colour/radius to keep memory flat.
var _style_cache := {}
var _style_v_cache := {}

## Events that carry a name filter, and which picker supplies it.
const EVENT_FILTER := {
	"timer": {"kind": "timer", "label": "field.timer_name"},
	"var_changed": {"kind": "var", "label": "field.var_name"},
	"widget_changed": {"kind": "obj", "label": "field.widget"},
	"obj_touch_begin": {"kind": "obj", "label": "field.node"},
	"obj_touch_end": {"kind": "obj", "label": "field.node"},
	"collide": {"kind": "obj", "label": "field.node"},
	"collide_end": {"kind": "obj", "label": "field.node"},
}
## Field types that open a list/menu instead of the expression editor.
const LIST_PICKS := ["obj", "var", "sprite", "sound", "font", "event", "table", "style", "prop"]
const DIM_BG := Color(0.75, 0.75, 0.75)
const DIM_TITLE := 0.9
const DIM_TEXT := 0.92

#region Setup & caches

func setup(ed: GyroBlockEditor, flow: FlowHandler) -> void:
	editor = ed
	flow_handler = flow

func clear_field_cache() -> void:
	_field_nodes.clear()
	_block_panels.clear()
	_block_rules.clear()
	_block_parent.clear()
	_block_children.clear()
	_rule_titles.clear()
	_name_edits.clear()
	_style_cache.clear()
	_style_v_cache.clear()

## Pushes a value into an already built field button (no rebuild needed).
func update_field_value(resource: Variant, key: String, value: Variant) -> void:
	if not _field_nodes.has(resource):
		return
	var fields: Dictionary = _field_nodes[resource]
	if not fields.has(key):
		return
	var btn := fields[key] as Button
	if not is_instance_valid(btn):
		return
	editor._set_pick_text(btn, editor._display_value(value))

func get_block_panel(resource: Variant) -> PanelContainer:
	if _block_panels.has(resource):
		var panel = _block_panels[resource]
		if is_instance_valid(panel):
			return panel
	return null

#endregion

#region Look (disabled / collapsed dimming)

## Legacy hook for DragDropController.get_alpha_fn: dimming is applied via
## self_modulate now, so the drag restore alpha is always 1.
func block_alpha(_resource: Variant) -> float:
	return 1.0

func refresh_block_alpha(resource: Variant) -> void:
	refresh_block_look(resource)

## Refreshes a block and its whole flow subtree.
func refresh_block_look(resource: Variant) -> void:
	_refresh_one_block(resource)
	for child in _block_children.get(resource, []):
		refresh_block_look(child)

func _refresh_one_block(resource: Variant) -> void:
	var panel := get_block_panel(resource)
	if panel == null:
		return
	var title: Label = panel.get_meta("gyro_title_label", null)
	var dimmed := _ancestor_dimmed(resource) or bool(resource.get("disabled")) or bool(editor.state.block_collapsed.get(resource, false))
	_apply_block_look(panel, title, dimmed)

## A block is dimmed when any ancestor flow block (or its rule) is disabled
## or collapsed. Depth-capped so a corrupted parent map cannot hang.
func _ancestor_dimmed(resource: Variant) -> bool:
	var p = _block_parent.get(resource, null)
	var guard := 0
	while p != null and is_instance_valid(p) and guard < 32:
		if bool(p.get("disabled")) or bool(editor.state.block_collapsed.get(p, false)):
			return true
		p = _block_parent.get(p, null)
		guard += 1
	var rule = _block_rules.get(resource, null)
	return rule != null and is_instance_valid(rule) and bool(rule.disabled)

func refresh_rule_look(rule: GyroEventRule) -> void:
	var wrapper = editor.drag_drop.rule_wrappers.get(rule)
	if wrapper == null or not is_instance_valid(wrapper):
		return
	var title: Label = _rule_titles.get(rule, null)
	_apply_wrapper_look(wrapper, title, rule.disabled)
	for resource in _block_panels.keys():
		if _block_rules.get(resource, null) == rule:
			refresh_block_look(resource)

func _apply_block_look(panel: PanelContainer, title: Label, dimmed: bool) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	var k := DIM_BG.r if dimmed else 1.0
	panel.self_modulate = Color(k, k, k, 1.0)
	_walk_dim(panel, k, title, dimmed)

func _apply_wrapper_look(wrapper: Control, title: Label, dimmed: bool) -> void:
	if wrapper == null or not is_instance_valid(wrapper):
		return
	var k := DIM_BG.r if dimmed else 1.0
	for c in wrapper.get_children():
		var p := c as PanelContainer
		if p == null:
			continue
		p.self_modulate = Color(k, k, k, 1.0)
		_walk_dim(p, k, title, dimmed)

## Nested block panels dim themselves, so they are skipped here — otherwise
## the tint would multiply and nested blocks would go almost black.
func _walk_dim(node: Node, k: float, title: Label, dimmed: bool) -> void:
	for c in node.get_children():
		if c is PanelContainer and (c as PanelContainer).has_meta("gyro_title_label"):
			continue
		if c is Label:
			var net := 1.0
			if dimmed:
				net = DIM_TITLE if c == title else DIM_TEXT
			(c as Label).modulate = Color(net, net, net, 1.0)
			continue
		if c is CanvasItem:
			(c as CanvasItem).self_modulate = Color(k, k, k, 1.0)
		if c is PanelContainer:
			continue
		_walk_dim(c, k, title, dimmed)

#endregion

#region Rule card

## Header + body wrapper. The header is the drag handle for reordering rules.
func build_event_block(parent: Control, rule: GyroEventRule, collapsed: bool) -> VBoxContainer:
	var wrapper := VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)
	parent.add_child(wrapper)
	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel", _style_v(GyroBlocks.COLOR_EVENT, 10, 0))
	wrapper.add_child(header)
	var header_row := HBoxContainer.new()
	header.add_child(header_row)
	GyroUI.attach_hold_drag(header, func(): editor._start_drag_from_rule(rule, wrapper))
	var title_label := Label.new()
	title_label.text = _rule_title(rule)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.add_theme_font_size_override("font_size", GyroUI.fs(20))
	title_label.add_theme_color_override("font_color", Color.WHITE)
	title_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	title_label.add_theme_constant_override("outline_size", 2)
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header_row.add_child(title_label)
	_rule_titles[rule] = title_label
	var options_btn := GyroUI.icon_button("res://ui/icons/more.svg", GyroUI.fs(26), 10)
	options_btn.pressed.connect(func(): block_menu_requested.emit("rule", rule, rule))
	header_row.add_child(options_btn)
	# Body keeps the bottom rounding; header keeps the top one.
	var body_panel := PanelContainer.new()
	body_panel.add_theme_stylebox_override("panel", _style_v(GyroBlocks.COLOR_EVENT.darkened(0.35), 0, 10))
	body_panel.visible = not collapsed
	wrapper.add_child(body_panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	body_panel.add_child(body)
	if not collapsed:
		_build_rule_body(body, rule)
	_apply_wrapper_look(wrapper, title_label, rule.disabled)
	return wrapper

## Note, event name (named events only), event filter, then conditions and
## actions in execution order.
func _build_rule_body(body: VBoxContainer, rule: GyroEventRule) -> void:
	var note_row := HBoxContainer.new()
	body.add_child(note_row)
	var note_label := Label.new()
	note_label.text = GyroLang.t("note")
	_field_label(note_label)
	note_row.add_child(note_label)
	var note_btn := _make_pick_button(rule.note, "expr", GyroBlocks.COLOR_EVENT)
	note_btn.set_meta("expr_raw", rule.note)
	var note_set := func(_key: String, value: Variant):
		if not is_instance_valid(rule):
			return
		rule.note = str(value)
		editor._mark_dirty()
	note_btn.pressed.connect(func(): expr_pick_requested.emit(note_set, "note", note_btn))
	note_row.add_child(note_btn)
	if rule.is_named():
		var name_row := HBoxContainer.new()
		body.add_child(name_row)
		var name_label := Label.new()
		name_label.text = GyroLang.t("event_name_label")
		_field_label(name_label)
		name_row.add_child(name_label)
		var name_btn := _make_pick_button(rule.event_name, "expr", GyroBlocks.COLOR_EVENT)
		name_btn.set_meta("expr_raw", rule.event_name)
		# Invalid or duplicate names roll back to the previous value.
		var name_set := func(_key: String, value: Variant):
			if not is_instance_valid(rule):
				return
			var clean := str(value).strip_edges()
			if clean == "" or GyroBlocks.BUILTIN_EVENTS.has(clean) or editor._is_event_name_taken(clean, rule):
				editor._set_pick_text(name_btn, rule.event_name)
				name_btn.set_meta("expr_raw", rule.event_name)
				return
			rule.event_name = clean
			refresh_rule_title(rule)
			editor._mark_dirty()
		name_btn.pressed.connect(func(): expr_pick_requested.emit(name_set, "event_name", name_btn))
		name_row.add_child(name_btn)
		_name_edits[rule] = name_btn
	var fmeta: Dictionary = EVENT_FILTER.get(rule.event_type, {})
	if not fmeta.is_empty():
		var frow := HBoxContainer.new()
		body.add_child(frow)
		var flabel := Label.new()
		flabel.text = GyroLang.t(str(fmeta.label))
		_field_label(flabel)
		frow.add_child(flabel)
		var fbtn := _make_pick_button(rule.event_filter, "chevron", GyroBlocks.COLOR_EVENT)
		fbtn.set_meta("expr_raw", rule.event_filter)
		if rule.event_filter == "":
			var fl := fbtn.get_child(0) as Label
			if fl != null:
				fl.text = GyroLang.t("filter_any")
		var set_filter := func(_key: String, value: Variant):
			if not is_instance_valid(rule):
				return
			rule.event_filter = str(value)
			editor._mark_dirty()
		match str(fmeta.kind):
			"timer":
				fbtn.pressed.connect(func(): editor.menus.open_timer_for(set_filter, "event_filter", fbtn))
			"var":
				fbtn.pressed.connect(func(): var_pick_requested.emit(set_filter, "event_filter", fbtn, rule))
			"obj":
				fbtn.pressed.connect(func(): obj_pick_requested.emit(set_filter, "event_filter", fbtn))
		frow.add_child(fbtn)
	for condition_value in rule.conditions:
		var condition := condition_value as GyroCondition
		if condition != null:
			_build_condition_block(body, rule, condition)
	for action_value in rule.actions:
		var action := action_value as GyroAction
		if action != null:
			_build_action_block(body, rule, action)

func _field_label(label: Label) -> void:
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	label.add_theme_constant_override("outline_size", 2)

#endregion

#region Data blocks

func _build_condition_block(parent: Control, rule: GyroEventRule, condition: GyroCondition) -> void:
	var schema: Array = GyroBlocks.CONDITION_SCHEMAS.get(condition.type, [])
	var color: Color = GyroBlocks.CONDITION_COLORS.get(condition.type, Color(0.45, 0.5, 0.3))
	_build_data_block(
		parent, rule, "condition", condition, color,
		GyroBlocks.condition_name(condition.type), schema, condition.data,
		func(): remove_condition_requested.emit(rule, condition),
		func(): copy_condition_requested.emit(rule, condition),
		func(key: String, value: Variant): condition.data[key] = value
	)

## Custom blocks bring their own schema/colour/name from the registry;
## a missing definition still renders a placeholder card instead of vanishing.
func _build_action_block(parent: Control, rule: GyroEventRule, action: GyroAction) -> void:
	var schema: Array
	var color: Color
	var title_text: String
	if str(action.type).begins_with("custom:"):
		var def := GyroCustomRegistry.find_block(editor.state.project, str(action.type).substr(7))
		if def != null:
			schema = def.renderer_schema()
			color = def.color
			title_text = def.block_name
		else:
			schema = []
			color = Color(0.35, 0.35, 0.40)
			title_text = str(action.type)
	else:
		schema = GyroBlocks.ACTION_SCHEMAS.get(action.type, [])
		color = GyroBlocks.ACTION_COLORS.get(action.type, Color(0.72, 0.55, 0.25))
		title_text = GyroBlocks.action_name(action.type)
	_build_data_block(
		parent, rule, "action", action, color,
		title_text, schema, action.data,
		func(): remove_action_requested.emit(rule, action),
		func(): copy_action_requested.emit(rule, action),
		func(key: String, value: Variant): action.data[key] = value,
		[]
	)

## One block card: title row, primary fields, optional sections, flow pocket.
## [param owner_array] is the array this block lives in — flow children pass
## their pocket array so drag-and-drop can resolve the source correctly.
func _build_data_block(
	parent: Control, rule: GyroEventRule, kind: String, resource: Variant,
	color: Color, title_text: String, schema: Array, data: Dictionary,
	remove_cb: Callable, copy_cb: Callable, set_callback: Callable,
	owner_array: Array = []
) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _style(color, 8))
	parent.add_child(panel)
	_block_panels[resource] = panel
	_block_rules[resource] = rule
	GyroUI.attach_hold_drag(panel, func(): editor._start_drag_from_panel(kind, resource, rule, panel))
	var is_collapsed := bool(editor.state.block_collapsed.get(resource, false))
	var arr := owner_array if not owner_array.is_empty() else editor._array_for(rule, kind)
	editor.drag_drop.register_item({
		"kind": kind, "resource": resource, "rule": rule, "panel": panel, "array": arr,
	})
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)
	var title_row := HBoxContainer.new()
	vbox.add_child(title_row)
	var title := Label.new()
	title.text = title_text
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	title.add_theme_constant_override("outline_size", 2)
	title.add_theme_font_size_override("font_size", GyroUI.fs(18))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title)
	# Look refresh finds the title through this meta.
	panel.set_meta("gyro_title_label", title)
	var more := GyroUI.icon_button("res://ui/icons/more.svg", GyroUI.fs(26), 10)
	more.pressed.connect(func(): block_menu_requested.emit(kind, resource, rule))
	title_row.add_child(more)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 4)
	fields.visible = not is_collapsed
	vbox.add_child(fields)
	if kind == "action":
		var flow_action := resource as GyroAction
		if flow_action != null and (flow_action.type == "If" or flow_action.type == "Repeat" or flow_action.type == "ForEachTable" or flow_action.type == "LoopRange" or flow_action.type == "Parallel"):
			_build_flow_pocket(vbox, rule, flow_action)
	var type := ""
	if resource is GyroAction:
		type = (resource as GyroAction).type
	elif resource is GyroCondition:
		type = (resource as GyroCondition).type
	var primary := GyroBlocks.primary_keys(type, schema)
	var sections := GyroBlocks.section_tree(type, schema, primary)
	var field_map: Dictionary = {}
	_field_nodes[resource] = field_map
	_render_field_rows(fields, schema, data, primary, set_callback, resource, field_map, color)
	if not sections.is_empty():
		_build_sections(fields, rule, resource, schema, data, sections, set_callback, field_map, color)
	refresh_block_look(resource)

#endregion

#region Sections ("More" toggle + nested groups)

func _build_sections(
	parent: Control, rule: GyroEventRule, resource: Variant, schema: Array,
	data: Dictionary, sections: Array, set_callback: Callable, field_map: Dictionary, block_color: Color
) -> void:
	var store := _section_store(resource)
	var all_open := bool(store.get("__all__", false))
	var total := GyroBlocks.count_section_keys(sections)
	parent.add_child(_section_gap(2))
	parent.add_child(_make_more_toggle(rule, resource, sections, all_open, total))
	if not all_open:
		return
	for section in sections:
		_render_section(parent, rule, resource, schema, data, section as Dictionary, "", 0, set_callback, field_map, block_color)

## Dashed frame when collapsed, solid when expanded — the affordance for
## "there are N more fields hidden here".
func _make_more_toggle(rule: GyroEventRule, resource: Variant, sections: Array, all_open: bool, total: int) -> Button:
	var toggle := Button.new()
	toggle.flat = true
	toggle.focus_mode = Control.FOCUS_NONE
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle.custom_minimum_size = Vector2(0, GyroUI.sz(32))
	toggle.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0, 0, 0, 0.16) if all_open else Color(0, 0, 0, 0.0)
	n.set_corner_radius_all(8)
	toggle.add_theme_stylebox_override("normal", n)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(0, 0, 0, 0.28)
	toggle.add_theme_stylebox_override("hover", h)
	toggle.add_theme_stylebox_override("pressed", h)
	var frame := DashedFrame.new()
	frame.color = Color(1, 1, 1, 0.3 if not all_open else 0.14)
	frame.radius = 8.0
	frame.solid = all_open
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toggle.add_child(frame)
	toggle.mouse_entered.connect(func():
		frame.color = Color(1, 1, 1, 0.55 if not all_open else 0.28)
		frame.queue_redraw()
	)
	toggle.mouse_exited.connect(func():
		frame.color = Color(1, 1, 1, 0.3 if not all_open else 0.14)
		frame.queue_redraw()
	)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", 6)
	toggle.add_child(row)
	var chev := TextureRect.new()
	chev.texture = load("res://ui/icons/chevron_down.svg")
	chev.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chev.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chev.custom_minimum_size = Vector2(14, 14)
	chev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chev.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chev.modulate = Color(1, 1, 1, 0.85)
	chev.pivot_offset = Vector2(7, 7)
	chev.rotation = PI if all_open else 0.0
	row.add_child(chev)
	var label := Label.new()
	label.text = GyroLang.t("block_less") if all_open else GyroLang.t("block_more") % total
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_font_size_override("font_size", GyroUI.fs(13))
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	label.add_theme_constant_override("outline_size", 2)
	row.add_child(label)
	toggle.pressed.connect(func():
		var s := _section_store(resource)
		var next := not bool(s.get("__all__", false))
		s["__all__"] = next
		_mark_paths(sections, "", next, s)
		editor.rebuild.rebuild_rule_only(rule)
	)
	return toggle

func _section_gap(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, maxf(0.0, float(h) * GyroUI.ui_scale))
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

## Opening "More" also opens every nested section path, so the user does not
## have to expand each group by hand.
func _mark_paths(sections: Array, prefix: String, value: bool, store: Dictionary) -> void:
	for section in sections:
		var d := section as Dictionary
		var path := prefix + "/" + str(d.get("title", ""))
		store[path] = value
		_mark_paths(d.get("children", []) as Array, path, value, store)

func _render_section(
	parent: Control, rule: GyroEventRule, resource: Variant, schema: Array, data: Dictionary,
	section: Dictionary, prefix: String, depth: int, set_callback: Callable, field_map: Dictionary, block_color: Color
) -> void:
	var path := prefix + "/" + str(section.get("title", ""))
	var store := _section_store(resource)
	var open := bool(store.get(path, false))
	if depth == 0:
		parent.add_child(_section_gap(4))
	var header := DialogStyles.section_header(str(section.get("title", "")), open, depth)
	header.pressed.connect(func():
		var s := _section_store(resource)
		s[path] = not bool(s.get(path, false))
		editor.rebuild.rebuild_rule_only(rule)
	)
	parent.add_child(header)
	if not open:
		return
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12 + depth * 12)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(margin)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 4)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_child(inner)
	_render_field_rows(inner, schema, data, section.get("keys", []) as Array, set_callback, resource, field_map, block_color)
	for child in section.get("children", []) as Array:
		_render_section(inner, rule, resource, schema, data, child as Dictionary, path, depth + 1, set_callback, field_map, block_color)

## Per-resource section state lives in the editor session (not in the project).
func _section_store(resource: Variant) -> Dictionary:
	var sections: Dictionary = editor.state.block_sections
	if not sections.has(resource):
		sections[resource] = {}
	return sections[resource]

#endregion

#region Field rows

## Renders only the requested [param keys] from [param schema]; the field type
## decides the picker (colour swatch, list menu, or expression editor).
func _render_field_rows(
	container: Control, schema: Array, data: Dictionary, keys: Array,
	set_callback: Callable, resource: Variant, field_map: Dictionary, block_color: Color
) -> void:
	for field_value in schema:
		var field := field_value as Array
		var key := str(field[0])
		if not keys.has(key):
			continue
		var label_text := str(field[1])
		var field_type := str(field[2]) if field.size() > 2 else ""
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		container.add_child(row)
		var label := Label.new()
		label.text = GyroLang.t(label_text)
		label.custom_minimum_size = Vector2(GyroUI.sz(104), 0)
		label.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
		label.add_theme_constant_override("outline_size", 2)
		label.add_theme_font_size_override("font_size", GyroUI.fs(15))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(label)
		var adornment := "expr"
		if field_type == "color":
			adornment = "swatch"
		elif LIST_PICKS.has(field_type):
			adornment = "chevron"
		var btn := _make_pick_button(editor._display_value(data.get(key, null)), adornment, block_color)
		if field_type == "color":
			btn.set_meta("color_raw", data.get(key, null))
			DialogStyles.set_block_swatch(btn, str(data.get(key, "#ffffff")))
			btn.pressed.connect(func(): color_pick_requested.emit(set_callback, key, btn, str(data.get(key, "#ffffff"))))
		elif field_type == "var":
			btn.set_meta("expr_raw", data.get(key, null))
			btn.pressed.connect(func(): var_pick_requested.emit(set_callback, key, btn, resource))
		elif field_type == "obj":
			btn.pressed.connect(func(): obj_pick_requested.emit(set_callback, key, btn))
		elif field_type == "sprite" or field_type == "sound" or field_type == "font":
			btn.pressed.connect(func(): asset_pick_requested.emit(set_callback, key, btn, field_type))
		elif field_type == "event":
			btn.pressed.connect(func(): event_pick_requested.emit(set_callback, key, btn))
		elif field_type == "table":
			btn.pressed.connect(func(): table_pick_requested.emit(set_callback, key, btn))
		elif field_type == "style":
			btn.pressed.connect(func(): style_pick_requested.emit(set_callback, key, btn))
		elif field_type == "prop":
			btn.pressed.connect(func(): prop_pick_requested.emit(set_callback, key, btn))
		else:
			btn.set_meta("expr_raw", data.get(key, null))
			btn.pressed.connect(func(): expr_pick_requested.emit(set_callback, key, btn))
		row.add_child(btn)
		field_map[key] = btn

func _rule_title(rule: GyroEventRule) -> String:
	if rule.is_named():
		return rule.event_name if rule.event_name != "" else GyroLang.t("event_name_placeholder")
	return GyroBlocks.event_name(rule.event_type)

func refresh_rule_title(rule: GyroEventRule) -> void:
	var l = _rule_titles.get(rule, null)
	if is_instance_valid(l):
		l.text = _rule_title(rule)

func mark_rule_name_invalid(rule: GyroEventRule, on: bool) -> void:
	var e = _name_edits.get(rule, null)
	if is_instance_valid(e):
		e.modulate = Color(1.0, 0.6, 0.6) if on else Color.WHITE

#endregion

#region Flow pockets

## The inset drop area inside If / Repeat / ForEachTable / LoopRange / Parallel.
## Registered as a "flow" drag item so blocks can be dropped into it.
func _build_flow_pocket(vbox: VBoxContainer, rule: GyroEventRule, flow_action: GyroAction) -> void:
	var pocket := PanelContainer.new()
	var pocket_style := StyleBoxFlat.new()
	pocket_style.bg_color = Color(0, 0, 0, 0.25)
	pocket_style.set_corner_radius_all(8)
	pocket_style.content_margin_left = 6
	pocket_style.content_margin_right = 6
	pocket_style.content_margin_top = 6
	pocket_style.content_margin_bottom = 8
	pocket.add_theme_stylebox_override("panel", pocket_style)
	pocket.custom_minimum_size = Vector2(0, GyroUI.sz(48))
	pocket.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(pocket)
	var pocket_vbox := VBoxContainer.new()
	pocket_vbox.add_theme_constant_override("separation", 4)
	pocket_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pocket.add_child(pocket_vbox)
	var arr: Array = flow_handler.get_array(flow_action)
	_block_children[flow_action] = []
	for child_value in arr:
		var child := child_value as GyroAction
		if child != null:
			_block_parent[child] = flow_action
			(_block_children[flow_action] as Array).append(child)
			_build_flow_child_block(pocket_vbox, rule, flow_action, child)
	editor.drag_drop.register_item({"kind": "flow", "action": flow_action, "panel": pocket})

## FIXME: only built-in schemas are resolved here — a custom block nested in a
## flow pocket renders without its fields. Mirror the lookup done in
## [_build_action_block] to fix.
func _build_flow_child_block(parent: Control, rule: GyroEventRule, flow_action: GyroAction, child: GyroAction) -> void:
	var schema: Array = GyroBlocks.ACTION_SCHEMAS.get(child.type, [])
	var color: Color = GyroBlocks.ACTION_COLORS.get(child.type, Color(0.72, 0.55, 0.25))
	# Every mutation syncs the pocket array back into flow_action.data.
	var remove_callback := func():
		if not is_instance_valid(flow_action) or not is_instance_valid(child):
			return
		flow_handler.get_array(flow_action).erase(child)
		flow_handler.sync(flow_action)
		editor._on_flow_changed()
	var copy_callback := func():
		if not is_instance_valid(flow_action) or not is_instance_valid(child):
			return
		var arr: Array = flow_handler.get_array(flow_action)
		var index: int = arr.find(child)
		var copy := child.duplicate(true) as GyroAction
		arr.insert(index + 1, copy)
		flow_handler.sync(flow_action)
		editor._on_flow_changed()
	var set_callback := func(key: String, value: Variant):
		if not is_instance_valid(child):
			return
		child.data[key] = value
		flow_handler.sync(flow_action)
	_build_data_block(
		parent, rule, "action", child, color,
		GyroBlocks.action_name(child.type), schema, child.data,
		remove_callback, copy_callback, set_callback,
		flow_handler.get_array(flow_action)
	)

#endregion

#region Style helpers

func _make_pick_button(initial_text: String, adornment := "none", block_color := Color(0.2, 0.2, 0.24)) -> Button:
	var text := _short(str(initial_text)) if str(initial_text) != "" else GyroLang.t("pick")
	return DialogStyles.block_field(text, adornment, block_color)

func _short(text: String, max_chars: int = 28) -> String:
	if text.length() > max_chars:
		return text.substr(0, max_chars - 1) + "…"
	return text

## Shared stylebox per colour+radius; blocks of the same type reuse one instance.
func _style(color: Color, radius: int) -> StyleBoxFlat:
	var key := str(color) + "_" + str(radius)
	if _style_cache.has(key):
		return _style_cache[key]
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_style_cache[key] = style
	return style

## Split rounding: header gets the top corners, body the bottom ones.
func _style_v(color: Color, r_top: int, r_bottom: int) -> StyleBoxFlat:
	var key := str(color) + "_" + str(r_top) + "_" + str(r_bottom)
	if _style_v_cache.has(key):
		return _style_v_cache[key]
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.corner_radius_top_left = r_top
	style.corner_radius_top_right = r_top
	style.corner_radius_bottom_right = r_bottom
	style.corner_radius_bottom_left = r_bottom
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_style_v_cache[key] = style
	return style

func _style_field(edit: LineEdit, _underline: bool = true) -> void:
	DialogStyles.style_field(edit)

#endregion

## Dashed (collapsed) or solid (expanded) rounded outline drawn behind the
## "More" toggle. Corners are left empty so the dashes read as a hint, not a box.
class DashedFrame extends Control:
	var color := Color(1, 1, 1, 0.3)
	var dash := 6.0
	var gap := 4.0
	var radius := 8.0
	var solid := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size).grow(-1.0)
		if r.size.x < 4.0 or r.size.y < 4.0:
			return
		if solid:
			draw_rect(r, color, false, 1.5)
			return
		var rad := minf(radius, minf(r.size.x, r.size.y) * 0.5)
		_dash(Vector2(r.position.x + rad, r.position.y), Vector2(r.end.x - rad, r.position.y))
		_dash(Vector2(r.end.x, r.position.y + rad), Vector2(r.end.x, r.end.y - rad))
		_dash(Vector2(r.end.x - rad, r.end.y), Vector2(r.position.x + rad, r.end.y))
		_dash(Vector2(r.position.x, r.end.y - rad), Vector2(r.position.x, r.position.y + rad))

	func _dash(a: Vector2, b: Vector2) -> void:
		var len := a.distance_to(b)
		if len <= 0.0:
			return
		var dir := (b - a) / len
		var t := 0.0
		while t < len:
			var t2 := minf(t + dash, len)
			draw_line(a + dir * t, a + dir * t2, color, 1.5)
			t = t2 + gap
