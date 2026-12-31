## Property inspector for the selected scene node or asset.
##
## Node properties are grouped into collapsible sections (see
## [constant GyroNodeSchemas.INSPECTOR_SECTIONS]); the section holding the
## type's primary fields is sorted first ([method _sort_sections]). Commits
## go through [_commit] and surface as [signal props_changed], which triggers
## a viewport re-instantiation.
class_name GyroInspectorDock
extends GyroEditorDock

signal props_changed(node: GyroSceneNode)
## Emitted BEFORE a property is written, so the shell can snapshot the
## pre-edit state (see UndoRedoManager.mark_field_focus).
signal props_about_to_change(node: GyroSceneNode)
signal anchor_change_requested(node: GyroSceneNode, anchor: String)

var _node: GyroSceneNode
var _project: GyroProject
## property key -> live editor control, for [method sync_values].
var _fields := {}
## "<node id>/<section title>" -> collapsed flag (session only).
var _sec_collapsed := {}
var _list: VBoxContainer
var _filter: LineEdit
var _asset_menu: PopupMenu
var _asset_key := ""
var _asset_kind := ""
var _asset: GyroAsset
var _asset_project_path := ""
var _audio: AudioStreamPlayer

func _init() -> void:
	super(GyroLang.t("ed.inspector"), "x", false)
	expanded_size = 250.0
	_filter = DialogStyles.field()
	_filter.placeholder_text = GyroLang.t("ed.filter_props")
	_filter.clear_button_enabled = true
	_filter.custom_minimum_size = Vector2(0, GyroUI.sz(32))
	_filter.add_theme_font_size_override("font_size", GyroUI.fs(13))
	_filter.text_changed.connect(func(_t: String): rebuild())
	body.add_child(_filter)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 5)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(gap)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 7)
	scroll.add_child(_list)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	# Property fields are LineEdits: touch scroll must not steal their focus.
	ts.allow_text_focus = true
	ts.setup(scroll)
	_asset_menu = PopupMenu.new()
	add_child(_asset_menu)
	_asset_menu.id_pressed.connect(_on_asset_pick)

#region Targets

func set_project(proj: GyroProject) -> void:
	_project = proj

func set_node(node: GyroSceneNode) -> void:
	_stop_audio()
	_asset = null
	_node = node
	rebuild()

func set_asset(a: GyroAsset, proj_path: String) -> void:
	_stop_audio()
	_asset = a
	_asset_project_path = proj_path
	_node = null
	rebuild()

#endregion

#region Rebuild & sections

func rebuild() -> void:
	_stop_audio()
	GyroUI.clear_children(_list)
	_fields.clear()
	if _asset != null:
		_build_asset()
		return
	if _node == null:
		return
	var title := DialogStyles.title(_node.node_name + "  ·  " + GyroNodeSchemas.type_name(_node.type))
	title.add_theme_font_size_override("font_size", GyroUI.fs(15))
	_list.add_child(title)
	var q := _filter.text.strip_edges().to_lower()
	var schema := GyroNodeSchemas.schema_for(_node.type)
	# Search mode renders a flat filtered list, sections are skipped.
	if q != "":
		var shown := 0
		for field in schema:
			var f := field as Array
			var key := str(f[0]).to_lower()
			var label := GyroLang.t(str(f[1])).to_lower()
			if not key.contains(q) and not label.contains(q):
				continue
			_build_field_into(_list, f)
			shown += 1
		if shown == 0:
			_list.add_child(DialogStyles.body(GyroLang.t("settings.no_results")))
		return
	var used := {}
	var sections: Array = []
	for section in GyroNodeSchemas.INSPECTOR_SECTIONS:
		var d := section as Dictionary
		var keys: Array = d.get("keys", [])
		var fields: Array = []
		for fv in schema:
			var f := fv as Array
			var k := str(f[0])
			if keys.has(k) and not used.has(k):
				fields.append(f)
				used[k] = true
		if fields.is_empty():
			continue
		sections.append({"title": str(d.get("title", "")), "fields": fields})
	var leftover: Array = []
	for fv in schema:
		var f := fv as Array
		if not used.has(str(f[0])):
			leftover.append(f)
	if not leftover.is_empty():
		sections.append({"title": "group.extra", "fields": leftover})
	_sort_sections(sections, _node.type)
	for s in sections:
		_render_section(str(s.title), s.fields as Array)

