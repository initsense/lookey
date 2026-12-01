class_name PlayerGrab
extends Node
## Picks up the grabbable object under the crosshair, carries it, and throws or drops it.

## Margin (meters) added when checking whether a released object has cleared the player capsule.
const PLAYER_CLEAR_MARGIN: float = 0.02

## How far the crosshair looks for something to pick up, in meters.
@export var reach: float = 4.0
## Distance in front of the camera where a newly picked-up object is held, in meters.
@export var hold_distance: float = 2.0
## Closest the mouse wheel can bring a held object, in meters.
@export var min_hold_distance: float = 1.0
## Farthest the mouse wheel can push a held object, in meters.
@export var max_hold_distance: float = 3.5
## How far one mouse-wheel notch moves a held object, in meters.
@export var distance_step: float = 0.25
## Extra speed added along the view when a held object is thrown, in meters per second.
@export var throw_speed: float = 8.0
## How fast the mouse turns a held object, in radians per pixel.
@export var rotate_speed: float = 0.01
## Physics layers the crosshair searches. The body does not use these layers.
@export_flags_3d_physics var grab_mask: int = 8

var _held: Grabbable = null
var _held_body: RigidBody3D = null
var _ignored_bodies: Array[RigidBody3D] = []
var _pending_release_bodies: Array[RigidBody3D] = []
var _player: CharacterBody3D = null
var _collision_capsule: CollisionShape3D = null
var _floor_ray: RayCast3D = null
var _cam_holder: SpringArm3D = null
var _ragdoll_bones: Array[PhysicalBone3D] = []
var _player_refs_cached: bool = false

var _wanted_basis: Basis = Basis.IDENTITY
var _last_camera_yaw: float = 0.0
var _has_saved_hold_distance: bool = false
var _saved_hold_distance: float = 2.0
var _throw_latched: bool = false
var _queued_interact: bool = false
var _queued_throw: bool = false
var _queued_nearer: bool = false
var _queued_farther: bool = false
var _interact_was_down: bool = false
var _throw_was_down: bool = false
var _nearer_was_down: bool = false
var _farther_was_down: bool = false
var _interact_used: bool = false
var _throw_used: bool = false
var _nearer_used: bool = false
var _farther_used: bool = false


func _ready() -> void:
	# After the object's own physics, so a game can switch the volume off in the same frame.
	process_physics_priority = 10
	if editor_description.is_empty():
		editor_description = (
			"Picks up the object under the crosshair. E or the left mouse button lifts it, "
			+ "the wheel sets how far away it sits, T and the mouse turn it, and a left click throws it."
		)
	_ensure_player_refs()


func _exit_tree() -> void:
	_held = null
	_held_body = null
	var remaining: Array[RigidBody3D] = _ignored_bodies.duplicate()
	for body: RigidBody3D in remaining:
		_restore_body_on_player(body)
	_ignored_bodies.clear()
	_pending_release_bodies.clear()


## True while an object is being carried.
func is_holding() -> bool:
	return _held != null and is_instance_valid(_held)


## True while an object is held and allows at least one rotation direction.
func can_rotate_held() -> bool:
	return is_holding() and _held.can_rotate()


## The body currently carried, or null.
func held_body() -> RigidBody3D:
	if not is_holding():
		return null
	return _held.get_body()


## True while player collisions and probes are currently ignoring this body.
func is_ignoring_body(body: RigidBody3D) -> bool:
	return body != null and _ignored_bodies.has(body)


## Physics RIDs of bodies currently ignored by the player (held or still clearing overlap after release).
func excluded_probe_rids() -> Array[RID]:
	var rids: Array[RID] = []
	for body: RigidBody3D in _ignored_bodies:
		if body != null and is_instance_valid(body):
			var rid: RID = body.get_rid()
			if rid.is_valid():
				rids.append(rid)
	return rids


