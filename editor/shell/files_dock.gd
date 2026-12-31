## Project file browser: folders, scripts, scenes and assets in one tree.
##
## The tree is virtual — it is rebuilt from [GyroProject] collections on every
## [method rebuild]; folders exist only as path strings in `project.folders`
## and `project.asset_folders`. A synthetic "Project" root row heads the tree
## and doubles as the drop target for "move to root".
## Drag & drop moves items between folders; the drop indicator and the edge
## autoscroll live here (see [_autoscroll_list]).
class_name GyroFilesDock
extends GyroEditorDock

signal assets_changed
signal structure_changed
signal open_script_requested(script: GyroScript)
signal open_scene_requested(scene: GyroScene)
signal item_selected(item: Dictionary)

const KINDS := ["sprite", "sound", "font", "video", "other"]
const ROW_H := 40.0
const ICON_SIDE := 20.0

var project: GyroProject
var project_path := ""
## folder path -> expanded flag; persisted in `.files_ui.json`.
var expanded := {}
var selected_key := ""
var selected_item: Dictionary = {}
var _scroll: ScrollContainer
var _list: VBoxContainer
var _touch: GyroTouchScroll
var _menu: GyroMenuDialog
## Which menu is currently open: "item" (row actions) or "add" (plus button).
var _menu_mode := ""
var _indicator: ColorRect
## Drop zones: rows that accept a dragged item (folders + the root row +
## object rows, which resolve to their parent folder).
var _drop_rows: Array = []
var _drag_item: Dictionary = {}
var _drag_panel: Control
var _drag_moved := false
var _press_pos := Vector2.ZERO
var _drop_path := ""
var _drop_found := false
var _pointer := Vector2.ZERO
var _last_tap_key := ""
var _last_tap_ms := 0
var _query := ""
var _search_dialog: GyroDockSearchDialog

#region Path helpers

static func join_path(a: String, b: String) -> String:
	if a == "":
		return b
	if b == "":
		return a
	return a + "/" + b

static func parent_of(path: String) -> String:
	var i := path.rfind("/")
	return "" if i < 0 else path.substr(0, i)

## Drops the leading kind segment ("sprite/chars/x" -> "chars/x").
static func strip_kind(path: String) -> String:
	var p := path.replace("\\", "/")
	if p == "":
		return ""
	var parts := p.split("/")
	if parts.size() > 0 and KINDS.has(str(parts[0])):
		parts.remove_at(0)
	return "/".join(parts)

## Asset folders are stored as "kind/display/path"; this returns display/path.
static func display_folder(a: GyroAsset) -> String:
	var f := str(a.folder).replace("\\", "/")
	if f == "":
		return ""
	var parts := f.split("/")
	if parts.size() > 0 and str(parts[0]) == a.kind:
		parts.remove_at(0)
	return "/".join(parts)

static func store_folder(kind: String, display: String) -> String:
	return "" if display == "" else kind + "/" + display

## Guesses the asset kind from the picked file extension.
static func kind_for_ext(ext: String) -> String:
	match ext.to_lower():
		"png", "jpg", "jpeg", "webp", "svg": return "sprite"
		"mp3", "ogg", "wav": return "sound"
		"ttf", "otf", "woff2", "woff": return "font"
		"webm", "ogv": return "video"
	return "other"

#endregion

func _init() -> void:
	super(GyroLang.t("ed.files"), "y", true, true, true)
	expanded_size = 200.0
	search_pressed.connect(_open_search)
	menu_pressed.connect(_open_selected_menu)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 2)
	_scroll.add_child(_list)
	_touch = GyroTouchScroll.new()
	add_child(_touch)
	_touch.setup(_scroll)
	# Touch scrolling must not fight an active drag.
	_touch.gate = func(): return _drag_item.is_empty()
	_indicator = ColorRect.new()
	_indicator.color = Color(0.35, 0.82, 0.98, 0.9)
	_indicator.visible = false
	_indicator.z_index = 6
	_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_indicator)
	add_pressed.connect(_open_add_menu2)

func _ready() -> void:
	pass

## Top-level Control ancestor; dialogs are parented to it so they cover
## the whole editor screen, not just the dock rect.
func _host() -> Control:
	var n: Node = self
	var last: Control = self
	while n != null:
		if n is Control:
			last = n as Control
		n = n.get_parent()
	return last

func _open_search() -> void:
	if _search_dialog == null:
		_search_dialog = GyroDockSearchDialog.new()
		_host().add_child(_search_dialog)
		_search_dialog.z_index = 120
		_search_dialog.query_changed.connect(func(t: String):
			_query = t
			rebuild()
		)
	_search_dialog.open(GyroLang.t("search"), _query)