func _render_section(title_key: String, fields: Array) -> void:
	if _node == null:
		return
	var store_key := str(_node.id) + "/" + title_key
	var open := not bool(_sec_collapsed.get(store_key, false))
	var header := DialogStyles.section_header(GyroLang.t(title_key), open, 0)
	header.pressed.connect(func():
		_sec_collapsed[store_key] = open
		rebuild()
	)
	_list.add_child(header)
	if not open:
		return
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(margin)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 4)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_child(inner)
	for f in fields:
		_build_field_into(inner, f as Array)

## Orders sections so the one containing the type's primary fields comes
## first; inside each section primary fields move to the top.
func _sort_sections(sections: Array, type: String) -> void:
	var primary: Array = GyroNodeSchemas.INSPECTOR_PRIMARY.get(type, [])
	var scored: Array = []
	for i in sections.size():
		var fields: Array = (sections[i] as Dictionary).fields
		var best := -1
		for pi in primary.size():
			var pk := str(primary[pi])
			var found := false
			for fv in fields:
				if str((fv as Array)[0]) == pk:
					found = true
					break
			if found:
				best = pi
				break
		scored.append({"i": i, "p": best})
	scored.sort_custom(func(a, b):
		var ap: int = a.p
		var bp: int = b.p
		if (ap >= 0) != (bp >= 0):
			return ap >= 0
		if ap != bp:
			return ap < bp
		return int(a.i) < int(b.i)
	)
	var ordered: Array = []
	for e in scored:
		ordered.append(sections[int(e.i)])
	for i in ordered.size():
		sections[i] = ordered[i]
	for s in sections:
		var fl: Array = (s as Dictionary).fields
		fl.sort_custom(func(a, b):
			var ia: int = primary.find(str((a as Array)[0]))
			var ib: int = primary.find(str((b as Array)[0]))
			if ia < 0 or ib < 0:
				return ia >= 0 and ib < 0
			return ia < ib
		)

#endregion

#region Fields

## Builds one property row. `pick` decides the editor widget: bool/color/
## align/anchor/asset pickers, everything else is a text field with
## commit-on-submit and commit-on-focus-loss.
func _build_field_into(parent: Control, field: Array) -> void:
	var key := str(field[0])
	var pick := str(field[2]) if field.size() > 2 else ""
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)
	row.add_child(DialogStyles.caption(GyroLang.t(str(field[1]))))
	var value = _node.props.get(key, _default_for(key))
	var btn: Button
	match pick:
		"bool":
			btn = DialogStyles.value_field("", "toggle")
			DialogStyles.set_value_toggle(btn, _to_bool(value))
			btn.pressed.connect(func():
				if _node == null:
					return
				var on := not _to_bool(_node.props.get(key, _default_for(key)))
				_commit(key, on)
				DialogStyles.set_value_toggle(btn, on))
		"color":
			btn = DialogStyles.value_field(str(value), "swatch")
			DialogStyles.set_value_swatch(btn, str(value))
			btn.pressed.connect(func(): _pick_color(key, btn))
		"align":
			btn = DialogStyles.value_field(str(value), "chevron")
			btn.pressed.connect(func(): _pick_list(key, btn, ["left", "center", "right"], false))
		"stretch":
			btn = DialogStyles.value_field(str(value), "chevron")
			btn.pressed.connect(func(): _pick_list(key, btn, ["scale", "keep_aspect", "keep_centered"], false))
		"shape":
			btn = DialogStyles.value_field(str(value), "chevron")
			btn.pressed.connect(func(): _pick_list(key, btn, ["rect", "circle"], false))
		"anchor":
			btn = DialogStyles.value_field(str(value), "chevron")
			btn.pressed.connect(func(): _pick_list(key, btn, GyroNodeSchemas.ANCHORS, true))
		"sprite", "font", "sound", "video":
			btn = DialogStyles.value_field(_asset_label(str(value), pick), "chevron")
			btn.pressed.connect(func(): _open_assets(key, pick, btn))
		_:
			var numeric := value is int or value is float
			btn = DialogStyles.value_field(_display(value), "none")
			btn.pressed.connect(func(): _pick_text(key, btn, numeric))
	btn.set_meta("gyro_pick", pick)
	row.add_child(btn)
	_fields[key] = btn

