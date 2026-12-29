## Static catalog of scene node types.
##
## Single source of truth for: the create-node dialog sections
## ([constant NODE_SECTIONS]), display names and icons, the Control/Node2D
## split ([constant CONTROL_TYPES]), default props, inspector schemas
## ([method schema_for]) and inspector field grouping
## ([constant INSPECTOR_SECTIONS] / [constant INSPECTOR_PRIMARY]).
##
## `type` strings are Gyro-internal keys; display names follow Godot where a
## direct equivalent exists (Sprite2D, RigidBody2D, …) and stay custom where
## they do not (Rect, Circle, Group).
class_name GyroNodeSchemas
extends RefCounted

#region Node catalog

## Create-dialog sections, in display order.
const NODE_SECTIONS := [
	{"id": "basics", "title": "nd_sec_basics", "types": ["node2d", "group", "control", "marker"]},
	{"id": "sprites", "title": "nd_sec_sprites", "types": ["sprite", "sprite_anim", "polygon", "line", "circle", "rect"]},
	{"id": "text", "title": "nd_sec_text", "types": ["label", "rich_label"]},
	{"id": "effects", "title": "nd_sec_effects", "types": ["particles", "canvas_modulate", "light2d"]},
	{"id": "physics", "title": "nd_sec_physics", "types": ["rigid_body", "static_body", "area", "ray_cast"]},
	{"id": "camera", "title": "nd_sec_camera", "types": ["camera_2d", "parallax_background", "video_player"]},
	{"id": "ui", "title": "nd_sec_ui", "types": ["button", "input", "slider", "toggle", "progress_bar", "nine_patch", "texture_rect"]},
	{"id": "sound", "title": "nd_sec_sound", "types": ["audio_player"]},
]

const TYPE_NAMES := {
	"node2d": "Node2D",
	"group": "Group",
	"rect": "Rect",
	"sprite": "Sprite2D",
	"circle": "Circle",
	"line": "Line2D",
	"label": "Label",
	"sprite_anim": "AnimatedSprite2D",
	"particles": "GPUParticles2D",
	"input": "LineEdit",
	"slider": "HSlider",
	"toggle": "CheckBox",
	"polygon": "Polygon2D",
	"texture_rect": "TextureRect",
	"rich_label": "RichTextLabel",
	"rigid_body": "RigidBody2D",
	"static_body": "StaticBody2D",
	"area": "Area2D",
	"ray_cast": "RayCast2D",
	"camera_2d": "Camera2D",
	"marker": "Marker2D",
	"parallax_background": "ParallaxBackground",
	"progress_bar": "ProgressBar",
	"nine_patch": "NinePatchRect",
	"button": "Button",
	"video_player": "VideoStreamPlayer",
	"audio_player": "AudioStreamPlayer",
	"canvas_modulate": "CanvasModulate",
	"light2d": "PointLight2D",
	"control": "Control",
}