func setup(proj: GyroProject, path: String) -> void:
	project = proj
	project_path = path
	selected_key = ""
	selected_item = {}
	_load_state()
	rebuild()

#region Rebuild & rendering

func rebuild() -> void:
	GyroUI.clear_children(_list)
	_drop_rows.clear()
	_indicator.visible = false
	set_menu_enabled(not selected_item.is_empty() and str(selected_item.type) != "root")
	if project == null:
		return
	var q := _query.strip_edges().to_lower()
	var root := _collect()
	var count := 0
	if q != "":
		count = _render_matches(root, q)
	else:
		_render_root_row()
		if bool(expanded.get("__root__", true)):
			_render_level(root, 1)
	if _list.get_child_count() == 0:
		var hint := Label.new()
		hint.text = GyroLang.t("ed.files_empty")
		hint.add_theme_font_size_override("font_size", GyroUI.fs(12))
		hint.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
		_list.add_child(hint)
	if _search_dialog != null and is_instance_valid(_search_dialog) and _search_dialog.visible:
		_search_dialog.set_count(count)
	_save_state()

## Assembles the virtual tree from project collections into nested dicts.
func _collect() -> Dictionary:
	var root := _new_dir("", "")
	for f in project.folders:
		_ensure_dir(root, str(f).replace("\\", "/"))
	for f in project.asset_folders:
		_ensure_dir(root, strip_kind(str(f)))
	for sv in project.scripts:
		var s := sv as GyroScript
		if s == null:
			continue
		var folder := str(s.folder).replace("\\", "/")
		_ensure_dir(root, folder)
		_place(root, folder, {"type": "script", "name": s.script_name, "ref": s})
	for av in project.assets:
		var a := av as GyroAsset
		if a == null:
			continue
		var folder := display_folder(a)
		_ensure_dir(root, folder)
		_place(root, folder, {"type": "asset", "name": a.asset_name, "ref": a})
	for scv in project.scenes:
		var sc := scv as GyroScene
		if sc == null:
			continue
		# Scenes always live at the tree root (no folder support).
		_place(root, "", {"type": "scene", "name": sc.scene_name, "ref": sc})
	return root

func _new_dir(nm: String, path: String) -> Dictionary:
	return {"type": "folder", "name": nm, "path": path, "key": "folder:" + path, "ref": null, "dirs": {}, "files": []}

func _ensure_dir(root: Dictionary, path: String) -> Dictionary:
	var cur := root
	if path == "":
		return cur
	var acc := ""
	for seg in path.split("/"):
		var s := str(seg)
		if s == "":
			continue
		acc = join_path(acc, s)
		var dirs: Dictionary = cur.dirs
		if not dirs.has(s):
			dirs[s] = _new_dir(s, acc)
		cur = dirs[s]
	return cur

func _place(root: Dictionary, folder: String, item: Dictionary) -> void:
	var dir := _ensure_dir(root, folder)
	var path := join_path(folder, str(item.name))
	item["path"] = path
	item["key"] = str(item.type) + ":" + path
	(dir.files as Array).append(item)

func _render_level(node: Dictionary, depth: int) -> void:
	var names: Array = (node.dirs as Dictionary).keys()
	names.sort_custom(func(a, b): return str(a).to_lower() < str(b).to_lower())
	for nm in names:
		var child: Dictionary = (node.dirs as Dictionary)[nm]
		_render_row(child, depth)
		if bool(expanded.get(str(child.path), false)):
			_render_level(child, depth + 1)
	var files: Array = (node.files as Array).duplicate()
	files.sort_custom(func(a, b): return str(a.name).to_lower() < str(b.name).to_lower())
	for f in files:
		_render_row(f as Dictionary, depth)

func _render_matches(node: Dictionary, q: String) -> int:
	var flat: Array = []
	_flatten(node, flat)
	flat.sort_custom(func(a, b): return str(a.path).to_lower() < str(b.path).to_lower())
	var count := 0
	for fv in flat:
		var f := fv as Dictionary
		if str(f.type) == "folder":
			continue
		if not str(f.name).to_lower().contains(q) and not str(f.path).to_lower().contains(q):
			continue
		# Search results are flat; the parent path goes into the tooltip.
		_render_row(f, 0, str(parent_of(str(f.path))))
		count += 1
	return count

func _flatten(node: Dictionary, out: Array) -> void:
	for nm in (node.dirs as Dictionary).keys():
		var child: Dictionary = (node.dirs as Dictionary)[nm]
		out.append(child)
		_flatten(child, out)
	for f in (node.files as Array):
		out.append(f)

