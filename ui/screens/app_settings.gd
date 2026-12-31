## Application-level settings. Every option is a value button opening a
## dialog; booleans toggle in place. The scene's legacy OptionButton/CheckBox
## nodes stay hidden so the .tscn does not need to change.
class_name AppSettingsScreen
extends Control

signal back_requested
signal lang_changed
signal about_requested

const BACKUP_VALUES := [0, 1, 5, 15, 30, 60]
const FRICTION_VALUES := [0.5, 1.0, 2.0]

var app_settings: GyroAppSettings
var lang_btn: Button
var vib_btn: Button
var log_btn: Button
var backup_btn: Button
var friction_btn: Button
var about_button: Button

func _ready() -> void:
	%Title.add_theme_font_size_override("font_size", GyroUI.fs(28))
	%BackButton.pressed.connect(func(): back_requested.emit())
	# Legacy widgets are replaced by dialog-backed value buttons.
	%LanguageOption.visible = false
	%VibrationCheck.visible = false
	%LogCheck.visible = false
	lang_btn = DialogStyles.value_field("", "chevron")
	lang_btn.pressed.connect(_pick_language)
	%LanguageLabel.get_parent().add_child(lang_btn)
	var root := get_node("Root") as VBoxContainer
	vib_btn = DialogStyles.value_field("", "toggle")
	vib_btn.pressed.connect(func():
		if app_settings == null:
			return
		app_settings.vibration_enabled = not app_settings.vibration_enabled
		GyroAppSettings.save_settings(app_settings)
		DialogStyles.set_value_toggle(vib_btn, app_settings.vibration_enabled))
	root.add_child(vib_btn)
	log_btn = DialogStyles.value_field("", "toggle")
	log_btn.pressed.connect(func():
		if app_settings == null:
			return
		app_settings.show_test_log = not app_settings.show_test_log
		GyroAppSettings.save_settings(app_settings)
		DialogStyles.set_value_toggle(log_btn, app_settings.show_test_log))
	root.add_child(log_btn)
	_build_extra_settings()
	apply_lang()
	GyroUI.apply_background(self)

func _build_extra_settings() -> void:
	var root := get_node("Root") as VBoxContainer
	if root == null:
		return
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 8)
	root.add_child(sep)
	root.add_child(DialogStyles.caption(GyroLang.t("backup_interval")))
	backup_btn = DialogStyles.value_field("", "chevron")
	backup_btn.pressed.connect(_pick_backup)
	root.add_child(backup_btn)
	root.add_child(DialogStyles.caption(GyroLang.t("scroll_friction")))
	friction_btn = DialogStyles.value_field("", "chevron")
	friction_btn.pressed.connect(_pick_friction)
	root.add_child(friction_btn)
	about_button = DialogStyles.value_field(GyroLang.t("about"), "chevron")
	about_button.pressed.connect(func(): about_requested.emit())
	root.add_child(about_button)

#region Pickers

func _pick_language() -> void:
	var dlg := GyroListDialog.new()
	dlg.free_on_close = true
	add_child(dlg)
	dlg.item_selected.connect(func(id: String):
		if app_settings == null:
			return
		app_settings.language = "ru" if id == "ru" else "en"
		GyroAppSettings.save_settings(app_settings)
		GyroLang.set_language(app_settings.language))
	dlg.open(GyroLang.t("language"), [
		{"id": "ru", "label": "Русский"},
		{"id": "en", "label": "English"},
	], false)

func _pick_backup() -> void:
	var items: Array = []
	for v in BACKUP_VALUES:
		items.append({"id": str(v), "label": _backup_label(int(v))})
	var dlg := GyroListDialog.new()
	dlg.free_on_close = true
	add_child(dlg)
	dlg.item_selected.connect(func(id: String):
		if app_settings == null:
			return
		app_settings.backup_interval_minutes = int(id)
		app_settings.backups_enabled = int(id) > 0
		GyroAppSettings.save_settings(app_settings)
		DialogStyles.set_value_text(backup_btn, _backup_label(int(id))))
	dlg.open(GyroLang.t("backup_interval"), items, false)

func _pick_friction() -> void:
	var items: Array = []
	for i in FRICTION_VALUES.size():
		items.append({"id": str(i), "label": _friction_label(i)})
	var dlg := GyroListDialog.new()
	dlg.free_on_close = true
	add_child(dlg)
	dlg.item_selected.connect(func(id: String):
		if app_settings == null:
			return
		var idx := clampi(int(id), 0, FRICTION_VALUES.size() - 1)
		app_settings.scroll_friction = FRICTION_VALUES[idx]
		GyroAppSettings.save_settings(app_settings)
		DialogStyles.set_value_text(friction_btn, _friction_label(idx)))
	dlg.open(GyroLang.t("scroll_friction"), items, false)

func _backup_label(minutes: int) -> String:
	match minutes:
		0: return GyroLang.t("backups_off")
		1: return "1 " + GyroLang.t("minute")
		60: return "1 " + GyroLang.t("hour")
	return str(minutes) + " " + GyroLang.t("minutes")

func _friction_label(idx: int) -> String:
	match idx:
		0: return GyroLang.t("friction_smooth")
		2: return GyroLang.t("friction_fast")
	return GyroLang.t("friction_normal")

#endregion

#region Lang & state

func apply_lang() -> void:
	%Title.text = GyroLang.t("settings")
	%LanguageLabel.text = GyroLang.t("language")
	if about_button != null:
		DialogStyles.set_value_text(about_button, GyroLang.t("about"))
	_refresh()

func setup(s: GyroAppSettings) -> void:
	app_settings = s
	_refresh()

func _refresh() -> void:
	if app_settings == null:
		return
	DialogStyles.set_value_text(lang_btn, "Русский" if app_settings.language == "ru" else "English")
	DialogStyles.set_value_toggle(vib_btn, app_settings.vibration_enabled)
	DialogStyles.set_value_toggle(log_btn, app_settings.show_test_log)
	DialogStyles.set_value_text(backup_btn, _backup_label(app_settings.backup_interval_minutes))
	var idx := 1
	if app_settings.scroll_friction <= 0.5:
		idx = 0
	elif app_settings.scroll_friction >= 2.0:
		idx = 2
	DialogStyles.set_value_text(friction_btn, _friction_label(idx))

#endregion
