class_name ProjectSettingsScreen
extends Control

signal back_requested
signal settings_changed

const COMMON_PERMS := [
	"android.permission.INTERNET",
	"android.permission.ACCESS_NETWORK_STATE",
	"android.permission.VIBRATE",
	"android.permission.CAMERA",
	"android.permission.RECORD_AUDIO",
	"android.permission.ACCESS_FINE_LOCATION",
	"android.permission.ACCESS_COARSE_LOCATION",
	"android.permission.READ_MEDIA_IMAGES",
	"android.permission.READ_MEDIA_AUDIO",
	"android.permission.READ_MEDIA_VIDEO",
	"android.permission.POST_NOTIFICATIONS",
	"android.permission.WAKE_LOCK",
	"android.permission.BLUETOOTH_CONNECT",
	"android.permission.MODIFY_AUDIO_SETTINGS",
]

const TREE := [
	{"id": "display", "title": "settings.display", "children": [
		{"id": "display.window", "title": "settings.window"},
		{"id": "display.stretch", "title": "settings.stretch"},
	]},
	{"id": "rendering", "title": "settings.rendering"},
	{"id": "physics", "title": "settings.physics"},
	{"id": "audio", "title": "settings.audio"},
]

const PRESETS := [
	[480, 720], [720, 1280], [1080, 1920], [800, 600], [1280, 720], [1920, 1080], [1024, 768],
]

const HINTS := {
	"display.window": "settings.window_hint",
	"display.stretch": "settings.stretch_hint",
	"rendering": "settings.rendering_hint",
	"physics": "settings.physics_hint",
	"audio": "settings.audio_hint",
}

var project: GyroProject
var save_path := ""
var updating := false

var _current := "display.window"
var _expanded := {"display": true}
var _narrow := false
var _nav_mode := true
var _query := ""


func _ready() -> void:
	%Title.add_theme_font_size_override("font_size", GyroUI.fs(26))
	%BackButton.pressed.connect(func(): back_requested.emit())
	DialogStyles.style_field(%SearchEdit)
	%SearchEdit.text_changed.connect(func(t: String):
		_query = t.strip_edges().to_lower()
		if _query != "":
			_nav_mode = false
		_build_page()
		_apply_responsive()
	)
	DialogStyles.apply_surface(%NavPanel)
	DialogStyles.apply_surface(%ContentPanel)
	var nav_ts := GyroTouchScroll.new()
	add_child(nav_ts)
	nav_ts.setup(%NavScroll)
	var content_ts := GyroTouchScroll.new()
	add_child(content_ts)
	content_ts.setup(%ContentScroll)
	resized.connect(_apply_responsive)
	apply_lang()
	_apply_responsive()
	GyroUI.apply_background(self)
	_animate_in()


func _animate_in() -> void:
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, DesignTokens.ANIM_NORMAL).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func setup(proj: GyroProject, path: String) -> void:
	project = proj
	save_path = path
	_query = ""
	%SearchEdit.text = ""
	_build_nav()
	_build_page()
	_apply_responsive()


func apply_lang() -> void:
	%Title.text = GyroLang.t("project_settings")
	%SearchEdit.placeholder_text = GyroLang.t("settings.search")
	_build_nav()
	_build_page()


func _btn(text: String, kind := "normal") -> Button:
	var b := DialogStyles.button(kind)
	b.text = text
	return b


func _apply_responsive() -> void:
	_narrow = size.x < GyroUI.sz(720)
	if _narrow:
		%NavPanel.custom_minimum_size.x = 0
		%NavPanel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		%NavPanel.visible = _nav_mode
		%ContentPanel.visible = not _nav_mode
	else:
		%NavPanel.custom_minimum_size.x = GyroUI.sz(230)
		%NavPanel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		%NavPanel.visible = true
		%ContentPanel.visible = true


func _pages() -> Array:
	var out: Array = []
	for node in TREE:
		_collect_pages(node as Dictionary, out)
	return out


func _collect_pages(d: Dictionary, out: Array) -> void:
	var kids: Array = d.get("children", [])
	if kids.is_empty():
		out.append(str(d.id))
		return
	for c in kids:
		_collect_pages(c as Dictionary, out)