## [icon path, tint]; tints keep families visually grouped.
const TYPE_ICONS := {
	"node2d": ["res://ui/icons/expand.svg", Color(0.48, 0.56, 0.66)],
	"group": ["res://ui/icons/folder.svg", Color(0.48, 0.56, 0.66)],
	"rect": ["res://ui/icons/frame.svg", Color(0.42, 0.68, 0.34)],
	"sprite": ["res://ui/icons/file.svg", Color(0.80, 0.45, 0.55)],
	"sprite_anim": ["res://ui/icons/play.svg", Color(0.80, 0.45, 0.55)],
	"circle": ["res://ui/icons/star_empty.svg", Color(0.40, 0.66, 0.50)],
	"line": ["res://ui/icons/arrow_left.svg", Color(0.55, 0.62, 0.42)],
	"label": ["res://ui/icons/rename.svg", Color(0.80, 0.64, 0.32)],
	"particles": ["res://ui/icons/star_filled.svg", Color(0.58, 0.48, 0.74)],
	"input": ["res://ui/icons/script_code.svg", Color(0.46, 0.58, 0.70)],
	"slider": ["res://ui/icons/gear.svg", Color(0.46, 0.58, 0.70)],
	"toggle": ["res://ui/icons/unlock.svg", Color(0.46, 0.58, 0.70)],
	"polygon": ["res://ui/icons/frame.svg", Color(0.42, 0.68, 0.34)],
	"texture_rect": ["res://ui/icons/file.svg", Color(0.80, 0.45, 0.55)],
	"rich_label": ["res://ui/icons/rename.svg", Color(0.80, 0.64, 0.32)],
	"rigid_body": ["res://ui/icons/magnet.svg", Color(0.35, 0.62, 0.85)],
	"static_body": ["res://ui/icons/lock.svg", Color(0.46, 0.58, 0.70)],
	"area": ["res://ui/icons/frame.svg", Color(0.30, 0.75, 0.85)],
	"ray_cast": ["res://ui/icons/arrow_left.svg", Color(0.45, 0.80, 0.45)],
	"camera_2d": ["res://ui/icons/eye.svg", Color(0.35, 0.82, 0.98)],
	"marker": ["res://ui/icons/plus.svg", Color(0.95, 0.62, 0.25)],
	"parallax_background": ["res://ui/icons/layout.svg", Color(0.58, 0.48, 0.74)],
	"progress_bar": ["res://ui/icons/timer.svg", Color(0.46, 0.58, 0.70)],
	"nine_patch": ["res://ui/icons/grid.svg", Color(0.46, 0.58, 0.70)],
	"button": ["res://ui/icons/frame.svg", Color(0.46, 0.58, 0.70)],
	"video_player": ["res://ui/icons/play.svg", Color(0.58, 0.48, 0.74)],
	"audio_player": ["res://ui/icons/sound.svg", Color(0.16, 0.55, 0.60)],
	"canvas_modulate": ["res://ui/icons/grid.svg", Color(0.55, 0.50, 0.45)],
	"light2d": ["res://ui/icons/star_filled.svg", Color(0.95, 0.85, 0.45)],
	"control": ["res://ui/icons/frame.svg", Color(0.46, 0.58, 0.70)],
}

## Control types live on the StageUI layer and get the reduced transform
## schema (position + anchor only); everything else is a Stage Node2D.
const CONTROL_TYPES := ["input", "slider", "toggle", "progress_bar", "nine_patch", "button", "video_player", "control"]

const TYPE_DEFAULTS := {
	"node2d": {},
	"group": {},
	"rect": {"w": 80, "h": 80, "color": "#ffffff", "radius": 0},
	"sprite": {"w": 100, "h": 100, "texture": ""},
	"circle": {"radius": 40, "color": "#ffffff", "border_w": 0, "border_color": "#ffffff"},
	"line": {"x2": 100, "y2": 0, "color": "#ffffff", "width": 4},
	"label": {"w": 200, "h": 60, "text": "Text", "size": 24, "font": "", "color": "#ffffff"},
	"sprite_anim": {"sprite": "", "frame_w": 32, "frame_h": 32, "count": 4, "fps": 8, "anim": "default"},
	"particles": {"preset": "snow"},
	"input": {"w": 240, "text": "", "multiline": false, "secret": false},
	"slider": {"vertical": false, "value": 50},
	"toggle": {"on": false},
	"polygon": {"points": [[0, 0], [80, 0], [80, 80], [0, 80]], "color": "#ffffff"},
	"texture_rect": {"texture": "", "w": 100, "h": 100, "color": "#ffffff", "stretch": "scale"},
	"rich_label": {"w": 240, "h": 80, "text": "[b]Text[/b]", "size": 20, "color": "#ffffff", "bbcode": true},
	"rigid_body": {"shape": "rect", "w": 80, "h": 80, "color": "#ffffff", "mass": 1.0, "friction": 1.0, "bounce": 0.0, "gravity_scale": 1.0, "freeze": false},
	"static_body": {"shape": "rect", "w": 200, "h": 40, "color": "#ffffff", "friction": 1.0, "bounce": 0.0},
	"area": {"shape": "rect", "w": 120, "h": 120, "color": "#38bdf8", "monitoring": true},
	"ray_cast": {"target_x": 0, "target_y": 100, "enabled": true, "collide_with_bodies": true, "collide_with_areas": false},
	"camera_2d": {"zoom": 1.0, "offset_x": 0, "offset_y": 0, "smooth": 5.0, "active": true, "limit_left": -10000000, "limit_right": 10000000, "limit_top": -10000000, "limit_bottom": 10000000},
	"marker": {},
	"parallax_background": {"scroll_x": 0.5, "scroll_y": 0.5},
	"progress_bar": {"w": 220, "h": 24, "min": 0, "max": 100, "value": 50, "show_percent": true},
	"nine_patch": {"texture": "", "w": 160, "h": 64, "patch_left": 12, "patch_top": 12, "patch_right": 12, "patch_bottom": 12},
	"button": {"text": "Button", "w": 160, "h": 48},
	"video_player": {"video": "", "w": 320, "h": 180, "autoplay": false, "loop": false, "volume": 1.0, "expand": true},
	"audio_player": {"sound": "", "volume": 1.0, "loop": false, "autoplay": false},
	"canvas_modulate": {"color": "#ffffff"},
	"light2d": {"color": "#ffffff", "energy": 1.0, "radius": 200},
	"control": {},
}

