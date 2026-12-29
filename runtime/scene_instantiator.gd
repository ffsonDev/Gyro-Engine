## Builds the live node tree from a [GyroScene].
##
## Two builder paths share one pipeline:
## - action-based types ([constant TYPE_ACTIONS]) reuse the ObjectFactory
##   blocks, so a scene sprite behaves exactly like a runtime-created one;
## - native types ([constant NATIVE_TYPES]) construct Godot nodes directly
##   for everything the block set does not cover (bodies, camera, widgets,
##   media, lights).
##
## Every produced node is tagged with `gyro_scene_type` (and `gyro_scene_root`
## for the root) so picking, physics walks and deletion guards can tell scene
## objects apart from runtime objects and visuals. Anchors are resolved last,
## after the whole tree exists, via [method GyroEventHost.reapply_anchors].
class_name SceneInstantiator
extends RefCounted

var runtime: GyroEventRuntime
## radius bucket -> radial gradient texture, shared across rebuilds.
static var _light_tex_cache := {}

#region Catalog

## Scene type -> block action that creates an equivalent runtime object.
const TYPE_ACTIONS := {
	"rect": "CreateObject",
	"sprite": "CreateObject",
	"label": "CreateObject",
	"circle": "CreateCircle",
	"line": "CreateLine",
	"group": "CreateGroup",
	"node2d": "CreateGroup",
	"sprite_anim": "CreateSpriteAnim",
	"particles": "CreateParticles",
	"input": "CreateInput",
	"slider": "CreateSlider",
	"toggle": "CreateToggle",
}

## Which props each create-action reads; anything else stays scene-only.
const CREATE_KEYS := {
	"CreateObject": ["type", "x", "y", "w", "h", "color", "radius", "text", "texture", "font", "size"],
	"CreateCircle": ["radius", "color", "border_w", "border_color", "x", "y"],
	"CreateLine": ["x", "y", "x2", "y2", "color", "width"],
	"CreateGroup": ["x", "y"],
	"CreateSpriteAnim": ["sprite", "frame_w", "frame_h", "count", "fps", "anim", "x", "y"],
	"CreateParticles": ["preset", "x", "y"],
	"CreateInput": ["text", "multiline", "secret", "x", "y", "w"],
	"CreateSlider": ["vertical", "value", "x", "y"],
	"CreateToggle": ["on", "x", "y"],
}

## Types built as plain Godot nodes instead of via blocks.
const NATIVE_TYPES := [
	"polygon", "texture_rect", "rich_label",
	"rigid_body", "static_body", "area",
	"ray_cast", "camera_2d", "marker", "parallax_background",
	"progress_bar", "nine_patch",
	"button", "video_player", "audio_player", "canvas_modulate",
	"light2d", "control",
]

#endregion

func _init(rt: GyroEventRuntime) -> void:
	runtime = rt

#region Build pipeline

## Entry point. A scene whose root has no type yet (fresh scene) builds nothing.
func instantiate(scene: GyroScene) -> void:
	if runtime == null or scene == null or scene.root == null or scene.root.type == "":
		return
	if runtime.object_system != null and runtime.object_system.pool != null:
		runtime.object_system.pool.ensure_textures()
	_build(scene.root, null, true, true)
	var gh := runtime.host as GyroEventHost
	if gh != null:
		gh.reapply_anchors()

## Recursive builder. [param top_level] marks nodes whose anchor applies
## (root children); [param is_root] marks the scene root itself, which never
## anchors and, when a Control, fills its stage layer.
func _build(data: GyroSceneNode, parent: Node, top_level := false, is_root := false) -> void:
	if data == null or runtime == null:
		return
	var node_name := GyroEventRuntime.sanitize_node_name(data.node_name)
	if node_name == "":
		return
	var node: Node = null
	if NATIVE_TYPES.has(data.type):
		node = _build_native(data, node_name, parent)
	else:
		node = _build_action(data, node_name, parent)
	if node == null:
		return
	node.set_meta("gyro_scene_type", data.type)
	if is_root:
		node.set_meta("gyro_scene_root", true)
		if node is Control:
			(node as Control).set_anchors_preset(Control.PRESET_FULL_RECT)
	_apply_transform(data, node)
	_place(data, node, node_name, top_level or parent == null, is_root)
	runtime.invalidate_node_cache()
	for child in data.children:
		_build(child, node, is_root, false)

