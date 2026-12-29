## Standard confirm / alert dialog (title + wrapping body + OK/Cancel).
##
## The scene ships a plain body label; [_build] re-parents it into a
## ScrollContainer created in code so long bodies scroll instead of pushing
## the buttons off-screen. The scroll height is fitted to the measured text
## in [_open_content] (150px reserved for title/buttons/padding).
##
## [member _danger] restyles the OK button red for destructive confirms.
class_name GyroDialog
extends BaseDialog

var _title_text := ""
var _body_text := ""
var _ok_text := ""
var _cancel_text := ""
var _danger := false
var _title: Label
var _body: Label
var _ok: Button
var _cancel: Button
var _body_scroll: ScrollContainer

#region Build & configuration

func _build() -> void:
	_bind(%Overlay, %Panel)
	_title = %TitleLabel
	_body = %BodyLabel
	_ok = %OkButton
	_cancel = %CancelButton
	_base_width = 400.0
	_placement = DialogLayout.Placement.CENTER
	var box := _panel.get_child(0) as VBoxContainer
	box.add_theme_constant_override("separation", 8)
	DialogStyles.style_title(_title)
	DialogStyles.style_body(_body)
	# Wrap the body label in a scroller, keeping its original layout slot.
	_body_scroll = ScrollContainer.new()
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var idx := _body.get_index()
	box.remove_child(_body)
	_body_scroll.add_child(_body)
	box.add_child(_body_scroll)
	box.move_child(_body_scroll, idx)
	var ts := GyroTouchScroll.new()
	add_child(ts)
	ts.setup(_body_scroll, [_overlay])
	_ok.get_parent().add_theme_constant_override("separation", 8)
	DialogStyles.style_button(_cancel, "normal")
	DialogStyles.style_button(_ok, "primary")
	_ok.pressed.connect(_confirm)
	_cancel.pressed.connect(close)

func setup(title: String, body: String, ok_text := "", cancel_text := "", danger := false) -> void:
	_title_text = title
	_body_text = body
	_ok_text = ok_text
	_cancel_text = cancel_text
	_danger = danger

## Empty strings keep the values stored by [method setup].
func open(title := "", body := "", ok_text := "", cancel_text := "", danger := false) -> void:
	if title != "":
		_title_text = title
	if body != "":
		_body_text = body
	if ok_text != "":
		_ok_text = ok_text
	if cancel_text != "":
		_cancel_text = cancel_text
	_danger = danger
	super.open()

#endregion

#region Lifecycle

func _open_content() -> void:
	_title.text = _title_text
	_title.visible = true
	_body.text = _body_text
	_ok.text = _ok_text if _ok_text != "" else GyroLang.t("ok")
	_cancel.text = _cancel_text if _cancel_text != "" else GyroLang.t("cancel")
	DialogStyles.style_button(_ok, "danger" if _danger else "primary")
	relayout()
	# Size the scroller to the wrapped text so short bodies never scroll.
	var inner := DialogLayout.width(_base_width) - DialogStyles.PAD_H * 2.0
	_fit_scroll(_body_scroll, DialogStyles.text_height(_body, inner) + 4.0, 150.0)

#endregion
