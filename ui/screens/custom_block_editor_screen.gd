class_name CustomBlockEditorScreen
extends Control

signal back_requested
signal open_body(block: GyroCustomBlock)
signal changed

var project: GyroProject
var pack: GyroCustomPack
var block: GyroCustomBlock
var save_path := ""
var name_btn: Button
var color_btn: Button
var _block_name := ""
var _block_color := Color(0.55, 0.40, 0.60)
var fields_vbox: VBoxContainer
var logic_btn: Button
var export_btn: Button
var gear_btn: Button
var gear_overlay: ColorRect
var gear_panel: PanelContainer
var _rows: Array = []

const TYPE_PICKS := ["", "", "", "color", "obj", "var", "sprite", "sound", "event"]

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = DesignTokens.COLOR_SURFACE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.z_index = -1
	add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 20
	root.offset_top = 16
	root.offset_right = -20
	root.offset_bottom = -16
	root.add_theme_constant_override("separation", 12)
	add_child(root)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	root.add_child(header)
	var back := GyroUI.icon_button("res://ui/icons/arrow_left.svg", GyroUI.fs(30))
	back.pressed.connect(_on_back)
	header.add_child(back)
	var title := Label.new()
	title.text = GyroLang.t("custom_new_block")
	title.add_theme_font_size_override("font_size", GyroUI.fs(28))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	gear_btn = GyroUI.icon_button("res://ui/icons/gear.svg", GyroUI.fs(28))
	gear_btn.pressed.connect(_open_gear)
	header.add_child(gear_btn)
	root.add_child(DialogStyles.caption(GyroLang.t("custom_block_name")))
	name_btn = DialogStyles.value_field("", "none")
	name_btn.pressed.connect(func():
		var dlg := preload("res://ui/components/gyro_input_dialog.tscn").instantiate()
		dlg.free_on_close = true
		add_child(dlg)
		dlg.confirmed_text.connect(func(t: String):
			var clean := GyroUI.sanitize_name(t)
			if GyroUI.is_bad_name(clean):
				GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("enter_correct_name"))
				return
			_block_name = clean
			DialogStyles.set_value_text(name_btn, clean))
		dlg.open(GyroLang.t("custom_block_name"), GyroLang.t("name_placeholder"), _block_name))
	root.add_child(name_btn)
	root.add_child(DialogStyles.caption(GyroLang.t("field.color")))
	color_btn = DialogStyles.value_field("", "swatch")
	color_btn.pressed.connect(func():
		var dlg := GyroColorDialog.new()
		dlg.free_on_close = true
		add_child(dlg)
		dlg.color_selected.connect(func(c: Color):
			_block_color = c
			DialogStyles.set_value_text(color_btn, "#" + c.to_html(false))
			DialogStyles.set_value_swatch(color_btn, "#" + c.to_html(false)))
		dlg.open(GyroLang.t("field.color"), _block_color))
	root.add_child(color_btn)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	fields_vbox = VBoxContainer.new()
	fields_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(fields_vbox)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	ts.setup(scroll)
	var add_field := Button.new()
	add_field.text = "+ " + GyroLang.t("custom_add_field")
	add_field.custom_minimum_size = Vector2(0, GyroUI.sz(56))
	add_field.pressed.connect(func(): _add_row({"key": "", "label": "", "pick": "", "default": ""}))
	root.add_child(add_field)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	root.add_child(bottom)
	logic_btn = Button.new()
	logic_btn.custom_minimum_size = Vector2(0, GyroUI.sz(72))
	logic_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	logic_btn.pressed.connect(func():
		_commit()
		open_body.emit(block)
	)
	bottom.add_child(logic_btn)
	export_btn = Button.new()
	export_btn.text = GyroLang.t("export")
	export_btn.custom_minimum_size = Vector2(0, GyroUI.sz(72))
	export_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	export_btn.pressed.connect(_export)
	bottom.add_child(export_btn)
	_build_gear()

func _build_gear() -> void:
	gear_overlay = ColorRect.new()
	gear_overlay.color = Color(0, 0, 0, 0.5)
	gear_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gear_overlay.visible = false
	gear_overlay.z_index = 36
	gear_overlay.gui_input.connect(func(event: InputEvent):
		if GyroUI.is_tap(event):
			_close_gear()
	)
	add_child(gear_overlay)
	gear_panel = PanelContainer.new()
	GyroUI.apply_glass_style(gear_panel)
	gear_panel.custom_minimum_size = Vector2(GyroUI.dialog_width(320), 0)
	GyroUI.center(gear_panel)
	gear_panel.visible = false
	gear_panel.z_index = 37
	add_child(gear_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	gear_panel.add_child(vbox)
	var dup := Button.new()
	dup.text = GyroLang.t("duplicate")
	dup.custom_minimum_size = Vector2(0, GyroUI.sz(56))
	dup.pressed.connect(func():
		_close_gear()
		_commit()
		var nb := GyroCustomRegistry.duplicate_block(project, block)
		_save()
		changed.emit()
		setup(project, pack, nb, save_path)
	)
	vbox.add_child(dup)
	var del := Button.new()
	del.text = GyroLang.t("delete")
	del.custom_minimum_size = Vector2(0, GyroUI.sz(56))
	del.add_theme_color_override("font_color", Color(0.94, 0.54, 0.53))
	del.pressed.connect(func():
		_close_gear()
		_confirm_delete()
	)
	vbox.add_child(del)

func _open_gear() -> void:
	gear_overlay.visible = true
	gear_panel.visible = true

func _close_gear() -> void:
	gear_overlay.visible = false
	gear_panel.visible = false

func _confirm_delete() -> void:
	_commit()
	var count := GyroCustomRegistry.count_usages(project, block.block_id)
	var body := GyroLang.t("delete_block_q")
	if count > 0:
		body += "\n" + GyroLang.t("custom_used_in_rules") % count
	var dialog := preload("res://ui/components/gyro_dialog.tscn").instantiate()
	add_child(dialog)
	dialog.z_index = 40
	dialog.open(GyroLang.t("delete"), body, GyroLang.t("delete"), GyroLang.t("cancel"))
	dialog.confirmed.connect(func():
		dialog.queue_free()
		GyroCustomRegistry.remove_block_everywhere(project, block.block_id)
		_save()
		changed.emit()
		back_requested.emit()
	)

func _export() -> void:
	_commit()
	var tmp := "user://_tmp_pack.gyropack"
	if not GyroCustomRegistry.export_single_block(block, tmp):
		GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("export_failed"))
		return
	GyroFilePicker.save_file(tmp, "other", block.block_name + ".gyropack",
		func(_p): DirAccess.remove_absolute(tmp),
		func(_m): DirAccess.remove_absolute(tmp)
	)

