## Main IDE screen: docks, viewport, block canvas, tabs and run control.
##
## Owns the [GyroEditorState] session (open scenes/scripts, selection, mode),
## the shell-level [UndoRedoManager] (scene edits only; block edits keep their
## own stack inside the embedded editor) and the debounced project save.
## Editor UI state (tabs, active scene/script, mode) persists per project in
## `<project>.editor_ui.json`; the scene camera lives in [GyroScene],
## the canvas camera in [GyroScript].
class_name GyroEditorScreen
extends Control

signal close_requested
signal custom_block_requested(block_name: String, pack_name: String)
signal custom_pack_requested(pack_name: String)
signal custom_import_requested
signal custom_edit_block_requested(block_id: String)
signal custom_edit_pack_requested(pack_name: String)
signal functions_requested
## Emitted after a custom-block body tab is saved and closed.
signal custom_body_closed

var state := GyroEditorState.new()
## Shell undo stack for scene-level edits (nodes, reparent, root type).
var undo := UndoRedoManager.new()
var viewport: GyroViewportPanel
var tools_bar: GyroViewportToolsBar
var canvas_tools_bar: GyroCanvasToolsBar
var canvas: GyroBlockCanvas
var scene_dock: GyroSceneTreeDock
var files_dock: GyroFilesDock
var inspector: GyroInspectorDock
var output_dock: GyroEditorDock
var node_dialog: GyroNodeDialog
var _node_menu: GyroMenuDialog
var _menu_node: GyroSceneNode
var strip: GyroPlayStrip
var _topbar: HBoxContainer
var _tabs: HBoxContainer
var _tabs_scroll: ScrollContainer
var _splitters: Array = []
var _left: VBoxContainer
var _center: VBoxContainer
var _middle: HBoxContainer
var _lsplit: GyroDockSplitter
var _rsplit: GyroDockSplitter
var _bsplit: GyroDockSplitter
var _title: Label
var _scene_btn: Button
var _script_btn: Button
var _eye_btn: Button
var _play_btn: Button
var _pause_btn: Button
var _stop_btn: Button

const SETTINGS_SCENE := preload("res://ui/screens/project_settings.tscn")

var _burger_panel: PanelContainer
var _burger_overlay: ColorRect
var _burger_btn: Button
var _export_dialog: GyroExportDialog
var _settings_screen: ProjectSettingsScreen
var _burger_entries: Array = []
## Debounced project save; flushed explicitly on back/export/close.
var _save_timer: Timer
var _log_viewer: GyroLogViewer
var _running := false
var _paused := false
var _peek := false
var _bg: ColorRect

#region Chrome & layout

func _ready() -> void:
	# Back/stop must keep working while the tree is paused during play.
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg = ColorRect.new()
	_bg.color = DesignTokens.COLOR_SURFACE
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	_build_topbar(root)
	_middle = HBoxContainer.new()
	_middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_middle.add_theme_constant_override("separation", 0)
	root.add_child(_middle)
	_build_left()
	_lsplit = GyroDockSplitter.new("x")
	_middle.add_child(_lsplit)
	_lsplit.configure(_left, 170.0, 460.0)
	_splitters.append(_lsplit)
	_build_center()
	_rsplit = GyroDockSplitter.new("x", true)
	inspector = GyroInspectorDock.new()
	_middle.add_child(_rsplit)
	_middle.add_child(inspector)
	_rsplit.configure(inspector, 190.0, 520.0)
	_splitters.append(_rsplit)
	node_dialog = GyroNodeDialog.new()
	add_child(node_dialog)
	node_dialog.type_selected.connect(_create_node)
	_node_menu = GyroMenuDialog.new()
	add_child(_node_menu)
	_node_menu.item_pressed.connect(_on_node_menu_item)
	_export_dialog = GyroExportDialog.new()
	add_child(_export_dialog)
	_settings_screen = SETTINGS_SCENE.instantiate()
	_settings_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_screen.visible = false
	_settings_screen.z_index = 97
	add_child(_settings_screen)
	_settings_screen.back_requested.connect(_close_settings)
	scene_dock.add_pressed.connect(func(): node_dialog.open())
	scene_dock.node_selected.connect(_on_select)
	scene_dock.node_activated.connect(_on_activate)
	scene_dock.node_menu_requested.connect(_open_node_menu)
	scene_dock.node_props_changed.connect(_on_props_changed)
	scene_dock.node_props_about_to_change.connect(func(_n: GyroSceneNode): undo.mark_field_focus())
	scene_dock.node_reparent_requested.connect(_on_reparent_to)
	scene_dock.root_type_requested.connect(_on_root_type)
	viewport.node_selected.connect(_on_select)
	viewport.node_move_started.connect(func(_n: GyroSceneNode): undo.mark_field_focus())
	viewport.node_moved.connect(_on_node_moved)
	# Camera moves mark the project dirty so view state gets saved.
	viewport.view_stored.connect(_touch)
	inspector.anchor_change_requested.connect(func(n: GyroSceneNode, a: String): viewport.apply_anchor_to(n, a))
	inspector.props_about_to_change.connect(func(_n: GyroSceneNode): undo.mark_field_focus())
	inspector.props_changed.connect(_on_props_changed)
	files_dock.assets_changed.connect(func(): inspector.rebuild())
	files_dock.structure_changed.connect(_on_files_changed)
	files_dock.open_script_requested.connect(open_script)
	files_dock.open_scene_requested.connect(func(sc: GyroScene):
		state.activate_scene(sc.id)
		_set_mode("scene")
		_refresh_all()
	)
	files_dock.item_selected.connect(func(item: Dictionary):
		if str(item.type) == "asset":
			inspector.set_asset(item.ref as GyroAsset, state.project_path)
			inspector.set_open(true)
	)
	undo.setup(_snapshot, _restore)
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 1.5
	_save_timer.timeout.connect(func():
		if state.dirty:
			state.save()
	)
	add_child(_save_timer)
	_build_burger()
	strip = GyroPlayStrip.new()
	strip.visible = false
	add_child(strip)
	strip.peek_requested.connect(_toggle_peek)
	strip.pause_requested.connect(_toggle_pause)
	strip.stop_requested.connect(_stop)
	_update_run_buttons()
	resized.connect(_clamp_splits)
	_clamp_splits.call_deferred()

