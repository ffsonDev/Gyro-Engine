## Static helpers shared by the whole object subsystem.
##
## Conventions used across the engine:
## - an object's "visual" is its first CanvasItem child;
## - bounds are reported as {"size", "origin"} in the visual's local space;
## - pivots live in the "gyro_pivot" meta as a 0..1 fraction of the bounds
##   (Controls use the native pivot_offset instead);
## - addressable scene/runtime objects are Node2D roots; visuals, bodies and
##   gizmo nodes are skipped by [method collect_objects].
class_name ObjectUtils
extends RefCounted

#region Visual lookup

## First CanvasItem child is the visual.
## FIXME: after SetBorder + a visual swap the border Line2D can become the
## first CanvasItem and be mistaken for the visual (skipped test P1).
static func get_visual(node: Node) -> Node:
	for child in node.get_children():
		if child is CanvasItem:
			return child
	return null

static func get_label(node: Node) -> Label:
	var v := get_visual(node)
	if v is Label:
		return v as Label
	return null

static func get_sprite(node: Node) -> Sprite2D:
	var v := get_visual(node)
	if v is Sprite2D:
		return v as Sprite2D
	return null

static func get_body(node: Node) -> CollisionObject2D:
	for child in node.get_children():
		if child is CollisionObject2D:
			return child as CollisionObject2D
	return null

static func get_collision_shape(body: Node) -> CollisionShape2D:
	for child in body.get_children():
		if child is CollisionShape2D:
			return child as CollisionShape2D
	return null

#endregion

#region Bounds & geometry

## Axis-aligned bbox of a point set (polygons, line polylines).
static func polygon_rect(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var min_v := poly[0]
	var max_v := poly[0]
	for i in range(1, poly.size()):
		var p: Vector2 = poly[i]
		if p.x < min_v.x: min_v.x = p.x
		if p.y < min_v.y: min_v.y = p.y
		if p.x > max_v.x: max_v.x = p.x
		if p.y > max_v.y: max_v.y = p.y
	return Rect2(min_v, max_v - min_v)

## Local-space bounds of every supported visual type; "origin" is the offset
## from the node origin to the top-left corner of the bounds.
static func get_visual_bounds(visual: Node) -> Dictionary:
	if visual is Sprite2D:
		var sp := visual as Sprite2D
		var size := Vector2.ZERO
		if sp.texture != null:
			size = sp.texture.get_size() * Vector2(absf(sp.scale.x), absf(sp.scale.y))
		var origin := Vector2.ZERO if not sp.centered else -size * 0.5
		return {"size": size, "origin": origin}
	elif visual is AnimatedSprite2D:
		var asp := visual as AnimatedSprite2D
		var size := Vector2.ZERO
		if asp.sprite_frames != null and asp.animation != "" and asp.sprite_frames.has_animation(asp.animation):
			var tex := asp.sprite_frames.get_frame_texture(asp.animation, 0)
			if tex != null:
				size = tex.get_size() * Vector2(absf(asp.scale.x), absf(asp.scale.y))
		var origin := Vector2.ZERO if not asp.centered else -size * 0.5
		return {"size": size, "origin": origin}
	elif visual is Label:
		var lb := visual as Label
		return {"size": lb.size, "origin": Vector2.ZERO}
	elif visual is Polygon2D:
		var pg := visual as Polygon2D
		var rect := polygon_rect(pg.polygon)
		return {"size": rect.size, "origin": rect.position}
	elif visual is Line2D:
		var ln := visual as Line2D
		var rect := polygon_rect(ln.points)
		return {"size": rect.size, "origin": rect.position}
	elif visual is Light2D:
		var lt := visual as Light2D
		var ls := Vector2.ZERO
		if lt.texture != null:
			ls = lt.texture.get_size() * lt.scale
		return {"size": ls, "origin": -ls * 0.5}
	elif visual is Control:
		return {"size": (visual as Control).size, "origin": Vector2.ZERO}
	return {"size": Vector2.ZERO, "origin": Vector2.ZERO}

#endregion

#region Procedural shapes & textures

## Rounded rectangle as a polygon: 6 tessellation steps per corner arc.
static func make_rounded_rect(w: float, h: float, r: int) -> PackedVector2Array:
	r = mini(r, int(minf(w, h) / 2.0))
	if r <= 0:
		return PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)])
	var points := PackedVector2Array()
	const CORNER_STEPS := 6
	var steps := CORNER_STEPS
	var corners := [
		Vector2(r, r), Vector2(w - r, r),
		Vector2(w - r, h - r), Vector2(r, h - r)
	]
	var start_angles := [PI, 1.5 * PI, 0.0, PI * 0.5]
	for ci in 4:
		var center: Vector2 = corners[ci]
		var sa: float = start_angles[ci]
		for i in steps + 1:
			var a: float = sa + PI * 0.5 * float(i) / float(steps)
			points.append(center + Vector2(cos(a), sin(a)) * r)
	return points

