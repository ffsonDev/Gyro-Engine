## Static catalogue of the visual language: block schemas, colours, palette
## layout and field grouping rules.
##
## A schema is an array of `[key, label_key, pick_type]` triples. The pick type
## decides which editor widget the renderer builds (colour swatch, list menu or
## expression editor); an empty pick type means a plain expression field.
##
## Field layout is two-stage: [method primary_keys] picks the fields shown on
## the card, [method section_tree] groups the rest into collapsible sections —
## first by the explicit [constant ACTION_GROUPS] layout, then by the generic
## [constant KEY_BUCKET] fallback.
class_name GyroBlocks
extends RefCounted

## Event header colour; rule bodies use a darkened variant.
const COLOR_EVENT := Color(0.11, 0.55, 0.62)

#region Block schemas

const ACTION_SCHEMAS := {
	"Print": [["message", "field.message"]],
	"SetVariable": [["name", "field.var_name", "var"], ["value", "field.value"]],
	"AddToVariable": [["name", "field.var_name", "var"], ["amount", "field.amount"]],
	"EmitEvent": [["event", "field.event", "event"], ["payload", "field.payload"]],
	"MoveNode": [["node", "field.node", "obj"], ["mode", "field.mode"], ["x", "field.x"], ["y", "field.y"]],
	"SetNodeProperty": [["node", "field.node", "obj"], ["property", "field.property"], ["x", "field.x"], ["y", "field.y"], ["value", "field.value"]],
	"GetNodeProperty": [["node", "field.node", "obj"], ["property", "field.property", "prop"], ["variable", "field.variable", "var"]],
	"SetSize": [["node", "field.node", "obj"], ["w", "field.w"], ["h", "field.h"]],
	"SetText": [["node", "field.node", "obj"], ["text", "field.text"]],
	"PlayAnimation": [["node", "field.node", "obj"], ["animation", "field.animation"]],
	"Spawn": [["scene", "field.scene"], ["parent", "field.parent"], ["x", "field.x"], ["y", "field.y"], ["variable", "field.variable"]],
	# FIXME: the legacy "font" field here is a font *size* for label objects and
	# is not read by ObjectFactory (which uses "size"); kept for old projects.
	"CreateObject": [["name", "field.name"], ["type", "field.type"], ["x", "field.x"], ["y", "field.y"], ["w", "field.w"], ["h", "field.h"], ["color", "field.color", "color"], ["text", "field.text"], ["texture", "field.texture", "sprite"], ["font", "field.font"], ["variable", "field.variable"]],
	"CreateSprite": [["name", "field.name"], ["texture", "field.texture", "sprite"], ["x", "field.x"], ["y", "field.y"], ["w", "field.w"], ["h", "field.h"]],
	"CreateText": [["name", "field.name"], ["text", "field.text"], ["font", "field.font", "font"], ["size", "field.size"], ["x", "field.x"], ["y", "field.y"], ["w", "field.w"], ["h", "field.h"]],
	"DeleteObject": [["node", "field.node", "obj"]],
	"SetVelocity": [["node", "field.node", "obj"], ["x", "field.vel_x"], ["y", "field.vel_y"]],
	"AddVelocity": [["node", "field.node", "obj"], ["x", "field.imp_x"], ["y", "field.imp_y"]],
	"SetGravity": [["node", "field.node", "obj"], ["value", "field.gravity"]],
	"SetSolid": [["node", "field.node", "obj"], ["on", "field.solid"]],
	"PlaySound": [["sound", "field.sound", "sound"], ["volume", "field.volume"], ["loop", "field.loop"]],
	"StopSound": [["sound", "field.sound", "sound"]],
	"StartTimer": [["name", "field.timer_name"], ["wait", "field.wait"], ["one_shot", "field.one_shot"], ["repeat", "field.repeat"]],
	"StopTimer": [["name", "field.timer_name"]],
	"SetVisible": [["node", "field.node", "obj"], ["on", "field.on"]],
	"SetOpacity": [["node", "field.node", "obj"], ["value", "field.percent"]],
	"SetRotation": [["node", "field.node", "obj"], ["mode", "field.mode"], ["angle", "field.angle"]],
	"SetScale": [["node", "field.node", "obj"], ["percent", "field.percent"], ["x", "field.x"], ["y", "field.y"]],
	"ChangeLayer": [["node", "field.node", "obj"], ["dir", "field.dir"]],
	"SetFontSize": [["node", "field.node", "obj"], ["size", "field.size"]],
	"SetColor": [["node", "field.node", "obj"], ["color", "field.color", "color"]],
	"SetTextAlign": [["node", "field.node", "obj"], ["align", "field.align"]],
	"SaveValue": [["key", "field.key"], ["value", "field.value"]],
	"LoadValue": [["key", "field.key"], ["variable", "field.variable", "var"]],
	"RandomSeed": [["seed", "field.seed"]],
	"Quit": [],
	"Toast": [["text", "field.text"]],
	"Wait": [["wait", "field.wait"]],
	"WaitUntil": [["condition", "field.condition"], ["timeout", "field.timeout"]],
	"SetBackgroundColor": [["color", "field.color", "color"]],
	"SetOrientation": [["mode", "field.mode"]],
	"Clipboard": [["mode", "field.mode"], ["text", "field.text"], ["variable", "field.variable", "var"]],
	"SetTexture": [["node", "field.node", "obj"], ["texture", "field.texture", "sprite"]],
	"SetCornerRadius": [["node", "field.node", "obj"], ["radius", "field.radius"]],
	"OpenURL": [["url", "field.url"]],
	"SetSoundVolume": [["sound", "field.sound", "sound"], ["volume", "field.volume"]],
	"MediaPlay": [["node", "field.node", "obj"], ["from", "field.from"]],
	"MediaStop": [["node", "field.node", "obj"]],
	"SetNodeStyle": [["node", "field.node", "obj"], ["key", "field.style_key", "style"], ["value", "field.value"]],
	"SetSensor": [["node", "field.node", "obj"], ["on", "field.on"]],
	"SetPhysicsPaused": [["on", "field.on"]],
	"SetDraggable": [["node", "field.node", "obj"], ["on", "field.on"]],
	"FaceObject": [["node", "field.node", "obj"], ["target", "field.target", "obj"]],
	"SetPivot": [["node", "field.node", "obj"], ["x", "field.x"], ["y", "field.y"]],
	"SetObjectMeta": [["node", "field.node", "obj"], ["key", "field.key"], ["value", "field.value"]],
	"StopAnimation": [["node", "field.node", "obj"]],
	"SetCameraPosition": [["x", "field.x"], ["y", "field.y"]],
	"CameraFollow": [["node", "field.node", "obj"], ["smooth", "field.smooth"]],
	"TweenPosition": [["node", "field.node", "obj"], ["x", "field.x"], ["y", "field.y"], ["time", "field.time"], ["ease", "field.ease"]],
	"TweenScale": [["node", "field.node", "obj"], ["percent", "field.percent"], ["time", "field.time"], ["ease", "field.ease"]],
	"TweenRotation": [["node", "field.node", "obj"], ["angle", "field.angle"], ["time", "field.time"], ["ease", "field.ease"]],
	"TweenOpacity": [["node", "field.node", "obj"], ["value", "field.percent"], ["time", "field.time"], ["ease", "field.ease"]],
	"StopTween": [["node", "field.node", "obj"]],
	"ReadFile": [["path", "field.path"], ["variable", "field.variable", "var"]],
	"WriteFile": [["path", "field.path"], ["value", "field.value"]],
	"FileOp": [["op", "field.op"], ["path1", "field.path1"], ["path2", "field.path2"]],
	"HttpRequest": [["url", "field.url"], ["method", "field.method"], ["body", "field.body"], ["variable", "field.variable", "var"]],
	"CreateInput": [["name", "field.name"], ["text", "field.text"], ["multiline", "field.multiline"], ["secret", "field.secret"], ["x", "field.x"], ["y", "field.y"], ["w", "field.w"]],
	"CreateSlider": [["name", "field.name"], ["vertical", "field.vertical"], ["value", "field.value"], ["x", "field.x"], ["y", "field.y"]],
	"CreateToggle": [["name", "field.name"], ["on", "field.on"], ["x", "field.x"], ["y", "field.y"]],
	"GetWidgetText": [["widget", "field.widget", "obj"], ["variable", "field.variable", "var"]],
	"SetSliderValue": [["widget", "field.widget", "obj"], ["value", "field.value"]],
	"SetToggleState": [["widget", "field.widget", "obj"], ["on", "field.on"]],
	"AddTag": [["node", "field.node", "obj"], ["tag", "field.tag"]],
	"DeleteByTag": [["tag", "field.tag"]],
	"SetVisibleByTag": [["tag", "field.tag"], ["on", "field.on"]],
	"SetPositionByTag": [["tag", "field.tag"], ["mode", "field.mode"], ["x", "field.x"], ["y", "field.y"]],
	"SetRotationByTag": [["tag", "field.tag"], ["angle", "field.angle"]],
	"SetOpacityByTag": [["tag", "field.tag"], ["value", "field.percent"]],
	"SetScaleByTag": [["tag", "field.tag"], ["percent", "field.percent"]],
	"ChangeLayerByTag": [["tag", "field.tag"], ["dir", "field.dir"]],
	"If": [["condition", "field.condition"]],
	"Repeat": [["count", "field.count"]],
	"CreateGroup": [["name", "field.name"], ["x", "field.x"], ["y", "field.y"], ["w", "field.w"], ["h", "field.h"]],
	"AddToGroup": [["node", "field.node", "obj"], ["group", "field.group", "obj"]],
	"CreateSpriteAnim": [["name", "field.name"], ["sprite", "field.texture", "sprite"], ["frame_w", "field.frame_w"], ["frame_h", "field.frame_h"], ["count", "field.count"], ["fps", "field.fps"], ["anim", "field.anim"], ["x", "field.x"], ["y", "field.y"]],
	"SetFrame": [["node", "field.node", "obj"], ["frame", "field.frame"]],
	"CreateParticles": [["name", "field.name"], ["preset", "field.preset"], ["x", "field.x"], ["y", "field.y"]],
	"SetParticlesParam": [["node", "field.node", "obj"], ["param", "field.param"], ["value", "field.value"]],
	"DeleteParticles": [["node", "field.node", "obj"]],
	"SetGlobalGravity": [["value", "field.value"]],
	"CreateCircle": [["name", "field.name"], ["radius", "field.radius"], ["color", "field.color", "color"], ["border_w", "field.border_w"], ["border_color", "field.border_color", "color"], ["x", "field.x"], ["y", "field.y"]],
	"CreateLine": [["name", "field.name"], ["x", "field.x"], ["y", "field.y"], ["x2", "field.x2"], ["y2", "field.y2"], ["color", "field.color", "color"], ["width", "field.width"]],
	"SetGradient": [["node", "field.node", "obj"], ["mode", "field.type"], ["color1", "field.color1", "color"], ["color2", "field.color2", "color"]],
	"SetBorder": [["node", "field.node", "obj"], ["color", "field.border_color", "color"], ["width", "field.width"]],
	"SetParallax": [["node", "field.node", "obj"], ["x", "field.x"], ["y", "field.y"]],
	"SetTableValue": [["name", "field.table", "table"], ["key", "field.key", ""], ["value", "field.value", ""]],
	"GetTableValue": [["name", "field.table", "table"], ["key", "field.key", ""], ["variable", "field.variable", "var"]],
	"OverwriteTable": [["name", "field.table", "table"], ["json", "field.json", ""]],
	"ForEachTable": [["name", "field.table", "table"], ["element", "field.element", "var"], ["keyvar", "field.keyvar", "var"]],
	"InsertArrayValue": [["name", "field.table", "table"], ["index", "field.index", ""], ["value", "field.value", ""]],
	"RemoveArrayValue": [["name", "field.table", "table"], ["index", "field.index", ""]],
	"LoopRange": [["from", "field.from"], ["to", "field.to"], ["step", "field.step"], ["variable", "field.variable", "var"]],
	"SetAnchor": [["node", "field.node", "obj"], ["anchor", "field.anchor"]],
	"Parallel": [["nowait", "field.parallel_nowait", "bool"]],
}