## The synthetic tree head; also the drop zone for "move to root".
func _render_root_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2(0, ROW_H)
	_list.add_child(row)
	var open := bool(expanded.get("__root__", true))
	var arrow := DialogStyles.chevron(open, 15, Vector2(22, ROW_H))
	arrow.pressed.connect(func():
		expanded["__root__"] = not open
		rebuild()
	)
	row.add_child(arrow)
	row.add_child(GyroUI.icon("res://ui/icons/folder.svg", int(ICON_SIDE), Color(0.35, 0.82, 0.98)))
	var btn := Button.new()
	btn.text = GyroLang.t("files_root")
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.clip_text = true
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, ROW_H)
	btn.add_theme_font_size_override("font_size", GyroUI.fs(14))
	var sel := selected_key == "root"
	btn.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY if sel else DesignTokens.COLOR_TEXT_SECONDARY)
	var st := StyleBoxFlat.new()
	st.bg_color = DesignTokens.COLOR_ACCENT_SOFT if sel else Color(0, 0, 0, 0)
	st.set_corner_radius_all(6)
	st.content_margin_left = 6
	btn.add_theme_stylebox_override("normal", st)
	btn.add_theme_stylebox_override("hover", st)
	btn.add_theme_stylebox_override("pressed", st)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.pressed.connect(func(): _on_row_tapped({"type": "root", "name": GyroLang.t("files_root"), "path": "", "key": "root", "ref": null}, btn))
	row.add_child(btn)
	_drop_rows.append({"path": "", "control": row})

func _render_row(item: Dictionary, depth: int, subtitle := "") -> void:
	var is_folder := str(item.type) == "folder"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2(0, ROW_H)
	_list.add_child(row)
	if depth > 0:
		row.add_child(_guide(depth))
	if is_folder:
		var open := bool(expanded.get(str(item.path), false))
		var arrow := DialogStyles.chevron(open, 15, Vector2(22, ROW_H))
		arrow.pressed.connect(func():
			expanded[str(item.path)] = not bool(expanded.get(str(item.path), false))
			rebuild()
		)
		row.add_child(arrow)
	else:
		var pad := Control.new()
		pad.custom_minimum_size = Vector2(22, 0)
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(pad)
	row.add_child(_make_icon(item))
	var btn := Button.new()
	btn.text = str(item.name)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, ROW_H)
	btn.add_theme_font_size_override("font_size", GyroUI.fs(14))
	var sel := str(item.key) == selected_key
	btn.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY if sel else DesignTokens.COLOR_TEXT_SECONDARY)
	btn.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
	var st := StyleBoxFlat.new()
	st.bg_color = DesignTokens.COLOR_ACCENT_SOFT if sel else Color(0, 0, 0, 0)
	st.set_corner_radius_all(6)
	st.content_margin_left = 6
	st.content_margin_right = 6
	btn.add_theme_stylebox_override("normal", st)
	var hov := st.duplicate() as StyleBoxFlat
	hov.bg_color = DesignTokens.COLOR_SURFACE_2 if not sel else DesignTokens.COLOR_ACCENT_SOFT
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", hov)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if subtitle != "":
		btn.tooltip_text = subtitle
	btn.pressed.connect(func(): _on_row_tapped(item, btn))
	btn.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			selected_key = str(item.key)
			selected_item = item
			set_menu_enabled(true)
			item_selected.emit(item)
			_open_selected_menu()
	)
	# Drag starts on move (no long-press): see GyroUI.attach_drag.
	GyroUI.attach_drag(btn, func(): _start_drag(item, row), 24.0)
	row.add_child(btn)
	# Disabled scripts render dimmed, mirroring the structure screen.
	if item.ref is GyroScript and (item.ref as GyroScript).disabled:
		row.modulate.a = 0.45
	if is_folder:
		_drop_rows.append({"path": str(item.path), "control": row})
	else:
		# Dropping onto an object means "into its folder".
		_drop_rows.append({"path": parent_of(str(item.path)), "control": row})

## Vertical indent guides; one 22px slot per level, line centered in the slot.
const GUIDE_W := 22.0
func _guide(depth: int) -> Control:
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	for i in depth:
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(GUIDE_W, ROW_H)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var v := ColorRect.new()
		v.color = Color(1, 1, 1, 0.14)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.position = Vector2(GUIDE_W * 0.5 - 0.5, 0.0)
		v.size = Vector2(1.0, ROW_H)
		slot.add_child(v)
		box.add_child(slot)
	return box