## Resolves the anchor and writes the resulting position plus the anchor
## metas used by resize re-pinning. Root and nested nodes stay "free".
func _place(data: GyroSceneNode, node: Node, node_name: String, top_level: bool, is_root := false) -> void:
	var p := data.props
	var base := Vector2(runtime._to_float(p.get("x", 0)), runtime._to_float(p.get("y", 0)))
	var anchor := "free" if is_root else (str(p.get("anchor", "free")) if top_level else "free")
	var pos := runtime.apply_anchor(node, node_name, anchor, base)
	if anchor != "" and anchor != "free":
		node.set_meta("gyro_anchor", anchor)
		node.set_meta("gyro_anchor_offset", base)
	else:
		node.set_meta("gyro_anchor", "")
		node.set_meta("gyro_anchor_offset", Vector2.ZERO)
	if node is Node2D:
		(node as Node2D).position = pos
	elif node is Control:
		(node as Control).position = pos

## Runs the matching create-block, then re-parents the result under the scene
## parent (blocks always spawn on the stage root).
func _build_action(data: GyroSceneNode, node_name: String, parent: Node) -> Node:
	var action_type := str(TYPE_ACTIONS.get(data.type, ""))
	if action_type == "":
		return null
	var action := GyroAction.new()
	action.type = action_type
	action.data = _create_data(data, node_name, action_type)
	runtime.execute_action(action, {})
	var node := runtime._get_target_node(node_name)
	if node == null:
		return null
	if parent != null and node.get_parent() != parent:
		var old := node.get_parent()
		if old != null:
			old.remove_child(node)
		parent.add_child(node)
	_apply_style_props(node, data.props)
	return node

## Native path. A stale node with the same name is replaced first so repeated
## refreshes never accumulate duplicates.
func _build_native(data: GyroSceneNode, node_name: String, parent: Node) -> Node:
	var p := data.props
	var control := GyroNodeSchemas.is_control(data.type)
	var old := runtime._get_target_node(node_name)
	if old != null:
		runtime.object_system.on_object_deleted(node_name)
		if old.get_parent() != null:
			old.get_parent().remove_child(old)
		old.queue_free()
	var root: Node = Control.new() if control else Node2D.new()
	root.name = node_name
	var target_parent := parent
	if target_parent == null:
		target_parent = runtime._get_stage_ui() if control else runtime._get_stage()
	if target_parent == null:
		root.queue_free()
		return null
	target_parent.add_child(root)
	match data.type:
		"polygon": _make_polygon(root as Node2D, p)
		"texture_rect": _make_texture(root as Node2D, p)
		"rich_label": _make_rich(root as Node2D, p)
		"rigid_body", "static_body", "area": _make_body(root as Node2D, data)
		"ray_cast": _make_ray(root as Node2D, p)
		"camera_2d": _make_camera(root as Node2D, p)
		"parallax_background": _make_parallax(node_name, p)
		"progress_bar": _make_progress(root as Control, p)
		"nine_patch": _make_nine(root as Control, p)
		"button": _make_button(root as Control, p)
		"video_player": _make_video(root as Control, p)
		"audio_player": _make_audio(root as Node2D, p)
		"canvas_modulate": _make_modulate(root as Node2D, p)
		"light2d": _make_light(root as Node2D, p)
		"control": _make_control_root(p)
	_apply_style_props(root, p)
	runtime.invalidate_node_cache()
	if runtime.object_system != null:
		runtime.object_system.update_aabb(root)
		runtime.object_system.last_object_name = node_name
	return root

#endregion

#region Native builders: shapes & text

func _make_polygon(root: Node2D, p: Dictionary) -> void:
	var poly := Polygon2D.new()
	var points := PackedVector2Array()
	var raw = p.get("points", [])
	if raw is Array:
		for item in raw:
			if item is Array and (item as Array).size() >= 2:
				points.append(Vector2(runtime._to_float((item as Array)[0]), runtime._to_float((item as Array)[1])))
	# Degenerate polygons would render nothing; fall back to a square.
	if points.size() < 3:
		points = PackedVector2Array([Vector2.ZERO, Vector2(80, 0), Vector2(80, 80), Vector2(0, 80)])
	poly.polygon = points
	poly.color = runtime._parse_color(str(p.get("color", "#ffffff")))
	root.add_child(poly)