const CONDITION_SCHEMAS := {
	"Always": [],
	"VariableEquals": [["name", "field.var_name", "var"], ["value", "field.value"]],
	"VariableGreaterThan": [["name", "field.var_name", "var"], ["value", "field.value"]],
	"PayloadEquals": [["key", "field.key"], ["value", "field.value"]],
	"PayloadGreaterThan": [["key", "field.key"], ["value", "field.value"]],
}

#endregion

#region Legacy data migration

## Blocks that address a table by name.
const TABLE_TYPES := ["SetTableValue", "GetTableValue", "InsertArrayValue", "RemoveArrayValue", "OverwriteTable", "ForEachTable"]

## In-place upgrade of old project data:
## - table blocks used `table` instead of `name`;
## - ForEachTable used `variable` for the element and had no key variable.
## Recurses into flow pockets so nested blocks are migrated too.
static func normalize_action_data(type: String, data: Dictionary) -> void:
	if TABLE_TYPES.has(type):
		if data.has("table"):
			var t := str(data["table"])
			if t != "" or not data.has("name"):
				data["name"] = t
			data.erase("table")
		if type == "ForEachTable":
			if data.has("variable"):
				var v := str(data["variable"])
				if v != "":
					data["element"] = v
				data.erase("variable")
			if not data.has("element"):
				data["element"] = "item"
			if not data.has("keyvar"):
				data["keyvar"] = "k"
	var blocks = data.get("blocks", [])
	if blocks is Array:
		for b in (blocks as Array):
			if b is Dictionary:
				var bd := b as Dictionary
				var inner = bd.get("data", {})
				if inner is Dictionary:
					normalize_action_data(str(bd.get("type", "")), inner as Dictionary)

