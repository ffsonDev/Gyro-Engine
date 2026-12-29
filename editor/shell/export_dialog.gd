## Export dialog: shareable `.gyroproj` archive or on-device Android APK build.
##
## The left column picks the preset; the right column is a form bound straight
## to [member GyroProject.settings] (writes go through [_set_setting], which is
## muted by [_updating] while the form is rebuilt). The Android preset exposes
## identity, icon/splash, texture compression, permissions and both keystores.
##
## APK output is saved into Documents via MediaStore when possible and falls
## back to a share-sheet save ([method _share_apk]).
class_name GyroExportDialog
extends BaseDialog

var project: GyroProject
var project_path := ""
## "gyroproj" (shareable archive) or "android" (on-device APK build).
var _format := "gyroproj"
## settings key -> editor control, for potential future sync.
var _fields := {}
var _preset_box: VBoxContainer
var _form: VBoxContainer
var _perms_btn: Button
var _build_dialog: GyroBuildDialog
var _pending_apk := ""
## Mutes _set_setting while the form is (re)built from settings.
var _updating := false

#region Chrome

## NOTE: this BaseDialog hook is currently DEAD CODE — the `_ready` override
## below shadows [method BaseDialog._ready], so `_build` (and with it `_bind`,
## `_apply_chrome` and the open/close animation wiring) never runs. The dialog
## still works because `_ready` builds an equivalent UI manually, but it loses
## animations and overlay-tap handling. FIXME: drop `_ready` and move its body
## here (or call `super._ready()`).
func _build() -> void:
	_placement = DialogLayout.Placement.CENTER
	_scrim_alpha = 0.6
	close_on_overlay = false
	z_index = 96
	var overlay := DialogStyles.scrim(0.6)
	add_child(overlay)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 16
	panel.offset_top = 16
	panel.offset_right = -16
	panel.offset_bottom = -16
	add_child(panel)
	_overlay = overlay
	_panel = panel
	_overlay.gui_input.connect(_on_overlay_input)
	DialogStyles.apply_surface(panel)
	var root := DialogStyles.column(10)
	panel.add_child(root)
	root.add_child(_title_label(GyroLang.t("ed.export_title")))
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	root.add_child(body)
	_preset_box = DialogStyles.column(6)
	_preset_box.custom_minimum_size = Vector2(GyroUI.sz(200), 0)
	body.add_child(_preset_box)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_form = DialogStyles.column(8)
	scroll.add_child(_form)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	ts.setup(scroll, [overlay])
	var bottom := _button_row()
	root.add_child(bottom)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	var close_btn := _button(GyroLang.t("close"))
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	close_btn.custom_minimum_size = Vector2(GyroUI.sz(120), GyroUI.sz(52))
	close_btn.pressed.connect(close)
	bottom.add_child(close_btn)
	var export_btn := _button(GyroLang.t("export"), "primary")
	export_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	export_btn.custom_minimum_size = Vector2(GyroUI.sz(140), GyroUI.sz(52))
	export_btn.pressed.connect(_on_export)
	bottom.add_child(export_btn)

## The export sheet is full-size by design; BaseDialog relayout is a no-op.
func relayout() -> void:
	pass

func open(proj: GyroProject = null, path := "") -> void:
	if proj != null:
		project = proj
		project_path = path
	super.open()

func _open_content() -> void:
	_rebuild_presets()
	_rebuild_form()

## Live builder (see the FIXME on [_build]): full-screen dim + panel with the
## preset column and the scrolling settings form.
func _ready() -> void:
	visible = false
	z_index = 96
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	GyroUI.apply_glass_style(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 16
	panel.offset_top = 16
	panel.offset_right = -16
	panel.offset_bottom = -16
	add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)
	var title := Label.new()
	title.text = GyroLang.t("ed.export_title")
	title.add_theme_font_size_override("font_size", GyroUI.fs(22))
	root.add_child(title)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	root.add_child(body)
	_preset_box = VBoxContainer.new()
	_preset_box.custom_minimum_size = Vector2(GyroUI.sz(200), 0)
	_preset_box.add_theme_constant_override("separation", 6)
	body.add_child(_preset_box)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_form.add_theme_constant_override("separation", 8)
	scroll.add_child(_form)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	ts.setup(scroll, [dim])
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	root.add_child(bottom)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	var close_btn := Button.new()
	close_btn.text = GyroLang.t("close")
	close_btn.custom_minimum_size = Vector2(GyroUI.sz(120), GyroUI.sz(52))
	close_btn.pressed.connect(close)
	bottom.add_child(close_btn)
	var export_btn := Button.new()
	export_btn.text = GyroLang.t("export")
	export_btn.custom_minimum_size = Vector2(GyroUI.sz(140), GyroUI.sz(52))
	export_btn.pressed.connect(_on_export)
	bottom.add_child(export_btn)

