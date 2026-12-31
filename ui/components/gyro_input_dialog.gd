## Single-line text input dialog (rename / create / prompt).
##
## Configuration is two-stage: [method setup] stores the defaults for a fixed
## caller, [method open] may override any of them per invocation (empty strings
## keep the stored value, except [member _initial] — see the FIXME there).
##
## Accepting emits BOTH [signal BaseDialog.confirmed] (via `_result = "ok"`)
## and [signal confirmed_text] with the raw text; callers that need the value
## listen to [signal confirmed_text]. Enter submits through `text_submitted`.
class_name GyroInputDialog
extends BaseDialog

signal confirmed_text(text: String)

var _title_text := ""
var _placeholder := ""
var _initial := ""
var _ok_text := ""
var _cancel_text := ""
## Requests the numeric soft keyboard on mobile.
var numeric := false
## Masks the value (keystore passwords).
var secret := false
var _title: Label
var _edit: LineEdit
var _ok: Button
var _cancel: Button

#region Build & configuration

## Binds to the scene's unique nodes and applies the shared dialog styling.
func _build() -> void:
	_bind(%Overlay, %Panel)
	_title = %TitleLabel
	_edit = %Input
	_ok = %OkButton
	_cancel = %CancelButton
	_base_width = 400.0
	_placement = DialogLayout.Placement.CENTER
	# The keyboard is this dialog's main mode: keep the field above it.
	keyboard_aware = true
	_panel.get_child(0).add_theme_constant_override("separation", 8)
	DialogStyles.style_title(_title)
	DialogStyles.style_field(_edit)
	# Enter in the field is the same as pressing OK.
	_edit.text_submitted.connect(func(_t: String): _submit())
	_ok.get_parent().add_theme_constant_override("separation", 8)
	DialogStyles.style_button(_cancel, "normal")
	DialogStyles.style_button(_ok, "primary")
	_ok.pressed.connect(_submit)
	_cancel.pressed.connect(close)

func setup(title: String, placeholder: String, initial := "", ok_text := "", cancel_text := "") -> void:
	_title_text = title
	_placeholder = placeholder
	_initial = initial
	_ok_text = ok_text
	_cancel_text = cancel_text

## Per-invocation overrides: an empty argument keeps the value stored by
## [method setup]. Clear the initial text through setup(), not through open().
func open(title := "", placeholder := "", initial := "", ok_text := "", cancel_text := "") -> void:
	if title != "":
		_title_text = title
	if placeholder != "":
		_placeholder = placeholder
	if initial != "":
		_initial = initial
	if ok_text != "":
		_ok_text = ok_text
	if cancel_text != "":
		_cancel_text = cancel_text
	super.open()

#endregion

#region Lifecycle

func _open_content() -> void:
	_title.text = _title_text
	_title.visible = true
	_edit.placeholder_text = _placeholder
	_edit.secret = secret
	_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER if numeric else LineEdit.KEYBOARD_TYPE_DEFAULT
	_edit.text = _initial
	_ok.text = _ok_text if _ok_text != "" else GyroLang.t("ok")
	_cancel.text = _cancel_text if _cancel_text != "" else GyroLang.t("cancel")
	_focus_input.call_deferred()

func _on_close() -> void:
	_edit.release_focus()

## Focus + select-all so typing replaces the previous value immediately.
func _focus_input() -> void:
	if not visible:
		return
	_edit.grab_focus()
	_edit.select_all()

## Marks the run as accepted, closes, then reports the text.
func _submit() -> void:
	var text := _edit.text
	_result = "ok"
	close()
	confirmed_text.emit(text)

#endregion
