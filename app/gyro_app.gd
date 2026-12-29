## Application shell: screen router, Android-back handler, autosave flush and
## periodic backups.
##
## Owns every top-level screen (home, settings, docs, about, custom pack/block
## editors, functions, IDE) and switches between them via [_show], which stops
## any running play session first and plays a [ScreenTransition] between the
## old and new screen.
##
## Two boot paths:
## - editor: normal app with home screen and IDE;
## - player: an exported build detects `res://gyro_data/project.json` in
##   [_try_player_mode] and boots straight into a standalone [GyroEventHost],
##   skipping the whole editor bootstrap.
class_name GyroApp
extends Control

var current_project: GyroProject
var current_project_path := ""
var home_ui: HomeScreen
const HOME_SCENE := preload("res://ui/screens/home_screen.tscn")
var app_settings_screen: AppSettingsScreen
const APP_SETTINGS_SCENE := preload("res://ui/screens/app_settings.tscn")
var settings_screen: ProjectSettingsScreen
const SETTINGS_SCENE := preload("res://ui/screens/project_settings.tscn")
var app_settings: GyroAppSettings
## Standalone host for exported player builds; null in editor mode.
var player_host: GyroEventHost = null
var about_screen: AboutScreen
const ABOUT_SCENE := preload("res://ui/screens/about_screen.tscn")
var doc_screen: DocScreen
const DOC_SCENE := preload("res://ui/screens/doc_screen.tscn")
var custom_pack_screen: CustomPackEditorScreen
var custom_block_screen: CustomBlockEditorScreen
## Where to return after a nested editor (block/pack/function/about) closes.
var _block_return: Control = null
var _about_return: Control = null
var _backup_timer: Timer
var function_screen: GyroFunctionScreen
var ide: GyroEditorScreen
var _pack_return: Control = null
var _fn_return: Control = null

#region Bootstrap

func _ready() -> void:
	# Android back is routed through _handle_back, not the default quit.
	get_tree().quit_on_go_back = false
	_apply_square_stretch()
	GyroFunctions.install()
	# Exported games never reach the editor code below.
	if _try_player_mode():
		return
	GyroFunctions.load_library()
	get_tree().quit_on_go_back = false
	app_settings = GyroAppSettings.load_settings()
	GyroLang.lang = app_settings.language
	GyroLang.load_lang()
	GyroLang.add_lang_changed_callback(_on_lang_changed)
	GyroUI.init_scale(get_viewport_rect().size)
	theme = GyroTheme.make()
	# Re-derive scale/theme on window changes, but never fight an active
	# play-session override (GyroDisplay owns the window then).
	get_tree().root.size_changed.connect(func():
		_apply_square_stretch()
		if not GyroDisplay.is_overridden():
			GyroUI.init_scale(get_viewport_rect().size)
			theme = GyroTheme.make()
	)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = DesignTokens.COLOR_SURFACE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_build_home()
	ide = GyroEditorScreen.new()
	ide.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ide.visible = false
	add_child(ide)
	ide.close_requested.connect(func():
		ide.stop_runtime()
		home_ui.refresh()
		GyroUI.set_orientation("portrait")
		_show(home_ui)
	)
	ide.custom_block_requested.connect(_on_create_block)
	ide.custom_pack_requested.connect(_on_create_pack)
	ide.custom_import_requested.connect(_on_import_pack)
	ide.custom_edit_block_requested.connect(_on_edit_block)
	ide.custom_edit_pack_requested.connect(_on_edit_pack)
	settings_screen = SETTINGS_SCENE.instantiate()
	settings_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_screen.visible = false
	add_child(settings_screen)
	app_settings_screen = APP_SETTINGS_SCENE.instantiate()
	app_settings_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app_settings_screen.visible = false
	add_child(app_settings_screen)
	app_settings_screen.back_requested.connect(func(): _show(home_ui))
	app_settings_screen.lang_changed.connect(func(): GyroLang.set_language(app_settings.language))
	app_settings_screen.about_requested.connect(func():
		_about_return = app_settings_screen
		_show(about_screen)
	)
	doc_screen = DOC_SCENE.instantiate()
	doc_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	doc_screen.visible = false
	add_child(doc_screen)
	doc_screen.back_requested.connect(func(): _show(home_ui))
	about_screen = ABOUT_SCENE.instantiate()
	about_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	about_screen.visible = false
	add_child(about_screen)
	about_screen.back_requested.connect(func():
		var target: Control = _about_return if _about_return != null and is_instance_valid(_about_return) else home_ui
		_about_return = null
		_show(target)
	)
	home_ui.open_requested.connect(_open_project)
	# Project settings now live behind the IDE burger; back returns to the IDE.
	settings_screen.back_requested.connect(func(): _show(ide))
	settings_screen.settings_changed.connect(_on_project_settings_changed)
	ide.custom_body_closed.connect(_on_custom_body_closed)
	custom_pack_screen = CustomPackEditorScreen.new()
	custom_pack_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	custom_pack_screen.visible = false
	add_child(custom_pack_screen)
	custom_pack_screen.back_requested.connect(func():
		_refresh_palette()
		var target := _pack_return
		_pack_return = null
		if target != null and is_instance_valid(target):
			_show(target)
		elif current_project != null:
			_show(ide)
		else:
			_show(home_ui)
	)
	custom_pack_screen.edit_block.connect(func(b: GyroCustomBlock):
		_block_return = custom_pack_screen
		custom_block_screen.setup(current_project, custom_pack_screen.pack, b, current_project_path)
		_show(custom_block_screen)
	)
	custom_pack_screen.changed.connect(func(): _refresh_palette())
	custom_block_screen = CustomBlockEditorScreen.new()
	custom_block_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	custom_block_screen.visible = false
	add_child(custom_block_screen)
	custom_block_screen.back_requested.connect(func():
		_refresh_palette()
		if _block_return != null:
			_show(_block_return)
		elif current_project != null:
			_show(ide)
		else:
			_show(home_ui)
	)
	custom_block_screen.open_body.connect(_open_custom_body)
	custom_block_screen.changed.connect(func(): _refresh_palette())
	function_screen = GyroFunctionScreen.new()
	function_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	function_screen.visible = false
	add_child(function_screen)
	function_screen.back_requested.connect(func(): _show(ide))
	ide.functions_requested.connect(func():
		function_screen.setup(current_project)
		_show(function_screen)
	)
	GyroUI.transition = ScreenTransition.new()
	GyroUI.transition.setup(self)
	# Interval backups; editors are force-flushed first so snapshots are fresh.
	_backup_timer = Timer.new()
	_backup_timer.wait_time = 60.0
	_backup_timer.autostart = true
	_backup_timer.timeout.connect(func(): _backup_now(false))
	add_child(_backup_timer)

