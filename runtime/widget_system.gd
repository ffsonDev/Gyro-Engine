## UI widgets living on the StageUI layer.
##
## Creates LineEdit/TextEdit, HSlider/VSlider and CheckBox nodes by name and
## wires each of them to emit `widget_changed` (payload: name / value) on user
## interaction. Recreating a widget with an existing name frees the old node
## **immediately** (not queue_free) so the name is reusable in the same frame.
## Signal lambdas hold [WeakRef]s to avoid touching freed controls.
class_name WidgetSystem
extends GyroSystem

#region Dispatch

func execute(action: GyroAction, payload: Dictionary) -> void:
	match action.type:
		"CreateInput": _action_create_input(action, payload)
		"CreateSlider": _action_create_slider(action, payload)
		"CreateToggle": _action_create_toggle(action, payload)
		"GetWidgetText": _action_get_widget(action, payload)
		"SetSliderValue": _action_set_slider(action, payload)
		"SetToggleState": _action_set_toggle(action, payload)

#endregion

#region Create actions

func _action_create_input(action: GyroAction, payload: Dictionary) -> void:
	var stage := runtime._get_stage_ui()
	if stage == null:
		return
	var widget_name := GyroEventRuntime.sanitize_node_name(str(runtime._resolve_value(action.data.get("name", ""), payload)))
	if widget_name == "":
		return
	var old := stage.get_node_or_null(NodePath(widget_name))
	if old != null:
		runtime.object_system.on_object_deleted(widget_name)
		stage.remove_child(old)
		old.free()
	var w := runtime._to_float(runtime._resolve_value(action.data.get("w", 240), payload))
	var pos := Vector2(
		runtime._to_float(runtime._resolve_value(action.data.get("x", 0), payload)),
		runtime._to_float(runtime._resolve_value(action.data.get("y", 0), payload))
	)
	var node: Control
	if runtime._to_bool(runtime._resolve_value(action.data.get("multiline", false), payload)):
		var text_edit := TextEdit.new()
		text_edit.text = str(runtime._resolve_value(action.data.get("text", ""), payload))
		var weak_ref: Variant = weakref(text_edit)
		text_edit.text_changed.connect(func():
			var te = weak_ref.get_ref()
			if te != null:
				runtime.emit_event("widget_changed", {"name": widget_name, "value": te.text})
		)
		node = text_edit
	else:
		var line_edit := LineEdit.new()
		line_edit.text = str(runtime._resolve_value(action.data.get("text", ""), payload))
		line_edit.secret = runtime._to_bool(runtime._resolve_value(action.data.get("secret", false), payload))
		var weak_ref: Variant = weakref(line_edit)
		line_edit.text_changed.connect(func(_t: String):
			var le = weak_ref.get_ref()
			if le != null:
				runtime.emit_event("widget_changed", {"name": widget_name, "value": le.text})
		)
		node = line_edit
	node.name = widget_name
	node.mouse_filter = Control.MOUSE_FILTER_STOP
	node.custom_minimum_size = Vector2(w, 48)
	node.size = Vector2(w, 48)
	node.position = runtime.apply_anchor(node, widget_name, str(action.data.get("anchor", "free")), pos)
	stage.add_child(node)
	runtime.invalidate_node_cache()
	runtime.object_system.last_object_name = widget_name

func _action_create_slider(action: GyroAction, payload: Dictionary) -> void:
	var stage: Control = runtime._get_stage_ui()
	if stage == null:
		return
	var widget_name := GyroEventRuntime.sanitize_node_name(str(runtime._resolve_value(action.data.get("name", ""), payload)))
	if widget_name == "":
		return
	var old := stage.get_node_or_null(NodePath(widget_name))
	if old != null:
		runtime.object_system.on_object_deleted(widget_name)
		stage.remove_child(old)
		old.free()
	var vertical := runtime._to_bool(runtime._resolve_value(action.data.get("vertical", false), payload))
	var slider: Slider = VSlider.new() if vertical else HSlider.new()
	slider.max_value = 100.0
	slider.value = runtime._to_float(runtime._resolve_value(action.data.get("value", 50), payload))
	slider.name = widget_name
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	slider.custom_minimum_size = Vector2(48, 200) if vertical else Vector2(200, 48)
	slider.position = runtime.apply_anchor(slider, widget_name, str(action.data.get("anchor", "free")), Vector2(
		runtime._to_float(runtime._resolve_value(action.data.get("x", 0), payload)),
		runtime._to_float(runtime._resolve_value(action.data.get("y", 0), payload))
	))
	var weak_ref: Variant = weakref(slider)
	slider.value_changed.connect(func(v: float):
		var s = weak_ref.get_ref()
		if s != null:
			runtime.emit_event("widget_changed", {"name": widget_name, "value": v})
	)
	stage.add_child(slider)
	runtime.invalidate_node_cache()
	runtime.object_system.last_object_name = widget_name

func _action_create_toggle(action: GyroAction, payload: Dictionary) -> void:
	var stage := runtime._get_stage_ui()
	if stage == null:
		return
	var widget_name := GyroEventRuntime.sanitize_node_name(str(runtime._resolve_value(action.data.get("name", ""), payload)))
	if widget_name == "":
		return
	var old := stage.get_node_or_null(NodePath(widget_name))
	if old != null:
		runtime.object_system.on_object_deleted(widget_name)
		stage.remove_child(old)
		old.free()
	var check := CheckBox.new()
	check.button_pressed = runtime._to_bool(runtime._resolve_value(action.data.get("on", false), payload))
	check.name = widget_name
	check.mouse_filter = Control.MOUSE_FILTER_STOP
	check.custom_minimum_size = Vector2(48, 48)
	check.position = runtime.apply_anchor(check, widget_name, str(action.data.get("anchor", "free")), Vector2(
		runtime._to_float(runtime._resolve_value(action.data.get("x", 0), payload)),
		runtime._to_float(runtime._resolve_value(action.data.get("y", 0), payload))
	))
	var weak_ref: Variant = weakref(check)
	check.toggled.connect(func(v: bool):
		var c = weak_ref.get_ref()
		if c != null:
			runtime.emit_event("widget_changed", {"name": widget_name, "value": v})
	)
	stage.add_child(check)
	runtime.invalidate_node_cache()
	runtime.object_system.last_object_name = widget_name

#endregion

#region Read & write actions

## Read precedence: text -> value -> button_pressed, so the same block works
## for inputs, sliders and toggles.
func _action_get_widget(action: GyroAction, payload: Dictionary) -> void:
	var variable_name := str(action.data.get("variable", ""))
	if variable_name == "":
		return
	var target := runtime._node_from_value(runtime._resolve_value(action.data.get("widget", ""), payload))
	if target == null:
		return
	if "text" in target:
		runtime.variables[variable_name] = target.get("text")
	elif "value" in target:
		runtime.variables[variable_name] = target.get("value")
	elif "button_pressed" in target:
		runtime.variables[variable_name] = target.get("button_pressed")

func _action_set_slider(action: GyroAction, payload: Dictionary) -> void:
	var target := runtime._node_from_value(runtime._resolve_value(action.data.get("widget", ""), payload))
	if target != null and "value" in target:
		target.set("value", runtime._to_float(runtime._resolve_value(action.data.get("value", 0), payload)))

func _action_set_toggle(action: GyroAction, payload: Dictionary) -> void:
	var target := runtime._node_from_value(runtime._resolve_value(action.data.get("widget", ""), payload))
	if target != null and "button_pressed" in target:
		target.set("button_pressed", runtime._to_bool(runtime._resolve_value(action.data.get("on", true), payload)))

#endregion