## Stretch modes map the texture into the declared w/h box.
func _make_texture(root: Node2D, p: Dictionary) -> void:
	var sp := Sprite2D.new()
	sp.centered = false
	var tex := runtime._load_texture_ref(str(p.get("texture", "")))
	if tex != null:
		sp.texture = tex
	var w := maxf(1.0, runtime._to_float(p.get("w", 100)))
	var h := maxf(1.0, runtime._to_float(p.get("h", 100)))
	var tw := maxf(1.0, tex.get_width() if tex != null else 1.0)
	var th := maxf(1.0, tex.get_height() if tex != null else 1.0)
	match str(p.get("stretch", "scale")):
		"keep_aspect":
			var s := minf(w / tw, h / th)
			sp.scale = Vector2(s, s)
			sp.position = Vector2((w - tw * s) * 0.5, (h - th * s) * 0.5)
		"keep_centered":
			sp.scale = Vector2.ONE
			sp.position = Vector2((w - tw) * 0.5, (h - th) * 0.5)
		_:
			sp.scale = Vector2(w / tw, h / th)
	sp.modulate = runtime._parse_color(str(p.get("color", "#ffffff")))
	root.add_child(sp)

func _make_rich(root: Node2D, p: Dictionary) -> void:
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = runtime._to_bool(p.get("bbcode", true))
	rt.text = str(p.get("text", ""))
	# Rich labels must not swallow touches or scroll on their own.
	rt.scroll_active = false
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w := maxf(1.0, runtime._to_float(p.get("w", 240)))
	var h := maxf(1.0, runtime._to_float(p.get("h", 80)))
	rt.custom_minimum_size = Vector2(w, h)
	rt.size = Vector2(w, h)
	var fs := int(runtime._to_float(p.get("size", 20)))
	if fs > 0:
		rt.add_theme_font_size_override("normal_font_size", fs)
	rt.add_theme_color_override("default_color", runtime._parse_color(str(p.get("color", "#ffffff"))))
	root.add_child(rt)

#endregion

#region Native builders: physics & sensors

## Visual + PhysicsBody pair. Areas render as a translucent editor-only ghost
## so they stay visible while editing but invisible in play.
func _make_body(root: Node2D, data: GyroSceneNode) -> void:
	var p := data.props
	var shape := str(p.get("shape", "rect"))
	var w := maxf(1.0, runtime._to_float(p.get("w", 80)))
	var h := maxf(1.0, runtime._to_float(p.get("h", 80)))
	var color := runtime._parse_color(str(p.get("color", "#ffffff")))
	var sp := Sprite2D.new()
	if shape == "circle":
		sp.texture = runtime.object_system.pool.get_circle_tex()
		sp.centered = true
		sp.scale = Vector2(w / 64.0, h / 64.0)
		root.set_meta("gyro_shape", "circle")
	else:
		sp.texture = runtime.object_system.pool.get_white_tex()
		sp.centered = false
		sp.scale = Vector2(w, h)
		sp.modulate = color
	if data.type == "area":
		sp.modulate.a = 0.35
		sp.visible = _edit_mode()
	root.add_child(sp)
	var ps := runtime.physics_system
	if ps == null:
		return
	var mode := "rigid"
	if data.type == "static_body":
		mode = "static"
	elif data.type == "area":
		mode = "area"
	var body := ps._ensure_physics_body(root, mode)
	if body is RigidBody2D:
		var rb := body as RigidBody2D
		rb.mass = maxf(0.01, runtime._to_float(p.get("mass", 1.0)))
		var mat := PhysicsMaterial.new()
		mat.friction = clampf(runtime._to_float(p.get("friction", 1.0)), 0.0, 1.0)
		mat.bounce = clampf(runtime._to_float(p.get("bounce", 0.0)), 0.0, 1.0)
		rb.physics_material_override = mat
		var gs := runtime._to_float(p.get("gravity_scale", 1.0))
		rb.gravity_scale = gs
		ps._get_state(root.name).gravity = gs * PhysicsSystem.DEFAULT_GRAVITY
		if runtime._to_bool(p.get("freeze", false)):
			rb.freeze = true
			rb.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
	elif body is Area2D:
		(body as Area2D).monitoring = runtime._to_bool(p.get("monitoring", true))