## Closed polyline ring used as a circle outline.
static func make_circle_border(r: float, color: Color, width: float) -> Line2D:
	var line := Line2D.new()
	line.width = width
	line.default_color = color
	const BORDER_STEPS := 48
	var steps := BORDER_STEPS
	for i in steps + 1:
		var a := TAU * float(i) / float(steps)
		line.add_point(Vector2(cos(a) * r, sin(a) * r))
	return line

## Pixel-wise two-color gradient baked into a texture (linear/vertical/radial).
static func make_gradient_texture(w: int, h: int, c1: Color, c2: Color, mode: String) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	if mode == "radial":
		var center := Vector2(w * 0.5, h * 0.5)
		var max_r := maxf(1.0, minf(w, h) * 0.5)
		for y in h:
			for x in w:
				var t := clampf(Vector2(x + 0.5, y + 0.5).distance_to(center) / max_r, 0.0, 1.0)
				img.set_pixel(x, y, c1.lerp(c2, t))
	elif mode == "vertical":
		for y in h:
			var t := float(y) / maxf(1.0, float(h - 1))
			img.fill_rect(Rect2(0, y, w, 1), c1.lerp(c2, t))
	else:
		for x in w:
			var t := float(x) / maxf(1.0, float(w - 1))
			img.fill_rect(Rect2(x, 0, 1, h), c1.lerp(c2, t))
	return ImageTexture.create_from_image(img)

#endregion

#region Pivot

static func get_pivot(node: Node) -> Vector2:
	if node == null:
		return Vector2.ZERO
	if node is Control:
		return (node as Control).pivot_offset
	var fraction: Vector2 = Vector2(0.5, 0.5)
	if node.has_meta("gyro_pivot"):
		fraction = node.get_meta("gyro_pivot")
	var visual := get_visual(node)
	if visual == null:
		return Vector2.ZERO
	var bounds: Dictionary = get_visual_bounds(visual)
	var size: Vector2 = bounds.get("size", Vector2.ZERO)
	var origin: Vector2 = bounds.get("origin", Vector2.ZERO)
	return origin + Vector2(size.x * fraction.x, size.y * fraction.y)

## Stores the pivot as a bounds fraction so it survives resizes.
static func set_pivot(node: Node, value: Vector2) -> void:
	if node == null:
		return
	if node is Control:
		(node as Control).pivot_offset = value
		return
	var visual := get_visual(node)
	if visual == null:
		return
	var bounds: Dictionary = get_visual_bounds(visual)
	var size: Vector2 = bounds.get("size", Vector2.ZERO)
	var origin: Vector2 = bounds.get("origin", Vector2.ZERO)
	var f := Vector2.ZERO
	if size.x > 0.0:
		f.x = (value.x - origin.x) / size.x
	if size.y > 0.0:
		f.y = (value.y - origin.y) / size.y
	node.set_meta("gyro_pivot", f)