func _clamp_splits() -> void:
	for s in _splitters:
		if s != null and is_instance_valid(s):
			s.clamp_now()

func _build_left() -> void:
	_left = VBoxContainer.new()
	_left.clip_contents = true
	_left.custom_minimum_size = Vector2(GyroUI.sz(220), 0)
	_left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_theme_constant_override("separation", 0)
	_middle.add_child(_left)
	scene_dock = GyroSceneTreeDock.new()
	_left.add_child(scene_dock)
	var vsplit := GyroDockSplitter.new("y")
	_left.add_child(vsplit)
	vsplit.configure(scene_dock, 96.0, 620.0, true)
	_splitters.append(vsplit)
	files_dock = GyroFilesDock.new()
	_left.add_child(files_dock)

func _build_center() -> void:
	_center = VBoxContainer.new()
	_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_center.add_theme_constant_override("separation", 0)
	_middle.add_child(_center)
	_tabs_scroll = ScrollContainer.new()
	_tabs_scroll.custom_minimum_size = Vector2(0, GyroUI.sz(36))
	_tabs_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_tabs_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_center.add_child(_tabs_scroll)
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 4)
	_tabs.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_tabs_scroll.add_child(_tabs)
	var tabs_touch := GyroTouchScroll.new()
	add_child(tabs_touch)
	tabs_touch.horizontal = true
	tabs_touch.setup(_tabs_scroll)
	canvas_tools_bar = GyroCanvasToolsBar.new()
	canvas_tools_bar.visible = false
	_center.add_child(canvas_tools_bar)
	viewport = GyroViewportPanel.new()
	tools_bar = GyroViewportToolsBar.new()
	_center.add_child(tools_bar)
	tools_bar.setup(viewport)
	tools_bar.undo_requested.connect(func(): undo.undo())
	tools_bar.redo_requested.connect(func(): undo.redo())
	viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewport.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_center.add_child(viewport)
	canvas = GyroBlockCanvas.new()
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.visible = false
	_center.add_child(canvas)
	canvas_tools_bar.setup(canvas)
	canvas_tools_bar.undo_requested.connect(func(): canvas.undo())
	canvas_tools_bar.redo_requested.connect(func(): canvas.redo())
	canvas.changed.connect(_touch)
	canvas.undo_point.connect(func(): undo.push_undo())
	canvas.create_block_requested.connect(func(a, b): custom_block_requested.emit(a, b))
	canvas.create_pack_requested.connect(func(a): custom_pack_requested.emit(a))
	canvas.import_pack_requested.connect(func(): custom_import_requested.emit())
	canvas.edit_block_requested.connect(func(a): custom_edit_block_requested.emit(a))
	canvas.edit_pack_requested.connect(func(a): custom_edit_pack_requested.emit(a))
	canvas.back_requested.connect(handle_back)
	canvas.functions_requested.connect(func(): functions_requested.emit())
	_bsplit = GyroDockSplitter.new("y", true)
	_center.add_child(_bsplit)
	output_dock = GyroEditorDock.new(GyroLang.t("ed.output"), "y", false)
	output_dock.expanded_size = 150.0
	_center.add_child(output_dock)
	_log_viewer = GyroLogViewer.new()
	_log_viewer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	output_dock.body.add_child(_log_viewer)
	_bsplit.configure(output_dock, 90.0, 420.0, true, true)
	_splitters.append(_bsplit)
	_bind_undo_stacks()

func _build_topbar(root: VBoxContainer) -> void:
	_topbar = HBoxContainer.new()
	_topbar.custom_minimum_size = Vector2(0, GyroUI.sz(44))
	_topbar.add_theme_constant_override("separation", 4)
	root.add_child(_topbar)
	_burger_btn = GyroUI.icon_button("res://ui/icons/burger.svg", GyroUI.fs(20), 8)
	_burger_btn.pressed.connect(_toggle_burger)
	_topbar.add_child(_burger_btn)
	_scene_btn = _mode_button(GyroLang.t("ed.scene"), func(): _set_mode("scene"))
	_topbar.add_child(_scene_btn)
	_script_btn = _mode_button(GyroLang.t("ed.script"), func(): _set_mode("script"))
	_topbar.add_child(_script_btn)
	_title = Label.new()
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.add_theme_font_size_override("font_size", GyroUI.fs(16))
	_title.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_topbar.add_child(_title)
	_eye_btn = GyroUI.icon_button("res://ui/icons/eye.svg", GyroUI.fs(20), 8)
	_eye_btn.pressed.connect(_toggle_peek)
	_eye_btn.visible = false
	_topbar.add_child(_eye_btn)
	_play_btn = GyroUI.icon_button("res://ui/icons/play.svg", GyroUI.fs(20), 8)
	_play_btn.tooltip_text = GyroLang.t("ed.play")
	_play_btn.pressed.connect(_play)
	_topbar.add_child(_play_btn)
	_pause_btn = GyroUI.icon_button("res://ui/icons/pause.svg", GyroUI.fs(20), 8)
	_pause_btn.tooltip_text = GyroLang.t("pause")
	_pause_btn.pressed.connect(_toggle_pause)
	_topbar.add_child(_pause_btn)
	_stop_btn = GyroUI.icon_button("res://ui/icons/stop.svg", GyroUI.fs(20), 8)
	_stop_btn.tooltip_text = GyroLang.t("ed.stop")
	_stop_btn.pressed.connect(_stop)
	_topbar.add_child(_stop_btn)
	var tail := Control.new()
	tail.custom_minimum_size = Vector2(6, 0)
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_topbar.add_child(tail)