func _make_ray(root: Node2D, p: Dictionary) -> void:
	var ray := RayCast2D.new()
	ray.name = "RayCast"
	ray.target_position = Vector2(runtime._to_float(p.get("target_x", 0)), runtime._to_float(p.get("target_y", 100)))
	ray.enabled = runtime._to_bool(p.get("enabled", true))
	ray.collide_with_bodies = runtime._to_bool(p.get("collide_with_bodies", true))
	ray.collide_with_areas = runtime._to_bool(p.get("collide_with_areas", false))
	root.add_child(ray)

#endregion

#region Native builders: camera & parallax

## Camera settings live in metas; CameraSystem reads them each frame, so a
## scene camera needs no live Camera2D node.
func _make_camera(root: Node2D, p: Dictionary) -> void:
	root.set_meta("gyro_camera", true)
	root.set_meta("gyro_camera_zoom", maxf(0.05, runtime._to_float(p.get("zoom", 1.0))))
	root.set_meta("gyro_camera_smooth", maxf(0.0, runtime._to_float(p.get("smooth", 5.0))))
	root.set_meta("gyro_camera_active", runtime._to_bool(p.get("active", true)))
	root.set_meta("gyro_camera_offset", Vector2(runtime._to_float(p.get("offset_x", 0)), runtime._to_float(p.get("offset_y", 0))))
	var left := runtime._to_float(p.get("limit_left", -10000000))
	var right := runtime._to_float(p.get("limit_right", 10000000))
	var top := runtime._to_float(p.get("limit_top", -10000000))
	var bottom := runtime._to_float(p.get("limit_bottom", 10000000))
	root.set_meta("gyro_camera_limits", Rect2(left, top, right - left, bottom - top))

## Parallax layers are just names + factors consumed by CameraSystem.step.
func _make_parallax(node_name: String, p: Dictionary) -> void:
	if runtime.camera_system == null:
		return
	runtime.camera_system.parallax[node_name] = Vector2(
		clampf(runtime._to_float(p.get("scroll_x", 0.5)), 0.0, 1.0),
		clampf(runtime._to_float(p.get("scroll_y", 0.5)), 0.0, 1.0)
	)

#endregion

#region Native builders: widgets & media

func _make_progress(root: Control, p: Dictionary) -> void:
	var bar := ProgressBar.new()
	bar.min_value = runtime._to_float(p.get("min", 0))
	bar.max_value = runtime._to_float(p.get("max", 100))
	bar.value = runtime._to_float(p.get("value", 50))
	bar.show_percentage = runtime._to_bool(p.get("show_percent", true))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w := maxf(1.0, runtime._to_float(p.get("w", 220)))
	var h := maxf(1.0, runtime._to_float(p.get("h", 24)))
	bar.custom_minimum_size = Vector2(w, h)
	bar.size = Vector2(w, h)
	root.add_child(bar)

func _make_nine(root: Control, p: Dictionary) -> void:
	var panel := NinePatchRect.new()
	var tex := runtime._load_texture_ref(str(p.get("texture", "")))
	if tex != null:
		panel.texture = tex
	panel.patch_margin_left = int(runtime._to_float(p.get("patch_left", 12)))
	panel.patch_margin_top = int(runtime._to_float(p.get("patch_top", 12)))
	panel.patch_margin_right = int(runtime._to_float(p.get("patch_right", 12)))
	panel.patch_margin_bottom = int(runtime._to_float(p.get("patch_bottom", 12)))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w := maxf(1.0, runtime._to_float(p.get("w", 160)))
	var h := maxf(1.0, runtime._to_float(p.get("h", 64)))
	panel.custom_minimum_size = Vector2(w, h)
	panel.size = Vector2(w, h)
	root.add_child(panel)

## Emits widget_changed with value "pressed" so blocks see it like a widget.
func _make_button(root: Control, p: Dictionary) -> void:
	var b := Button.new()
	b.text = str(p.get("text", "Button"))
	var w := maxf(1.0, runtime._to_float(p.get("w", 160)))
	var h := maxf(1.0, runtime._to_float(p.get("h", 48)))
	b.custom_minimum_size = Vector2(w, h)
	b.size = Vector2(w, h)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	var nm := root.name
	var weak: Variant = weakref(b)
	b.pressed.connect(func():
		var bb = weak.get_ref()
		if bb != null:
			runtime.emit_event("widget_changed", {"name": nm, "value": "pressed"})
	)
	root.add_child(b)