## The grabbable volume the crosshair is pointing at, or null.
func target_under_crosshair() -> Grabbable:
	var camera := _camera()
	if camera == null or grab_mask == 0:
		return null
	var space := camera.get_world_3d().direct_space_state
	if space == null:
		return null
	var from: Vector3 = camera.global_position
	var ray_length: float = maxf(reach, _max_reach_override())
	var to: Vector3 = from + (-camera.global_basis.z) * ray_length
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = grab_mask
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return null
	var grabbable := Grabbable.from_collider(hit.get("collider"))
	if grabbable == null or not grabbable.can_be_grabbed():
		return null
	var allowed_reach: float = grabbable.reach_override if grabbable.reach_override > 0.0 else reach
	var hit_position: Vector3 = hit.get("position", to) as Vector3
	if from.distance_to(hit_position) > allowed_reach + 0.001:
		return null
	return grabbable


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		_queued_interact = true
	if event.is_action_pressed("throw"):
		_queued_throw = true
	if event.is_action_pressed("hold_nearer"):
		_queued_nearer = true
	if event.is_action_pressed("hold_farther"):
		_queued_farther = true
	if not can_rotate_held():
		return
	if not (event is InputEventMouseMotion):
		return
	if not _action_down("rotate_held"):
		return
	apply_mouse_look((event as InputEventMouseMotion).relative)
	get_viewport().set_input_as_handled()


## Turns the held object according to its rotation settings.
func apply_mouse_look(relative: Vector2) -> void:
	if not can_rotate_held():
		return
	var camera := _camera()
	if camera == null:
		return
	_wanted_basis = _held.compute_rotated_basis(_wanted_basis, relative, camera.global_basis, rotate_speed)


func _physics_process(delta: float) -> void:
	_update_pending_release_bodies()
	if _held != null and not is_instance_valid(_held):
		_held = null
		if _has_saved_hold_distance:
			hold_distance = _saved_hold_distance
			_has_saved_hold_distance = false
		if _held_body != null:
			var orphaned := _held_body
			_held_body = null
			_finalize_released_body(orphaned)

	var throw_press := _rising("throw", _queued_throw, _throw_was_down, _throw_used)
	_queued_throw = false
	_throw_was_down = throw_press.down
	_throw_used = throw_press.used
	var interact_press := _rising("interact", _queued_interact, _interact_was_down, _interact_used)
	_queued_interact = false
	_interact_was_down = interact_press.down
	_interact_used = interact_press.used
	var nearer_press := _rising("hold_nearer", _queued_nearer, _nearer_was_down, _nearer_used)
	_queued_nearer = false
	_nearer_was_down = nearer_press.down
	_nearer_used = nearer_press.used
	var farther_press := _rising("hold_farther", _queued_farther, _farther_was_down, _farther_used)
	_queued_farther = false
	_farther_was_down = farther_press.down
	_farther_used = farther_press.used

	var released_this_frame := false
	if is_holding():
		_sync_held_body_exception()
		if not _held.can_be_grabbed():
			_drop(Vector3.ZERO)
			released_this_frame = true
		elif throw_press.fired:
			if _held.can_be_thrown():
				var extra := Vector3.ZERO
				var camera := _camera()
				if camera:
					extra = -camera.global_basis.z * (throw_speed * maxf(_held.throw_speed_multiplier, 0.0))
				_drop(extra)
				released_this_frame = true
			_throw_latched = true
		elif interact_press.fired:
			_drop(Vector3.ZERO)
			released_this_frame = true
		else:
			_apply_wheel(nearer_press.fired, farther_press.fired)
			_apply_player_yaw_follow()
			var final_basis := _wanted_basis
			if _held.can_rotate() or _held.follow_player_yaw:
				final_basis = _held.apply_rotation_snap(_wanted_basis)
			_held.hold(_hold_point(), final_basis, delta)
	if _throw_latched and not _action_down("throw"):
		_throw_latched = false
	if not is_holding() and not released_this_frame and not _throw_latched:
		if interact_press.fired or throw_press.fired:
			_try_pickup()
	_update_crosshair()