## Burger menu: project-level actions (settings, export, backup, close).
func _build_burger() -> void:
	_burger_overlay = ColorRect.new()
	_burger_overlay.color = Color(0, 0, 0, 0)
	_burger_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_burger_overlay.visible = false
	_burger_overlay.z_index = 90
	_burger_overlay.gui_input.connect(func(e: InputEvent):
		if GyroUI.is_tap(e):
			_close_burger()
	)
	add_child(_burger_overlay)
	_burger_panel = PanelContainer.new()
	_burger_panel.add_theme_stylebox_override("panel", DialogStyles.menu_panel())
	_burger_panel.visible = false
	_burger_panel.z_index = 91
	_burger_panel.custom_minimum_size = Vector2(GyroUI.sz(238), 0)
	add_child(_burger_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	_burger_panel.add_child(vbox)
	_burger_entries.clear()
	_burger_item(vbox, "project_settings", _open_settings)
	_burger_item(vbox, "export", _open_export)
	_burger_item(vbox, "backups", _open_backups)
	vbox.add_child(HSeparator.new())
	_burger_item(vbox, "ed.close_project", func():
		_close_burger()
		flush()
		close_requested.emit()
	)

func _burger_item(parent: VBoxContainer, text_key: String, cb: Callable) -> void:
	var btn := DialogStyles.menu_item(GyroLang.t(text_key))
	btn.pressed.connect(cb)
	parent.add_child(btn)
	_burger_entries.append({"btn": btn, "key": text_key})

func _toggle_burger() -> void:
	if _burger_panel.visible:
		_close_burger()
	else:
		_open_burger()

func _open_burger() -> void:
	_burger_panel.reset_size()
	_burger_panel.visible = true
	_burger_overlay.visible = true
	var size_now := _burger_panel.get_combined_minimum_size()
	var origin := Vector2(6, GyroUI.sz(46))
	if _burger_btn != null and is_instance_valid(_burger_btn):
		origin = _burger_btn.global_position - global_position + Vector2(0, _burger_btn.size.y + 4)
	var vs := size
	origin.x = clampf(origin.x, 6.0, maxf(6.0, vs.x - size_now.x - 6.0))
	origin.y = clampf(origin.y, 6.0, maxf(6.0, vs.y - size_now.y - 6.0))
	_burger_panel.position = origin
	_burger_panel.pivot_offset = Vector2(0, 0)
	_burger_panel.scale = Vector2(0.97, 0.94)
	_burger_panel.modulate.a = 0.0
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	tw.tween_property(_burger_panel, "scale", Vector2.ONE, DesignTokens.ANIM_NORMAL).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_burger_panel, "modulate:a", 1.0, DesignTokens.ANIM_FAST)

func _close_burger() -> void:
	if _burger_overlay != null:
		_burger_overlay.visible = false
	if _burger_panel == null or not _burger_panel.visible:
		return
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	tw.tween_property(_burger_panel, "modulate:a", 0.0, DesignTokens.ANIM_FAST)
	tw.tween_property(_burger_panel, "scale", Vector2(0.97, 0.94), DesignTokens.ANIM_FAST)
	tw.set_parallel(false)
	tw.tween_callback(func():
		if is_instance_valid(_burger_panel):
			_burger_panel.visible = false
			_burger_panel.scale = Vector2.ONE
			_burger_panel.modulate.a = 1.0
	)

func _mode_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, GyroUI.sz(40))
	b.add_theme_font_size_override("font_size", GyroUI.fs(16))
	b.pressed.connect(cb)
	return b

## Active mode tab gets a bottom underline; inactive tabs stay flat.
func _mode_style(active: bool) -> StyleBox:
	if not active:
		return StyleBoxEmpty.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.border_width_bottom = 2
	s.border_color = DesignTokens.COLOR_TEXT_PRIMARY
	s.content_margin_left = 9
	s.content_margin_right = 9
	return s

func _style_mode_buttons() -> void:
	for entry in [[_scene_btn, state.mode == "scene"], [_script_btn, state.mode == "script"]]:
		var b := entry[0] as Button
		var active := bool(entry[1])
		if b == null:
			continue
		var st := _mode_style(active)
		b.add_theme_stylebox_override("normal", st)
		b.add_theme_stylebox_override("hover", st)
		b.add_theme_stylebox_override("pressed", st)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY if active else DesignTokens.COLOR_TEXT_MUTED)
		b.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY)
		b.add_theme_color_override("font_pressed_color", DesignTokens.COLOR_TEXT_PRIMARY)

#endregion

#region Project lifecycle & persistence