func _make_icon(item: Dictionary) -> Control:
	var t := str(item.type)
	if t == "asset":
		var a := item.ref as GyroAsset
		if a.kind == "sprite":
			var tex := GyroMedia.load_texture(GyroAssetPaths.resolve_asset_path(a.path, project_path))
			if tex != null:
				var tr := TextureRect.new()
				tr.texture = tex
				tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				tr.custom_minimum_size = Vector2(ICON_SIDE, ICON_SIDE)
				tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
				return tr
		if a.kind == "font":
			var fl := Label.new()
			fl.text = "Aa"
			fl.custom_minimum_size = Vector2(ICON_SIDE, ICON_SIDE)
			fl.add_theme_font_size_override("font_size", GyroUI.fs(12))
			fl.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
			fl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			return fl
	var path := "res://ui/icons/file.svg"
	match t:
		"folder": path = "res://ui/icons/folder.svg"
		"scene": path = "res://ui/icons/layout.svg"
		"script": path = "res://ui/icons/script_code.svg" if (item.ref as GyroScript).is_code else "res://ui/icons/script_visual.svg"
		"asset":
			match (item.ref as GyroAsset).kind:
				"sound": path = "res://ui/icons/sound.svg"
				"video": path = "res://ui/icons/play.svg"
	var rect := GyroUI.icon(path, int(ICON_SIDE), DesignTokens.COLOR_TEXT_MUTED)
	rect.custom_minimum_size = Vector2(ICON_SIDE, ICON_SIDE)
	return rect

#endregion

#region Selection & activation

func _on_row_tapped(item: Dictionary, btn: Button) -> void:
	if btn.get_meta("gyro_drag_fired", false):
		btn.set_meta("gyro_drag_fired", false)
		return
	if not _drag_item.is_empty():
		return
	var key := str(item.key)
	var now := Time.get_ticks_msec()
	selected_key = key
	selected_item = item
	item_selected.emit(item)
	# Double tap activates (open script/scene, toggle folder).
	if _last_tap_key == key and now - _last_tap_ms < 400:
		_last_tap_key = ""
		_activate(item)
		rebuild()
		return
	_last_tap_key = key
	_last_tap_ms = now
	rebuild()

func _activate(item: Dictionary) -> void:
	match str(item.type):
		"root":
			expanded["__root__"] = not bool(expanded.get("__root__", true))
		"folder":
			expanded[str(item.path)] = not bool(expanded.get(str(item.path), false))
		"script":
			open_script_requested.emit(item.ref as GyroScript)
		"scene":
			open_scene_requested.emit(item.ref as GyroScene)

## Folder where new items land: the selected folder, or the parent of the
## selected file.
func _target_folder() -> String:
	if selected_item.is_empty():
		return ""
	if str(selected_item.type) == "folder":
		return str(selected_item.path)
	return parent_of(str(selected_item.path))

#endregion

#region Menus

func _ensure_menu() -> void:
	if _menu == null:
		_menu = GyroMenuDialog.new()
		_menu.item_pressed.connect(_on_menu_item)
	if _menu.get_parent() == null:
		_host().add_child(_menu)
		_menu.z_index = 120

## Context menu for the selected row; item set depends on the row type.
func _open_selected_menu() -> void:
	if selected_item.is_empty() or str(selected_item.type) == "root":
		return
	_ensure_menu()
	_menu_mode = "item"
	var items: Array = []
	var t := str(selected_item.type)
	items.append({"id": "open", "label": GyroLang.t("open")})
	items.append({"id": "rename", "label": GyroLang.t("rename")})
	if t != "folder":
		items.append({"id": "duplicate", "label": GyroLang.t("duplicate")})
	if t == "folder":
		var open := bool(expanded.get(str(selected_item.path), false))
		items.append({"id": "toggle_folder", "label": GyroLang.t("folder_collapse") if open else GyroLang.t("folder_expand")})
	if t == "script":
		var dis := (selected_item.ref as GyroScript).disabled
		items.append({"id": "toggle_disable", "label": GyroLang.t("script_enable") if dis else GyroLang.t("script_disable")})
	items.append({"sep": true})
	items.append({"id": "delete", "label": GyroLang.t("delete"), "kind": "danger"})
	_menu.open_menu(str(selected_item.name), items)

func _open_add_menu2() -> void:
	_ensure_menu()
	_menu_mode = "add"
	var items := [
		{"id": "new_folder", "label": GyroLang.t("new_folder")},
		{"id": "new_script", "label": GyroLang.t("new_script")},
		{"id": "add_file", "label": GyroLang.t("add_file")},
		{"id": "new_scene", "label": GyroLang.t("ed.new_scene")},
	]
	_menu.open_menu(GyroLang.t("add"), items)