#endregion

#region Permissions

func _add_permissions() -> void:
	_perms_btn = _button("")
	_perms_btn.custom_minimum_size.y = GyroUI.sz(44)
	_perms_btn.pressed.connect(_open_perms)
	_form.add_child(_perms_btn)
	_update_perms_text()

## Opens the shared checklist; selections write straight into settings.
func _open_perms() -> void:
	if project == null or project.settings == null:
		return
	var dialog := GyroCheckListDialog.new()
	dialog.free_on_close = true
	dialog.setup(GyroLang.t("permissions"), ProjectSettingsScreen.COMMON_PERMS, project.settings.permissions)
	dialog.selection_changed.connect(func(keys: Array):
		var typed: Array[String] = []
		for key in keys:
			typed.append(str(key))
		project.settings.permissions = typed
		_update_perms_text())
	DialogService.enqueue(dialog)

func _update_perms_text() -> void:
	if _perms_btn == null:
		return
	var count := 0
	if project != null and project.settings != null:
		count = project.settings.permissions.size()
	_perms_btn.text = GyroLang.t("permissions") + " (" + str(count) + ")"

#endregion

#region Presets & form

func _rebuild_presets() -> void:
	GyroUI.clear_children(_preset_box)
	_preset_button("gyroproj", GyroLang.t("ed.export_gyroproj"))
	_preset_button("android", GyroLang.t("ed.export_android"))

func _preset_button(id: String, text: String) -> void:
	var btn := Button.new()
	btn.text = text
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.clip_text = true
	btn.custom_minimum_size = Vector2(0, GyroUI.sz(52))
	DialogStyles.style_button(btn, "primary" if _format == id else "normal")
	btn.pressed.connect(func():
		_format = id
		_rebuild_presets()
		_rebuild_form()
	)
	_preset_box.add_child(btn)

## gyroproj needs no fields (it archives the project as-is); android shows the
## full identity/keystore form.
func _rebuild_form() -> void:
	GyroUI.clear_children(_form)
	_fields.clear()
	_updating = true
	if _format == "gyroproj":
		var hint := Label.new()
		hint.text = GyroLang.t("ed.export_gyroproj_hint")
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_SECONDARY)
		_form.add_child(hint)
		_updating = false
		return
	_add_text("app_name", "app_name")
	_add_text("package_name", "package")
	_add_text("version_name", "version")
	_add_text("version_code", "version_code")
	_add_asset("icon_path", "icon", "icon")
	_add_asset("splash_path", "ed.splash", "splash")
	_add_check("compress_textures", "compress_textures")
	_add_check("build_release_version", "build_release_version")
	_add_permissions()
	_form.add_child(HSeparator.new())
	_add_keystore("keystore_path", "keystore", "release")
	_add_text("keystore_alias", "alias")
	_add_text("keystore_password", "password", true)
	_form.add_child(HSeparator.new())
	_add_keystore("debug_ks_path", "debug_keystore", "debug")
	_add_text("debug_ks_alias", "debug_alias")
	_add_text("debug_ks_password", "debug_password", true)
	_updating = false

func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", GyroUI.fs(13))
	l.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_MUTED)
	return l

func _value(key: String) -> String:
	if project == null or project.settings == null:
		return ""
	var v = project.settings.get(key)
	return str(v) if v != null else ""

## Single write path into settings; skipped while the form is being rebuilt.
func _set_setting(key: String, value: Variant) -> void:
	if _updating or project == null or project.settings == null:
		return
	project.settings.set(key, value)

func _add_text(key: String, label_key: String, secret := false) -> void:
	_form.add_child(_label(GyroLang.t(label_key)))
	var edit := LineEdit.new()
	edit.text = _value(key)
	edit.secret = secret
	edit.custom_minimum_size = Vector2(0, GyroUI.sz(38))
	edit.text_changed.connect(func(t: String):
		if key == "version_code":
			_set_setting(key, maxi(1, t.to_int()))
		else:
			_set_setting(key, t)
	)
	_form.add_child(edit)
	_fields[key] = edit

