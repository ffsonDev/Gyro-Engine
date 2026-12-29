class_name GyroBuildDialog
extends BaseDialog

signal build_completed(success: bool, output_path: String)

var _builder: GyroApkBuilder = null
var _out_path := ""
var _log_lines: Array[String] = []
var _start_time := 0
var _finished := false
var _project: GyroProject
var _project_path := ""

@onready var title_label: Label = $Panel/VBox/TitleLabel
@onready var stage_label: Label = $Panel/VBox/StageLabel
@onready var progress_bar: ProgressBar = $Panel/VBox/ProgressBar
@onready var log_label: RichTextLabel = $Panel/VBox/LogScroll/LogLabel
@onready var cancel_btn: Button = $Panel/VBox/ButtonsHBox/CancelButton
@onready var close_btn: Button = $Panel/VBox/ButtonsHBox/CloseButton


func _build() -> void:
	_bind($Overlay, $Panel)
	_placement = DialogLayout.Placement.CENTER
	_base_width = 420.0
	_scrim_alpha = DialogStyles.STRONG_SCRIM_ALPHA
	close_on_overlay = false
	close_on_escape = false
	DialogStyles.style_title(title_label)
	title_label.add_theme_font_size_override("font_size", GyroUI.fs(22))
	stage_label.add_theme_font_size_override("font_size", GyroUI.fs(14))
	stage_label.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
	DialogStyles.progress(progress_bar)
	DialogStyles.style_button(cancel_btn, "normal")
	DialogStyles.style_button(close_btn, "normal")
	cancel_btn.pressed.connect(_on_cancel)
	close_btn.pressed.connect(close)
	_update_lang()


func _update_lang() -> void:
	title_label.text = GyroLang.t("build_apk")
	cancel_btn.text = GyroLang.t("cancel")
	close_btn.text = GyroLang.t("close")


func _on_close() -> void:
	if _builder != null and _builder.is_running():
		_builder.cancel()


func is_building() -> bool:
	return _builder != null and _builder.is_running()


func start_build(project: GyroProject, project_path: String, out_path: String) -> void:
	if is_building() or project == null or project.settings == null:
		return
	_project = project
	_project_path = project_path
	_out_path = out_path
	open()


func _open_content() -> void:
	_log_lines.clear()
	_finished = false
	_start_time = Time.get_ticks_msec()
	progress_bar.value = 0.0
	stage_label.text = ""
	stage_label.add_theme_color_override("font_color", DesignTokens.COLOR_TEXT_PRIMARY)
	log_label.text = ""
	cancel_btn.visible = true
	cancel_btn.disabled = false
	close_btn.visible = false
	close_on_overlay = false
	close_on_escape = false
	_builder = GyroApkBuilder.new()
	_builder.progress_changed.connect(_on_progress, CONNECT_DEFERRED)
	_builder.log_added.connect(_on_log, CONNECT_DEFERRED)
	_builder.build_finished.connect(_on_build_done, CONNECT_DEFERRED)
	_builder.start(_project, _project_path, _out_path)


func _on_progress(value: float, stage: String) -> void:
	progress_bar.value = value * 100.0
	var names := {
		"validate": "1/4 " + GyroLang.t("build_stage_validate"),
		"compile": "2/4 " + GyroLang.t("build_stage_compile"),
		"link": "3/4 " + GyroLang.t("build_stage_link"),
		"sign": "4/4 " + GyroLang.t("build_stage_sign"),
		"done": GyroLang.t("build_stage_done"),
	}
	stage_label.text = names.get(stage, stage)


func _on_log(text: String) -> void:
	var elapsed := (Time.get_ticks_msec() - _start_time) / 1000.0
	_log_lines.append("[color=#6b7280][%.1fs][/color] %s" % [elapsed, text])
	log_label.text = "\n".join(_log_lines)
	log_label.scroll_to_line(log_label.get_line_count() - 1)


func _on_cancel() -> void:
	if _builder == null or not _builder.is_running():
		return
	_builder.cancel()
	cancel_btn.disabled = true
	_on_log("[color=#f59e0b]%s[/color]" % GyroLang.t("build_cancelled"))


func _on_build_done(success: bool, error: String, output_path: String) -> void:
	_finished = true
	close_on_overlay = true
	close_on_escape = true
	cancel_btn.visible = false
	close_btn.visible = true
	var elapsed := (Time.get_ticks_msec() - _start_time) / 1000.0
	if error == GyroApkBuilder.CANCELLED:
		stage_label.text = GyroLang.t("build_cancelled")
		stage_label.add_theme_color_override("font_color", DesignTokens.COLOR_ERROR)
		build_completed.emit(false, "")
		return
	if success:
		progress_bar.value = 100.0
		stage_label.text = GyroLang.t("build_stage_done")
		stage_label.add_theme_color_override("font_color", DesignTokens.COLOR_SUCCESS)
		_on_log("[color=#22c55e]%s (%.1fs)[/color]" % [GyroLang.t("build_success"), elapsed])
		build_completed.emit(true, output_path)
		return
	stage_label.text = GyroLang.t("build_failed")
	stage_label.add_theme_color_override("font_color", DesignTokens.COLOR_ERROR)
	if error != "":
		_on_log("[color=#ef4444]%s[/color]" % error)
	_on_log("[color=#6b7280]Time: %.1fs[/color]" % elapsed)
	build_completed.emit(false, "")


func _exit_tree() -> void:
	if _builder == null:
		return
	_builder.cancel()
	_builder.wait_finish()
	if _builder.progress_changed.is_connected(_on_progress):
		_builder.progress_changed.disconnect(_on_progress)
	if _builder.log_added.is_connected(_on_log):
		_builder.log_added.disconnect(_on_log)
	if _builder.build_finished.is_connected(_on_build_done):
		_builder.build_finished.disconnect(_on_build_done)
	_builder = null