#endregion

#region Colors & display names

const ACTION_COLORS := {
	"Print": Color(0.29, 0.56, 0.35),
	"SetVariable": Color(0.72, 0.55, 0.25),
	"AddToVariable": Color(0.65, 0.48, 0.20),
	"EmitEvent": Color(0.52, 0.35, 0.62),
	"MoveNode": Color(0.33, 0.58, 0.30),
	"SetNodeProperty": Color(0.33, 0.58, 0.30),
	"GetNodeProperty": Color(0.38, 0.52, 0.55),
	"SetSize": Color(0.38, 0.62, 0.28),
	"SetText": Color(0.72, 0.55, 0.25),
	"PlayAnimation": Color(0.70, 0.33, 0.47),
	"Spawn": Color(0.78, 0.44, 0.18),
	"CreateObject": Color(0.38, 0.62, 0.28),
	"CreateText": Color(0.38, 0.62, 0.28),
	"CreateSprite": Color(0.38, 0.62, 0.28),
	"DeleteObject": Color(0.70, 0.25, 0.20),
	"SetVelocity": Color(0.18, 0.48, 0.70),
	"AddVelocity": Color(0.15, 0.60, 0.68),
	"SetGravity": Color(0.42, 0.32, 0.68),
	"SetSolid": Color(0.48, 0.48, 0.55),
	"PlaySound": Color(0.16, 0.55, 0.60),
	"StopSound": Color(0.55, 0.30, 0.30),
	"StartTimer": Color(0.20, 0.55, 0.50),
	"StopTimer": Color(0.55, 0.35, 0.30),
	"SetVisible": Color(0.38, 0.62, 0.28),
	"SetOpacity": Color(0.45, 0.55, 0.60),
	"SetRotation": Color(0.55, 0.45, 0.60),
	"SetScale": Color(0.50, 0.60, 0.30),
	"ChangeLayer": Color(0.40, 0.45, 0.62),
	"SetFontSize": Color(0.72, 0.55, 0.25),
	"SetColor": Color(0.70, 0.40, 0.45),
	"SetTextAlign": Color(0.65, 0.55, 0.30),
	"SaveValue": Color(0.35, 0.50, 0.55),
	"LoadValue": Color(0.30, 0.55, 0.50),
	"RandomSeed": Color(0.50, 0.50, 0.40),
	"Quit": Color(0.70, 0.25, 0.20),
	"Toast": Color(0.45, 0.50, 0.35),
	"Wait": Color(0.55, 0.50, 0.25),
	"WaitUntil": Color(0.55, 0.50, 0.25),
	"SetBackgroundColor": Color(0.35, 0.40, 0.55),
	"SetOrientation": Color(0.40, 0.55, 0.45),
	"Clipboard": Color(0.50, 0.45, 0.50),
	"SetTexture": Color(0.45, 0.60, 0.50),
	"SetCornerRadius": Color(0.55, 0.55, 0.35),
	"OpenURL": Color(0.30, 0.45, 0.60),
	"SetSoundVolume": Color(0.16, 0.55, 0.60),
	"SetSensor": Color(0.48, 0.48, 0.55),
	"SetPhysicsPaused": Color(0.42, 0.42, 0.50),
	"SetDraggable": Color(0.35, 0.55, 0.60),
	"FaceObject": Color(0.55, 0.45, 0.35),
	"SetPivot": Color(0.50, 0.50, 0.42),
	"SetObjectMeta": Color(0.60, 0.50, 0.35),
	"StopAnimation": Color(0.70, 0.33, 0.47),
	"SetCameraPosition": Color(0.30, 0.45, 0.55),
	"CameraFollow": Color(0.28, 0.50, 0.60),
	"TweenPosition": Color(0.45, 0.55, 0.70),
	"TweenScale": Color(0.50, 0.60, 0.65),
	"TweenRotation": Color(0.55, 0.50, 0.70),
	"TweenOpacity": Color(0.45, 0.50, 0.60),
	"StopTween": Color(0.60, 0.40, 0.50),
	"ReadFile": Color(0.35, 0.50, 0.55),
	"WriteFile": Color(0.33, 0.48, 0.52),
	"FileOp": Color(0.40, 0.45, 0.50),
	"HttpRequest": Color(0.30, 0.45, 0.60),
	"CreateInput": Color(0.45, 0.50, 0.62),
	"CreateSlider": Color(0.42, 0.52, 0.60),
	"CreateToggle": Color(0.40, 0.55, 0.58),
	"GetWidgetText": Color(0.38, 0.52, 0.55),
	"SetSliderValue": Color(0.42, 0.50, 0.58),
	"SetToggleState": Color(0.40, 0.53, 0.56),
	"AddTag": Color(0.55, 0.48, 0.40),
	"DeleteByTag": Color(0.65, 0.35, 0.30),
	"SetVisibleByTag": Color(0.45, 0.55, 0.40),
	"SetPositionByTag": Color(0.40, 0.52, 0.45),
	"SetRotationByTag": Color(0.50, 0.50, 0.42),
	"SetOpacityByTag": Color(0.45, 0.52, 0.50),
	"SetScaleByTag": Color(0.48, 0.55, 0.45),
	"ChangeLayerByTag": Color(0.42, 0.48, 0.55),
	"If": Color(0.52, 0.40, 0.55),
	"Repeat": Color(0.45, 0.42, 0.58),
	"CreateGroup": Color(0.35, 0.45, 0.40),
	"AddToGroup": Color(0.38, 0.50, 0.42),
	"CreateSpriteAnim": Color(0.70, 0.33, 0.47),
	"SetFrame": Color(0.65, 0.40, 0.50),
	"CreateParticles": Color(0.45, 0.40, 0.60),
	"SetParticlesParam": Color(0.48, 0.44, 0.58),
	"DeleteParticles": Color(0.55, 0.35, 0.45),
	"SetGlobalGravity": Color(0.40, 0.42, 0.50),
	"CreateCircle": Color(0.40, 0.60, 0.45),
	"CreateLine": Color(0.45, 0.55, 0.40),
	"SetGradient": Color(0.50, 0.45, 0.65),
	"SetBorder": Color(0.55, 0.50, 0.45),
	"SetParallax": Color(0.35, 0.50, 0.60),
	"SetTableValue": Color(0.42, 0.48, 0.58),
	"GetTableValue": Color(0.40, 0.50, 0.56),
	"InsertArrayValue": Color(0.44, 0.46, 0.56),
	"RemoveArrayValue": Color(0.52, 0.42, 0.48),
	"OverwriteTable": Color(0.46, 0.44, 0.54),
	"ForEachTable": Color(0.40, 0.52, 0.60),
	"LoopRange": Color(0.44, 0.50, 0.62),
	"SetAnchor": Color(0.35, 0.55, 0.65),
	"Parallel": Color(0.40, 0.42, 0.66),
	"MediaPlay": Color(0.16, 0.55, 0.60),
	"MediaStop": Color(0.55, 0.30, 0.30),
	"SetNodeStyle": Color(0.50, 0.45, 0.65),
}