func _on_menu_item(id: String) -> void:
	if _menu_mode == "add":
		match id:
			"new_folder": _ask_name(GyroLang.t("new_folder"), "", "new_folder", {})
			"new_script": _ask_name(GyroLang.t("new_script"), "", "new_script", {})
			"add_file": _import(_target_folder())
			"new_scene": _ask_name(GyroLang.t("ed.new_scene"), "", "new_scene", {})
		return
	if selected_item.is_empty():
		return
	var item := selected_item
	match id:
		"open": _activate(item)
		"rename": _ask_name(GyroLang.t("rename"), str(item.name), "rename", item)
		"duplicate": _duplicate_item(item)
		"toggle_folder":
			var p := str(item.path)
			expanded[p] = not bool(expanded.get(p, false))
			_save_state()
			rebuild()
		"toggle_disable":
			var s := item.ref as GyroScript
			if s != null:
				s.disabled = not s.disabled
				project.mark_merged_dirty()
				_touch_project()
				rebuild()
		"delete": _ask_delete(item)

#endregion

#region Mutations (create / rename / duplicate / delete)

func _ask_name(title: String, initial: String, mode: String, target: Dictionary) -> void:
	var d := preload("res://ui/components/gyro_input_dialog.tscn").instantiate()
	_host().add_child(d)
	d.z_index = 120
	d.setup(title, GyroLang.t("name_placeholder"), initial)
	d.open()
	d.confirmed_text.connect(func(text: String): _apply_name(mode, target, text))
	d.visibility_changed.connect(func():
		if not d.visible:
			d.queue_free()
	)

func _apply_name(mode: String, target: Dictionary, raw: String) -> void:
	var clean := GyroUI.sanitize_name(raw)
	if GyroUI.is_bad_name(clean):
		GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("enter_correct_name"))
		return
	match mode:
		"new_folder":
			var p := join_path(_target_folder(), clean)
			if _folder_exists(p):
				GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("folder_exists"))
				return
			project.folders.append(p)
			expanded[p] = true
			expanded[parent_of(p)] = true
		"new_script":
			var folder := _target_folder()
			if _script_name_taken(clean, folder, null):
				GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("script_exists"))
				return
			var s := GyroScript.new()
			s.script_name = clean
			s.folder = folder
			s.blueprint = GyroEventBlueprint.new()
			project.scripts.append(s)
			expanded[folder] = true
		"new_scene":
			# Scene creation continues in the scene dock root-type panel.
			_create_scene(clean)
		"rename":
			_rename(target, clean)
	_touch_project()
	rebuild()

## New scenes start with an untyped root; the scene dock then offers the
## Godot-style "create root node" choice.
func _create_scene(scene_name: String) -> void:
	if project == null or scene_name == "":
		return
	var sc := GyroScene.new()
	sc.id = "scene_" + scene_name.to_lower() + "_" + str(project.scenes.size() + 1)
	sc.scene_name = scene_name
	sc.root.node_name = scene_name
	sc.root.id = "n_" + scene_name
	sc.root.type = ""
	project.scenes.append(sc)
	_touch_project()
	rebuild()

func _rename(item: Dictionary, clean: String) -> void:
	match str(item.type):
		"folder":
			var old := str(item.path)
			var next := join_path(parent_of(old), clean)
			if next != old:
				if _folder_exists(next):
					GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("folder_exists"))
					return
				_move_folder(old, parent_of(next), clean)
		"script":
			var s := item.ref as GyroScript
			if clean != s.script_name and _script_name_taken(clean, s.folder, s):
				GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("script_exists"))
				return
			s.script_name = clean
		"asset":
			var a := item.ref as GyroAsset
			if clean != a.asset_name and _asset_name_taken(clean, a.kind, a):
				GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("asset_exists"))
				return
			a.asset_name = clean
		"scene":
			var sc := item.ref as GyroScene
			sc.scene_name = clean
			if sc.root != null:
				sc.root.node_name = clean