## Entry point after the app opens a project. Restores the persisted editor
## UI state (tabs/mode) before building anything visible.
func open_project(proj: GyroProject, path: String) -> void:
	state.open_project(proj, path)
	_load_editor_ui()
	_title.text = path.get_file().get_basename()
	inspector.set_project(proj)
	files_dock.setup(proj, path)
	viewport.setup(proj, state.current_scene(), path)
	_refresh_all()
	_set_mode(state.mode)

## Forces every pending write to disk: block editor save, custom-block body
## sync, editor UI state and the debounced project save.
func flush() -> void:
	if _save_timer != null:
		_save_timer.stop()
	if canvas != null:
		canvas.flush_save()
	_sync_custom_bodies()
	_save_editor_ui()
	if state.dirty:
		state.save()

func _ui_state_path() -> String:
	return "" if state.project_path == "" else state.project_path.get_basename() + ".editor_ui.json"

func _save_editor_ui() -> void:
	var p := _ui_state_path()
	if p == "":
		return
	var scripts: Array = []
	for sv in state.open_scripts:
		var s := sv as GyroScript
		if s != null:
			scripts.append(s.folder + "::" + s.script_name)
	var data := {
		"mode": state.mode,
		"active_scene": state.active_scene,
		"open_scenes": state.open_scenes.duplicate(),
		"open_scripts": scripts,
		"active_script": (state.active_script.folder + "::" + state.active_script.script_name) if state.active_script != null else "",
	}
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data))
	f.close()

## Invalid keys (deleted scenes/scripts) are silently dropped.
func _load_editor_ui() -> void:
	var p := _ui_state_path()
	if p == "" or not FileAccess.file_exists(p):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(p))
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed
	var scenes: Array = []
	for idv in (d.get("open_scenes", []) as Array):
		if state.scene_by_id(str(idv)) != null:
			scenes.append(str(idv))
	if not scenes.is_empty():
		state.open_scenes = scenes
	var active_sc := str(d.get("active_scene", ""))
	if state.scene_by_id(active_sc) != null:
		state.active_scene = active_sc
	var open_keys: Array = d.get("open_scripts", []) as Array
	var active_key := str(d.get("active_script", ""))
	var scripts: Array = []
	var active: GyroScript = null
	if not open_keys.is_empty():
		for sv in state.project.scripts:
			var s := sv as GyroScript
			if s == null or s.is_code:
				continue
			var key := s.folder + "::" + s.script_name
			if open_keys.has(key):
				scripts.append(s)
				if key == active_key:
					active = s
	if not scripts.is_empty():
		state.open_scripts = scripts
		state.active_script = active if active != null else (scripts[0] as GyroScript)
	state.set_mode(str(d.get("mode", "scene")))

## Opens a script tab (files dock double-tap / structure entry point).
func open_script(script: GyroScript) -> void:
	if script == null or state.project == null:
		return
	state.activate_script(script)
	_set_mode("script")

## Custom-block bodies are edited as regular script tabs marked with a meta;
## the canvas derives `$param` names from the block definition on each open.
func open_custom_body(b: GyroCustomBlock) -> void:
	if b == null or state.project == null:
		return
	var script := GyroScript.new()
	script.script_name = b.block_name
	script.set_meta("gyro_custom_block_id", b.block_id)
	script.blueprint = GyroEventBlueprint.new()
	var rule := GyroEventRule.new()
	rule.event_type = "ready"
	for av in b.body:
		var src := av as GyroAction
		if src == null:
			continue
		var copy := GyroAction.new()
		copy.type = src.type
		copy.data = src.data.duplicate(true)
		copy.disabled = src.disabled
		rule.actions.append(copy)
	script.blueprint.rules.append(rule)
	state.activate_script(script)
	_set_mode("script")

func _active_custom_body_id() -> String:
	if state.active_script == null:
		return ""
	return str(state.active_script.get_meta("gyro_custom_block_id", ""))

## Copies every open body tab back into its block definition so bodies
## survive project saves even while the tab is still open.
func _sync_custom_bodies() -> void:
	if state.project == null:
		return
	for sv in state.open_scripts:
		var scr := sv as GyroScript
		if scr == null:
			continue
		var sid := str(scr.get_meta("gyro_custom_block_id", ""))
		if sid == "":
			continue
		var cb := GyroCustomRegistry.find_block(state.project, sid)
		if cb == null or scr.blueprint == null or scr.blueprint.rules.is_empty():
			continue
		var body_rule := scr.blueprint.rules[0] as GyroEventRule
		if body_rule == null:
			continue
		cb.body.clear()
		for av in body_rule.actions:
			var aa := av as GyroAction
			if aa != null:
				cb.body.append(aa)

## Saves the body, closes the tab and returns navigation to the app layer.
func _close_custom_body() -> void:
	var scr := state.active_script
	if scr == null:
		return
	flush()
	scr.set_meta("gyro_custom_block_id", "")
	state.close_script(scr)
	state.save()
	custom_body_closed.emit()
	if state.active_script == null:
		_set_mode("scene")

func stop_runtime() -> void:
	if _running:
		_stop()

## Re-applies project display settings (resolution/aspect) without reopening.
func reload_display() -> void:
	if viewport == null or viewport.host == null:
		return
	viewport.host.apply_project_display()
	viewport.refresh_scene()
	if not _running:
		viewport.fit_view()
	else:
		viewport.call_deferred("_apply_view")

#endregion

#region Undo & save

## Snapshot/restore pair for the shell undo stack: whole blueprints and scene
## trees serialized to dictionaries.
func _snapshot() -> Dictionary:
	if state.project == null:
		return {}
	var scripts: Array = []
	for sv in state.project.scripts:
		var s := sv as GyroScript
		if s != null:
			scripts.append(GyroProjectJSON.blueprint_to_dict(s.blueprint))
	var scenes: Array = []
	for scv in state.project.scenes:
		var sc := scv as GyroScene
		if sc != null:
			scenes.append(GyroProjectJSON.scene_to_dict(sc))
	return {"scripts": scripts, "scenes": scenes}

