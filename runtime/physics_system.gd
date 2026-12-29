## Physics wrapper for Gyro objects.
##
## Every object root may own a child node named "PhysicsBody"
## (RigidBody2D / Area2D / plain Node2D when physics is off). A rigid body
## never leaves its own origin: [method step] copies the body's local
## integration delta into the root transform each frame, so naming, AABBs,
## tweens and anchors keep working on the root while Godot integrates the
## body locally.
##
## Contacts are tracked per pair of object names and surfaced as the
## `collide` / `collide_end` events.
class_name PhysicsSystem
extends GyroSystem

## Meta key marking a node as an addressable Gyro object (body -> root name).
const META_OBJECT_NAME := "gyro_object_name"
## Meta key storing the collision shape hint ("circle" -> CircleShape2D).
const META_SHAPE := "gyro_shape"
const DEFAULT_GRAVITY := 980.0

## Per-object memory: velocity, gravity, solid/sensor flags.
var physics_states := {}
var physics_paused := false
var global_gravity := 0.0
## node name -> draggable flag (SetDraggable).
var draggable := {}
var _grab_node: Node = null
var _grab_offset := Vector2.ZERO
## Pairs touching as of the previous step.
var _contacts := {}
## Pairs reported by contact signals since the previous step.
var _contacts_now := {}
## `collide` payloads waiting to be emitted on the next step.
var _pending_collide_events: Array = []

#region Step & body sync

func step(delta: float) -> void:
	if host == null:
		return
	_sync_bodies()
	if physics_paused:
		_contacts_now.clear()
		_pending_collide_events.clear()
		return
	# FIXME: contact signals are edge-triggered, so an ongoing touch is not
	# re-reported into _contacts_now; collide_end therefore fires one step
	# after collide even while the bodies still overlap. Needs a persistent
	# overlap query instead of signal-only bookkeeping.
	for key in _contacts.keys():
		if not _contacts_now.has(key):
			runtime.emit_event("collide_end", _contacts[key])
	for event_payload in _pending_collide_events:
		runtime.emit_event("collide", event_payload)
	_pending_collide_events.clear()
	_contacts = _contacts_now.duplicate()
	_contacts_now = {}

func setup() -> void:
	var gh := runtime.host as GyroEventHost if runtime != null else null
	if gh != null and gh.project != null and gh.project.settings != null:
		global_gravity = gh.project.settings.default_gravity

## Copies each unfrozen body's local delta into its root transform, then
## resets the body back to the origin (the body acts as a delta accumulator).
func _sync_bodies() -> void:
	var stage := runtime._get_stage()
	if stage == null:
		return
	for child_value in ObjectUtils.collect_objects(stage):
		var root := child_value as Node2D
		if root == null:
			continue
		var body := root.get_node_or_null(NodePath("PhysicsBody")) as RigidBody2D
		if body == null or body.freeze:
			continue
		if body.position == Vector2.ZERO and body.rotation == 0.0:
			continue
		var delta := root.global_transform.basis_xform(body.position)
		if delta != Vector2.ZERO:
			root.global_position += delta
		if body.rotation != 0.0:
			root.global_rotation += body.rotation
		body.position = Vector2.ZERO
		body.rotation = 0.0
		if runtime.object_system != null:
			runtime.object_system.update_aabb(root)

## Freezes/unfreezes every body and mutes area monitoring at once.
func set_paused(on: bool) -> void:
	if physics_paused == on:
		return
	physics_paused = on
	var stage := runtime._get_stage()
	if stage != null:
		_apply_pause_recursive(stage, on)
	_contacts.clear()
	_contacts_now.clear()
	_pending_collide_events.clear()

func _apply_pause_recursive(node: Node, on: bool) -> void:
	for child in node.get_children():
		if child is RigidBody2D:
			var rb := child as RigidBody2D
			rb.freeze = on
			if on:
				rb.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
		elif child is Area2D:
			var area := child as Area2D
			area.monitoring = not on
			area.monitorable = not on
		_apply_pause_recursive(child, on)

#endregion

#region Body lifecycle