const CONDITION_COLORS := {
	"Always": Color(0.42, 0.47, 0.30),
	"VariableEquals": Color(0.55, 0.45, 0.22),
	"VariableGreaterThan": Color(0.60, 0.40, 0.20),
	"PayloadEquals": Color(0.35, 0.50, 0.40),
	"PayloadGreaterThan": Color(0.30, 0.55, 0.45),
}

## Engine-emitted events. Named events must not reuse these names.
const BUILTIN_EVENTS := [
	"ready", "update", "tap", "input", "timer", "collide", "collide_end",
	"obj_touch_begin", "obj_touch_end", "drag", "back",
	"app_paused", "app_resumed", "var_changed", "widget_changed", "http_done", "io_error", "media_finished",
]

## All three name helpers fall back to the raw type when no translation exists,
## which keeps custom/new types readable instead of showing a missing key.
static func event_name(type: String) -> String:
	var key := "event." + type
	var s := GyroLang.t(key)
	return s if s != key else type

static func action_name(type: String) -> String:
	var key := "action." + type
	var s := GyroLang.t(key)
	return s if s != key else type

static func condition_name(type: String) -> String:
	var key := "condition." + type
	var s := GyroLang.t(key)
	return s if s != key else type

#endregion

#region Palette

## Palette categories in display order. Items carry `kind` (event/action/
## condition/custom), `type`, a localized `name` and an optional `preset`
## dictionary merged into the block data on insert (e.g. the jump impulse).
static func palette_sections() -> Array:
	return [
		{"title": GyroLang.t("section.events"), "items": [
			{"kind": "event", "type": "ready", "name": event_name("ready")},
			{"kind": "event", "type": "update", "name": event_name("update")},
			{"kind": "event", "type": "tap", "name": event_name("tap")},
			{"kind": "event", "type": "input", "name": event_name("input")},
			{"kind": "event", "type": "timer", "name": event_name("timer")},
			{"kind": "event", "type": "collide", "name": event_name("collide")},
			{"kind": "event", "type": "collide_end", "name": event_name("collide_end")},
			{"kind": "event", "type": "obj_touch_begin", "name": event_name("obj_touch_begin")},
			{"kind": "event", "type": "obj_touch_end", "name": event_name("obj_touch_end")},
			{"kind": "event", "type": "drag", "name": event_name("drag")},
			{"kind": "event", "type": "back", "name": event_name("back")},
			{"kind": "event", "type": "app_paused", "name": event_name("app_paused")},
			{"kind": "event", "type": "app_resumed", "name": event_name("app_resumed")},
			{"kind": "event", "type": "var_changed", "name": event_name("var_changed")},
			{"kind": "event", "type": "widget_changed", "name": event_name("widget_changed")},
			{"kind": "event", "type": "http_done", "name": event_name("http_done")},
			{"kind": "event", "type": "io_error", "name": event_name("io_error")},
			{"kind": "event", "type": "custom", "name": GyroLang.t("preset.custom_event")},
			{"kind": "event", "type": "func", "name": GyroLang.t("preset.create_func")},
		]},
		{"title": GyroLang.t("section.objects"), "items": [
			{"kind": "action", "type": "CreateObject", "name": GyroLang.t("action.CreateObject")},
			{"kind": "action", "type": "CreateSprite", "name": GyroLang.t("palette.create_sprite")},
			{"kind": "action", "type": "CreateText", "name": GyroLang.t("palette.create_text")},
			{"kind": "action", "type": "CreateCircle", "name": action_name("CreateCircle")},
			{"kind": "action", "type": "CreateLine", "name": action_name("CreateLine")},
			{"kind": "action", "type": "CreateGroup", "name": action_name("CreateGroup")},
			{"kind": "action", "type": "CreateSpriteAnim", "name": action_name("CreateSpriteAnim")},
			{"kind": "action", "type": "Spawn", "name": action_name("Spawn")},
			{"kind": "action", "type": "AddToGroup", "name": action_name("AddToGroup")},
			{"kind": "action", "type": "DeleteObject", "name": action_name("DeleteObject")},
		]},
		{"title": GyroLang.t("doc_transforms"), "items": [
			{"kind": "action", "type": "MoveNode", "name": action_name("MoveNode")},
			{"kind": "action", "type": "SetSize", "name": action_name("SetSize")},
			{"kind": "action", "type": "SetRotation", "name": action_name("SetRotation")},
			{"kind": "action", "type": "SetScale", "name": action_name("SetScale")},
			{"kind": "action", "type": "SetPivot", "name": action_name("SetPivot")},
			{"kind": "action", "type": "FaceObject", "name": action_name("FaceObject")},
			{"kind": "action", "type": "SetAnchor", "name": action_name("SetAnchor")},
			{"kind": "action", "type": "ChangeLayer", "name": action_name("ChangeLayer")},
			{"kind": "action", "type": "SetObjectMeta", "name": action_name("SetObjectMeta")},
		]},
		{"title": GyroLang.t("doc_styles"), "items": [
			{"kind": "action", "type": "SetColor", "name": action_name("SetColor")},
			{"kind": "action", "type": "SetOpacity", "name": action_name("SetOpacity")},
			{"kind": "action", "type": "SetVisible", "name": action_name("SetVisible")},
			{"kind": "action", "type": "SetTexture", "name": action_name("SetTexture")},
			{"kind": "action", "type": "SetCornerRadius", "name": action_name("SetCornerRadius")},
			{"kind": "action", "type": "SetGradient", "name": action_name("SetGradient")},
			{"kind": "action", "type": "SetBorder", "name": action_name("SetBorder")},
			{"kind": "action", "type": "SetFontSize", "name": action_name("SetFontSize")},
			{"kind": "action", "type": "SetText", "name": action_name("SetText")},
			{"kind": "action", "type": "SetTextAlign", "name": action_name("SetTextAlign")},
			{"kind": "action", "type": "SetNodeStyle", "name": action_name("SetNodeStyle")},
		]},
		{"title": GyroLang.t("section.physics"), "items": [
			{"kind": "action", "type": "SetSolid", "name": action_name("SetSolid")},
			{"kind": "action", "type": "SetSensor", "name": action_name("SetSensor")},
			{"kind": "action", "type": "SetDraggable", "name": action_name("SetDraggable")},
			{"kind": "action", "type": "SetVelocity", "name": action_name("SetVelocity")},
			{"kind": "action", "type": "AddVelocity", "name": action_name("AddVelocity")},
			{"kind": "action", "type": "SetGravity", "name": action_name("SetGravity")},
			{"kind": "action", "type": "SetGlobalGravity", "name": action_name("SetGlobalGravity")},
			{"kind": "action", "type": "SetPhysicsPaused", "name": action_name("SetPhysicsPaused")},
			# Same block, pre-filled as a jump impulse.
			{"kind": "action", "type": "AddVelocity", "name": GyroLang.t("preset.jump"), "preset": {"y": -700}},
		]},
		{"title": GyroLang.t("section.timers"), "items": [
			{"kind": "action", "type": "StartTimer", "name": action_name("StartTimer")},
			{"kind": "action", "type": "StopTimer", "name": action_name("StopTimer")},
		]},
		{"title": GyroLang.t("doc_tweens"), "items": [
			{"kind": "action", "type": "TweenPosition", "name": action_name("TweenPosition")},
			{"kind": "action", "type": "TweenScale", "name": action_name("TweenScale")},
			{"kind": "action", "type": "TweenRotation", "name": action_name("TweenRotation")},
			{"kind": "action", "type": "TweenOpacity", "name": action_name("TweenOpacity")},
			{"kind": "action", "type": "StopTween", "name": action_name("StopTween")},
			{"kind": "action", "type": "PlayAnimation", "name": action_name("PlayAnimation")},
			{"kind": "action", "type": "StopAnimation", "name": action_name("StopAnimation")},
			{"kind": "action", "type": "SetFrame", "name": action_name("SetFrame")},
		]},
		{"title": GyroLang.t("section.sound"), "items": [
			{"kind": "action", "type": "PlaySound", "name": action_name("PlaySound")},
			{"kind": "action", "type": "StopSound", "name": action_name("StopSound")},
			{"kind": "action", "type": "SetSoundVolume", "name": action_name("SetSoundVolume")},
			{"kind": "action", "type": "MediaPlay", "name": action_name("MediaPlay")},
			{"kind": "action", "type": "MediaStop", "name": action_name("MediaStop")},
		]},
		{"title": GyroLang.t("doc_camera"), "items": [
			{"kind": "action", "type": "SetCameraPosition", "name": action_name("SetCameraPosition")},
			{"kind": "action", "type": "CameraFollow", "name": action_name("CameraFollow")},
			{"kind": "action", "type": "SetParallax", "name": action_name("SetParallax")},
		]},
		{"title": GyroLang.t("doc_particles"), "items": [
			{"kind": "action", "type": "CreateParticles", "name": action_name("CreateParticles")},
			{"kind": "action", "type": "SetParticlesParam", "name": action_name("SetParticlesParam")},
			{"kind": "action", "type": "DeleteParticles", "name": action_name("DeleteParticles")},
		]},
		{"title": GyroLang.t("section.tags"), "items": [
			{"kind": "action", "type": "AddTag", "name": action_name("AddTag")},
			{"kind": "action", "type": "DeleteByTag", "name": action_name("DeleteByTag")},
			{"kind": "action", "type": "SetVisibleByTag", "name": action_name("SetVisibleByTag")},
			{"kind": "action", "type": "SetPositionByTag", "name": action_name("SetPositionByTag")},
			{"kind": "action", "type": "SetRotationByTag", "name": action_name("SetRotationByTag")},
			{"kind": "action", "type": "SetOpacityByTag", "name": action_name("SetOpacityByTag")},
			{"kind": "action", "type": "SetScaleByTag", "name": action_name("SetScaleByTag")},
			{"kind": "action", "type": "ChangeLayerByTag", "name": action_name("ChangeLayerByTag")},
		]},
		{"title": GyroLang.t("section.variables"), "items": [
			{"kind": "action", "type": "SetVariable", "name": action_name("SetVariable")},
			{"kind": "action", "type": "AddToVariable", "name": action_name("AddToVariable")},
		]},
		{"title": GyroLang.t("section.tables"), "items": [
			{"kind": "action", "type": "SetTableValue", "name": action_name("SetTableValue")},
			{"kind": "action", "type": "GetTableValue", "name": action_name("GetTableValue")},
			{"kind": "action", "type": "InsertArrayValue", "name": action_name("InsertArrayValue")},
			{"kind": "action", "type": "RemoveArrayValue", "name": action_name("RemoveArrayValue")},
			{"kind": "action", "type": "OverwriteTable", "name": action_name("OverwriteTable")},
			{"kind": "action", "type": "ForEachTable", "name": action_name("ForEachTable")},
			{"kind": "action", "type": "LoopRange", "name": action_name("LoopRange")},
		]},
		{"title": GyroLang.t("section.logic"), "items": [
			{"kind": "action", "type": "If", "name": action_name("If")},
			{"kind": "action", "type": "Repeat", "name": action_name("Repeat")},
			{"kind": "action", "type": "Parallel", "name": action_name("Parallel")},
			{"kind": "action", "type": "Wait", "name": action_name("Wait")},
			{"kind": "action", "type": "WaitUntil", "name": action_name("WaitUntil")},
			{"kind": "action", "type": "Print", "name": action_name("Print")},
			{"kind": "action", "type": "Toast", "name": action_name("Toast")},
			{"kind": "action", "type": "EmitEvent", "name": action_name("EmitEvent")},
		]},
		{"title": GyroLang.t("section.widgets"), "items": [
			{"kind": "action", "type": "CreateInput", "name": action_name("CreateInput")},
			{"kind": "action", "type": "CreateSlider", "name": action_name("CreateSlider")},
			{"kind": "action", "type": "CreateToggle", "name": action_name("CreateToggle")},
			{"kind": "action", "type": "GetWidgetText", "name": action_name("GetWidgetText")},
			{"kind": "action", "type": "SetSliderValue", "name": action_name("SetSliderValue")},
			{"kind": "action", "type": "SetToggleState", "name": action_name("SetToggleState")},
		]},
		{"title": GyroLang.t("doc_advanced_files"), "items": [
			{"kind": "action", "type": "ReadFile", "name": action_name("ReadFile")},
			{"kind": "action", "type": "WriteFile", "name": action_name("WriteFile")},
			{"kind": "action", "type": "FileOp", "name": action_name("FileOp")},
			{"kind": "action", "type": "HttpRequest", "name": action_name("HttpRequest")},
			{"kind": "action", "type": "SaveValue", "name": action_name("SaveValue")},
			{"kind": "action", "type": "LoadValue", "name": action_name("LoadValue")},
		]},
		{"title": GyroLang.t("doc_system_actions"), "items": [
			{"kind": "action", "type": "SetBackgroundColor", "name": action_name("SetBackgroundColor")},
			{"kind": "action", "type": "SetOrientation", "name": action_name("SetOrientation")},
			{"kind": "action", "type": "Clipboard", "name": action_name("Clipboard")},
			{"kind": "action", "type": "OpenURL", "name": action_name("OpenURL")},
			{"kind": "action", "type": "Quit", "name": action_name("Quit")},
			{"kind": "action", "type": "RandomSeed", "name": action_name("RandomSeed")},
			{"kind": "action", "type": "SetNodeProperty", "name": action_name("SetNodeProperty")},
			{"kind": "action", "type": "GetNodeProperty", "name": action_name("GetNodeProperty")},
		]},
		{"title": GyroLang.t("section.conditions"), "items": [
			{"kind": "condition", "type": "Always", "name": condition_name("Always")},
			{"kind": "condition", "type": "VariableEquals", "name": condition_name("VariableEquals")},
			{"kind": "condition", "type": "VariableGreaterThan", "name": condition_name("VariableGreaterThan")},
			{"kind": "condition", "type": "PayloadEquals", "name": condition_name("PayloadEquals")},
			{"kind": "condition", "type": "PayloadGreaterThan", "name": condition_name("PayloadGreaterThan")},
		]},
	]

