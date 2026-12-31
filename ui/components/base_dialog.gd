## Base class for every modal dialog.
##
## Subclasses build their UI in [_build] (called once from `_ready`), refresh
## it in [_open_content] and tear down transient state in [_on_close]. The
## chrome (scrim + panel), placement, open/close animation, Escape/overlay
## handling and DialogService registration are all handled here.
##
## Result contract: [_confirm] marks the run as "ok" before closing, so
## [signal confirmed] fires instead of [signal cancelled] in [_finish_close].
## Dialogs created through [DialogService] set [member free_on_close] and are
## freed by the service on unregister — not by this class.
class_name BaseDialog
extends Control

signal opened
signal closed
signal confirmed
signal cancelled

const BASE_WIDTH := 400.0

## Honored by DialogService._unregister: the node is freed after closing.
var free_on_close := false
var close_on_overlay := true
var close_on_escape := true
var _overlay: ColorRect
var _panel: PanelContainer
var _placement := DialogLayout.Placement.CENTER
var _base_width := BASE_WIDTH
var _scrim_alpha := DialogStyles.SCRIM_ALPHA
## True while the close animation runs; guards input and re-entrancy.
var _closing := false
var _registered := false
## "ok" after _confirm(), empty otherwise; decides confirmed vs cancelled.
var _result := ""
var keyboard_aware := false
## Opt-in: poll the soft keyboard and keep the panel above it
var _kb := 0.0
var _kb_vs := Vector2.ZERO

func _ready() -> void:
	visible = false
	# Polling is enabled only for keyboard-aware dialogs while they are open.
	set_process(false)
	# The dialog covers the whole screen and swallows input behind the panel.
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	_apply_chrome()
	relayout()
	# Never leave a dangling entry in the service stack.
	tree_exiting.connect(_on_tree_exiting)

#region Subclass hooks

## Build the UI once. Call [_bind] with the scrim and panel you created.
func _build() -> void:
	pass

## Refresh content on every open (reset fields, rebuild lists, ...).
func _open_content() -> void:
	pass

## Release transient state before the close animation (kill tweens, drop focus).
func _on_close() -> void:
	pass

#endregion

#region Chrome & layout

## Wires the scrim: full-rect, input-stopping, tap-to-close.
func _bind(overlay: ColorRect, panel: PanelContainer) -> void:
	_overlay = overlay
	_panel = panel
	if _overlay != null:
		_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
		_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_overlay.gui_input.connect(_on_overlay_input)

func _apply_chrome() -> void:
	if _overlay != null:
		_overlay.color = Color(0, 0, 0, _scrim_alpha)
	if _panel != null:
		_panel.add_theme_stylebox_override("panel", DialogStyles.panel())

## Re-run after content changes so width/placement/pivot stay correct.
## The panel is clamped to the host rect: a dialog may live inside a panel
## narrower than the window, and an over-wide panel would be clipped away.
func relayout() -> void:
	if _panel == null:
		return
	var host := get_parent() as Control
	var host_w := GyroUI.viewport_size.x
	if host != null and host.size.x > 1.0:
		host_w = host.size.x
	var max_w := maxf(DialogLayout.MIN_WIDTH, host_w - DialogLayout.MARGIN * 2.0)
	if keyboard_aware and _kb > 0.0:
		DialogLayout.place_above_keyboard(_panel, _base_width, _kb, max_w)
		return
	DialogLayout.place(_panel, _base_width, _placement, max_w)

## Godot exposes no keyboard signal; poll and relayout only on real changes.
func _process(_delta: float) -> void:
	if not keyboard_aware or not is_open():
		return
	var kb := DialogLayout.keyboard_height()
	var vs := GyroUI.viewport_size
	if absf(kb - _kb) < 0.5 and vs == _kb_vs:
		return
	_kb = kb
	_kb_vs = vs
	# Clamp scrollable content first so relayout sees the fresh minimum size.
	_keyboard_layout_changed(kb)
	relayout()

## Override to clamp scroll areas to DialogLayout.available_height(reserve, kb).
func _keyboard_layout_changed(_kb_height: float) -> void:
	pass