func _path_of(id: String) -> Array:
	for node in TREE:
		var found := _walk_path(node as Dictionary, id, [])
		if not found.is_empty():
			return found
	return []


func _walk_path(d: Dictionary, id: String, acc: Array) -> Array:
	var next := acc.duplicate()
	next.append(GyroLang.t(str(d.title)))
	if str(d.id) == id:
		return next
	for c in d.get("children", []):
		var found := _walk_path(c as Dictionary, id, next)
		if not found.is_empty():
			return found
	return []


func _build_nav() -> void:
	GyroUI.clear_children(%NavVBox)
	var cap := DialogStyles.caption(GyroLang.t("settings.categories").to_upper())
	cap.custom_minimum_size = Vector2(0, GyroUI.sz(24))
	%NavVBox.add_child(cap)
	for node in TREE:
		_nav_node(node as Dictionary, 0)


func _nav_node(d: Dictionary, depth: int) -> void:
	var id := str(d.id)
	var kids: Array = d.get("children", [])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	%NavVBox.add_child(row)
	if depth > 0:
		var indent := Control.new()
		indent.custom_minimum_size = Vector2(depth * GyroUI.sz(14), 0)
		indent.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(indent)
	var btn := _btn(GyroLang.t(str(d.title)))
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size.y = GyroUI.sz(40)
	btn.add_theme_font_size_override("font_size", GyroUI.fs(14))
	row.add_child(btn)
	if kids.is_empty():
		var active := _current == id and _query == ""
		var st := StyleBoxFlat.new()
		st.set_corner_radius_all(8)
		st.content_margin_left = 10
		st.bg_color = DesignTokens.COLOR_ACCENT_SOFT if active else Color(0, 0, 0, 0)
		btn.add_theme_stylebox_override("normal", st)
		var hov := st.duplicate() as StyleBoxFlat
		hov.bg_color = DesignTokens.COLOR_SURFACE_2
		btn.add_theme_stylebox_override("hover", hov)
		btn.add_theme_stylebox_override("pressed", hov)
		btn.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY if active else DesignTokens.COLOR_TEXT_SECONDARY)
		btn.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
		btn.pressed.connect(func(): _select(id))
	else:
		var open := bool(_expanded.get(id, false))
		btn.flat = true
		btn.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
		btn.add_theme_font_size_override("font_size", GyroUI.fs(12))
		btn.text = ("▾  " if open else "▸  ") + GyroLang.t(str(d.title)).to_upper()
		btn.pressed.connect(func():
			_expanded[id] = not open
			_build_nav()
		)
		if open:
			for c in kids:
				_nav_node(c as Dictionary, depth + 1)


func _select(id: String) -> void:
	_current = id
	_query = ""
	%SearchEdit.text = ""
	_nav_mode = false
	_build_nav()
	_build_page()
	_apply_responsive()


func _build_page() -> void:
	GyroUI.clear_children(%ContentVBox)
	%ContentScroll.scroll_vertical = 0
	if project == null or project.settings == null:
		%ContentVBox.add_child(DialogStyles.body(GyroLang.t("ed.no_selection")))
		return
	updating = true
	if _query != "":
		_build_search()
	else:
		_build_regular()
	updating = false


func _build_regular() -> void:
	if _narrow:
		var back := _btn("‹  " + GyroLang.t("settings.categories"))
		back.custom_minimum_size.y = GyroUI.sz(38)
		back.pressed.connect(func():
			_nav_mode = true
			_apply_responsive()
		)
		%ContentVBox.add_child(back)
	var path := _path_of(_current)
	%ContentVBox.add_child(DialogStyles.caption(" › ".join(path)))
	%ContentVBox.add_child(DialogStyles.title(str(path.back()) if not path.is_empty() else GyroLang.t("project_settings")))
	if HINTS.has(_current):
		%ContentVBox.add_child(DialogStyles.body(GyroLang.t(str(HINTS[_current]))))
	%ContentVBox.add_child(HSeparator.new())
	for d in _fields_for(_current):
		_build_field(d as Dictionary)