#endregion

#region Defaults

## Generic fallback defaults derived from the schema. Block types needing
## meaningful values (names, positions, colours) override this in
## [method GyroBlockEditor._default_data].
## Note: bool picks intentionally start as "" — the runtime reads that as false.
static func default_data(type: String) -> Dictionary:
	var data := {}
	var schema: Array = ACTION_SCHEMAS.get(type, [])
	if schema.is_empty():
		schema = CONDITION_SCHEMAS.get(type, [])
	for field in schema:
		var key := str(field[0])
		var pick := str(field[2]) if field.size() > 2 else ""
		match pick:
			"color": data[key] = "#ffffff"
			"obj": data[key] = ""
			"var": data[key] = ""
			"sprite": data[key] = ""
			"sound": data[key] = ""
			"event": data[key] = ""
			_: data[key] = ""
	return data

#endregion

#region Field layout

## Generic "most important" keys used when a type has no explicit primary list.
const PRIMARY_KEYS := ["name", "type", "text", "x", "y", "w", "h"]

## Fields shown directly on the block card, in display order.
const ACTION_PRIMARY := {
	"CreateObject": ["name", "type", "x", "y", "w", "h"],
	"CreateSprite": ["name", "texture", "x", "y"],
	"CreateText": ["name", "text", "x", "y"],
	"CreateCircle": ["name", "radius", "x", "y"],
	"CreateLine": ["name", "x", "y"],
	"CreateGroup": ["name", "x", "y"],
	"CreateSpriteAnim": ["name", "sprite", "x", "y"],
	"CreateParticles": ["name", "preset", "x", "y"],
	"CreateInput": ["name", "text", "x", "y"],
	"CreateSlider": ["name", "value", "x", "y"],
	"CreateToggle": ["name", "on", "x", "y"],
	"PlaySound": ["sound"],
	"SetSoundVolume": ["sound", "volume"],
	"StopSound": ["sound"],
	"SetVariable": ["name", "value"],
	"AddToVariable": ["name", "amount"],
	"MoveNode": ["node", "x", "y"],
	"SetSize": ["node", "w", "h"],
	"SetText": ["node", "text"],
	"SetColor": ["node", "color"],
	"SetTexture": ["node", "texture"],
	"SetRotation": ["node", "angle"],
	"SetScale": ["node", "percent"],
	"SetPivot": ["node", "x", "y"],
	"SetAnchor": ["node", "anchor"],
	"FaceObject": ["node", "target"],
	"SetVelocity": ["node", "x", "y"],
	"AddVelocity": ["node", "x", "y"],
	"SetGravity": ["node", "value"],
	"SetNodeProperty": ["node", "property"],
	"GetNodeProperty": ["node", "property", "variable"],
	"SetObjectMeta": ["node", "key", "value"],
	"TweenPosition": ["node", "x", "y"],
	"TweenScale": ["node", "percent"],
	"TweenRotation": ["node", "angle"],
	"TweenOpacity": ["node", "value"],
	"StartTimer": ["name", "wait"],
	"HttpRequest": ["url"],
	"FileOp": ["op", "path1"],
	"ReadFile": ["path"],
	"WriteFile": ["path", "value"],
	"SaveValue": ["key", "value"],
	"LoadValue": ["key"],
	"EmitEvent": ["event"],
	"WaitUntil": ["condition"],
	"SetTableValue": ["name", "key", "value"],
	"GetTableValue": ["name", "key"],
	"InsertArrayValue": ["name", "index", "value"],
	"RemoveArrayValue": ["name", "index"],
	"OverwriteTable": ["name", "json"],
	"ForEachTable": ["name", "element"],
	"LoopRange": ["from", "to"],
	"SetGradient": ["node", "color1", "color2"],
	"SetBorder": ["node", "color", "width"],
	"SetParticlesParam": ["node", "param", "value"],
	"Spawn": ["scene", "x", "y"],
	"CameraFollow": ["node"],
	"SetParallax": ["node", "x", "y"],
	"Clipboard": ["mode", "text"],
	"AddTag": ["node", "tag"],
	"GetWidgetText": ["widget"],
	"SetSliderValue": ["widget", "value"],
	"SetToggleState": ["widget", "on"],
	"MediaPlay": ["node"],
	"MediaStop": ["node"],
	"SetNodeStyle": ["node", "key", "value"],
}