func _try_pickup() -> void:
	var target := target_under_crosshair()
	if target == null:
		return
	var body := target.get_body()
	if body == null:
		return
	_pending_release_bodies.erase(body)
	_held = target
	_held_body = body
	_wanted_basis = body.global_basis
	var camera := _camera()
	if camera != null:
		_last_camera_yaw = _camera_yaw(camera)
	_has_saved_hold_distance = false
	if target.hold_distance_override > 0.0:
		_saved_hold_distance = hold_distance
		_has_saved_hold_distance = true
		hold_distance = target.hold_distance_override
	_ignore_body_on_player(body)
	target.begin_grab()


func _drop(extra_velocity: Vector3) -> void:
	var held := _held
	var body := _held_body
	if body == null and held != null and is_instance_valid(held):
		body = held.get_body()
	_held = null
	_held_body = null
	if _has_saved_hold_distance:
		hold_distance = _saved_hold_distance
		_has_saved_hold_distance = false
	if held != null and is_instance_valid(held):
		held.release(extra_velocity)
	_finalize_released_body(body)


func _finalize_released_body(body: RigidBody3D) -> void:
	if body == null or not is_instance_valid(body) or not body.is_inside_tree():
		_restore_body_on_player(body)
		return
	if _body_overlaps_player(body):
		if not _pending_release_bodies.has(body):
			_pending_release_bodies.append(body)
	else:
		_restore_body_on_player(body)


func _sync_held_body_exception() -> void:
	if not is_holding():
		return
	var current_body := _held.get_body()
	if current_body == _held_body:
		return
	if _held_body != null:
		_restore_body_on_player(_held_body)
	_held_body = current_body
	if _held_body != null:
		_pending_release_bodies.erase(_held_body)
		_ignore_body_on_player(_held_body)


func _update_pending_release_bodies() -> void:
	if _pending_release_bodies.is_empty():
		return
	for index: int in range(_pending_release_bodies.size() - 1, -1, -1):
		var body: RigidBody3D = _pending_release_bodies[index]
		if body == null or not is_instance_valid(body) or not body.is_inside_tree():
			_pending_release_bodies.remove_at(index)
			_ignored_bodies.erase(body)
			continue
		if body == _held_body:
			_pending_release_bodies.remove_at(index)
			continue
		if not _body_overlaps_player(body):
			_restore_body_on_player(body)


func _ensure_player_refs() -> void:
	if _player_refs_cached and _player != null and is_instance_valid(_player):
		return
	_player = get_parent() as CharacterBody3D
	if _player == null:
		return
	_collision_capsule = _player.get_node_or_null("%CollisionCapsule") as CollisionShape3D
	if _collision_capsule == null:
		_collision_capsule = _player.get_node_or_null("CollisionCapsule") as CollisionShape3D
	_floor_ray = _player.get_node_or_null("%FloorRaycast") as RayCast3D
	if _floor_ray == null:
		_floor_ray = _player.get_node_or_null("Raycasts/FloorRaycast") as RayCast3D
	_cam_holder = _player.get_node_or_null("%CamHolder") as SpringArm3D
	if _cam_holder == null:
		_cam_holder = _player.get_node_or_null("CamHolder") as SpringArm3D
	_ragdoll_bones.clear()
	var visual_root := _player.get_node_or_null("VisualRoot")
	var bone_root: Node = visual_root if visual_root != null else _player
	for node: Node in bone_root.find_children("*", "PhysicalBone3D", true, false):
		_ragdoll_bones.append(node as PhysicalBone3D)
	_player_refs_cached = true