## Video/webm+ogv and audio players share the loop/finished contract:
## loop replays silently, otherwise `media_finished` fires with the root name.
func _make_video(root: Control, p: Dictionary) -> void:
	var vp := VideoStreamPlayer.new()
	vp.expand = runtime._to_bool(p.get("expand", true))
	var ref := str(p.get("video", ""))
	if ref != "":
		var resolved := _resolve_asset_path(ref, "video")
		if resolved != "":
			var stream: VideoStream = null
			if ResourceLoader.exists(resolved):
				stream = ResourceLoader.load(resolved) as VideoStream
			elif FileAccess.file_exists(resolved):
				var ext := resolved.get_extension().to_lower()
				if ext == "ogv":
					var th := VideoStreamTheora.new()
					th.file = resolved
					stream = th
				elif ext == "webm" and ClassDB.class_exists("VideoStreamWebM"):
					stream = ClassDB.instantiate("VideoStreamWebM") as VideoStream
					stream.set("file", resolved)
			vp.stream = stream
	var w := maxf(1.0, runtime._to_float(p.get("w", 320)))
	var h := maxf(1.0, runtime._to_float(p.get("h", 180)))
	vp.custom_minimum_size = Vector2(w, h)
	vp.size = Vector2(w, h)
	vp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vol := clampf(runtime._to_float(p.get("volume", 1.0)), 0.0, 1.0)
	vp.volume_db = -80.0 if vol <= 0.0 else linear_to_db(vol)
	var nm := root.name
	var loop := runtime._to_bool(p.get("loop", false))
	root.set_meta("gyro_media_loop", loop)
	vp.finished.connect(func():
		if loop:
			vp.play()
		else:
			runtime.emit_event("media_finished", {"name": nm})
	)
	root.add_child(vp)
	if runtime._to_bool(p.get("autoplay", false)):
		_play_when_in_tree(vp)

func _make_audio(root: Node2D, p: Dictionary) -> void:
	var ap := AudioStreamPlayer.new()
	var ref := str(p.get("sound", ""))
	if ref != "":
		var resolved := _resolve_asset_path(ref, "sound")
		if resolved != "":
			ap.stream = GyroMedia.load_audio(resolved)
	var vol := clampf(runtime._to_float(p.get("volume", 1.0)), 0.0, 1.0)
	ap.volume_db = -80.0 if vol <= 0.0 else linear_to_db(vol)
	var nm := root.name
	var loop := runtime._to_bool(p.get("loop", false))
	root.set_meta("gyro_media_loop", loop)
	ap.finished.connect(func():
		if loop:
			ap.play()
		else:
			runtime.emit_event("media_finished", {"name": nm})
	)
	root.add_child(ap)
	if runtime._to_bool(p.get("autoplay", false)):
		_play_when_in_tree(ap)

## Autoplay must wait for the tree: players cannot start before entering it.
func _play_when_in_tree(player: Node) -> void:
	if player.is_inside_tree():
		player.call("play")
	else:
		player.tree_entered.connect(func(): player.call("play"), CONNECT_ONE_SHOT)

func _make_modulate(root: Node2D, p: Dictionary) -> void:
	var cm := CanvasModulate.new()
	cm.color = runtime._parse_color(str(p.get("color", "#ffffff")))
	root.add_child(cm)

## PointLight2D is skipped in edit mode: lighting is a canvas-level effect and
## would leak over the whole editor UI (clip_contents does not stop it).
func _make_light(root: Node2D, p: Dictionary) -> void:
	if _edit_mode():
		return
	var light := PointLight2D.new()
	light.color = runtime._parse_color(str(p.get("color", "#ffffff")))
	light.energy = maxf(0.0, runtime._to_float(p.get("energy", 1.0)))
	light.mode = Light2D.BLEND_MODE_ADD
	var radius := maxf(8.0, runtime._to_float(p.get("radius", 200)))
	light.texture = _light_texture(radius)
	root.add_child(light)

