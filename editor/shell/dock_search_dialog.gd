## Live-search overlay shared by the editor docks (scene / files / inspector).
##
## Unlike the other dialogs it builds its chrome in code (no scene unique
## nodes). It never "confirms": every keystroke emits [signal query_changed],
## the dock rebuilds its list and reports the match count back through
## [method set_count]. Enter or the Done button simply closes it.
class_name GyroDockSearchDialog
extends BaseDialog

signal query_changed(text: String)

var _title: Label
var _edit: LineEdit
var _count: Label
var _title_text := ""
var _query := ""

#region Build & open

func _build() -> void:
	_base_width = 360.0
	_placement = DialogLayout.Placement.CENTER
	keyboard_aware = true
	var overlay := DialogStyles.scrim()
	add_child(overlay)
	var panel := PanelContainer.new()
	add_child(panel)
	_bind(overlay, panel)
	var box := DialogStyles.column()
	panel.add_child(box)
	_title = _title_label()
	box.add_child(_title)
	_edit = DialogStyles.field()
	_edit.placeholder_text = GyroLang.t("search")
	_edit.text_changed.connect(func(t: String): query_changed.emit(t))
	_edit.text_submitted.connect(func(_t: String): close())
	box.add_child(_edit)
	_count = DialogStyles.caption()
	box.add_child(_count)
	var row := _button_row()
	box.add_child(row)
	var clear := _button(GyroLang.t("ed.search_clear"))
	clear.pressed.connect(func():
		_edit.text = ""
		query_changed.emit("")
	)
	row.add_child(clear)
	var done := _button(GyroLang.t("close"), "primary")
	done.pressed.connect(close)
	row.add_child(done)

func open(title_text := "", query := "") -> void:
	_title_text = title_text
	_query = query
	super.open()

func _open_content() -> void:
	_title.text = _title_text
	_edit.text = _query
	_edit.grab_focus.call_deferred()
	_edit.caret_column = _query.length()

func _on_close() -> void:
	if _edit.has_focus():
		_edit.release_focus()

#endregion

#region Feedback

## Called by the owning dock after each rebuild to show "N results".
func set_count(n: int) -> void:
	_count.text = GyroLang.t("ed.search_results") % n

#endregion