## Returns (creating or converting as needed) the PhysicsBody child of
## [param root] in the requested mode: rigid / static / area / none.
## Mode switches rebuild the body but preserve its children (shapes).
func _ensure_physics_body(root: Node2D, mode: String) -> Node:
	var is_sensor := (mode == "area")
	var body := root.get_node_or_null(NodePath("PhysicsBody"))
	if body != null:
		var is_rigid_or_static := (body is RigidBody2D)
		var is_area := (body is Area2D)
		if (not is_sensor and is_rigid_or_static) or (is_sensor and is_area):
			if body is RigidBody2D:
				var rb := body as RigidBody2D
				rb.freeze = (mode == "static" or physics_paused)
				if rb.freeze:
					rb.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
				else:
					rb.gravity_scale = float(_get_state(root.name).gravity) / DEFAULT_GRAVITY
				rb.contact_monitor = true
				rb.max_contacts_reported = 8
				rb.can_sleep = false
			elif body is Area2D:
				var area := body as Area2D
				area.monitoring = not physics_paused
				area.monitorable = true
			_update_shape_only(body, root)
			return body
	var current_mode := "none"
	if body is RigidBody2D: current_mode = "rigid"
	elif body is StaticBody2D: current_mode = "static"
	elif body is Area2D: current_mode = "area"
	elif body is Node2D: current_mode = "none"
	if current_mode == mode:
		return body
	var children: Array = []
	if body != null:
		for child in body.get_children():
			children.append(child)
		_disconnect_signals(body, root.name)
		for child in body.get_children():
			body.remove_child(child)
		root.remove_child(body)
		body.queue_free()
	var new_body: Node
	match mode:
		"rigid", "static":
			var rb := RigidBody2D.new()
			rb.gravity_scale = float(_get_state(root.name).gravity) / DEFAULT_GRAVITY
			rb.contact_monitor = true
			rb.max_contacts_reported = 8
			rb.can_sleep = false
			rb.freeze = (mode == "static" or physics_paused)
			if rb.freeze:
				rb.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
			new_body = rb
		"area":
			var area := Area2D.new()
			area.monitoring = not physics_paused
			area.monitorable = true
			new_body = area
		_:
			# "none": keep the placeholder node so mode switches stay cheap.
			new_body = Node2D.new()
	new_body.name = "PhysicsBody"
	new_body.position = Vector2.ZERO
	new_body.set_meta(META_OBJECT_NAME, root.name)
	root.add_child(new_body)
	for child in children:
		if child is CollisionShape2D and mode == "none":
			child.queue_free()
		else:
			new_body.add_child(child)
	if mode != "none":
		var has_shape := false
		for child in new_body.get_children():
			if child is CollisionShape2D:
				has_shape = true
				break
		if not has_shape:
			var shape := _create_collision_shape(root)
			if shape != null:
				new_body.add_child(shape)
	if new_body is RigidBody2D:
		(new_body as RigidBody2D).body_entered.connect(_on_body_entered.bind(root.name, root.get_instance_id()))
		(new_body as RigidBody2D).body_exited.connect(_on_body_exited.bind(root.name))
	if new_body is Area2D:
		(new_body as Area2D).body_entered.connect(_on_body_entered.bind(root.name, root.get_instance_id()))
		(new_body as Area2D).body_exited.connect(_on_body_exited.bind(root.name))
		(new_body as Area2D).area_entered.connect(_on_area_entered.bind(root.name, root.get_instance_id()))
		(new_body as Area2D).area_exited.connect(_on_area_exited.bind(root.name))
	return new_body

func _update_shape_only(body: Node, root: Node2D) -> void:
	var old_shape: CollisionShape2D = null
	for child in body.get_children():
		if child is CollisionShape2D:
			old_shape = child
			break
	if old_shape != null:
		body.remove_child(old_shape)
		old_shape.queue_free()
	var new_shape := _create_collision_shape(root)
	if new_shape != null:
		body.add_child(new_shape)