func _duplicate_item(item: Dictionary) -> void:
	match str(item.type):
		"script":
			var s := item.ref as GyroScript
			if s == null:
				return
			var ns := GyroScript.new()
			ns.script_name = _unique_name(s.script_name, func(n: String): return _script_name_taken(n, s.folder, null))
			ns.folder = s.folder
			ns.disabled = s.disabled
			ns.blueprint = s.blueprint.duplicate(true) if s.blueprint != null else GyroEventBlueprint.new()
			project.scripts.append(ns)
			expanded[ns.folder] = true
		"asset":
			var a := item.ref as GyroAsset
			if a == null:
				return
			var na := GyroAsset.new()
			na.id = "a" + str(Time.get_unix_time_from_system()) + str(randi() % 100000)
			na.kind = a.kind
			na.asset_name = _unique_name(a.asset_name, func(n: String): return _asset_name_taken(n, a.kind, null))
			na.path = a.path
			na.folder = a.folder
			project.assets.append(na)
		"scene":
			var sc := item.ref as GyroScene
			if sc == null:
				return
			var nsc := sc.duplicate(true) as GyroScene
			nsc.id = "scene_" + str(Time.get_unix_time_from_system())
			nsc.scene_name = _unique_name(sc.scene_name, func(n: String): return _scene_name_taken(n))
			project.scenes.append(nsc)
	_touch_project()
	rebuild()

func _unique_name(base: String, taken: Callable) -> String:
	var candidate := base + "_copy"
	var i := 2
	while taken.call(candidate):
		candidate = base + "_copy" + str(i)
		i += 1
	return candidate

func _scene_name_taken(nm: String) -> bool:
	for scv in project.scenes:
		var sc := scv as GyroScene
		if sc != null and sc.scene_name == nm:
			return true
	return false

func _ask_delete(item: Dictionary) -> void:
	var body := ""
	match str(item.type):
		"folder": body = GyroLang.t("delete_folder_q") % str(item.path)
		"script": body = GyroLang.t("delete_script_q") % str(item.name)
		"asset": body = GyroLang.t("delete_asset_q") % str(item.name)
		"scene": body = GyroLang.t("ed.delete_scene_q") % str(item.name)
	var d := preload("res://ui/components/gyro_dialog.tscn").instantiate()
	_host().add_child(d)
	d.z_index = 120
	d.setup(GyroLang.t("delete"), body, GyroLang.t("delete"), GyroLang.t("cancel"), true)
	d.open()
	d.confirmed.connect(func(): _delete(item))
	d.visibility_changed.connect(func():
		if not d.visible:
			d.queue_free()
	)

func _delete(item: Dictionary) -> void:
	match str(item.type):
		"folder":
			_delete_folder(str(item.path))
		"script":
			project.scripts.erase(item.ref)
		"asset":
			var a := item.ref as GyroAsset
			GyroMedia.invalidate_texture(GyroAssetPaths.resolve_asset_path(a.path, project_path))
			project.assets.erase(a)
		"scene":
			# A project must always keep at least one scene.
			if project.scenes.size() <= 1:
				GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("ed.last_scene"))
				return
			var sc := item.ref as GyroScene
			project.scenes.erase(sc)
			if project.main_scene == sc.id:
				project.main_scene = project.scenes[0].id
	selected_key = ""
	selected_item = {}
	_touch_project()
	rebuild()

## Removes a folder and re-homes its contents into the parent folder.
func _delete_folder(path: String) -> void:
	var parent := parent_of(path)
	var prefix := path + "/"
	var keep: Array[String] = []
	for f in project.folders:
		var s := str(f)
		if s == path or s.begins_with(prefix):
			continue
		keep.append(s)
	project.folders = keep
	var akeep: Array[String] = []
	for f in project.asset_folders:
		var d := strip_kind(str(f))
		if d == path or d.begins_with(prefix):
			continue
		akeep.append(str(f))
	project.asset_folders = akeep
	for sv in project.scripts:
		var s := sv as GyroScript
		if s == null:
			continue
		if s.folder == path:
			s.folder = parent
		elif str(s.folder).begins_with(prefix):
			s.folder = join_path(parent, str(s.folder).substr(prefix.length()))
	for av in project.assets:
		var a := av as GyroAsset
		if a == null:
			continue
		var d := display_folder(a)
		if d == path:
			a.folder = store_folder(a.kind, parent)
		elif d.begins_with(prefix):
			a.folder = store_folder(a.kind, join_path(parent, d.substr(prefix.length())))
	expanded.erase(path)

func _folder_exists(path: String) -> bool:
	if path == "":
		return true
	for f in project.folders:
		if str(f) == path:
			return true
	for f in project.asset_folders:
		if strip_kind(str(f)) == path:
			return true
	for sv in project.scripts:
		var s := sv as GyroScript
		if s != null and str(s.folder) == path:
			return true
	for av in project.assets:
		var a := av as GyroAsset
		if a != null and display_folder(a) == path:
			return true
	return false

func _script_name_taken(nm: String, folder: String, exclude: GyroScript) -> bool:
	for sv in project.scripts:
		var s := sv as GyroScript
		if s != null and s != exclude and s.folder == folder and s.script_name == nm:
			return true
	return false