#endregion

#region Inspector schemas

## Per-type property rows: [key, label_key, pick_type].
## Pick types drive the inspector widget (bool/color/align/anchor/asset/…).
const SPECIFIC := {
	"rect": [["w", "field.w", ""], ["h", "field.h", ""], ["color", "field.color", "color"], ["radius", "field.radius", ""]],
	"sprite": [["texture", "field.texture", "sprite"], ["w", "field.w", ""], ["h", "field.h", ""]],
	"circle": [["radius", "field.radius", ""], ["color", "field.color", "color"], ["border_w", "field.border_w", ""], ["border_color", "field.border_color", "color"]],
	"line": [["x2", "field.dx2", ""], ["y2", "field.dy2", ""], ["color", "field.color", "color"], ["width", "field.width", ""]],
	"label": [["text", "field.text", ""], ["size", "field.size", ""], ["font", "field.font", "font"], ["color", "field.color", "color"], ["w", "field.w", ""], ["h", "field.h", ""]],
	"sprite_anim": [["sprite", "field.texture", "sprite"], ["frame_w", "field.frame_w", ""], ["frame_h", "field.frame_h", ""], ["count", "field.count", ""], ["fps", "field.fps", ""], ["anim", "field.anim", ""]],
	"particles": [["preset", "field.preset", ""]],
	"input": [["text", "field.text", ""], ["w", "field.w", ""], ["multiline", "field.multiline", "bool"], ["secret", "field.secret", "bool"]],
	"slider": [["value", "field.value", ""], ["vertical", "field.vertical", "bool"]],
	"toggle": [["on", "field.on", "bool"]],
	"polygon": [["points", "field.points", "json"], ["color", "field.color", "color"]],
	"texture_rect": [["texture", "field.texture", "sprite"], ["w", "field.w", ""], ["h", "field.h", ""], ["stretch", "field.stretch", "stretch"], ["color", "field.color", "color"]],
	"rich_label": [["text", "field.text", ""], ["size", "field.size", ""], ["color", "field.color", "color"], ["w", "field.w", ""], ["h", "field.h", ""], ["bbcode", "field.bbcode", "bool"]],
	"rigid_body": [["shape", "field.shape", "shape"], ["w", "field.w", ""], ["h", "field.h", ""], ["color", "field.color", "color"], ["mass", "field.mass", ""], ["friction", "field.friction", ""], ["bounce", "field.bounce", ""], ["gravity_scale", "field.gravity_scale", ""], ["freeze", "field.freeze", "bool"]],
	"static_body": [["shape", "field.shape", "shape"], ["w", "field.w", ""], ["h", "field.h", ""], ["color", "field.color", "color"], ["friction", "field.friction", ""], ["bounce", "field.bounce", ""]],
	"area": [["shape", "field.shape", "shape"], ["w", "field.w", ""], ["h", "field.h", ""], ["color", "field.color", "color"], ["monitoring", "field.monitoring", "bool"]],
	"ray_cast": [["target_x", "field.target_x", ""], ["target_y", "field.target_y", ""], ["enabled", "field.enabled", "bool"], ["collide_with_bodies", "field.collide_with_bodies", "bool"], ["collide_with_areas", "field.collide_with_areas", "bool"]],
	"camera_2d": [["zoom", "field.zoom", ""], ["offset_x", "field.offset_x", ""], ["offset_y", "field.offset_y", ""], ["smooth", "field.smooth", ""], ["active", "field.active", "bool"], ["limit_left", "field.limit_left", ""], ["limit_right", "field.limit_right", ""], ["limit_top", "field.limit_top", ""], ["limit_bottom", "field.limit_bottom", ""]],
	"parallax_background": [["scroll_x", "field.scroll_x", ""], ["scroll_y", "field.scroll_y", ""]],
	"progress_bar": [["w", "field.w", ""], ["h", "field.h", ""], ["min", "field.min", ""], ["max", "field.max", ""], ["value", "field.value", ""], ["show_percent", "field.show_percent", "bool"]],
	"nine_patch": [["texture", "field.texture", "sprite"], ["w", "field.w", ""], ["h", "field.h", ""], ["patch_left", "field.patch_left", ""], ["patch_top", "field.patch_top", ""], ["patch_right", "field.patch_right", ""], ["patch_bottom", "field.patch_bottom", ""]],
	"button": [["text", "field.text", ""], ["w", "field.w", ""], ["h", "field.h", ""]],
	"video_player": [["video", "field.video", "video"], ["w", "field.w", ""], ["h", "field.h", ""], ["autoplay", "field.autoplay", "bool"], ["loop", "field.loop", "bool"], ["volume", "field.volume", ""], ["expand", "field.expand", "bool"]],
	"audio_player": [["sound", "field.sound", "sound"], ["volume", "field.volume", ""], ["loop", "field.loop", "bool"], ["autoplay", "field.autoplay", "bool"]],
	"canvas_modulate": [["color", "field.color", "color"]],
	"light2d": [["color", "field.color", "color"], ["energy", "field.energy", ""], ["radius", "field.radius", ""]],
}