## Derives a collision shape from the object's visual child:
## circle meta -> CircleShape2D, Line2D -> capsule, Polygon2D -> convex hull,
## anything else -> rectangle of the visual bounds.
func _create_collision_shape(root: Node2D) -> CollisionShape2D:
	var visual: Node = null
	for child in root.get_children():
		if child is CanvasItem:
			visual = child
			break
	if visual == null:
		return null
	var shape_node := CollisionShape2D.new()
	var bounds: Dictionary = runtime.object_system.get_visual_bounds(visual)
	var size: Vector2 = bounds.get("size", Vector2.ZERO)
	var origin: Vector2 = bounds.get("origin", Vector2.ZERO)
	if size.x <= 0.0 or size.y <= 0.0:
		return null
	var visual_center: Vector2 = origin + size * 0.5
	var is_circle: bool = root.has_meta(META_SHAPE) and str(root.get_meta(META_SHAPE)) == "circle"
	if is_circle:
		var circle := CircleShape2D.new()
		circle.radius = maxf(1.0, minf(size.x, size.y)) * 0.5
		shape_node.shape = circle
		shape_node.position = visual_center
		return shape_node
	if visual is Line2D:
		var ln := visual as Line2D
		var points: PackedVector2Array = ln.points
		if points.size() >= 2:
			var p1: Vector2 = points[0]
			var p2: Vector2 = points[1]
			var length: float = p1.distance_to(p2)
			var center: Vector2 = (p1 + p2) * 0.5
			shape_node.position = center
			shape_node.rotation = (p2 - p1).angle()
			var cap := CapsuleShape2D.new()
			cap.height = length
			cap.radius = ln.width * 0.5
			shape_node.shape = cap
			return shape_node
	if visual is Polygon2D:
		var pg := visual as Polygon2D
		if pg.polygon.size() >= 3:
			var hull := Geometry2D.convex_hull(pg.polygon)
			if hull.size() >= 3:
				var convex := ConvexPolygonShape2D.new()
				convex.points = hull
				shape_node.shape = convex
				shape_node.position = Vector2.ZERO
				return shape_node
	var rect := RectangleShape2D.new()
	rect.size = size
	shape_node.shape = rect
	shape_node.position = visual_center
	return shape_node

## Disconnects only this system's handlers (matched by method name), so
## rebuilt bodies never double-report contacts.
func _disconnect_signals(body: Node, _object_name: String) -> void:
	if body is RigidBody2D:
		var rb := body as RigidBody2D
		for connection in rb.body_entered.get_connections():
			var callable: Callable = connection.get("callable")
			if callable.is_valid() and callable.get_object() == self and callable.get_method() == "_on_body_entered":
				rb.body_entered.disconnect(callable)
		for connection in rb.body_exited.get_connections():
			var callable: Callable = connection.get("callable")
			if callable.is_valid() and callable.get_object() == self and callable.get_method() == "_on_body_exited":
				rb.body_exited.disconnect(callable)
	elif body is Area2D:
		var area := body as Area2D
		for connection in area.body_entered.get_connections():
			var callable: Callable = connection.get("callable")
			if callable.is_valid() and callable.get_object() == self and callable.get_method() == "_on_body_entered":
				area.body_entered.disconnect(callable)
		for connection in area.body_exited.get_connections():
			var callable: Callable = connection.get("callable")
			if callable.is_valid() and callable.get_object() == self and callable.get_method() == "_on_body_exited":
				area.body_exited.disconnect(callable)
		for connection in area.area_entered.get_connections():
			var callable: Callable = connection.get("callable")
			if callable.is_valid() and callable.get_object() == self and callable.get_method() == "_on_area_entered":
				area.area_entered.disconnect(callable)
		for connection in area.area_exited.get_connections():
			var callable: Callable = connection.get("callable")
			if callable.is_valid() and callable.get_object() == self and callable.get_method() == "_on_area_exited":
				area.area_exited.disconnect(callable)

func _remove_physics_body(root: Node2D) -> void:
	var body := root.get_node_or_null(NodePath("PhysicsBody"))
	if body == null: return
	_disconnect_signals(body, root.name)
	root.remove_child(body)
	body.queue_free()

#endregion

#region Contact events

func _on_body_entered(other_body: Node, self_name: String, _self_id: int) -> void:
	var other_name := _get_object_name(other_body)
	if other_name == "" or other_name == self_name:
		return
	var key := _contact_key_by_name(self_name, other_name)
	var payload := {"a": self_name, "b": other_name}
	_contacts_now[key] = payload
	if not _contacts.has(key):
		_pending_collide_events.append(payload)