func _build_search() -> void:
	%ContentVBox.add_child(DialogStyles.title(GyroLang.t("settings.search")))
	var count := 0
	for page in _pages():
		for d in _fields_for(str(page)):
			var fd := d as Dictionary
			if not GyroLang.t(str(fd.label)).to_lower().contains(_query):
				continue
			count += 1
			%ContentVBox.add_child(DialogStyles.caption(" › ".join(_path_of(str(page)))))
			_build_field(fd)
	if count == 0:
		%ContentVBox.add_child(DialogStyles.body(GyroLang.t("settings.no_results")))


func _fields_for(id: String) -> Array:
	match id:
		"display.window":
			return [
				{"key": "design_width", "label": "settings.design_width", "type": "int", "min": 64, "max": 8192},
				{"key": "design_height", "label": "settings.design_height", "type": "int", "min": 64, "max": 8192},
				{"key": "_swap", "label": "settings.swap", "type": "swap"},
				{"key": "_presets", "label": "settings.presets", "type": "presets"},
				{"key": "orientation", "label": "orientation", "type": "option", "options": GyroProjectSettings.ORIENTATIONS, "labels": "orient"},
			]
		"display.stretch":
			return [
				{"key": "stretch_aspect", "label": "settings.stretch_aspect", "type": "option", "options": GyroProjectSettings.ASPECTS, "labels": "aspect"},
				{"key": "stretch_scale", "label": "settings.stretch_scale", "type": "float", "min": 0.25, "max": 4.0, "step": 0.05},
			]
		"rendering":
			return [
				{"key": "fps_target", "label": "settings.fps", "type": "option", "options": GyroProjectSettings.FPS_OPTIONS, "labels": "fps"},
				{"key": "vsync", "label": "settings.vsync", "type": "bool"},
				{"key": "clear_color", "label": "settings.clear_color", "type": "color"},
			]
		"physics":
			return [
				{"key": "default_gravity", "label": "settings.gravity", "type": "float", "min": -5000.0, "max": 5000.0, "step": 10.0},
				{"key": "physics_ticks", "label": "settings.physics_ticks", "type": "option", "options": GyroProjectSettings.TICK_OPTIONS, "labels": "ticks"},
			]
		"audio":
			return [
				{"key": "default_volume", "label": "settings.volume", "type": "float", "min": 0.0, "max": 1.0, "step": 0.05},
			]
	return []