## Hand-authored section layout (supports nesting) for the remaining fields.
const ACTION_GROUPS := {
	"CreateObject": [
		{"title": "group.look", "keys": ["color"], "children": [
			{"title": "group.media", "keys": ["texture", "font"]},
		]},
		{"title": "group.content", "keys": ["text"]},
		{"title": "group.data", "keys": ["variable"]},
	],
	"CreateSprite": [
		{"title": "group.geometry", "keys": ["w", "h"]},
	],
	"CreateText": [
		{"title": "group.look", "keys": ["font", "size"], "children": [
			{"title": "group.geometry", "keys": ["w", "h"]},
		]},
	],
	"CreateCircle": [
		{"title": "group.look", "keys": ["color"], "children": [
			{"title": "group.border", "keys": ["border_w", "border_color"]},
		]},
	],
	"CreateLine": [
		{"title": "group.geometry", "keys": ["x2", "y2"], "children": [
			{"title": "group.look", "keys": ["color", "width"]},
		]},
	],
	"CreateGroup": [
		{"title": "group.geometry", "keys": ["w", "h"]},
	],
	"CreateSpriteAnim": [
		{"title": "group.frames", "keys": ["frame_w", "frame_h"], "children": [
			{"title": "group.playback", "keys": ["count", "fps", "anim"]},
		]},
	],
	"CreateInput": [
		{"title": "group.geometry", "keys": ["w"], "children": [
			{"title": "group.state", "keys": ["multiline", "secret"]},
		]},
	],
	"CreateSlider": [
		{"title": "group.state", "keys": ["vertical"]},
	],
	"PlaySound": [
		{"title": "group.playback", "keys": ["volume", "loop"]},
	],
	"StartTimer": [
		{"title": "group.playback", "keys": ["one_shot", "repeat"]},
	],
	"HttpRequest": [
		{"title": "group.request", "keys": ["method", "body"], "children": [
			{"title": "group.data", "keys": ["variable"]},
		]},
	],
	"FileOp": [
		{"title": "group.files", "keys": ["path2"]},
	],
	"ReadFile": [
		{"title": "group.data", "keys": ["variable"]},
	],
	"LoadValue": [
		{"title": "group.data", "keys": ["variable"]},
	],
	"GetTableValue": [
		{"title": "group.data", "keys": ["variable"]},
	],
	"GetWidgetText": [
		{"title": "group.data", "keys": ["variable"]},
	],
	"Clipboard": [
		{"title": "group.data", "keys": ["variable"]},
	],
	"EmitEvent": [
		{"title": "group.data", "keys": ["payload"]},
	],
	"WaitUntil": [
		{"title": "group.time", "keys": ["timeout"]},
	],
	"TweenPosition": [
		{"title": "group.time", "keys": ["time"], "children": [
			{"title": "group.ease", "keys": ["ease"]},
		]},
	],
	"TweenScale": [
		{"title": "group.time", "keys": ["time"], "children": [
			{"title": "group.ease", "keys": ["ease"]},
		]},
	],
	"TweenRotation": [
		{"title": "group.time", "keys": ["time"], "children": [
			{"title": "group.ease", "keys": ["ease"]},
		]},
	],
	"TweenOpacity": [
		{"title": "group.time", "keys": ["time"], "children": [
			{"title": "group.ease", "keys": ["ease"]},
		]},
	],
	"MoveNode": [
		{"title": "group.state", "keys": ["mode"]},
	],
	"SetRotation": [
		{"title": "group.state", "keys": ["mode"]},
	],
	"SetScale": [
		{"title": "group.geometry", "keys": ["x", "y"]},
	],
	"SetNodeProperty": [
		{"title": "group.geometry", "keys": ["x", "y"], "children": [
			{"title": "group.data", "keys": ["value"]},
		]},
	],
	"GetNodeProperty": [
		{"title": "group.data", "keys": ["variable"]},
	],
	"SetGradient": [
		{"title": "group.look", "keys": ["mode"]},
	],
	"Spawn": [
		{"title": "group.target", "keys": ["parent"], "children": [
			{"title": "group.data", "keys": ["variable"]},
		]},
	],
	"CameraFollow": [
		{"title": "group.time", "keys": ["smooth"]},
	],
	"ForEachTable": [
		{"title": "group.data", "keys": ["keyvar"]},
	],
	"LoopRange": [
		{"title": "group.time", "keys": ["step"], "children": [
			{"title": "group.data", "keys": ["variable"]},
		]},
	],
	"MediaPlay": [
		{"title": "group.playback", "keys": ["from"]},
	],
	"SetNodeStyle": [
		{"title": "group.data", "keys": ["value"]},
	],
}