func _on_body_exited(other_body: Node, self_name: String) -> void:
	var other_name := _get_object_name(other_body)
	if other_name == "" or other_name == self_name:
		return
	var key := _contact_key_by_name(self_name, other_name)
	_contacts_now.erase(key)

func _on_area_entered(other_area: Node, self_name: String, _self_id: int) -> void:
	var other_name := _get_object_name(other_area)
	if other_name == "" or other_name == self_name:
		return
	var key := _contact_key_by_name(self_name, other_name)
	var payload := {"a": self_name, "b": other_name}
	_contacts_now[key] = payload
	if not _contacts.has(key):
		_pending_collide_events.append(payload)

func _on_area_exited(other_area: Node, self_name: String) -> void:
	var other_name := _get_object_name(other_area)
	if other_name == "" or other_name == self_name:
		return
	var key := _contact_key_by_name(self_name, other_name)
	_contacts_now.erase(key)

## Resolves the Gyro object name for a physics body by walking up to the
## node carrying [constant META_OBJECT_NAME]; direct stage children are
## registered on first sight.
func _get_object_name(node: Node) -> String:
	var current := node
	while current != null:
		if current.has_meta(META_OBJECT_NAME):
			return str(current.get_meta(META_OBJECT_NAME))
		if current is Node2D and current.get_parent() == runtime._get_stage():
			current.set_meta(META_OBJECT_NAME, current.name)
			return current.name
		current = current.get_parent()
	return ""

## Order-independent pair key so a|b and b|a collapse into one contact.
func _contact_key_by_name(a: String, b: String) -> String:
	if a < b:
		return a + "|" + b
	return b + "|" + a

#endregion

#region Grab (drag & drop)

## Picks the topmost draggable object under a design-space point and freezes
## its body (kinematic) for the duration of the drag.
func try_grab(design_pos: Vector2) -> bool:
	var stage := runtime._get_stage()
	if stage == null: return false
	var gh := runtime.host as GyroEventHost
	var scene_pos := design_pos + (gh.stage_shift() if gh != null else Vector2.ZERO)
	for child_value in ObjectUtils.collect_objects(stage):
		var root := child_value as Node2D
		if root == null or not root.visible: continue
		if not draggable.get(root.name, false): continue
		var aabb := runtime.object_system.get_aabb(root)
		if aabb.has_point(scene_pos):
			_grab_node = root
			_grab_offset = design_pos - root.position
			var body := root.get_node_or_null(NodePath("PhysicsBody"))
			if body is RigidBody2D:
				var rb := body as RigidBody2D
				rb.freeze = true
				rb.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
				rb.linear_velocity = Vector2.ZERO
				rb.angular_velocity = 0.0
			return true
	return false

func move_grab(pos: Vector2) -> void:
	if _grab_node != null and is_instance_valid(_grab_node):
		_grab_node.position = pos - _grab_offset

## Unfreezes the body and zeroes its velocity so drops never "throw".
func release_grab() -> void:
	if _grab_node != null and is_instance_valid(_grab_node) and _grab_node is Node2D:
		var body := (_grab_node as Node2D).get_node_or_null(NodePath("PhysicsBody"))
		if body is RigidBody2D and not physics_paused:
			var rb := body as RigidBody2D
			rb.freeze = false
			rb.linear_velocity = Vector2.ZERO
			rb.angular_velocity = 0.0
	_grab_node = null

func on_object_deleted(object_name: String) -> void:
	physics_states.erase(object_name)
	draggable.erase(object_name)
	if _grab_node != null and is_instance_valid(_grab_node) and _grab_node.name == object_name:
		_grab_node = null

func update_collision_shape(root: Node2D) -> void:
	var body := root.get_node_or_null(NodePath("PhysicsBody"))
	if body == null: return
	if not (body is CollisionObject2D): return
	var old_shape: CollisionShape2D = null
	for child in body.get_children():
		if child is CollisionShape2D:
			old_shape = child
			break
	if old_shape != null:
		body.remove_child(old_shape)
		old_shape.queue_free()
	var new_shape := _create_collision_shape(root)
	if new_shape != null:
		body.add_child(new_shape)

#endregion

#region Actions & state

