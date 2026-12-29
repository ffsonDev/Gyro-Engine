class_name GyroColorDialog
extends BaseDialog

signal color_changed(color: Color)
signal color_selected(color: Color)

var _color := Color.WHITE
var _title_text := ""
var _picker: ColorPicker
var _title: Label


func _build() -> void:
	_base_width = 320.0
	_placement = DialogLayout.Placement.CENTER
	var overlay := DialogStyles.scrim()
	add_child(overlay)
	var panel := PanelContainer.new()
	add_child(panel)
	_bind(overlay, panel)
	var box := DialogStyles.column()
	panel.add_child(box)
	_title = _title_label()
	box.add_child(_title)
	_picker = ColorPicker.new()
	_picker.color_mode = ColorPicker.MODE_RGB
	_picker.edit_alpha = false
	_picker.deferred_mode = false
	_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker.color_changed.connect(func(c: Color): color_changed.emit(c))
	box.add_child(_picker)
	var row := _button_row()
	box.add_child(row)
	var cancel := _button(GyroLang.t("cancel"))
	cancel.pressed.connect(close)
	row.add_child(cancel)
	var ok := _button(GyroLang.t("ok"), "primary")
	ok.pressed.connect(_confirm_color)
	row.add_child(ok)


func setup(title: String, color: Color) -> void:
	_title_text = title
	_color = color


func open(title := "", color := Color.WHITE) -> void:
	setup(title, color)
	super.open()


func _open_content() -> void:
	_title.text = _title_text
	_picker.color = _color


func _confirm_color() -> void:
	_result = "ok"
	var c := _picker.color
	close()
	color_selected.emit(c)