## Runtime style overrides (the inspector "Style" section); applied by
## ObjectUtils.apply_style_key both at instantiation and via SetNodeStyle.
const STYLE_SCHEMA := {
	"label": [["st_font_size", "field.st_font_size", ""], ["st_font_color", "field.st_font_color", "color"], ["st_align", "field.st_align", "align"]],
	"rich_label": [["st_font_size", "field.st_font_size", ""], ["st_font_color", "field.st_font_color", "color"]],
	"input": [["st_font_size", "field.st_font_size", ""], ["st_font_color", "field.st_font_color", "color"], ["st_align", "field.st_align", "align"], ["st_placeholder", "field.st_placeholder", ""], ["st_bg", "field.st_bg", "color"], ["st_border", "field.st_border", "color"], ["st_radius", "field.st_radius", ""]],
	"button": [["st_font_size", "field.st_font_size", ""], ["st_font_color", "field.st_font_color", "color"], ["st_align", "field.st_align", "align"], ["st_bg", "field.st_bg", "color"], ["st_border", "field.st_border", "color"], ["st_radius", "field.st_radius", ""]],
	"slider": [["st_accent", "field.st_accent", "color"], ["st_bg", "field.st_bg", "color"]],
	"toggle": [["st_accent", "field.st_accent", "color"]],
	"progress_bar": [["st_accent", "field.st_accent", "color"], ["st_bg", "field.st_bg", "color"]],
}

## Shared transform rows appended for non-Control types. Controls only get
## x/y/anchor because their size lives in SPECIFIC and rotation/scale/opacity
## are not part of the Control contract here.
const TRANSFORM := [
	["x", "field.x", ""],
	["y", "field.y", ""],
	["rotation", "field.angle", ""],
	["scale", "field.percent", ""],
	["z_index", "ed.node_layer", ""],
	["opacity", "field.percent", ""],
	["visible", "field.on", "bool"],
	["anchor", "field.anchor", "anchor"],
]

const ANCHORS := ["free", "tl", "tc", "tr", "ml", "c", "mr", "bl", "bc", "br"]

## Inspector section order; keys not claimed by any section fall into
## "group.extra". The section holding a type's primary fields is sorted first
## by the inspector (see INSPECTOR_PRIMARY).
const INSPECTOR_SECTIONS := [
	{"title": "insp.content", "keys": ["text", "size", "font", "bbcode", "stretch", "points", "preset"]},
	{"title": "insp.style", "keys": ["st_font_size", "st_font_color", "st_align", "st_placeholder", "st_bg", "st_border", "st_radius", "st_accent"]},
	{"title": "insp.appearance", "keys": ["texture", "sprite", "color", "border_color", "energy"]},
	{"title": "insp.transform", "keys": ["x", "y", "w", "h", "rotation", "scale", "z_index", "anchor", "visible", "opacity", "radius", "width", "border_w", "x2", "y2", "frame_w", "frame_h", "count", "fps", "anim", "patch_left", "patch_top", "patch_right", "patch_bottom"]},
	{"title": "insp.widget", "keys": ["multiline", "secret", "vertical", "on", "value", "min", "max", "show_percent"]},
	{"title": "insp.physics", "keys": ["shape", "mass", "friction", "bounce", "gravity_scale", "freeze", "monitoring"]},
	{"title": "insp.camera", "keys": ["zoom", "offset_x", "offset_y", "smooth", "active", "limit_left", "limit_right", "limit_top", "limit_bottom", "scroll_x", "scroll_y"]},
	{"title": "insp.ray", "keys": ["target_x", "target_y", "enabled", "collide_with_bodies", "collide_with_areas"]},
]