func _add_check(key: String, label_key: String) -> void:
	var check := CheckBox.new()
	check.text = GyroLang.t(label_key)
	check.button_pressed = _value(key) == "true"
	check.toggled.connect(func(on: bool): _set_setting(key, on))
	_form.add_child(check)
	_fields[key] = check

## Path field plus a picker that copies the chosen image into the project's
## `.files/<folder>/` tree and stores the relative path.
func _add_asset(key: String, label_key: String, folder: String) -> void:
	_form.add_child(_label(GyroLang.t(label_key)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_form.add_child(row)
	var edit := LineEdit.new()
	edit.text = _value(key)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.custom_minimum_size = Vector2(0, GyroUI.sz(38))
	edit.text_changed.connect(func(t: String): _set_setting(key, t))
	row.add_child(edit)
	_fields[key] = edit
	var pick := Button.new()
	pick.text = "..."
	pick.custom_minimum_size = Vector2(GyroUI.sz(52), GyroUI.sz(38))
	pick.pressed.connect(func(): _pick_asset(key, folder, edit))
	row.add_child(pick)

## SVG is refused for icons/splash: the launcher pipeline needs rasters.
func _pick_asset(key: String, folder: String, edit: LineEdit) -> void:
	GyroFilePicker.pick_file("sprite", func(path: String):
		var ext := path.get_extension().to_lower()
		if ext == "svg":
			GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("svg_icon_error"))
			return
		var base := GyroAssetPaths.files_base_for_project(project_path)
		if base == "":
			return
		var dir := base + folder + "/"
		DirAccess.make_dir_recursive_absolute(dir)
		var unique := GyroAssetPaths.make_unique_file_name(dir, path.get_file())
		var dest := dir + unique
		if DirAccess.copy_absolute(path, dest) != OK:
			GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("icon_copy_failed"))
			return
		if path.begins_with("user://imported"):
			DirAccess.remove_absolute(path)
		var rel := folder + "/" + unique
		edit.text = rel
		_set_setting(key, rel)
	, func(message: String):
		GyroUI.alert(self, GyroLang.t("error"), message)
	)

## Keystores are copied into `user://keystore/<slot>.p12` so the builder can
## read them without SAF permissions at build time.
func _add_keystore(key: String, label_key: String, slot: String) -> void:
	_form.add_child(_label(GyroLang.t(label_key)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_form.add_child(row)
	var edit := LineEdit.new()
	edit.text = _value(key)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.custom_minimum_size = Vector2(0, GyroUI.sz(38))
	edit.text_changed.connect(func(t: String): _set_setting(key, t))
	row.add_child(edit)
	_fields[key] = edit
	var pick := Button.new()
	pick.text = "..."
	pick.custom_minimum_size = Vector2(GyroUI.sz(52), GyroUI.sz(38))
	pick.pressed.connect(func():
		GyroFilePicker.pick_file("other", func(path: String):
			DirAccess.make_dir_recursive_absolute("user://keystore/")
			var dest := "user://keystore/" + slot + ".p12"
			if DirAccess.copy_absolute(path, dest) != OK:
				GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("keystore_copy_failed") % "copy")
				return
			if path.begins_with("user://imported"):
				DirAccess.remove_absolute(path)
			edit.text = dest
			_set_setting(key, dest)
		, func(message: String):
			GyroUI.alert(self, GyroLang.t("error"), message)
		)
	)
	row.add_child(pick)

#endregion

#region Export flows

## Persists the project first so the export always matches the saved state.
func _on_export() -> void:
	if project == null or project_path == "":
		return
	GyroProjectJSON.save_to_file(project, project_path)
	if _format == "gyroproj":
		_export_archive()
	else:
		_export_android()

## Builds to a temp archive, then hands it to the platform save dialog.
func _export_archive() -> void:
	var tmp := "user://_tmp_export.gyroproj"
	if not GyroProjectArchive.export_project(project_path, tmp):
		GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("export_failed"))
		return
	var base := project_path.get_file().get_basename()
	GyroFilePicker.save_file(tmp, "other", base + ".gyroproj",
		func(_p):
			DirAccess.remove_absolute(tmp)
			GyroUI.alert(self, GyroLang.t("export"), GyroLang.t("export_success")),
		func(message: String):
			DirAccess.remove_absolute(tmp)
			GyroUI.alert(self, GyroLang.t("error"), message)
	)