func _ignore_body_on_player(body: RigidBody3D) -> void:
	if body == null or not is_instance_valid(body):
		return
	_ensure_player_refs()
	if not _ignored_bodies.has(body):
		_ignored_bodies.append(body)
	if _player != null and is_instance_valid(_player):
		_player.add_collision_exception_with(body)
		body.add_collision_exception_with(_player)
	if _floor_ray != null and is_instance_valid(_floor_ray):
		_floor_ray.add_exception(body)
	var body_rid: RID = body.get_rid()
	if _cam_holder != null and is_instance_valid(_cam_holder) and body_rid.is_valid():
		_cam_holder.add_excluded_object(body_rid)
	for bone: PhysicalBone3D in _ragdoll_bones:
		if is_instance_valid(bone):
			bone.add_collision_exception_with(body)
			body.add_collision_exception_with(bone)


func _restore_body_on_player(body: RigidBody3D) -> void:
	_ignored_bodies.erase(body)
	_pending_release_bodies.erase(body)
	if body == null or not is_instance_valid(body):
		return
	var body_rid: RID = body.get_rid()
	if _player != null and is_instance_valid(_player):
		_player.remove_collision_exception_with(body)
		body.remove_collision_exception_with(_player)
	if _floor_ray != null and is_instance_valid(_floor_ray):
		_floor_ray.remove_exception(body)
	if _cam_holder != null and is_instance_valid(_cam_holder) and body_rid.is_valid():
		_cam_holder.remove_excluded_object(body_rid)
	for bone: PhysicalBone3D in _ragdoll_bones:
		if is_instance_valid(bone):
			bone.remove_collision_exception_with(body)
			body.remove_collision_exception_with(bone)