func _asset_name_taken(nm: String, kind: String, exclude: GyroAsset) -> bool:
	for av in project.assets:
		var a := av as GyroAsset
		if a != null and a != exclude and a.kind == kind and a.asset_name == nm:
			return true
	return false

#endregion

#region Import

func _import(folder: String) -> void:
	GyroFilePicker.pick_file("other", func(src: String): _do_import(src, folder), func(message: String):
		GyroUI.alert(_host(), GyroLang.t("error"), message)
	)

## Copies a picked file into the project `.files` tree, optionally compressing
## sprites, and registers it as an asset.
func _do_import(src: String, folder: String) -> void:
	var base := GyroAssetPaths.files_base_for_project(project_path)
	if base == "":
		return
	var kind := kind_for_ext(src.get_extension())
	var dir := base + kind + "/"
	DirAccess.make_dir_recursive_absolute(dir)
	var desired := GyroFilePicker.last_picked_file if GyroFilePicker.last_picked_file != "" else src.get_file()
	var unique := GyroAssetPaths.make_unique_file_name(dir, desired)
	var dest := dir + unique
	if DirAccess.copy_absolute(src, dest) != OK:
		GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("file_copy_failed"))
		return
	if src.begins_with("user://imported_"):
		DirAccess.remove_absolute(src)
	if kind == "sprite" and project.settings != null and project.settings.compress_textures:
		var res := GyroTextureCodec.process_sprite_file(dest)
		if bool(res.get("ok", false)) and str(res.get("new_path", "")) != "":
			dest = str(res.get("new_path"))
			unique = dest.get_file()
	var a := GyroAsset.new()
	a.id = "a" + str(Time.get_unix_time_from_system()) + str(randi() % 100000)
	a.kind = kind
	a.asset_name = GyroUI.sanitize_name(unique.get_basename())
	a.path = kind + "/" + unique
	a.folder = store_folder(kind, folder)
	project.assets.append(a)
	if folder != "":
		_register_folder(folder)
	expanded[folder] = true
	assets_changed.emit()
	_touch_project()
	rebuild()

## Materialises display folders into both folder registries so they survive
## a rebuild even while empty.
func _register_folder(display: String) -> void:
	if display == "":
		return
	if not project.folders.has(display):
		project.folders.append(display)
	for kind in KINDS:
		var stored := store_folder(kind, display)
		if not project.asset_folders.has(stored):
			project.asset_folders.append(stored)

#endregion

#region Drag & drop

func _start_drag(item: Dictionary, panel: Control) -> void:
	# Scenes are root-level only; dragging them is not supported.
	if str(item.type) == "scene":
		return
	_drag_item = item
	_drag_panel = panel
	_drag_moved = true
	_press_pos = _pointer
	panel.modulate.a = 0.5
	_update_drop()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
		_pointer = event.position
		var released := false
		if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
			released = (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
		elif event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed:
			released = true
		if released and not _drag_item.is_empty():
			_finish_drag()
			return
	if not _drag_item.is_empty():
		_autoscroll_list()
		_update_drop()

## Keeps the indicator (and thus the drop target) fresh every frame, even
## between input events — fixes the "flashing indicator" on touch.
func _process(_delta: float) -> void:
	if not _drag_item.is_empty():
		_update_drop()

## Edge autoscroll while dragging near the list borders.
func _autoscroll_list() -> void:
	var r := _scroll.get_global_rect()
	var zone := 56.0
	var step := 0.0
	if _pointer.y < r.position.y + zone:
		step = -14.0
	elif _pointer.y > r.end.y - zone:
		step = 14.0
	if step != 0.0:
		var max_v := _scroll.get_v_scroll_bar().max_value
		_scroll.scroll_vertical = int(clampf(_scroll.scroll_vertical + step, 0.0, max_v))

## Legacy fallback: dropping above the header also means "to root".
func _header_rect() -> Rect2:
	var root := get_child(0) as VBoxContainer
	if root == null or root.get_child_count() == 0:
		return Rect2()
	var header := root.get_child(0) as Control
	return header.get_global_rect() if header != null else Rect2()

func _update_drop() -> void:
	_drop_found = false
	_drop_path = ""
	_indicator.visible = false
	if not _drag_moved:
		return
	var drag_folder := str(_drag_item.type) == "folder"
	var drag_path := str(_drag_item.path)
	for zone in _drop_rows:
		var p := str(zone.path)
		var c := zone.control as Control
		if not is_instance_valid(c):
			continue
		if not c.get_global_rect().has_point(_pointer):
			continue
		# Never allow dropping a folder into itself or its own subtree.
		if drag_folder and (p == drag_path or p.begins_with(drag_path + "/")):
			continue
		_drop_path = p
		_drop_found = true
		_indicator.visible = true
		var r := c.get_global_rect()
		_indicator.global_position = Vector2(r.position.x, r.end.y - 2)
		_indicator.size = Vector2(r.size.x, 2)
		return
	var hr := _header_rect()
	if hr.size.x > 0.0 and hr.has_point(_pointer):
		_drop_found = true
		_drop_path = ""
		_indicator.visible = true
		_indicator.global_position = Vector2(hr.position.x, hr.end.y - 2)
		_indicator.size = Vector2(hr.size.x, 2)

func _finish_drag() -> void:
	if is_instance_valid(_drag_panel):
		_drag_panel.modulate.a = 1.0
	var item := _drag_item
	var found := _drop_found
	var path := _drop_path
	_drag_item = {}
	_drag_panel = null
	_drag_moved = false
	_drop_found = false
	_indicator.visible = false
	if item.is_empty():
		return
	if not found:
		return
	match str(item.type):
		"folder":
			_move_folder(str(item.path), path, str(item.name))
		"script":
			var s := item.ref as GyroScript
			if s.folder != path:
				if _script_name_taken(s.script_name, path, s):
					GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("script_exists"))
					return
				s.folder = path
				_register_folder(path)
		"asset":
			var a := item.ref as GyroAsset
			var stored := store_folder(a.kind, path)
			if a.folder != stored:
				if _asset_name_taken(a.asset_name, a.kind, a):
					GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("asset_exists"))
					return
				a.folder = stored
				_register_folder(path)
	expanded[path] = true
	_touch_project()
	rebuild()

