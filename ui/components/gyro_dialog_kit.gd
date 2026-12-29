class_name GyroDialogKit
extends RefCounted

const TOP := DialogLayout.TOP_PORTRAIT
const MARGIN := DialogLayout.MARGIN
const RADIUS := DialogStyles.RADIUS
const PAD_H := DialogStyles.PAD_H
const PAD_V := DialogStyles.PAD_V


static func push_modal(c: Control, closer: Callable) -> void:
	DialogService.register_popup(c, closer)


static func pop_modal(c: Control) -> void:
	DialogService.unregister_popup(c)


static func close_top() -> bool:
	return DialogService.close_top()


static func width_for(base: float) -> float:
	return DialogLayout.width(base)


static func place(panel: Control, base_width: float, top := TOP) -> void:
	DialogLayout.place(panel, base_width, DialogLayout.Placement.TOP)


static func content_height(reserve := 0.0) -> float:
	return DialogLayout.available_height(reserve)


static func style() -> StyleBoxFlat:
	return DialogStyles.panel()


static func column(separation := 8) -> VBoxContainer:
	return DialogStyles.column(separation)


static func title(text: String) -> Label:
	return DialogStyles.title(text)


static func body(text: String) -> Label:
	return DialogStyles.body(text)


static func caption(text: String) -> Label:
	return DialogStyles.caption(text)


static func field(placeholder: String, initial := "") -> LineEdit:
	var e := DialogStyles.field()
	e.placeholder_text = placeholder
	e.text = initial
	return e


static func button(text: String, kind := "normal") -> Button:
	var b := DialogStyles.button(kind)
	b.text = text
	return b


static func icon_btn(path: String, icon_side := 16, hit := 32) -> Button:
	return DialogStyles.icon_button(path, icon_side, hit)


static func scrim(color := Color(0, 0, 0, 0.5)) -> ColorRect:
	return DialogStyles.scrim(color.a)


static func text_height(label: Label, width: float) -> float:
	return DialogStyles.text_height(label, width)


static func animate_in(panel: Control, overlay: Control) -> void:
	panel.pivot_offset = DialogLayout.pivot(panel)
	panel.scale = Vector2(0.98, 0.94)
	panel.modulate.a = 0.0
	overlay.modulate.a = 0.0
	var tw := panel.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	tw.tween_property(overlay, "modulate:a", 1.0, DesignTokens.ANIM_FAST)
	tw.tween_property(panel, "scale", Vector2.ONE, DesignTokens.ANIM_NORMAL).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "modulate:a", 1.0, DesignTokens.ANIM_FAST)


static func animate_out(panel: Control, overlay: Control, done: Callable) -> void:
	panel.pivot_offset = DialogLayout.pivot(panel)
	var tw := panel.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	tw.tween_property(overlay, "modulate:a", 0.0, DesignTokens.ANIM_FAST)
	tw.tween_property(panel, "scale", Vector2(0.98, 0.94), DesignTokens.ANIM_FAST)
	tw.tween_property(panel, "modulate:a", 0.0, DesignTokens.ANIM_FAST)
	tw.set_parallel(false)
	tw.tween_callback(func():
		panel.scale = Vector2.ONE
		panel.modulate.a = 1.0
		overlay.modulate.a = 1.0
		if done.is_valid():
			done.call())