func _body_overlaps_player(body: RigidBody3D) -> bool:
	if body == null or not is_instance_valid(body) or not body.is_inside_tree():
		return false
	_ensure_player_refs()
	if _player == null or not is_instance_valid(_player) or not _player.is_inside_tree():
		return false
	var world := _player.get_world_3d()
	if world == null or world.direct_space_state == null:
		return false
	var space := world.direct_space_state
	var body_rid: RID = body.get_rid()
	var body_xf: Transform3D = (
		PhysicsServer3D.body_get_state(body_rid, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D
		if body_rid.is_valid()
		else body.global_transform
	)

	var player_mask: int = _player.collision_layer
	for bone: PhysicalBone3D in _ragdoll_bones:
		if is_instance_valid(bone):
			player_mask |= bone.collision_layer
	var query_margin: float = maxf(_player.safe_margin, PLAYER_CLEAR_MARGIN)
	var check_standing_capsule: bool = (
		_collision_capsule != null
		and is_instance_valid(_collision_capsule)
		and _collision_capsule.shape != null
		and (_collision_capsule.disabled or player_mask == 0)
	)
	var standing_aabb := AABB()
	if check_standing_capsule:
		var cap_world_xf: Transform3D = _player.global_transform * _collision_capsule.transform
		var cap_frame := Transform3D(cap_world_xf.basis.orthonormalized(), cap_world_xf.origin)
		var cap_scale: Vector3 = cap_world_xf.basis.get_scale().abs()
		standing_aabb = _shape_world_aabb(_collision_capsule.shape, cap_frame, cap_scale).grow(query_margin)

	for child: Node in body.get_children():
		var shape_node := child as CollisionShape3D
		if shape_node == null or shape_node.shape == null or shape_node.disabled:
			continue
		var world_shape_xf: Transform3D = body_xf * shape_node.transform
		var frame := Transform3D(world_shape_xf.basis.orthonormalized(), world_shape_xf.origin)
		var shape_scale: Vector3 = world_shape_xf.basis.get_scale().abs()
		if player_mask != 0:
			var built: Dictionary = _build_query_shape(shape_node.shape, frame, shape_scale)
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = built["shape"] as Shape3D
			query.transform = built["transform"] as Transform3D
			query.collision_mask = player_mask
			query.margin = query_margin
			query.collide_with_areas = false
			query.collide_with_bodies = true
			if body_rid.is_valid():
				query.exclude = [body_rid]
			var hits: Array[Dictionary] = space.intersect_shape(query, 16)
			for hit: Dictionary in hits:
				var collider: Object = hit.get("collider")
				if collider == _player:
					return true
				if collider is PhysicalBone3D and _ragdoll_bones.has(collider as PhysicalBone3D):
					return true
		if check_standing_capsule:
			var body_shape_aabb: AABB = _shape_world_aabb(shape_node.shape, frame, shape_scale)
			if standing_aabb.intersects(body_shape_aabb):
				return true
	return false


func _build_query_shape(source_shape: Shape3D, frame: Transform3D, shape_scale: Vector3) -> Dictionary:
	if (
		shape_scale.is_equal_approx(Vector3.ONE)
		and not (source_shape is ConcavePolygonShape3D)
		and not (source_shape is WorldBoundaryShape3D)
	):
		return {"shape": source_shape, "transform": frame}
	if source_shape is BoxShape3D:
		var box := BoxShape3D.new()
		box.size = (source_shape as BoxShape3D).size * shape_scale
		return {"shape": box, "transform": frame}
	if source_shape is SphereShape3D:
		var sphere := SphereShape3D.new()
		sphere.radius = (source_shape as SphereShape3D).radius * maxf(shape_scale.x, maxf(shape_scale.y, shape_scale.z))
		return {"shape": sphere, "transform": frame}
	if source_shape is CapsuleShape3D:
		var cap := CapsuleShape3D.new()
		var src_cap := source_shape as CapsuleShape3D
		var radial_scale: float = maxf(shape_scale.x, shape_scale.z)
		cap.radius = src_cap.radius * radial_scale
		cap.height = maxf(src_cap.height * shape_scale.y, cap.radius * 2.0)
		return {"shape": cap, "transform": frame}
	if source_shape is CylinderShape3D:
		var cyl := CylinderShape3D.new()
		var src_cyl := source_shape as CylinderShape3D
		cyl.radius = src_cyl.radius * maxf(shape_scale.x, shape_scale.z)
		cyl.height = src_cyl.height * shape_scale.y
		return {"shape": cyl, "transform": frame}
	if source_shape is ConvexPolygonShape3D:
		var convex := ConvexPolygonShape3D.new()
		var points: PackedVector3Array = (source_shape as ConvexPolygonShape3D).points
		for i: int in range(points.size()):
			points[i] *= shape_scale
		convex.points = points
		return {"shape": convex, "transform": frame}
	var bounds: AABB = _shape_local_aabb(source_shape)
	var proxy := BoxShape3D.new()
	proxy.size = bounds.size * shape_scale
	return {
		"shape": proxy,
		"transform": frame * Transform3D(Basis.IDENTITY, bounds.get_center() * shape_scale),
	}


func _shape_world_aabb(shape: Shape3D, frame: Transform3D, shape_scale: Vector3) -> AABB:
	var local_bounds: AABB = _shape_local_aabb(shape)
	var scaled_bounds := AABB(local_bounds.position * shape_scale, local_bounds.size * shape_scale)
	return frame * scaled_bounds


func _shape_local_aabb(shape: Shape3D) -> AABB:
	if shape is BoxShape3D:
		var box_size: Vector3 = (shape as BoxShape3D).size
		return AABB(-box_size * 0.5, box_size)
	if shape is SphereShape3D:
		var r: float = (shape as SphereShape3D).radius
		var ext := Vector3(r, r, r)
		return AABB(-ext, ext * 2.0)
	if shape is CapsuleShape3D:
		var cap := shape as CapsuleShape3D
		var half := Vector3(cap.radius, maxf(cap.height * 0.5, cap.radius), cap.radius)
		return AABB(-half, half * 2.0)
	if shape is CylinderShape3D:
		var cyl := shape as CylinderShape3D
		var half_cyl := Vector3(cyl.radius, cyl.height * 0.5, cyl.radius)
		return AABB(-half_cyl, half_cyl * 2.0)
	if shape is ConvexPolygonShape3D:
		var points: PackedVector3Array = (shape as ConvexPolygonShape3D).points
		if points.is_empty():
			return AABB()
		var bounds := AABB(points[0], Vector3.ZERO)
		for point: Vector3 in points:
			bounds = bounds.expand(point)
		return bounds
	var debug_mesh: ArrayMesh = shape.get_debug_mesh()
	return debug_mesh.get_aabb() if debug_mesh != null else AABB()


func _apply_wheel(nearer_pressed: bool, farther_pressed: bool) -> void:
	if not is_holding() or not _held.can_adjust_distance or not _held.can_move_horizontally:
		return
	var min_d := _effective_min_hold_distance()
	var max_d := _effective_max_hold_distance()
	if nearer_pressed:
		hold_distance = maxf(min_d, hold_distance - distance_step)
	if farther_pressed:
		hold_distance = minf(max_d, hold_distance + distance_step)


func _apply_player_yaw_follow() -> void:
	var camera := _camera()
	if camera == null:
		return
	var current_yaw := _camera_yaw(camera)
	var delta_yaw := wrapf(current_yaw - _last_camera_yaw, -PI, PI)
	_last_camera_yaw = current_yaw
	if is_holding() and _held.follow_player_yaw and absf(delta_yaw) > 0.00001:
		_wanted_basis = (Basis(Vector3.UP, delta_yaw) * _wanted_basis).orthonormalized()


func _effective_min_hold_distance() -> float:
	if is_holding() and _held.hold_distance_override > 0.0:
		return minf(min_hold_distance, _held.hold_distance_override)
	return min_hold_distance


func _effective_max_hold_distance() -> float:
	var min_d := _effective_min_hold_distance()
	var max_d := max_hold_distance
	if is_holding() and _held.hold_distance_override > 0.0:
		max_d = maxf(max_d, _held.hold_distance_override)
	return maxf(min_d, max_d)


func _max_reach_override() -> float:
	var tree := get_tree()
	if tree == null:
		return 0.0
	var max_reach: float = 0.0
	for node: Node in tree.get_nodes_in_group(Grabbable.GROUP_NAME):
		if node is Grabbable:
			var r: float = (node as Grabbable).reach_override
			if r > max_reach:
				max_reach = r
	return max_reach


func _camera_yaw(camera: Camera3D) -> float:
	var forward := -camera.global_basis.z
	return atan2(-forward.x, -forward.z)


func _rising(action: StringName, queued: bool, was_down: bool, used: bool) -> Dictionary:
	var down := _action_down(action)
	var just := _just_pressed(action)
	var fired := (queued or just or (down and not was_down)) and not used
	if fired:
		used = true
	if not down and not just:
		used = false
	return {"fired": fired, "used": used, "down": down}


func _hold_point() -> Vector3:
	var camera := _camera()
	if camera == null:
		return Vector3.ZERO
	return camera.global_position + (-camera.global_basis.z) * hold_distance


func _update_crosshair() -> void:
	var mark_node := get_node_or_null("../Crosshair/Mark") as GrabCrosshair
	if mark_node == null:
		return
	if is_holding():
		mark_node.set_mark(GrabCrosshair.Mark.HELD)
		return
	if target_under_crosshair() != null:
		mark_node.set_mark(GrabCrosshair.Mark.FILLED)
		return
	mark_node.set_mark(GrabCrosshair.Mark.HOLLOW)


func _camera() -> Camera3D:
	var named := get_node_or_null("%Camera3D") as Camera3D
	if named:
		return named
	var parent := get_parent()
	if parent == null:
		return null
	return parent.find_child("Camera3D", true, false) as Camera3D


func _just_pressed(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_just_pressed(action)


func _action_down(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action)