## "Most important" fields per type: shown first and used to order sections.
const INSPECTOR_PRIMARY := {
	"sprite": ["texture"],
	"texture_rect": ["texture", "stretch"],
	"nine_patch": ["texture"],
	"sprite_anim": ["sprite"],
	"label": ["text", "size", "font"],
	"rich_label": ["text", "size", "bbcode"],
	"rect": ["color", "radius"],
	"circle": ["radius", "color"],
	"line": ["color", "width"],
	"polygon": ["points", "color"],
	"particles": ["preset"],
	"input": ["text", "w"],
	"slider": ["value", "vertical"],
	"toggle": ["on"],
	"progress_bar": ["value", "min", "max"],
	"rigid_body": ["shape", "mass"],
	"static_body": ["shape"],
	"area": ["shape", "monitoring"],
	"ray_cast": ["target_x", "target_y"],
	"camera_2d": ["zoom", "smooth"],
	"parallax_background": ["scroll_x", "scroll_y"],
	"button": ["text"],
	"video_player": ["video"],
	"audio_player": ["sound"],
	"canvas_modulate": ["color"],
	"light2d": ["color", "radius"],
}

## Full schema for a type: specific + style rows, plus transform rows
## (full set for Node2D types, reduced set for Controls).
## An empty type (untyped fresh scene root) yields no fields at all.
static func schema_for(type: String) -> Array:
	var out: Array = []
	if type == "":
		return out
	for f in SPECIFIC.get(type, []):
		out.append(f)
	for f in STYLE_SCHEMA.get(type, []):
		out.append(f)
	if not is_control(type):
		for f in TRANSFORM:
			out.append(f)
	else:
		out.append(["x", "field.x", ""])
		out.append(["y", "field.y", ""])
		out.append(["anchor", "field.anchor", "anchor"])
	return out

#endregion

#region Lookups & helpers

static func is_control(type: String) -> bool:
	return CONTROL_TYPES.has(type)

static func type_name(type: String) -> String:
	return str(TYPE_NAMES.get(type, type))

static func icon_for(type: String) -> Array:
	return TYPE_ICONS.get(type, ["res://ui/icons/file.svg", DesignTokens.COLOR_TEXT_MUTED])

static func all_types() -> Array:
	var out: Array = []
	for section in NODE_SECTIONS:
		for t in (section as Dictionary).get("types", []):
			out.append(str(t))
	return out

## Section title for search-result subtitles.
static func category_of(type: String) -> String:
	for section in NODE_SECTIONS:
		if ((section as Dictionary).get("types", []) as Array).has(type):
			return GyroLang.t(str((section as Dictionary).get("title", "")))
	return ""

## Defaults plus the creation position; fed straight into GyroSceneNode.props.
static func default_props(type: String, pos: Vector2) -> Dictionary:
	var props := {"x": pos.x, "y": pos.y}
	for key in TYPE_DEFAULTS.get(type, {}):
		props[key] = (TYPE_DEFAULTS[type] as Dictionary)[key]
	return props

## Base name for auto-numbering new nodes ("sprite" -> sprite, sprite_2, …).
static func base_name(type: String) -> String:
	match type:
		"node2d": return "node"
		"group": return "group"
		"rect": return "rect"
		"sprite": return "sprite"
		"circle": return "circle"
		"line": return "line"
		"label": return "label"
		"sprite_anim": return "anim"
		"particles": return "fx"
		"input": return "input"
		"slider": return "slider"
		"toggle": return "toggle"
		"polygon": return "polygon"
		"texture_rect": return "texture"
		"rich_label": return "rich_text"
		"rigid_body": return "body"
		"static_body": return "static"
		"area": return "area"
		"ray_cast": return "ray"
		"camera_2d": return "camera"
		"marker": return "marker"
		"parallax_background": return "parallax"
		"progress_bar": return "progress"
		"nine_patch": return "panel"
		"button": return "button"
		"video_player": return "video"
		"audio_player": return "audio"
		"canvas_modulate": return "tint"
		"light2d": return "light"
		"control": return "control"
	return "node"

#endregion