## Editor UI lives on a square 480x480 expand canvas so GyroUI scale depends
## on the smaller window side only, not on orientation.
func _apply_square_stretch() -> void:
	if GyroDisplay.is_overridden():
		return
	var win := get_window()
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.content_scale_size = Vector2(480, 480)

func _build_home() -> void:
	home_ui = HOME_SCENE.instantiate()
	home_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(home_ui)
	home_ui.doc_pressed.connect(func(): _show(doc_screen))
	home_ui.settings_pressed.connect(func():
		app_settings_screen.setup(app_settings)
		_show(app_settings_screen)
	)

#endregion

#region Player mode (exported build)

## Detects a packaged game and boots only the runtime host.
## Asset paths are rewritten into `res://gyro_data/files/` because the export
## bundles the `.files` tree there.
func _try_player_mode() -> bool:
	var pj := "res://gyro_data/project.json"
	if not FileAccess.file_exists(pj):
		return false
	var f := FileAccess.open(pj, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return false
	GyroFunctions.install_from_array((parsed as Dictionary).get("custom_functions", []))
	var proj := GyroProjectJSON.dict_to_project(parsed)
	if proj == null:
		return false
	for v in proj.assets:
		var a := v as GyroAsset
		if a == null:
			continue
		if not a.path.begins_with("res://") and not a.path.begins_with("user://"):
			a.path = "res://gyro_data/files/" + a.path
	var merged := proj.merge_blueprints()
	var bg := ColorRect.new()
	bg.name = "GyroBackground"
	bg.color = Color(0, 0, 0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	if proj.settings != null:
		GyroDisplay.apply_project(proj.settings)
	player_host = GyroEventHost.new()
	player_host.blueprint = merged
	player_host.project = proj
	player_host.project_path = "res://gyro_data/project.tres"
	add_child(player_host)
	return true

#endregion

#region Navigation & back

## Single switch point: stops play sessions, hides every screen, shows the
## target and plays the transition from the previous screen.
func _show(node: Control) -> void:
	if ide != null:
		ide.stop_runtime()
	var old_screen: Control = null
	if home_ui.visible: old_screen = home_ui
	elif settings_screen.visible: old_screen = settings_screen
	elif app_settings_screen.visible: old_screen = app_settings_screen
	elif doc_screen.visible: old_screen = doc_screen
	elif about_screen.visible: old_screen = about_screen
	elif custom_pack_screen.visible: old_screen = custom_pack_screen
	elif custom_block_screen.visible: old_screen = custom_block_screen
	elif function_screen.visible: old_screen = function_screen
	elif ide.visible: old_screen = ide
	home_ui.visible = false
	settings_screen.visible = false
	app_settings_screen.visible = false
	doc_screen.visible = false
	about_screen.visible = false
	custom_pack_screen.visible = false
	custom_block_screen.visible = false
	function_screen.visible = false
	ide.visible = false
	node.visible = true
	if GyroUI.transition != null and old_screen != null:
		GyroUI.transition.show_screen(node, old_screen)

## Ordered escape hatch, innermost layer first:
## dialogs -> player `back` event -> IDE -> sub-screens -> functions ->
## home -> quit.
func _handle_back() -> void:
	if DialogService.close_top():
		return
	if player_host != null:
		if player_host.runtime.has_event("back"):
			player_host.emit_event("back", {})
		else:
			get_tree().quit()
		return
	if ide != null and ide.visible:
		ide.handle_back()
		return
	if app_settings_screen.visible:
		_show(home_ui)
	elif doc_screen.visible:
		_show(home_ui)
	elif function_screen.visible:
		_show(ide)
	elif home_ui.visible:
		get_tree().quit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_handle_back()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_backup_now(false)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_handle_back()
		get_viewport().set_input_as_handled()

#endregion

#region Input & focus

## Tapping anywhere outside the focused field drops focus, which hides the
## mobile keyboard — there is no hardware Esc on phones.
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		_release_focus_outside(event.position)
	elif event is InputEventMouseButton and event.pressed:
		_release_focus_outside(event.position)

func _release_focus_outside(pos: Vector2) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null:
		return
	if focused.get_global_rect().has_point(pos):
		return
	get_viewport().gui_release_focus()

#endregion

#region Project open & validation

## Loads (json or legacy tres), runs every migration, validates, wires the
## IDE and takes the first backup of the session.
func _open_project(path: String) -> void:
	GyroMedia.clear_texture_cache()
	var loaded: GyroProject = null
	if path.ends_with(".json"):
		loaded = GyroProjectJSON.load_from_file(path)
	else:
		loaded = ResourceLoader.load(path) as GyroProject
	if loaded == null:
		GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("open_project_failed") % path)
		return
	current_project = loaded
	if GyroAssetPaths.migrate_project(current_project, path):
		GyroUI.save_resource(current_project, path)
	elif current_project.settings == null:
		current_project.settings = GyroProjectSettings.new()
	_validate_project(current_project)
	var fn_report := GyroFunctions.adopt(GyroProjectJSON.peek_custom_functions(path))
	if not fn_report.is_empty():
		GyroUI.alert(self, GyroLang.t("functions_title"), "\n".join(fn_report.map(func(x): return str(x))))
	GyroGlobalBlocks.adopt(current_project)
	if current_project.migrate_event_names():
		GyroUI.save_resource(current_project, path)
	if current_project.format_version > GyroProject.FORMAT_VERSION:
		GyroUI.alert(self, GyroLang.t("warning"), GyroLang.t("newer_version_warning"))
	current_project_path = path
	if current_project.format_version < GyroProject.FORMAT_VERSION:
		current_project.format_version = GyroProject.FORMAT_VERSION
	if current_project.last_modified == 0.0:
		current_project.last_modified = Time.get_unix_time_from_system()
	GyroUI.save_resource(current_project, path)
	ide.open_project(current_project, path)
	_show(ide)
	# The IDE layout is landscape-first.
	GyroUI.set_orientation("landscape")
	await get_tree().process_frame
	GyroBackups.make_backup(path)

## Repairs minimally-broken records so later code can rely on invariants
## (non-empty names, existing blueprint/scene, unique asset ids).
func _validate_project(proj: GyroProject) -> void:
	for s in proj.scripts:
		if s == null:
			continue
		if s.script_name == "":
			s.script_name = "Script"
		if s.blueprint == null:
			s.blueprint = GyroEventBlueprint.new()
	for a in proj.assets:
		if a == null:
			continue
		if a.kind == "":
			a.kind = "other"
		if a.asset_name == "":
			a.asset_name = "asset"
		if a.id == "":
			a.id = "a" + str(Time.get_unix_time_from_system()) + str(randi() % 100000)
	proj.ensure_scene()

func _on_project_settings_changed() -> void:
	if ide != null and is_instance_valid(ide):
		ide.reload_display()

#endregion

#region Custom block / pack routing

func _open_custom_body(b: GyroCustomBlock) -> void:
	if b == null or current_project == null:
		return
	ide.open_custom_body(b)
	_show(ide)

func _on_custom_body_closed() -> void:
	_refresh_palette()
	if _block_return != null and is_instance_valid(_block_return):
		_show(_block_return)
	elif current_project != null:
		_show(ide)
	else:
		_show(home_ui)

func _refresh_palette() -> void:
	if ide != null and ide.canvas != null:
		ide.canvas.refresh_palette()

func _on_create_block(block_name: String, pack_name: String) -> void:
	if current_project == null:
		return
	var b := GyroCustomBlock.new()
	b.block_id = GyroCustomRegistry.make_unique_id(current_project, "block")
	b.block_name = block_name
	var pk: GyroCustomPack = null
	if pack_name != "":
		pk = GyroCustomRegistry.find_pack_by_name(current_project, pack_name)
	if pk != null:
		b.author = pk.author
		pk.blocks.append(b)
	else:
		b.author = current_project.settings.app_name if current_project.settings != null else ""
		current_project.custom_blocks.append(b)
	GyroProjectJSON.save_to_file(current_project, current_project_path)
	_refresh_palette()
	_block_return = ide
	custom_block_screen.setup(current_project, pk, b, current_project_path)
	_show(custom_block_screen)

func _on_create_pack(pack_name: String) -> void:
	if current_project == null:
		return
	var pk := GyroCustomPack.new()
	pk.pack_name = pack_name
	pk.author = current_project.settings.app_name if current_project.settings != null else ""
	current_project.custom_packs.append(pk)
	GyroProjectJSON.save_to_file(current_project, current_project_path)
	_refresh_palette()

## Imports a .gyropck archive; the temp picker copy is removed afterwards.
func _on_import_pack() -> void:
	if current_project == null:
		return
	var on_selected := func(path: String):
		var res := GyroCustomRegistry.import_pack(current_project, path)
		if path.begins_with("user://imported"):
			DirAccess.remove_absolute(path)
		if not bool(res.get("ok", false)):
			GyroUI.alert(self, GyroLang.t("error"), str(res.get("report", ["?"])))
			return
		GyroProjectJSON.save_to_file(current_project, current_project_path)
		_refresh_palette()
		var report: Array = res.get("report", [])
		if not report.is_empty():
			GyroUI.alert(self, GyroLang.t("custom_import_pack"), "\n".join(report.map(func(x): return str(x))))
	var on_failed := func(message: String):
		GyroUI.alert(self, GyroLang.t("error"), message)
	GyroFilePicker.pick_file("other", on_selected, on_failed)

func _on_edit_block(block_id: String) -> void:
	if current_project == null:
		return
	var b := GyroCustomRegistry.find_block(current_project, block_id)
	if b == null:
		return
	var pk := GyroCustomRegistry.find_pack_of(current_project, block_id)
	_block_return = ide
	custom_block_screen.setup(current_project, pk, b, current_project_path)
	_show(custom_block_screen)

func _on_edit_pack(pack_name: String) -> void:
	if current_project == null:
		return
	var pk := GyroCustomRegistry.find_pack_by_name(current_project, pack_name)
	if pk == null:
		return
	custom_pack_screen.setup(current_project, pk, current_project_path)
	_show(custom_pack_screen)

#endregion

#region Backups & flushing

func _backup_now(force: bool) -> void:
	if current_project_path == "":
		return
	_flush_open_editors()
	if force:
		GyroBackups.make_backup_force(current_project_path)
	else:
		GyroBackups.make_backup(current_project_path)

func _flush_open_editors() -> void:
	if ide != null and ide.visible:
		ide.flush()

#endregion

#region Language

func _on_lang_changed() -> void:
	if home_ui != null:
		home_ui.apply_lang()
	if settings_screen != null:
		settings_screen.apply_lang()
	if app_settings_screen != null:
		app_settings_screen.apply_lang()
	if doc_screen != null:
		doc_screen.apply_lang()
	if function_screen != null:
		function_screen.apply_lang()
	if ide != null:
		ide.apply_lang()

#endregion