## TODO: index-based mapping breaks when an undo crosses scene/script
## creation or deletion; match by id/name instead.
func _restore(data: Dictionary) -> void:
	if state.project == null:
		return
	var scripts: Array = data.get("scripts", [])
	for i in mini(scripts.size(), state.project.scripts.size()):
		var s := state.project.scripts[i] as GyroScript
		if s != null:
			s.blueprint = GyroProjectJSON.dict_to_blueprint(scripts[i] as Dictionary)
	var scenes: Array = data.get("scenes", [])
	for i in mini(scenes.size(), state.project.scenes.size()):
		var sc := state.project.scenes[i] as GyroScene
		if sc != null:
			sc.root = GyroProjectJSON.dict_to_scene(scenes[i] as Dictionary).root
	state.selected = null
	_touch()
	_refresh_all()
	if canvas != null and canvas.visible:
		canvas.refresh()

func _touch() -> void:
	state.mark_dirty()
	if _save_timer != null:
		_save_timer.start()

## Wires both undo stacks (shell + block editor) to the toolbar buttons.
func _bind_undo_stacks() -> void:
	if not undo.stacks_changed.is_connected(_refresh_undo_buttons):
		undo.stacks_changed.connect(_refresh_undo_buttons)
	if canvas != null:
		var cm := canvas.undo_manager()
		if cm != null and not cm.stacks_changed.is_connected(_refresh_undo_buttons):
			cm.stacks_changed.connect(_refresh_undo_buttons)
	_refresh_undo_buttons()

func _refresh_undo_buttons() -> void:
	if tools_bar != null and is_instance_valid(tools_bar):
		tools_bar.set_undo_state(undo.can_undo(), undo.can_redo())
	if canvas_tools_bar != null and is_instance_valid(canvas_tools_bar):
		var cm := canvas.undo_manager() if canvas != null else null
		if cm != null:
			canvas_tools_bar.set_undo_state(cm.can_undo(), cm.can_redo())
		else:
			canvas_tools_bar.set_undo_state(false, false)

#endregion

#region Scene editing

func _refresh_all() -> void:
	scene_dock.set_scene(state.current_scene(), state.selected)
	inspector.set_node(state.selected)
	viewport.set_scene(state.current_scene())
	viewport.set_selected(state.selected)
	_rebuild_tabs()

func _on_select(node: GyroSceneNode) -> void:
	state.select(node)
	viewport.set_selected(node)
	scene_dock.set_scene(state.current_scene(), node)
	inspector.set_node(node)

func _on_activate(node: GyroSceneNode) -> void:
	state.select(node)
	inspector.set_node(node)
	inspector.set_open(true)
	viewport.set_selected(node)

## The pre-edit snapshot was taken by node_move_started / props_about_to_change;
## here we only seal the step. commit_pending() drops it when nothing changed,
## so a click without a drag costs no undo entry.
func _on_node_moved(_node: GyroSceneNode) -> void:
	undo.commit_pending()
	_touch()
	inspector.sync_values()
	viewport.queue_redraw()

func _on_props_changed(_node: GyroSceneNode) -> void:
	undo.commit_pending()
	_touch()
	viewport.refresh_scene()
	viewport.set_selected(state.selected)
	scene_dock.set_scene(state.current_scene(), state.selected)

## Creates a node from the node dialog. When the scene root has no type yet
## (fresh scene), the picked type becomes the root instead of a child.
func _create_node(type: String) -> void:
	var sc := state.current_scene()
	if sc == null:
		return
	if sc.root != null and sc.root.type == "":
		undo.push_undo()
		sc.root.type = type
		sc.root.node_name = sc.unique_name(GyroNodeSchemas.base_name(type))
		sc.root.id = "n_" + sc.root.node_name
		state.selected = sc.root
		_touch()
		_refresh_all()
		inspector.set_open(true)
		return
	undo.push_undo()
	var parent := state.selected if state.selected != null else sc.root
	var node := GyroSceneNode.new()
	node.node_name = sc.unique_name(GyroNodeSchemas.base_name(type))
	node.id = "n_" + node.node_name
	node.type = type
	var center := viewport.host.design_size * 0.5 if viewport.host != null else Vector2(240, 360)
	node.props = GyroNodeSchemas.default_props(type, center)
	parent.children.append(node)
	state.selected = node
	_touch()
	_refresh_all()
	inspector.set_open(true)

## Handler for the scene dock's "create root node" panel.
func _on_root_type(type: String) -> void:
	var sc := state.current_scene()
	if sc == null or sc.root == null or sc.root.type != "":
		return
	undo.push_undo()
	sc.root.type = type
	sc.root.node_name = sc.unique_name(GyroNodeSchemas.base_name(type))
	sc.root.id = "n_" + sc.root.node_name
	state.selected = sc.root
	_touch()
	_refresh_all()
	inspector.set_open(true)

