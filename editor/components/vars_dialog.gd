## Variables / tables picker and manager, built on BaseDialog.
##
## Every row is a value button plus a "more" menu (rename / delete). The
## bottom row holds [Create] [Cancel]; creation asks for a name in a separate
## input dialog, so this dialog never owns a text field or a keyboard.
##
## View-only: all mutations leave as signals and are applied by
## [BlockEditorActions], which also owns the undo step.
class_name VarsDialog
extends BaseDialog

signal variable_picked(name: String)
signal variable_added(name: String)
signal variable_removed(name: String)
signal variable_renamed(old_name: String, new_name: String)
signal table_picked(name: String)
signal table_added(name: String)
signal table_removed(name: String)

const ROW_H := 46.0

var _blueprint: GyroEventBlueprint
var _picking := false
var _tables_mode := false
var _title: Label
var _scroll: ScrollContainer
var _list: VBoxContainer
var _create: Button
var _cancel: Button
var _menu: GyroMenuDialog
var _menu_target := ""
var _needed_h := 0.0

#region Build & open

func _build() -> void:
	_base_width = 420.0
	_placement = DialogLayout.Placement.CENTER
	var overlay := DialogStyles.scrim()
	add_child(overlay)
	var panel := PanelContainer.new()
	add_child(panel)
	_bind(overlay, panel)
	var box := DialogStyles.column(10)
	panel.add_child(box)
	_title = _title_label()
	box.add_child(_title)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_scroll)
	_list = DialogStyles.column(4)
	_scroll.add_child(_list)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	ts.setup(_scroll, [overlay])
	var row := _button_row()
	box.add_child(row)
	_create = _button(GyroLang.t("create"), "primary")
	_create.pressed.connect(_on_create)
	row.add_child(_create)
	_cancel = _button(GyroLang.t("cancel"))
	_cancel.pressed.connect(close)
	row.add_child(_cancel)

func set_blueprint(bp: GyroEventBlueprint) -> void:
	_blueprint = bp

func set_picking(on: bool, for_table: bool = false) -> void:
	_picking = on
	if on:
		_tables_mode = for_table

func open(for_tables: bool = false) -> void:
	_tables_mode = for_tables
	super.open()

func _open_content() -> void:
	_title.text = GyroLang.t("section.tables") if _tables_mode else GyroLang.t("variables")
	rebuild()

func _on_close() -> void:
	if _menu != null and is_instance_valid(_menu) and _menu.visible:
		_menu.close()

#endregion

#region List

func rebuild() -> void:
	if _list == null:
		return
	GyroUI.clear_children(_list)
	var source: Dictionary = {}
	if _blueprint != null:
		source = _blueprint.tables if _tables_mode else _blueprint.variables
	if source.is_empty():
		var hint := _body_label(GyroLang.t("tables_empty_hint") if _tables_mode else GyroLang.t("variables_empty_hint"))
		_list.add_child(hint)
		_needed_h = GyroUI.sz(64)
	else:
		for key in source.keys():
			_add_row(str(key))
		_needed_h = float(source.size()) * GyroUI.sz(int(ROW_H)) + 8.0
	_fit_scroll(_scroll, _needed_h, 200.0)
	relayout()

func _add_row(entry: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(row)
	var pick := DialogStyles.value_field(entry, "none")
	pick.custom_minimum_size.y = GyroUI.sz(int(ROW_H))
	pick.pressed.connect(func(): _pick(entry))
	row.add_child(pick)
	var more := GyroUI.icon_button("res://ui/icons/more.svg", GyroUI.fs(16), 8)
	more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	more.pressed.connect(func(): _open_row_menu(entry))
	row.add_child(more)

## Single tap picks and closes; management actions live in the row menu.
func _pick(entry: String) -> void:
	_result = "ok"
	close()
	if _tables_mode:
		table_picked.emit(entry)
	else:
		variable_picked.emit(entry)

#endregion

#region Row menu (rename / delete)

func _open_row_menu(entry: String) -> void:
	_menu_target = entry
	if _menu == null or not is_instance_valid(_menu):
		_menu = GyroMenuDialog.new()
		_menu.free_on_close = false
		add_child(_menu)
		_menu.item_pressed.connect(_on_row_menu)
	_menu.open_menu(entry, [
		{"id": "rename", "label": GyroLang.t("rename")},
		{"sep": true},
		{"id": "delete", "label": GyroLang.t("delete"), "kind": "danger"},
	])

func _on_row_menu(id: String) -> void:
	var target := _menu_target
	if target == "":
		return
	match id:
		"rename":
			_ask_name(GyroLang.t("rename_variable"), target, func(clean: String):
				if clean == target:
					return
				variable_renamed.emit(target, clean))
		"delete":
			if _tables_mode:
				table_removed.emit(target)
			else:
				variable_removed.emit(target)
			rebuild()

#endregion

#region Creation

func _on_create() -> void:
	_ask_name(GyroLang.t("create"), "", func(clean: String):
		if _tables_mode:
			table_added.emit(clean)
		else:
			variable_added.emit(clean)
		rebuild())

## Shared name prompt: validates, checks collisions, then hands the clean
## name to [param on_ok]. Storage mutation stays in BlockEditorActions.
func _ask_name(title: String, initial: String, on_ok: Callable) -> void:
	var dlg := preload("res://ui/components/gyro_input_dialog.tscn").instantiate()
	dlg.free_on_close = true
	add_child(dlg)
	dlg.confirmed_text.connect(func(text: String):
		var raw := text.strip_edges()
		if raw.length() > 32:
			raw = raw.substr(0, 32)
		var clean := GyroUI.sanitize_name(raw).replace(" ", "_")
		if GyroUI.is_bad_name(clean):
			GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("enter_correct_variable"))
			return
		var source: Dictionary = {}
		if _blueprint != null:
			source = _blueprint.tables if _tables_mode else _blueprint.variables
		if source.has(clean) and clean != initial:
			GyroUI.alert(self, GyroLang.t("error"), GyroLang.t("variable_exists") % clean)
			return
		on_ok.call(clean))
	dlg.open(title, GyroLang.t("name_placeholder"), initial)

#endregion