## Generic fallback grouping when a type has no hand-authored layout.
const KEY_BUCKET := {
	"name": "identity", "type": "identity",
	"x": "geometry", "y": "geometry", "w": "geometry", "h": "geometry",
	"x2": "geometry", "y2": "geometry", "radius": "geometry", "width": "geometry",
	"angle": "geometry", "percent": "geometry", "dir": "geometry", "anchor": "geometry",
	"color": "look", "color1": "look", "color2": "look", "texture": "look",
	"font": "look", "size": "look", "align": "look", "border_w": "look", "border_color": "look",
	"sprite": "media", "sound": "media", "volume": "media", "loop": "media",
	"animation": "media", "anim": "media", "frame": "media", "frame_w": "media",
	"frame_h": "media", "count": "media", "fps": "media", "preset": "media",
	"time": "time", "wait": "time", "timeout": "time", "ease": "time",
	"repeat": "time", "one_shot": "time", "step": "time", "from": "time",
	"to": "time", "smooth": "time",
	"variable": "data", "value": "data", "key": "data", "json": "data",
	"index": "data", "element": "data", "keyvar": "data", "payload": "data",
	"property": "data", "param": "data", "seed": "data", "amount": "data",
	"path": "files", "path1": "files", "path2": "files", "op": "files",
	"url": "files", "method": "files", "body": "files",
	"node": "target", "target": "target", "group": "target", "widget": "target",
	"parent": "target", "scene": "target",
	"on": "state", "secret": "state", "multiline": "state", "vertical": "state", "mode": "state",
	"text": "content", "message": "content",
	"condition": "logic", "event": "logic", "tag": "logic",
}