func setup(proj: GyroProject, pk: GyroCustomPack, b: GyroCustomBlock, path: String) -> void:
	project = proj
	pack = pk
	block = b
	save_path = path
	_fill()

func _fill() -> void:
	if block == null:
		return
	_block_name = block.block_name
	_block_color = block.color
	DialogStyles.set_value_text(name_btn, _block_name)
	DialogStyles.set_value_text(color_btn, "#" + _block_color.to_html(false))
	DialogStyles.set_value_swatch(color_btn, "#" + _block_color.to_html(false))
	GyroUI.clear_children(fields_vbox)
	_rows.clear()
	for f in block.fields:
		_add_row((f as Dictionary).duplicate(true))
	if logic_btn != null:
		logic_btn.text = GyroLang.t("custom_logic")

## One field = a card with four dialog-backed values (key/label/type/default).
## Row state lives in a Dictionary, so _commit never reads widgets.
func _add_row(f: Dictionary) -> void:
	var data := {
		"key": str(f.get("key", "")),
		"label": str(f.get("label", "")),
		"pick": str(f.get("pick", "")),
		"default": str(f.get("default", "")),
	}
	_rows.append(data)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", DialogStyles.menu_panel())
	fields_vbox.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var cap := DialogStyles.caption(GyroLang.t("custom_add_field"))
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(cap)
	var del := GyroUI.icon_button("res://ui/icons/close.svg", GyroUI.fs(15), 6)
	del.pressed.connect(func():
		_rows.erase(data)
		panel.queue_free())
	head.add_child(del)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	_text_cell(grid, "custom_field_key", data, "key")
	_text_cell(grid, "custom_field_label", data, "label")
	_type_cell(grid, data)
	_text_cell(grid, "custom_field_default", data, "default")

func _text_cell(grid: GridContainer, label_key: String, data: Dictionary, field: String) -> void:
	var cell := VBoxContainer.new()
	cell.add_theme_constant_override("separation", 3)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(cell)
	cell.add_child(DialogStyles.caption(GyroLang.t(label_key)))
	var btn := DialogStyles.value_field(str(data[field]), "none")
	btn.pressed.connect(func():
		var dlg := preload("res://ui/components/gyro_input_dialog.tscn").instantiate()
		dlg.free_on_close = true
		add_child(dlg)
		dlg.confirmed_text.connect(func(t: String):
			data[field] = t
			DialogStyles.set_value_text(btn, t))
		dlg.open(GyroLang.t(label_key), GyroLang.t("name_placeholder"), str(data[field])))
	cell.add_child(btn)

func _type_cell(grid: GridContainer, data: Dictionary) -> void:
	var cell := VBoxContainer.new()
	cell.add_theme_constant_override("separation", 3)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(cell)
	cell.add_child(DialogStyles.caption(GyroLang.t("field.type")))
	var btn := DialogStyles.value_field(_type_label(str(data["pick"])), "chevron")
	btn.pressed.connect(func():
		var items: Array = []
		for i in TYPE_PICKS.size():
			items.append({"id": str(i), "label": GyroLang.t("f_type_" + str(i))})
		var dlg := GyroListDialog.new()
		dlg.free_on_close = true
		add_child(dlg)
		dlg.item_selected.connect(func(id: String):
			var idx := clampi(int(id), 0, TYPE_PICKS.size() - 1)
			data["pick"] = TYPE_PICKS[idx]
			DialogStyles.set_value_text(btn, GyroLang.t("f_type_" + str(idx))))
		dlg.open(GyroLang.t("field.type"), items, false))
	cell.add_child(btn)

func _type_label(pick: String) -> String:
	var idx := TYPE_PICKS.find(pick)
	return GyroLang.t("f_type_" + str(idx if idx >= 0 else 0))

func _commit() -> void:
	if block == null:
		return
	var clean_name := GyroUI.sanitize_name(_block_name)
	block.block_name = clean_name if not GyroUI.is_bad_name(clean_name) else "Block"
	block.color = _block_color
	var new_fields: Array = []
	var seen: Array = []
	for r in _rows:
		var key := GyroUI.sanitize_name(str(r["key"])).to_lower().replace(" ", "_")
		if key == "" or seen.has(key):
			continue
		seen.append(key)
		var label := str(r["label"])
		new_fields.append({
			"key": key,
			"label": label if label != "" else key,
			"pick": str(r["pick"]),
			"default": str(r["default"]),
		})
	block.fields = new_fields
	_save()

func _save() -> void:
	if project != null and save_path != "":
		GyroProjectJSON.save_to_file(project, save_path)

func _on_back() -> void:
	_commit()
	changed.emit()
	back_requested.emit()