func _build_field(d: Dictionary) -> void:
	var key := str(d.key)
	var type := str(d.type)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	%ContentVBox.add_child(box)
	box.add_child(DialogStyles.caption(GyroLang.t(str(d.label))))
	match type:
		"text", "secret":
			var edit := DialogStyles.field()
			edit.text = str(_val(key))
			edit.secret = type == "secret"
			edit.text_changed.connect(func(t: String):
				_write(key, t)
				if str(d.get("validate", "")) == "package":
					edit.modulate = Color.WHITE if _is_valid_package(t) else Color(1.0, 0.6, 0.6)
			)
			if str(d.get("validate", "")) == "package":
				edit.modulate = Color.WHITE if _is_valid_package(edit.text) else Color(1.0, 0.6, 0.6)
			box.add_child(edit)
		"int", "float":
			var spin := SpinBox.new()
			spin.min_value = _num(d.get("min", 0))
			spin.max_value = _num(d.get("max", 100000), 100000.0)
			spin.step = _num(d.get("step", 1.0 if type == "int" else 0.01), 1.0)
			spin.rounded = type == "int"
			spin.value = _num(_val(key))
			spin.custom_minimum_size = Vector2(0, GyroUI.sz(40))
			spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			DialogStyles.style_field(spin.get_line_edit())
			spin.value_changed.connect(func(v: float):
				_write(key, int(v) if type == "int" else v)
			)
			box.add_child(spin)
		"bool":
			var check := CheckBox.new()
			check.button_pressed = bool(_val(key))
			check.custom_minimum_size = Vector2(0, GyroUI.sz(38))
			check.toggled.connect(func(on: bool): _write(key, on))
			box.add_child(check)
		"color":
			var cp := ColorPickerButton.new()
			cp.custom_minimum_size = Vector2(0, GyroUI.sz(40))
			cp.edit_alpha = false
			var raw := str(_val(key))
			cp.color = Color(raw) if raw.begins_with("#") else Color.BLACK
			cp.color_changed.connect(func(c: Color): _write(key, "#" + c.to_html(false)))
			box.add_child(cp)
		"option":
			var opt := OptionButton.new()
			var options: Array = d.get("options", [])
			for i in options.size():
				opt.add_item(_option_label(str(d.get("labels", "")), options[i]), i)
			var current = _val(key)
			var idx := options.find(current)
			if idx < 0 and (current is int or current is float):
				idx = options.find(_int(current))
			opt.selected = maxi(0, idx)
			opt.custom_minimum_size = Vector2(0, GyroUI.sz(40))
			opt.item_selected.connect(func(i: int):
				_write(key, options[i])
				if key == "orientation":
					project.settings.orient_design()
					_save()
					settings_changed.emit()
					_build_page()
			)
			box.add_child(opt)
		"swap":
			var swap := _btn("⇄  " + str(int(_num(_val("design_width")))) + " × " + str(int(_num(_val("design_height")))))
			swap.custom_minimum_size.y = GyroUI.sz(40)
			swap.pressed.connect(func():
				project.settings.swap_design()
				_save()
				settings_changed.emit()
				_build_page()
			)
			box.add_child(swap)
		"presets":
			var grid := GridContainer.new()
			grid.columns = 3 if not _narrow else 2
			grid.add_theme_constant_override("h_separation", 6)
			grid.add_theme_constant_override("v_separation", 6)
			for p in PRESETS:
				var w := int(p[0])
				var h := int(p[1])
				if project.settings.is_landscape() and w < h:
					var t := w
					w = h
					h = t
				elif not project.settings.is_landscape() and w > h:
					var t2 := w
					w = h
					h = t2
				var btn := _btn("%d × %d" % [w, h])
				btn.custom_minimum_size.y = GyroUI.sz(38)
				btn.pressed.connect(func():
					project.settings.design_width = w
					project.settings.design_height = h
					_save()
					settings_changed.emit()
					_build_page()
				)
				grid.add_child(btn)
			box.add_child(grid)
	%ContentVBox.add_child(_spacer(4))


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, GyroUI.sz(h))
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _option_label(kind: String, value: Variant) -> String:
	match kind:
		"orient": return GyroLang.t("orient_" + str(value))
		"aspect": return GyroLang.t("settings.aspect_" + str(value))
		"fps": return GyroLang.t("settings.fps_unlimited") if _int(value) == 0 else str(_int(value)) + " FPS"
		"ticks": return str(_int(value)) + " Hz"
	return str(value)

func _val(key: String) -> Variant:
	if project == null or project.settings == null:
		return _fallback(key)
	var v = project.settings.get(key)
	return v if v != null else _fallback(key)


func _fallback(key: String) -> Variant:
	match key:
		"design_width": return 480
		"design_height": return 720
		"stretch_aspect": return "expand"
		"stretch_scale": return 1.0
		"orientation": return "auto"
		"fps_target", "physics_ticks": return 60
		"vsync", "compress_textures": return true
		"build_release_version": return false
		"clear_color": return "#000000"
		"default_gravity": return 0.0
		"default_volume": return 1.0
		"version_code": return 1
		"version_name": return "1.0.0"
		"permissions": return []
	return ""


func _num(value: Variant, fallback := 0.0) -> float:
	if value is float:
		return value
	if value is int:
		return float(value)
	if value is bool:
		return 1.0 if value else 0.0
	if value is String:
		return str(value).to_float()
	return fallback


func _int(value: Variant, fallback := 0) -> int:
	if value is int:
		return value
	if value is float or value is bool or value is String:
		return int(_num(value, float(fallback)))
	return fallback


func _write(key: String, value: Variant) -> void:
	if updating or project == null or project.settings == null:
		return
	project.settings.set(key, value)
	_save()
	settings_changed.emit()


func _save() -> void:
	if project != null and save_path != "":
		GyroProjectJSON.save_to_file(project, save_path)

func _is_valid_package(value: String) -> bool:
	if value == "":
		return true
	var regex := RegEx.create_from_string("^[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)+$")
	return regex.search(value) != null