## APK builds only run on Android (the Gradle helper lives in the app bundle).
func _export_android() -> void:
	if OS.get_name() != "Android":
		GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("apk_build_android_only"))
		return
	DirAccess.make_dir_recursive_absolute("user://builds/")
	var pkg := project.settings.package_name
	if pkg == "":
		pkg = "com.gyro.game"
	var out_path := "user://builds/" + pkg + "-" + project.settings.version_name + ".apk"
	if _build_dialog == null:
		_build_dialog = preload("res://ui/components/gyro_build_dialog.tscn").instantiate()
		add_child(_build_dialog)
		_build_dialog.build_completed.connect(_on_build_completed)
	_build_dialog.start_build(project, project_path, out_path)

## Async: streams the APK into Documents, then reports or falls back to share.
func _on_build_completed(success: bool, output_path: String) -> void:
	if not success:
		return
	var f := FileAccess.open(output_path, FileAccess.READ)
	if f == null or f.get_length() == 0:
		GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("apk_empty_error"))
		return
	var kb := f.get_length() / 1024
	f.close()
	var file_name := output_path.get_file()
	var saved := await _save_to_documents(output_path, file_name)
	if saved != "":
		GyroUI.alert(self, GyroLang.t("build_apk"), GyroLang.t("apk_saved_to") % saved + " (" + str(kb) + " " + GyroLang.t("kb") + ")")
	else:
		_share_apk(output_path, file_name)

## MediaStore insert + chunked stream copy (1 MiB per frame so the UI lives).
## Returns the Documents-relative path, or "" when unavailable/failed.
func _save_to_documents(src_path: String, file_name: String) -> String:
	if OS.get_name() != "Android":
		return ""
	var runtime := Engine.get_singleton("AndroidRuntime")
	if runtime == null:
		return ""
	var activity = runtime.getActivity()
	if activity == null:
		return ""
	var ContentValues := JavaClassWrapper.wrap("android.content.ContentValues")
	var MediaStoreFiles := JavaClassWrapper.wrap("android.provider.MediaStore$Files")
	var values = ContentValues.new()
	values.put("_display_name", file_name)
	values.put("mime_type", "application/vnd.android.package-archive")
	values.put("relative_path", "Documents/GyroEngine/")
	var uri = MediaStoreFiles.getContentUri("external")
	var resolver = activity.getContentResolver()
	var result_uri = resolver.insert(uri, values)
	if result_uri == null:
		return ""
	var out = resolver.openOutputStream(result_uri)
	if out == null:
		return ""
	var src := FileAccess.open(src_path, FileAccess.READ)
	if src == null:
		out.close()
		return ""
	var total := src.get_length()
	var copied := 0
	var chunk := 1048576
	while copied < total:
		var buf := src.get_buffer(mini(chunk, total - copied))
		if buf.size() == 0:
			break
		out.write(buf)
		copied += buf.size()
		await get_tree().process_frame
		if not is_instance_valid(self):
			src.close()
			out.close()
			return ""
	src.close()
	out.close()
	if copied < total:
		return ""
	return "Documents/GyroEngine/" + file_name

## Fallback: let the user pick a location via the file-picker plugin.
func _share_apk(out_path: String, file_name: String) -> void:
	if OS.get_name() != "Android" or not Engine.has_singleton("GodotFilePicker"):
		return
	var picker = Engine.get_singleton("GodotFilePicker")
	if not picker.is_connected("file_saved", _on_apk_saved):
		picker.connect("file_saved", _on_apk_saved)
	_pending_apk = out_path
	picker.saveFileAs(ProjectSettings.globalize_path(out_path), "application/vnd.android.package-archive", file_name)

## The temp build is removed once the user saved a copy elsewhere.
func _on_apk_saved(ok: bool, _uri: String) -> void:
	if ok and _pending_apk != "":
		DirAccess.remove_absolute(_pending_apk)
		_pending_apk = ""

func _exit_tree() -> void:
	if OS.get_name() == "Android" and Engine.has_singleton("GodotFilePicker"):
		var picker = Engine.get_singleton("GodotFilePicker")
		if picker.is_connected("file_saved", _on_apk_saved):
			picker.disconnect("file_saved", _on_apk_saved)

#endregion