func execute(action: GyroAction, payload: Dictionary) -> void:
	match action.type:
		"SetVelocity":
			var object_name := runtime._name_from_value(runtime._resolve_value(action.data.get("node", ""), payload))
			if object_name == "": return
			var root := runtime._get_target_node(object_name) as Node2D
			if root == null: return
			var body := _ensure_physics_body(root, "rigid") as RigidBody2D
			if body == null: return
			var velocity := body.linear_velocity
			var x_value: Variant = action.data.get("x", null)
			var y_value: Variant = action.data.get("y", null)
			if x_value != null: velocity.x = runtime._to_float(runtime._resolve_value(x_value, payload))
			if y_value != null: velocity.y = runtime._to_float(runtime._resolve_value(y_value, payload))
			body.linear_velocity = velocity
			var state := _get_state(object_name)
			state.velocity = velocity
		"AddVelocity":
			var object_name := runtime._name_from_value(runtime._resolve_value(action.data.get("node", ""), payload))
			if object_name == "": return
			var root := runtime._get_target_node(object_name) as Node2D
			if root == null: return
			var body := _ensure_physics_body(root, "rigid") as RigidBody2D
			if body == null: return
			var velocity := body.linear_velocity
			var x_value: Variant = action.data.get("x", null)
			var y_value: Variant = action.data.get("y", null)
			if x_value != null: velocity.x += runtime._to_float(runtime._resolve_value(x_value, payload))
			if y_value != null: velocity.y += runtime._to_float(runtime._resolve_value(y_value, payload))
			body.linear_velocity = velocity
			var state := _get_state(object_name)
			state.velocity = velocity
		"SetGravity":
			var object_name := runtime._name_from_value(runtime._resolve_value(action.data.get("node", ""), payload))
			if object_name == "": return
			var root := runtime._get_target_node(object_name) as Node2D
			if root == null: return
			var gravity := runtime._to_float(runtime._resolve_value(action.data.get("value", 0.0), payload))
			var state := _get_state(object_name)
			state.gravity = gravity
			var body := _ensure_physics_body(root, "rigid") as RigidBody2D
			if body == null: return
			body.freeze = false
			body.gravity_scale = gravity / DEFAULT_GRAVITY
		"SetSolid":
			var object_name := runtime._name_from_value(runtime._resolve_value(action.data.get("node", ""), payload))
			if object_name == "": return
			var root := runtime._get_target_node(object_name) as Node2D
			if root == null: return
			var solid := runtime._to_bool(runtime._resolve_value(action.data.get("on", true), payload))
			if solid: _ensure_physics_body(root, "static")
			else: _remove_physics_body(root)
		"SetSensor":
			var object_name := runtime._name_from_value(runtime._resolve_value(action.data.get("node", ""), payload))
			if object_name == "": return
			var root := runtime._get_target_node(object_name) as Node2D
			if root == null: return
			var sensor := runtime._to_bool(runtime._resolve_value(action.data.get("on", true), payload))
			if sensor: _ensure_physics_body(root, "area")
			else: _remove_physics_body(root)
		"SetDraggable":
			var object_name := runtime._name_from_value(runtime._resolve_value(action.data.get("node", ""), payload))
			draggable[object_name] = runtime._to_bool(runtime._resolve_value(action.data.get("on", true), payload))
		"SetPhysicsPaused":
			set_paused(runtime._to_bool(runtime._resolve_value(action.data.get("on", true), payload)))
		"SetGlobalGravity":
			global_gravity = runtime._to_float(runtime._resolve_value(action.data.get("value", 0), payload))
			for key in physics_states.keys():
				var root := runtime._get_target_node(str(key)) as Node2D
				if root != null:
					var body := root.get_node_or_null(NodePath("PhysicsBody")) as RigidBody2D
					if body != null:
						body.gravity_scale = global_gravity / DEFAULT_GRAVITY
				physics_states[key].gravity = global_gravity

## Lazily creates the per-object state bucket with current global defaults.
func _get_state(object_name: String) -> Dictionary:
	if not physics_states.has(object_name):
		physics_states[object_name] = {
			"velocity": Vector2.ZERO,
			"gravity": global_gravity,
			"solid": false,
			"sensor": false
		}
	return physics_states[object_name]

#endregion