#endregion

#region Style application

## One StyleBoxFlat per control, stored in meta and shared across all button
## states, so st_bg/st_border/st_radius edits stay cheap and consistent.
static func style_box_for(c: Control) -> StyleBoxFlat:
	if c.has_meta("gyro_st_box"):
		var old := c.get_meta("gyro_st_box") as StyleBoxFlat
		if old != null:
			return old
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(0)
	c.set_meta("gyro_st_box", sb)
	for state in ["normal", "hover", "pressed", "focus", "read_only", "disabled"]:
		c.add_theme_stylebox_override(state, sb)
	return sb

static func _as_color(value: Variant) -> Color:
	if value is Color:
		return value
	var s := str(value)
	return Color(s) if s.begins_with("#") else Color.WHITE

static func _as_float(value: Variant) -> float:
	if value is float or value is int:
		return float(value)
	return str(value).to_float()

## Single applier for the `st_*` keys; used both at instantiation time
## (SceneInstantiator) and at runtime by SetNodeStyle.
static func apply_style_key(visual: Node, key: String, value: Variant) -> void:
	if visual == null or not is_instance_valid(visual):
		return
	match key:
		"st_font_size":
			var fs := int(_as_float(value))
			if visual is RichTextLabel:
				(visual as RichTextLabel).add_theme_font_size_override("normal_font_size", fs)
			elif visual is Label:
				(visual as Label).add_theme_font_size_override("font_size", fs)
			elif visual is LineEdit or visual is TextEdit or visual is Button:
				visual.add_theme_font_size_override("font_size", fs)
		"st_font_color":
			var c := _as_color(value)
			if visual is RichTextLabel:
				(visual as RichTextLabel).add_theme_color_override("default_color", c)
			elif visual is Label or visual is LineEdit or visual is TextEdit or visual is Button:
				visual.add_theme_color_override("font_color", c)
		"st_align":
			var a := str(value).to_lower()
			var h := 1 if a == "center" else (2 if a == "right" else 0)
			if visual is Label:
				(visual as Label).horizontal_alignment = h
			elif visual is LineEdit or visual is TextEdit or visual is Button:
				visual.alignment = h
		"st_placeholder":
			if visual is LineEdit or visual is TextEdit:
				visual.placeholder_text = str(value)
		"st_bg":
			if visual is Control:
				style_box_for(visual as Control).bg_color = _as_color(value)
		"st_border":
			if visual is Control:
				var sb := style_box_for(visual as Control)
				sb.border_color = _as_color(value)
				sb.set_border_width_all(1)
		"st_radius":
			if visual is Control:
				style_box_for(visual as Control).set_corner_radius_all(int(_as_float(value)))
		"st_accent":
			var ac := _as_color(value)
			if visual is ProgressBar:
				var fill := StyleBoxFlat.new()
				fill.bg_color = ac
				fill.set_corner_radius_all(999)
				(visual as ProgressBar).add_theme_stylebox_override("fill", fill)
			else:
				# Sliders/toggles have no accent theme color: tint as a whole.
				visual.modulate = ac

#endregion

#region Scene object walk

## Visuals and service nodes are not addressable objects; everything else
## Node2D-shaped under the stage is (scene roots, groups, runtime objects).
static func is_visual_node(c: Node) -> bool:
	return c is Sprite2D or c is AnimatedSprite2D or c is Label or c is Polygon2D \
		or c is Line2D or c is Control or c is Light2D or c is RayCast2D \
		or c is Camera2D or c is CollisionShape2D or c is GPUParticles2D \
		or c is CanvasModulate or c is AudioStreamPlayer

static func collect_objects(stage: Node) -> Array:
	var out: Array = []
	if stage != null:
		_collect_objects(stage, out)
	return out

static func _collect_objects(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is Node2D and str(c.name) != "PhysicsBody" and not is_visual_node(c):
			out.append(c)
			_collect_objects(c, out)

#endregion