## Display order of the generic buckets (target first: "what do I act on").
const BUCKET_ORDER := ["target", "identity", "content", "geometry", "look", "media", "time", "data", "files", "state", "logic"]

## Properties readable by GetNodeProperty; labels reuse existing field keys.
const READABLE_PROPS := ["x", "y", "w", "h", "rotation", "scale", "visible", "opacity", "z_index", "text", "value", "on", "color"]
const READABLE_PROP_LABELS := {
	"x": "field.x", "y": "field.y", "w": "field.w", "h": "field.h",
	"rotation": "field.angle", "scale": "field.percent", "visible": "field.on",
	"opacity": "field.percent", "z_index": "ed.node_layer", "text": "field.text",
	"value": "field.value", "on": "field.on", "color": "field.color",
}

## Ordered unique field keys of a schema.
static func schema_keys(schema: Array) -> Array:
	var out: Array = []
	for f in schema:
		var key := str((f as Array)[0])
		if key != "" and not out.has(key):
			out.append(key)
	return out

## Primary field resolution order: explicit list -> generic PRIMARY_KEYS ->
## first field. Custom blocks simply show their first three fields.
static func primary_keys(type: String, schema: Array) -> Array:
	var keys := schema_keys(schema)
	if keys.is_empty():
		return []
	if type.begins_with("custom:"):
		var count := mini(3, keys.size())
		return keys.slice(0, count)
	var declared: Array = ACTION_PRIMARY.get(type, [])
	var out: Array = []
	for k in declared:
		if keys.has(str(k)):
			out.append(str(k))
	if out.is_empty():
		for k in keys:
			if PRIMARY_KEYS.has(k):
				out.append(k)
	if out.is_empty():
		out.append(keys[0])
	return out

## Builds the collapsible section tree for everything not shown as primary.
## Hand-authored groups win; leftovers fall back to bucket grouping when no
## group exists at all, otherwise they land in a single "extra" section.
static func section_tree(type: String, schema: Array, primary: Array) -> Array:
	var keys := schema_keys(schema)
	var remaining: Array = []
	for k in keys:
		if not primary.has(k):
			remaining.append(k)
	if remaining.is_empty():
		return []
	if type.begins_with("custom:"):
		return [{"title": GyroLang.t("group.extra"), "keys": remaining, "children": []}]
	var used: Array = []
	var out: Array = []
	if ACTION_GROUPS.has(type):
		for node in (ACTION_GROUPS[type] as Array):
			var built := _build_section(node as Dictionary, remaining, used)
			if not built.is_empty():
				out.append(built)
	var leftover: Array = []
	for k in remaining:
		if not used.has(k):
			leftover.append(k)
	if not leftover.is_empty():
		if out.is_empty():
			out.append_array(_bucket_sections(leftover))
		else:
			out.append({"title": GyroLang.t("group.extra"), "keys": leftover, "children": []})
	return out

## Claims keys for one section (marking them used so siblings cannot repeat
## them) and recurses into children. Empty sections are dropped.
static func _build_section(node: Dictionary, remaining: Array, used: Array) -> Dictionary:
	var own: Array = []
	for k in node.get("keys", []):
		var key := str(k)
		if remaining.has(key) and not used.has(key):
			own.append(key)
		used.append(key)
	var kids: Array = []
	for c in node.get("children", []):
		var built := _build_section(c as Dictionary, remaining, used)
		if not built.is_empty():
			kids.append(built)
	if own.is_empty() and kids.is_empty():
		return {}
	return {"title": GyroLang.t(str(node.get("title", "group.extra"))), "keys": own, "children": kids}

static func _bucket_sections(keys: Array) -> Array:
	var buckets := {}
	for k in keys:
		var bucket := str(KEY_BUCKET.get(k, "data"))
		if not buckets.has(bucket):
			buckets[bucket] = []
		(buckets[bucket] as Array).append(k)
	var out: Array = []
	for bucket in BUCKET_ORDER:
		if buckets.has(bucket):
			out.append({
				"title": GyroLang.t("group." + str(bucket)),
				"keys": buckets[bucket],
				"children": [],
			})
	# Unknown buckets still get a section so no field is silently hidden.
	for bucket in buckets.keys():
		if not BUCKET_ORDER.has(str(bucket)):
			out.append({"title": GyroLang.t("group.extra"), "keys": buckets[bucket], "children": []})
	return out

## Total field count behind the "More (N)" toggle, including nested sections.
static func count_section_keys(sections: Array) -> int:
	var total := 0
	for s in sections:
		var d := s as Dictionary
		total += (d.get("keys", []) as Array).size()
		total += count_section_keys(d.get("children", []) as Array)
	return total

#endregion