func _on_delete_node(node: GyroSceneNode) -> void:
	var sc := state.current_scene()
	if sc != null and node == sc.root:
		GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("ed.root_no_delete"))
		return
	var dialog := preload("res://ui/components/gyro_dialog.tscn").instantiate()
	add_child(dialog)
	dialog.z_index = 95
	dialog.setup(GyroLang.t("delete"), GyroLang.t("ed.delete_node") % node.node_name, GyroLang.t("delete"), GyroLang.t("cancel"), true)
	dialog.open()
	dialog.confirmed.connect(func():
		var current := state.current_scene()
		# No parent means the root (or a foreign node): nothing to delete.
		if current == null or current.parent_of(node) == null:
			return
		undo.push_undo()
		current.remove_node(node)
		if state.selected == node:
			state.selected = null
		_touch()
		_refresh_all()
	)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free()
	)

func _on_duplicate_node(node: GyroSceneNode) -> void:
	var sc := state.current_scene()
	if sc == null:
		return
	undo.push_undo()
	var copy := sc.duplicate_node(node)
	if copy == null:
		return
	state.selected = copy
	_touch()
	_refresh_all()

func _on_rename_node(node: GyroSceneNode) -> void:
	var dialog := preload("res://ui/components/gyro_input_dialog.tscn").instantiate()
	add_child(dialog)
	dialog.z_index = 95
	dialog.setup(GyroLang.t("rename"), GyroLang.t("name_placeholder"), node.node_name)
	dialog.open()
	dialog.confirmed_text.connect(func(text: String):
		var sc := state.current_scene()
		if sc == null:
			return
		var old := node.node_name
		undo.push_undo()
		if sc.rename_node(node, text):
			# Blocks referencing the old name must follow the rename.
			GyroProjectMigrate.rename_node_refs(state.project, old, node.node_name)
			_touch()
			_refresh_all()
		else:
			GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("ed.name_taken"))
	)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free()
	)

## Reparent with position re-based into the new parent's local space.
func _on_reparent_to(node: GyroSceneNode, parent: GyroSceneNode) -> void:
	var sc := state.current_scene()
	if sc == null or viewport.host == null:
		return
	var rn := viewport.host.runtime._get_target_node(node.node_name)
	var pn: Node = viewport.host.get_stage()
	if parent != sc.root:
		pn = viewport.host.runtime._get_target_node(parent.node_name)
	var local := Vector2(float(node.props.get("x", 0)), float(node.props.get("y", 0)))
	if rn is Node2D and pn is Node2D:
		local = (pn as Node2D).to_local((rn as Node2D).global_position)
	undo.push_undo()
	if sc.reparent_node(node, parent, local):
		_touch()
		_refresh_all()

## Keeps open tabs in sync after files-dock mutations (delete/rename).
func _on_files_changed() -> void:
	if state.project == null:
		return
	for sv in state.open_scripts.duplicate():
		if not state.project.scripts.has(sv):
			state.close_script(sv as GyroScript)
	for id in state.open_scenes.duplicate():
		if state.scene_by_id(str(id)) == null:
			state.close_scene(str(id))
	if state.open_scenes.is_empty():
		for sc in state.project.scenes:
			if sc != null:
				state.open_scenes.append(sc.id)
		state.active_scene = state.project.get_main_scene().id
	_touch()
	_refresh_all()

## Context menu for a scene node; the root gets a reduced item set.
func _open_node_menu(n: GyroSceneNode) -> void:
	if n == null:
		return
	_menu_node = n
	var items: Array = []
	items.append({"id": "rename", "label": GyroLang.t("rename")})
	var sc := state.current_scene()
	var is_root := sc != null and n == sc.root
	if not is_root:
		items.append({"id": "duplicate", "label": GyroLang.t("duplicate")})
	var vis := _to_bool(n.props.get("visible", true))
	items.append({"id": "visibility", "label": GyroLang.t("ed.hide_node") if vis else GyroLang.t("ed.show_node")})
	var locked := _to_bool(n.props.get("locked", false))
	items.append({"id": "lock", "label": GyroLang.t("ed.unlock_node") if locked else GyroLang.t("ed.lock_node")})
	if not is_root:
		items.append({"sep": true})
		items.append({"id": "delete", "label": GyroLang.t("delete"), "kind": "danger"})
	_node_menu.open_menu(n.node_name, items)

func _on_node_menu_item(id: String) -> void:
	if _menu_node == null:
		return
	var n := _menu_node
	match id:
		"rename": _on_rename_node(n)
		"duplicate": _on_duplicate_node(n)
		"visibility":
			undo.push_undo()
			n.props["visible"] = not _to_bool(n.props.get("visible", true))
			_on_props_changed(n)
		"lock":
			undo.push_undo()
			n.props["locked"] = not _to_bool(n.props.get("locked", false))
			_on_props_changed(n)
		"delete": _on_delete_node(n)

#endregion

#region Tabs & modes

func _rebuild_tabs() -> void:
	GyroUI.clear_children(_tabs)
	if state.mode == "scene":
		for id in state.open_scenes:
			var sc := state.scene_by_id(str(id))
			if sc == null:
				continue
			_tabs.add_child(_tab_button(sc.scene_name, str(id) == state.active_scene, func():
				state.activate_scene(str(id))
				_refresh_all()
			, func():
				state.close_scene(str(id))
				_refresh_all()
			))
	else:
		for s in state.open_scripts:
			var script := s as GyroScript
			if script == null:
				continue
			var is_body := str(script.get_meta("gyro_custom_block_id", "")) != ""
			var label := ("◆ " + script.script_name) if is_body else script.script_name
			_tabs.add_child(_tab_button(label, script == state.active_script, func():
				state.activate_script(script)
				_set_mode("script")
			, func():
				# Closing a body tab saves the body back into the block.
				if str(script.get_meta("gyro_custom_block_id", "")) != "":
					state.activate_script(script)
					_close_custom_body()
					return
				state.close_script(script)
				_set_mode("script")
			))
	_update_run_buttons()