func _pick_text(key: String, btn: Button, numeric: bool) -> void:
	if _node == null:
		return
	var dlg := preload("res://ui/components/gyro_input_dialog.tscn").instantiate()
	dlg.free_on_close = true
	dlg.numeric = numeric
	add_child(dlg)
	dlg.confirmed_text.connect(func(t: String):
		_commit_text(key, t)
		DialogStyles.set_value_text(btn, _display(_node.props.get(key, _default_for(key)))))
	dlg.open(GyroLang.t("ed.inspector"), GyroLang.t("field.value"), _display(_node.props.get(key, _default_for(key))))

func _pick_color(key: String, btn: Button) -> void:
	if _node == null:
		return
	var raw := str(_node.props.get(key, "#ffffff"))
	var dlg := GyroColorDialog.new()
	dlg.free_on_close = true
	add_child(dlg)
	dlg.color_selected.connect(func(c: Color):
		var hex := "#" + c.to_html(false)
		_commit(key, hex)
		DialogStyles.set_value_text(btn, hex)
		DialogStyles.set_value_swatch(btn, hex))
	dlg.open(GyroLang.t("field.color"), Color(raw) if raw.begins_with("#") else Color.WHITE)

func _pick_list(key: String, btn: Button, options: Array, is_anchor: bool) -> void:
	if _node == null:
		return
	var items: Array = []
	for o in options:
		items.append({"id": str(o), "label": str(o)})
	var dlg := GyroListDialog.new()
	dlg.free_on_close = true
	add_child(dlg)
	dlg.item_selected.connect(func(id: String):
		if is_anchor:
			# Anchors move the node, so they go through the viewport.
			anchor_change_requested.emit(_node, id)
		else:
			_commit(key, id)
		DialogStyles.set_value_text(btn, id))
	dlg.open(GyroLang.t("field." + key) if not is_anchor else GyroLang.t("field.anchor"), items, options.size() > 6)


## Pushes current prop values back into the controls without touching the
## focused field (so typing is never interrupted by a refresh).
func sync_values() -> void:
	if _node == null:
		return
	for key in _fields:
		var btn := _fields[key] as Button
		if btn == null or not is_instance_valid(btn):
			continue
		var pick := str(btn.get_meta("gyro_pick", ""))
		var value = _node.props.get(key, _default_for(str(key)))
		match pick:
			"bool":
				DialogStyles.set_value_toggle(btn, _to_bool(value))
			"color":
				DialogStyles.set_value_text(btn, str(value))
				DialogStyles.set_value_swatch(btn, str(value))
			"sprite", "font", "sound", "video":
				DialogStyles.set_value_text(btn, _asset_label(str(value), pick))
			_:
				DialogStyles.set_value_text(btn, _display(value))

## Text fields accept numbers/booleans implicitly via this coercion.
func _commit_text(key: String, raw: String) -> void:
	var t := raw.strip_edges()
	var value: Variant = t
	if t.is_valid_float():
		value = t.to_float()
	elif t == "true":
		value = true
	elif t == "false":
		value = false
	_commit(key, value)

func _commit(key: String, value: Variant) -> void:
	if _node == null:
		return
	if _node.props.get(key, null) == value:
		return
	props_about_to_change.emit(_node)
	_node.props[key] = value
	props_changed.emit(_node)

func _open_assets(key: String, kind: String, btn: Button) -> void:
	_asset_key = key
	_asset_kind = kind
	_asset_menu.clear()
	var list := _assets(kind)
	if list.is_empty():
		_asset_menu.add_item(GyroLang.t("no_assets"), -1)
	else:
		for i in list.size():
			_asset_menu.add_item(str((list[i] as GyroAsset).asset_name), i)
	_asset_menu.set_meta("btn", btn)
	_asset_menu.position = Vector2i(btn.global_position) + Vector2i(0, int(btn.size.y))
	_asset_menu.popup()

func _on_asset_pick(id: int) -> void:
	var list := _assets(_asset_kind)
	if id < 0 or id >= list.size():
		return
	var asset := list[id] as GyroAsset
	var btn = _asset_menu.get_meta("btn")
	if is_instance_valid(btn):
		DialogStyles.set_value_text(btn as Button, asset.asset_name)
	_commit(_asset_key, asset.id)