#endregion

#region Open / close

func is_open() -> bool:
	return visible and not _closing

## FIXME: opening while a close animation is running is silently ignored;
## a fast close→open sequence leaves the dialog shut.
func open() -> void:
	if visible or _closing:
		return
	_result = ""
	if keyboard_aware:
		_kb = DialogLayout.keyboard_height()
		_kb_vs = GyroUI.viewport_size
		set_process(true)
	_open_content()
	relayout()
	visible = true
	_register()
	_animate_in()
	opened.emit()

## Closing a hidden dialog is a no-op: callers may close twice (picker +
## receiver) and must not re-emit closed/confirmed/cancelled.
func close() -> void:
	if _closing or not visible:
		return
	_closing = true
	_on_close()
	_animate_out(_finish_close)

func _confirm() -> void:
	_result = "ok"
	close()

func _finish_close() -> void:
	visible = false
	_closing = false
	if keyboard_aware:
		set_process(false)
	_unregister()
	closed.emit()
	if _result == "ok":
		confirmed.emit()
	else:
		cancelled.emit()

#endregion

#region Stack registration

func _register() -> void:
	if _registered:
		return
	_registered = true
	DialogService._register(self, close)

func _unregister() -> void:
	if not _registered:
		return
	_registered = false
	DialogService._unregister(self)

func _on_tree_exiting() -> void:
	_unregister()

#endregion

#region Input

func _on_overlay_input(event: InputEvent) -> void:
	if close_on_overlay and GyroUI.is_tap(event):
		close()

func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or _closing or not close_on_escape:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

#endregion

#region Animation

## Scale + fade in. TWEEN_PAUSE_PROCESS keeps dialogs animating while the
## editor has the tree paused during a play session.
func _animate_in() -> void:
	if _panel == null:
		return
	_panel.pivot_offset = DialogLayout.pivot(_panel)
	_panel.scale = Vector2(0.98, 0.94)
	_panel.modulate.a = 0.0
	if _overlay != null:
		_overlay.modulate.a = 0.0
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	if _overlay != null:
		tw.tween_property(_overlay, "modulate:a", 1.0, DesignTokens.ANIM_FAST)
	tw.tween_property(_panel, "scale", Vector2.ONE, DesignTokens.ANIM_NORMAL).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_panel, "modulate:a", 1.0, DesignTokens.ANIM_FAST)

## Restores scale/alpha before invoking [param done], so a reused dialog never
## starts its next open from the shrunken state.
## FIXME: the callback touches _panel/_overlay without is_instance_valid guards.
func _animate_out(done: Callable) -> void:
	if _panel == null:
		if done.is_valid():
			done.call()
		return
	_panel.pivot_offset = DialogLayout.pivot(_panel)
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	if _overlay != null:
		tw.tween_property(_overlay, "modulate:a", 0.0, DesignTokens.ANIM_FAST)
	tw.tween_property(_panel, "scale", Vector2(0.98, 0.94), DesignTokens.ANIM_FAST)
	tw.tween_property(_panel, "modulate:a", 0.0, DesignTokens.ANIM_FAST)
	tw.set_parallel(false)
	tw.tween_callback(func():
		_panel.scale = Vector2.ONE
		_panel.modulate.a = 1.0
		if _overlay != null:
			_overlay.modulate.a = 1.0
		if done.is_valid():
			done.call())

#endregion

#region Widget helpers

func _title_label(text := "") -> Label:
	return DialogStyles.title(text)

func _body_label(text := "") -> Label:
	return DialogStyles.body(text)

func _button(text: String, kind := "normal") -> Button:
	var b := DialogStyles.button(kind)
	b.text = text
	return b

func _button_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	return row

## Clamps a scroll area to the content it needs, never past the screen budget
## (keyboard strip included for keyboard-aware dialogs).
func _fit_scroll(scroll: Control, needed: float, reserve: float) -> void:
	if scroll != null:
		var kb := _kb if keyboard_aware else 0.0
		scroll.custom_minimum_size.y = clampf(needed, 0.0, DialogLayout.available_height(reserve, kb))

#endregion