## Rewrites every stored path under the moved folder prefix.
func _move_folder(old: String, new_parent: String, new_name: String) -> void:
	var next := join_path(new_parent, new_name)
	if next == old or next.begins_with(old + "/"):
		return
	if _folder_exists(next):
		GyroUI.alert(_host(), GyroLang.t("error"), GyroLang.t("folder_exists"))
		return
	var prefix := old + "/"
	var rewritten: Array[String] = []
	for f in project.folders:
		var s := str(f)
		if s == old:
			rewritten.append(next)
		elif s.begins_with(prefix):
			rewritten.append(next + "/" + s.substr(prefix.length()))
		else:
			rewritten.append(s)
	if not rewritten.has(next):
		rewritten.append(next)
	project.folders = rewritten
	var arewritten: Array[String] = []
	for f in project.asset_folders:
		var raw := str(f)
		var d := strip_kind(raw)
		var kind := raw.split("/")[0] if KINDS.has(str(raw.split("/")[0])) else ""
		if d == old:
			arewritten.append(store_folder(kind, next) if kind != "" else next)
		elif d.begins_with(prefix):
			var nd := next + "/" + d.substr(prefix.length())
			arewritten.append(store_folder(kind, nd) if kind != "" else nd)
		else:
			arewritten.append(raw)
	project.asset_folders = arewritten
	for sv in project.scripts:
		var s := sv as GyroScript
		if s == null:
			continue
		if s.folder == old:
			s.folder = next
		elif str(s.folder).begins_with(prefix):
			s.folder = next + "/" + str(s.folder).substr(prefix.length())
	for av in project.assets:
		var a := av as GyroAsset
		if a == null:
			continue
		var d := display_folder(a)
		if d == old:
			a.folder = store_folder(a.kind, next)
		elif d.begins_with(prefix):
			a.folder = store_folder(a.kind, next + "/" + d.substr(prefix.length()))
	expanded.erase(old)
	expanded[next] = true
	expanded[new_parent] = true

#endregion

#region Persistence

## Dock edits are discrete user actions, so they save immediately (no debounce).
func _touch_project() -> void:
	GyroProjectJSON.save_to_file(project, project_path)
	project.mark_merged_dirty()
	structure_changed.emit()

func _ui_path() -> String:
	return "" if project_path == "" else project_path.get_basename() + ".files_ui.json"

func _load_state() -> void:
	expanded = {}
	var p := _ui_path()
	if p == "" or not FileAccess.file_exists(p):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if parsed is Dictionary:
		for k in (parsed as Dictionary).get("open", []):
			expanded[str(k)] = true

func _save_state() -> void:
	var p := _ui_path()
	if p == "":
		return
	var open: Array = []
	for k in expanded.keys():
		if bool(expanded[k]):
			open.append(k)
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"open": open}))
	f.close()

#endregion