## Empty Control used when a scene root (or node) is a plain container.
func _make_control_root(_p: Dictionary) -> void:
	pass

## Radial white->transparent mask, cached per 16px radius bucket so editing
## the radius slider does not regenerate a texture every frame.
func _light_texture(radius: float) -> ImageTexture:
	var bucket := int(clampf(round(radius / 16.0) * 16.0, 16.0, 1024.0))
	if _light_tex_cache.has(bucket):
		return _light_tex_cache[bucket] as ImageTexture
	var side := bucket * 2
	var tex := ObjectUtils.make_gradient_texture(side, side, Color(1, 1, 1, 1), Color(1, 1, 1, 0), "radial")
	_light_tex_cache[bucket] = tex
	return tex

func _edit_mode() -> bool:
	var gh := runtime.host as GyroEventHost
	return gh != null and gh.edit_mode

#endregion

#region Style & transform helpers

## Applies `st_*` style overrides to the visual child (or the node itself when
## it is the widget). The pre-check is intentionally loose ("st" prefix) — the
## inner loops do the exact "st_" filtering.
func _apply_style_props(node: Node, p: Dictionary) -> void:
	var has_style := false
	for k in p.keys():
		if str(k).begins_with("st"):
			has_style = true
			break
	if not has_style:
		return
	var visual := ObjectUtils.get_visual(node)
	var target: Node = visual if visual != null else node
	for k in p.keys():
		if str(k).begins_with("st_"):
			ObjectUtils.apply_style_key(target, str(k), p[k])
	if node is Control and node != target:
		for k in p.keys():
			if str(k).begins_with("st_"):
				ObjectUtils.apply_style_key(node, str(k), p[k])

## Resolves an asset reference (name or id) of a given kind to a stored path.
func _resolve_asset_path(ref: String, kind: String) -> String:
	var stored := ref
	var project := runtime._get_project()
	if project != null:
		for v in project.assets:
			var a := v as GyroAsset
			if a != null and a.kind == kind and (a.id == ref or a.asset_name == ref):
				stored = a.path
				break
	return GyroAssetPaths.resolve_asset_path(stored, runtime._project_path())

## Copies scene props into a create-action payload. Line endpoints are stored
## relative in props but absolute for the block, so they are re-based here.
func _create_data(data: GyroSceneNode, node_name: String, action_type: String) -> Dictionary:
	var out := {"name": node_name}
	if action_type == "CreateObject":
		out["type"] = data.type
	for key in CREATE_KEYS.get(action_type, []):
		if data.props.has(key):
			out[key] = data.props[key]
	if action_type == "CreateLine":
		out["x2"] = runtime._to_float(data.props.get("x", 0)) + runtime._to_float(data.props.get("x2", 0))
		out["y2"] = runtime._to_float(data.props.get("y", 0)) + runtime._to_float(data.props.get("y2", 0))
	# Style keys ride along so created widgets get themed on spawn.
	for k in data.props.keys():
		if str(k).begins_with("st_"):
			out[str(k)] = data.props[k]
	return out

## CanvasItem/Node2D presentation props (visible, z, opacity, rotation, scale).
## Scale is stored in percent; scale_x/scale_y allow non-uniform overrides.
func _apply_transform(data: GyroSceneNode, node: Node) -> void:
	var p := data.props
	if node is CanvasItem:
		var ci := node as CanvasItem
		if p.has("visible"):
			ci.visible = runtime._to_bool(p["visible"])
		if p.has("z_index"):
			ci.z_index = int(runtime._to_float(p["z_index"]))
		if p.has("opacity"):
			var c := ci.modulate
			c.a = clampf(runtime._to_float(p["opacity"]), 0.0, 100.0) / 100.0
			ci.modulate = c
	if node is Node2D:
		var n := node as Node2D
		if p.has("rotation"):
			n.rotation = deg_to_rad(runtime._to_float(p["rotation"]))
		if p.has("scale"):
			var s := runtime._to_float(p["scale"]) / 100.0
			n.scale = Vector2(s, s)
		if p.has("scale_x"):
			n.scale.x = runtime._to_float(p["scale_x"]) / 100.0
		if p.has("scale_y"):
			n.scale.y = runtime._to_float(p["scale_y"]) / 100.0
	if runtime.object_system != null:
		runtime.object_system.update_aabb(node)

#endregion