func _tab_button(text: String, active: bool, on_open: Callable, on_close: Callable) -> Control:
	var wrap := HBoxContainer.new()
	wrap.add_theme_constant_override("separation", 0)
	var btn := Button.new()
	btn.text = text
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, GyroUI.sz(34))
	btn.add_theme_font_size_override("font_size", GyroUI.fs(14))
	var st := _tab_style(active)
	btn.add_theme_stylebox_override("normal", st)
	btn.add_theme_stylebox_override("hover", st)
	btn.add_theme_stylebox_override("pressed", st)
	btn.add_theme_stylebox_override("disabled", st)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY if active else Color(1, 1, 1, 0.42))
	btn.add_theme_color_override("font_hover_color", DesignTokens.COLOR_TEXT_PRIMARY if active else Color(1, 1, 1, 0.68))
	btn.add_theme_color_override("font_pressed_color", DesignTokens.COLOR_TEXT_PRIMARY)
	btn.pressed.connect(on_open)
	wrap.add_child(btn)
	if active:
		var close := GyroUI.icon_button("res://ui/icons/close.svg", GyroUI.fs(12), 6)
		close.custom_minimum_size = Vector2(22, GyroUI.sz(34))
		close.pressed.connect(on_close)
		wrap.add_child(close)
	var tail := Control.new()
	tail.custom_minimum_size = Vector2(10, 0)
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(tail)
	return wrap

func _tab_style(active: bool) -> StyleBox:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.border_width_bottom = 2
	s.border_color = DesignTokens.COLOR_TEXT_PRIMARY if active else Color(0, 0, 0, 0)
	s.content_margin_left = 9
	s.content_margin_right = 2 if active else 9
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	return s

## Switches between the scene viewport and the block canvas. The canvas is
## rebuilt from the active script on every switch into script mode.
func _set_mode(mode: String) -> void:
	state.set_mode(mode)
	_style_mode_buttons()
	viewport.visible = state.mode == "scene" or _running
	canvas.visible = state.mode == "script" and not _running
	if canvas.visible:
		canvas.setup(state.project, state.active_script, state.project_path)
	_update_tools_visibility()
	_rebuild_tabs()

func _update_tools_visibility() -> void:
	if tools_bar != null:
		tools_bar.visible = state.mode == "scene" and not _running
	if canvas_tools_bar != null:
		canvas_tools_bar.visible = state.mode == "script" and not _running

#endregion

#region Run control

## Starts a play session: pushes project display settings, swaps the viewport
## into play mode and restarts the host runtime with the merged blueprint.
func _play() -> void:
	if state.project == null or _running:
		return
	# Custom-block body tabs must not be runnable as a game.
	if state.mode == "script" and _active_custom_body_id() != "":
		return
	var dups := _duplicate_event_names()
	if not dups.is_empty():
		GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("duplicate_events") % ", ".join(dups))
		return
	flush()
	_running = true
	_paused = false
	_peek = false
	if state.project != null:
		GyroDisplay.push_runtime(state.project.settings)
	_update_run_buttons()
	viewport.visible = true
	canvas.visible = false
	viewport.set_play_mode(true)
	var host := viewport.host
	host.blueprint = state.project.merge_blueprints()
	host.scene = state.current_scene()
	host.restart_runtime(true)
	host.runtime.print_handler = func(m): GyroLogger.get_instance().log_info(str(m))
	strip.set_title(state.project.settings.app_name if state.project.settings != null else "Gyro")
	strip.set_paused(false)
	strip.set_open(false, false)
	strip.visible = true
	_apply_chrome(false)
	_update_tools_visibility()
	# The project orientation must be applied before the view is computed:
	# on Android the rotation lands a few frames later.
	_apply_play_orientation(state.project.settings.orientation if state.project.settings != null else "auto")

## Sets the OS orientation and waits for the viewport to actually resize
## (bounded), then re-lays out the host and re-pins anchors.
func _apply_play_orientation(mode: String) -> void:
	GyroUI.set_orientation(mode)
	if OS.get_name() != "Android" and OS.get_name() != "iOS":
		viewport.call_deferred("_apply_view")
		return
	var vp := get_viewport()
	var resized := false
	var cb := func(): resized = true
	vp.size_changed.connect(cb)
	var deadline := Time.get_ticks_msec() + 800
	while not resized and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if vp.size_changed.is_connected(cb):
		vp.size_changed.disconnect(cb)
	if not _running or viewport == null or viewport.host == null:
		return
	viewport.host.refresh_layout()
	viewport.host.reapply_anchors()
	viewport.call_deferred("_apply_view")

func _stop() -> void:
	if not _running:
		return
	_running = false
	_paused = false
	_peek = false
	GyroDisplay.pop_runtime()
	get_tree().paused = false
	_update_run_buttons()
	viewport.set_play_mode(false)
	viewport.host.restart_runtime(false)
	strip.visible = false
	_eye_btn.visible = false
	_apply_chrome(true)
	_set_mode(state.mode)
	viewport.refresh_scene()
	# The IDE itself is landscape-first; restore it after a portrait run.
	GyroUI.set_orientation("landscape")
	viewport.call_deferred("fit_view")

func _toggle_pause() -> void:
	if not _running:
		return
	_paused = not _paused
	get_tree().paused = _paused
	strip.set_paused(_paused)

## Peek hides the play strip so the game can be inspected full-screen.
func _toggle_peek() -> void:
	if not _running:
		return
	_peek = not _peek
	strip.visible = not _peek
	_eye_btn.visible = _peek
	_apply_chrome(_peek)
	_update_tools_visibility()
	viewport.call_deferred("_apply_view")