func _assets(kind: String) -> Array:
	var out: Array = []
	if _project == null:
		return out
	for v in _project.assets:
		var a := v as GyroAsset
		if a != null and a.kind == kind:
			out.append(a)
	return out

func _asset_label(ref: String, kind: String) -> String:
	if ref == "":
		return GyroLang.t("pick")
	for v in _assets(kind):
		var a := v as GyroAsset
		if a.id == ref:
			return a.asset_name
	return ref

func _default_for(key: String) -> Variant:
	match key:
		"visible": return true
		"opacity", "scale": return 100
		"anchor": return "free"
		"z_index", "rotation", "x", "y": return 0
	return ""

func _to_bool(value: Variant) -> bool:
	if value is bool:
		return value
	return str(value).to_lower() == "true" or str(value) == "1"

## Compact number formatting: ints stay ints, floats keep at most 2 digits.
func _display(value: Variant) -> String:
	if value == null:
		return ""
	if value is float:
		var f := float(value)
		if f == floorf(f):
			return str(int(f))
		var r := roundf(f * 100.0) / 100.0
		if r == floorf(r):
			return str(int(r))
		var s := "%.2f" % r
		while s.ends_with("0"):
			s = s.substr(0, s.length() - 1)
		if s.ends_with("."):
			s = s.substr(0, s.length() - 1)
		return s
	return str(value)

#endregion

#region Asset preview

func _stop_audio() -> void:
	if _audio != null and is_instance_valid(_audio):
		_audio.stop()
		_audio.stream = null

func _build_asset() -> void:
	var a := _asset
	var resolved := GyroAssetPaths.resolve_asset_path(a.path, _asset_project_path)
	var title := DialogStyles.title(a.asset_name)
	title.add_theme_font_size_override("font_size", GyroUI.fs(15))
	_list.add_child(title)
	match a.kind:
		"sprite": _preview_sprite(resolved)
		"sound": _preview_sound(resolved)
		"font": _preview_font(resolved)
		_: _preview_none()
	_meta(GyroLang.t("field.type"), a.kind)
	_meta(GyroLang.t("ed.path"), a.path)
	_meta(GyroLang.t("folder_prefix"), GyroFilesDock.display_folder(a))

func _meta(label_text: String, value: String) -> void:
	var l := Label.new()
	l.text = label_text + " " + value
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", GyroUI.fs(11))
	l.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	_list.add_child(l)

func _preview_sprite(resolved: String) -> void:
	var tex := GyroMedia.load_texture(resolved)
	if tex == null:
		_preview_none()
		return
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(0, GyroUI.sz(130))
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_child(tr)
	_meta(GyroLang.t("field.size"), str(int(tex.get_width())) + "×" + str(int(tex.get_height())))

## Sound preview owns a player; it is stopped on every rebuild/target switch.
func _preview_sound(resolved: String) -> void:
	var stream := GyroMedia.load_audio(resolved)
	if stream == null:
		_preview_none()
		return
	if _audio == null or not is_instance_valid(_audio):
		_audio = AudioStreamPlayer.new()
		add_child(_audio)
	_audio.stream = stream
	var btn := DialogStyles.button()
	btn.text = GyroLang.t("ed.play")
	btn.custom_minimum_size = Vector2(0, GyroUI.sz(34))
	btn.pressed.connect(func():
		if _audio.playing:
			_audio.stop()
			btn.text = GyroLang.t("ed.play")
		else:
			_audio.play()
			btn.text = GyroLang.t("ed.stop")
	)
	_audio.finished.connect(func(): btn.text = GyroLang.t("ed.play"))
	_list.add_child(btn)
	_meta(GyroLang.t("field.time"), "%.2f" % stream.get_length())

func _preview_font(resolved: String) -> void:
	var font: Font = null
	if ResourceLoader.exists(resolved):
		font = ResourceLoader.load(resolved) as Font
	elif FileAccess.file_exists(resolved):
		var ff := FontFile.new()
		if ff.load_dynamic_font(resolved) == OK:
			font = ff
	if font == null:
		_preview_none()
		return
	var l := Label.new()
	l.text = "Aa Bb 0123"
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", GyroUI.fs(22))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_list.add_child(l)

func _preview_none() -> void:
	_list.add_child(DialogStyles.caption(GyroLang.t("ed.no_preview")))

#endregion