## Shows/hides all editor chrome around the viewport during play.
func _apply_chrome(editor_visible: bool) -> void:
	_topbar.visible = editor_visible
	_tabs.visible = editor_visible
	if canvas_tools_bar != null:
		canvas_tools_bar.visible = editor_visible and state.mode == "script" and not _running
	_left.visible = editor_visible
	inspector.visible = editor_visible
	output_dock.visible = editor_visible
	if _lsplit != null:
		_lsplit.visible = editor_visible
	if _rsplit != null:
		_rsplit.visible = editor_visible
	if _bsplit != null:
		_bsplit.visible = editor_visible
	if _bg != null:
		_bg.visible = editor_visible

func _update_run_buttons() -> void:
	var off := not _running
	for b in [_pause_btn, _stop_btn]:
		if b == null or not is_instance_valid(b):
			continue
		b.disabled = off
		b.modulate = Color(1, 1, 1, 0.3) if off else Color.WHITE
		b.mouse_default_cursor_shape = Control.CURSOR_FORBIDDEN if off else Control.CURSOR_POINTING_HAND
	if _play_btn != null and is_instance_valid(_play_btn):
		var blocked := _running or (state.mode == "script" and _active_custom_body_id() != "")
		_play_btn.disabled = blocked
		_play_btn.modulate = Color(1, 1, 1, 0.3) if blocked else Color.WHITE

## Named events must be unique across the merged blueprint; reported before
## a play session starts.
func _duplicate_event_names() -> Array:
	var seen := {}
	var dups: Array = []
	for r in state.project.merge_blueprints().rules:
		if r == null or not r.is_named():
			continue
		var fn := str(r.fire_name())
		if fn.strip_edges() == "":
			var ph := GyroLang.t("event_name_placeholder")
			if not dups.has(ph):
				dups.append(ph)
			continue
		if seen.has(fn):
			if not dups.has(fn):
				dups.append(fn)
		else:
			seen[fn] = true
	return dups

#endregion

#region Back / settings / export / lang

## Ordered escape hatch: overlays -> run control -> dialogs -> menus -> close.
func handle_back() -> void:
	if canvas != null and canvas.is_expr_open():
		canvas.close_expr()
		return
	if _running:
		if _peek:
			_toggle_peek()
		else:
			_stop()
		return
	if state.mode == "script" and _active_custom_body_id() != "":
		_close_custom_body()
		return
	if node_dialog.visible:
		node_dialog.visible = false
		return
	if _node_menu != null and _node_menu.visible:
		_node_menu.close()
		return
	if _settings_screen != null and _settings_screen.visible:
		_close_settings()
		return
	if _export_dialog != null and _export_dialog.visible:
		_export_dialog.visible = false
		return
	if _burger_panel.visible:
		_close_burger()
		return
	flush()
	close_requested.emit()

func _open_settings() -> void:
	_close_burger()
	if state.project == null or _settings_screen == null:
		return
	flush()
	_settings_screen.setup(state.project, state.project_path)
	_settings_screen.visible = true

func _close_settings() -> void:
	if _settings_screen != null:
		_settings_screen.visible = false
	_refresh_all()

func _open_export() -> void:
	_close_burger()
	flush()
	_export_dialog.open(state.project, state.project_path)

func _open_backups() -> void:
	_close_burger()
	flush()
	GyroBackups.make_backup_force(state.project_path)
	GyroUI.alert(self, GyroLang.t("backups"), GyroLang.t("backup_created"))

func apply_lang() -> void:
	_scene_btn.text = GyroLang.t("ed.scene")
	_script_btn.text = GyroLang.t("ed.script")
	scene_dock.title_label.text = GyroLang.t("ed.scene")
	files_dock.title_label.text = GyroLang.t("ed.files")
	inspector.title_label.text = GyroLang.t("ed.inspector")
	output_dock.title_label.text = GyroLang.t("ed.output")
	if canvas != null:
		canvas.apply_lang()
	if _pause_btn != null:
		_pause_btn.tooltip_text = GyroLang.t("pause")
	if _stop_btn != null:
		_stop_btn.tooltip_text = GyroLang.t("ed.stop")
	for entry in _burger_entries:
		var b := entry.btn as Button
		if is_instance_valid(b):
			b.text = GyroLang.t(str(entry.key))
	if _settings_screen != null and _settings_screen.has_method("apply_lang"):
		_settings_screen.apply_lang()

func _to_bool(v: Variant) -> bool:
	if v is bool:
		return v
	return str(v).to_lower() == "true" or str(v) == "1"

func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and (focus is LineEdit or focus is TextEdit or focus is SpinBox):
		return
	if event.keycode == KEY_F5:
		_play()
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_F8:
		_stop()
		get_viewport().set_input_as_handled()
		return
	if not event.ctrl_pressed:
		if event.keycode == KEY_DELETE and state.selected != null and not _running:
			_on_delete_node(state.selected)
			get_viewport().set_input_as_handled()
		return
	match event.keycode:
		KEY_S:
			flush()
			get_viewport().set_input_as_handled()
		KEY_D:
			if state.selected != null and not _running:
				_on_duplicate_node(state.selected)
			get_viewport().set_input_as_handled()
		KEY_Z:
			if event.shift_pressed:
				undo.redo()
			else:
				undo.undo()
			get_viewport().set_input_as_handled()
		KEY_Y:
			undo.redo()
			get_viewport().set_input_as_handled()

#endregion
