extends Node3D
## Checks which colored objects (PigmentEntity) are visible to the player through
## this mirror — both directly and bounced through other mirrors — and tells those
## objects when to enable or disable their physical collision.

const SURFACE_EPSILON: float = 0.01
const STAGGER_GROUP_SIZE: int = 4

static var _next_stagger_index: int = 0

## True while this mirror's bounding box is on the player's screen.
var is_mirror_visible: bool = false

@onready var _mirror: Mirror3D = get_parent() as Mirror3D
@onready var _mirror_quad: MeshInstance3D = _mirror.get_node_or_null("Quad") as MeshInstance3D

var _tracked_entities: Array[PigmentEntity] = []
var _linked_cache: Dictionary[PigmentEntity, bool] = {}
var _linked_chains_cache: Dictionary[PigmentEntity, Array] = {}
var _stagger_index: Dictionary[PigmentEntity, int] = {}
var _exclude_rids: Dictionary[PigmentEntity, Array] = {}
var _base_exclude_rids: Array = []
var _tree_connected: bool = false


func _ready() -> void:
	_base_exclude_rids = _build_base_exclude_rids()
	_refresh_tracked_entities()
	# Entities placed after this mirror in the scene tree run their _ready()
	# (and join GROUP_NAME) after our _ready(), while their node_added already fired.
	call_deferred("_refresh_tracked_entities")
	var tree := get_tree()
	if tree and not _tree_connected:
		tree.node_added.connect(_on_tree_node_added)
		tree.node_removed.connect(_on_tree_node_removed)
		_tree_connected = true


func _exit_tree() -> void:
	for entity: PigmentEntity in _tracked_entities:
		if is_instance_valid(entity):
			entity.clear_mirror_link_state(_mirror)
	_tracked_entities.clear()
	_linked_cache.clear()
	_linked_chains_cache.clear()
	_stagger_index.clear()
	_exclude_rids.clear()
	_base_exclude_rids.clear()

	var tree := get_tree()
	if tree and _tree_connected:
		if tree.node_added.is_connected(_on_tree_node_added):
			tree.node_added.disconnect(_on_tree_node_added)
		if tree.node_removed.is_connected(_on_tree_node_removed):
			tree.node_removed.disconnect(_on_tree_node_removed)
		_tree_connected = false


func _physics_process(_delta: float) -> void:
	if not _mirror.player:
		_mirror._resolve_player_and_camera()
	if not is_instance_valid(_mirror.player_cam):
		return

	# Entities may join the pigment group only after their own _ready(), which
	# runs after node_added (including entities placed below Mirrors in a .tscn).
	if _tracked_entities.size() != get_tree().get_node_count_in_group(PigmentEntity.GROUP_NAME):
		_refresh_tracked_entities()

	# Keep live player + outer-mirror RIDs fresh (e.g. when Grabbable converts Mirror/Collider to RigidBody3D).
	var live_base_rids: Array = _build_base_exclude_rids()
	if live_base_rids != _base_exclude_rids:
		_base_exclude_rids = live_base_rids
		for tracked: PigmentEntity in _tracked_entities:
			if is_instance_valid(tracked):
				_exclude_rids[tracked] = _build_exclude_rids(tracked)

	if not _passes_outer_mirror_frame_gate():
		for entity: PigmentEntity in _tracked_entities:
			if is_instance_valid(entity):
				_report_link_state(entity, false, [])
		return

	for entity: PigmentEntity in _tracked_entities:
		if not is_instance_valid(entity):
			continue
		_evaluate_entity(entity)


func _evaluate_entity(entity: PigmentEntity) -> void:
	if not _passes_outer_mirror_gates(entity):
		_report_link_state(entity, false, [])
		return

	var candidate_chains: Array = MirrorManager.get_chains_for_outer_mirror(_mirror)
	if candidate_chains.is_empty():
		if MirrorManager._mirrors.has(_mirror):
			_report_link_state(entity, false, [])
			return
		candidate_chains = [[_mirror]]

	var valid_chains: Array = []
	for chain: Array in candidate_chains:
		if _passes_chain_gates(entity, chain):
			valid_chains.append(chain)

	if valid_chains.is_empty():
		_report_link_state(entity, false, [])
		return

	var previously_linked: bool = _linked_cache.get(entity, false)
	var physics_frame: int = Engine.get_physics_frames()
	var stagger: int = _stagger_index.get(entity, 0)
	var should_raycast: bool = (
		not previously_linked
		or physics_frame % STAGGER_GROUP_SIZE == stagger
	)

	var is_linked: bool = previously_linked
	var linked_chains: Array = _linked_chains_cache.get(entity, [])
	if should_raycast:
		is_linked = false
		linked_chains = []
		for chain: Array in valid_chains:
			var chain_eligible: bool = _is_entity_eligible_for_chain(entity, chain)
			if is_linked and not chain_eligible:
				continue
			if _any_vertex_reflection_visible_along_chain(entity, chain):
				is_linked = true
				linked_chains.append(chain)
				if chain_eligible:
					break

	_report_link_state(entity, is_linked, linked_chains)


func _report_link_state(entity: PigmentEntity, is_linked: bool, linked_chains: Array) -> void:
	_linked_cache[entity] = is_linked
	_linked_chains_cache[entity] = linked_chains if is_linked else []
	var is_affected: bool = false
	if is_linked:
		for chain: Array in linked_chains:
			if _is_entity_eligible_for_chain(entity, chain):
				is_affected = true
				break
	entity.set_mirror_link_state(_mirror, is_linked, is_affected)


func _is_entity_eligible_for_chain(entity: PigmentEntity, chain: Array) -> bool:
	if chain.is_empty():
		return false
	var innermost: Mirror3D = chain[0] as Mirror3D
	if innermost == null or not is_instance_valid(innermost):
		return false
	var chain_pigment: Pigments.Pigment = Pigments.mix_mirror_chain_pigment(chain)
	var is_reveal: bool = innermost.mirror_type == Mirror3D.MirrorType.REVEAL
	return Pigments.is_entity_eligible(
		chain_pigment,
		is_reveal,
		entity.pigment,
		entity.is_hidden_entity()
	)


func _passes_outer_mirror_frame_gate() -> bool:
	# A mirror the player cannot see — hidden in the scene, beyond Opaque Distance,
	# viewed from behind its opaque back, or outside the player camera frustum —
	# must not link or affect entities.
	if not _mirror.is_visible_in_tree():
		return false

	if not is_instance_valid(_mirror.player_cam):
		return false

	var obs_pos: Vector3 = _mirror.get_observer_position(_mirror.player_cam)
	if not _mirror.is_within_activation_distance(_mirror.get_distance_to_glass(obs_pos)):
		return false

	var cam_pos: Vector3 = _mirror.player_cam.global_position
	var m_origin: Vector3 = _mirror.get_mirror_origin()
	var m_normal: Vector3 = _mirror.get_mirror_normal()
	if (obs_pos - m_origin).dot(m_normal) <= SURFACE_EPSILON:
		return false
	if (cam_pos - m_origin).dot(m_normal) <= SURFACE_EPSILON:
		return false

	if not _mirror.is_quad_in_camera_frustum(_mirror.player_cam):
		return false

	return true


func _passes_outer_mirror_gates(entity: PigmentEntity) -> bool:
	if not _passes_outer_mirror_frame_gate():
		return false
	if not entity.has_geometry():
		return false
	return true


func _passes_chain_gates(entity: PigmentEntity, chain: Array) -> bool:
	var count: int = chain.size()
	if count == 0:
		return false

	var innermost: Mirror3D = chain[0] as Mirror3D
	if innermost == null or not is_instance_valid(innermost):
		return false

	var obs_at_mirror: Vector3 = _mirror.get_observer_position(_mirror.player_cam)
	var idx: int = count - 1
	while idx >= 0:
		var m: Mirror3D = chain[idx] as Mirror3D
		if m == null or not is_instance_valid(m):
			return false
		if not m.is_within_activation_distance(m.get_distance_to_glass(obs_at_mirror)):
			return false
		if idx > 0:
			obs_at_mirror = m.reflect_point(obs_at_mirror)
		idx -= 1

	var object_to_inner: float = entity.get_world_center().distance_to(
		innermost.get_mirror_origin()
	)
	if object_to_inner > innermost.cull_far:
		return false

	var reflected_aabb: AABB = _reflected_entity_aabb_for_chain(entity, chain)
	if not _is_aabb_in_camera_frustum(reflected_aabb):
		return false

	return true


func _any_vertex_reflection_visible_along_chain(
	entity: PigmentEntity,
	chain: Array
) -> bool:
	var count: int = chain.size()
	if count == 0:
		return false

	var world_3d: World3D = get_world_3d()
	if world_3d == null or world_3d.direct_space_state == null:
		return false
	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state

	var seg0_mask: int = _compute_segment_occlusion_mask(chain, 0)
	var seg0_exclude: Array = _build_segment0_exclude_rids(entity, chain[0] as Mirror3D)
	var mid_masks: PackedInt32Array = PackedInt32Array()
	var mid_excludes: Array = []
	if count > 1:
		mid_masks.resize(count - 1)
		mid_excludes.resize(count - 1)
		for i: int in range(count - 1):
			mid_masks[i] = _compute_segment_occlusion_mask(chain, i + 1)
			mid_excludes[i] = _build_mirror_pair_exclude_rids(
				chain[i] as Mirror3D,
				chain[i + 1] as Mirror3D
			)
	var outer_mirror: Mirror3D = chain[count - 1] as Mirror3D
	var final_exclude: Array = (
		_base_exclude_rids
		if outer_mirror == _mirror
		else _build_single_mirror_exclude_rids(outer_mirror)
	)

	var target_point: Vector3 = _mirror.player_cam.global_position
	var frustum_planes: Array[Plane] = _mirror.get_camera_frustum_planes(_mirror.player_cam)
	for world_vertex: Vector3 in entity.get_link_sample_points():
		if _is_vertex_reflection_visible_along_chain(
			space_state,
			world_vertex,
			chain,
			target_point,
			frustum_planes,
			seg0_mask,
			seg0_exclude,
			mid_masks,
			mid_excludes,
			final_exclude
		):
			return true
	return false


func _is_vertex_reflection_visible_along_chain(
	space_state: PhysicsDirectSpaceState3D,
	world_vertex: Vector3,
	chain: Array,
	target_point: Vector3,
	frustum_planes: Array[Plane],
	seg0_mask: int,
	seg0_exclude: Array,
	mid_masks: PackedInt32Array,
	mid_excludes: Array,
	final_exclude: Array
) -> bool:
	var count: int = chain.size()
	if count == 0:
		return false

	# 1. Unfold the vertex sequentially across each mirror in the chain (innermost to outermost).
	var unfolded: Array[Vector3] = []
	unfolded.resize(count + 1)
	unfolded[0] = world_vertex
	for i: int in range(count):
		var m: Mirror3D = chain[i]
		unfolded[i + 1] = _reflect_point(
			unfolded[i],
			m.get_mirror_normal(),
			m.get_mirror_origin()
		)

	# 2. Back-project from the player camera down to the object to find the bounce point on each mirror,
	# requiring both the observer and reflected source to lie on each mirror's reflecting front face.
	var bounce_points: Array[Vector3] = []
	bounce_points.resize(count)
	var receiver_point: Vector3 = target_point

	var idx: int = count - 1
	while idx >= 0:
		var m: Mirror3D = chain[idx]
		var m_normal: Vector3 = m.get_mirror_normal()
		var m_origin: Vector3 = m.get_mirror_origin()
		if (receiver_point - m_origin).dot(m_normal) <= SURFACE_EPSILON:
			return false
		if (unfolded[idx] - m_origin).dot(m_normal) <= SURFACE_EPSILON:
			return false

		var virtual_source: Vector3 = unfolded[idx + 1]
		var direction: Vector3 = receiver_point - virtual_source
		var denom: float = direction.dot(m_normal)
		if is_zero_approx(denom):
			return false

		var t: float = (m_origin - virtual_source).dot(m_normal) / denom
		if t <= 0.0 or t >= 1.0:
			return false

		var q: Vector3 = virtual_source + t * direction
		if not _is_point_within_mirror_bounds(q, m):
			return false

		bounce_points[idx] = q
		receiver_point = q
		idx -= 1

	if not _is_point_in_frustum(bounce_points[count - 1], frustum_planes):
		return false

	for i: int in range(count - 1):
		var next_m: Mirror3D = chain[i + 1]
		if (bounce_points[i] - next_m.get_mirror_origin()).dot(next_m.get_mirror_normal()) <= SURFACE_EPSILON:
			return false

	# 3. Check occlusion fail-fast:
	# - Final real-world segment first, cast from player_cam toward the outer mirror (excluding only the
	#   outer mirror + player, never the target entity or other mirrors) so walls/doors block activation
	#   while walking backwards through a dissolved barrier keeps hit_from_inside = false aligned with CULL_BACK.
	if Pigments.is_segment_occluded(
		space_state,
		target_point,
		bounce_points[count - 1],
		Pigments.REAL_WORLD_OCCLUSION_MASK,
		final_exclude,
		SURFACE_EPSILON
	):
		return false

	if Pigments.is_segment_occluded(
		space_state,
		world_vertex,
		bounce_points[0],
		seg0_mask,
		seg0_exclude,
		SURFACE_EPSILON
	):
		return false

	for i: int in range(count - 1):
		if Pigments.is_segment_occluded(
			space_state,
			bounce_points[i],
			bounce_points[i + 1],
			mid_masks[i],
			mid_excludes[i] as Array,
			SURFACE_EPSILON
		):
			return false

	return true


func _compute_segment_occlusion_mask(chain: Array, start_index: int) -> int:
	var sub_chain: Array = chain.slice(start_index)
	if sub_chain.is_empty():
		return _mirror.cull_mask & Pigments.REFLECTED_OCCLUSION_MASK
	var segment_mirror: Mirror3D = sub_chain[0] as Mirror3D
	if segment_mirror == null or not is_instance_valid(segment_mirror):
		return _mirror.cull_mask & Pigments.REFLECTED_OCCLUSION_MASK
	var mixed_pigment: Pigments.Pigment = Pigments.mix_mirror_chain_pigment(sub_chain)
	var is_reveal: bool = segment_mirror.mirror_type == Mirror3D.MirrorType.REVEAL
	var mask: int = Pigments.compute_mirror_cull_mask(mixed_pigment, is_reveal)
	return mask & Pigments.REFLECTED_OCCLUSION_MASK


func _is_point_within_mirror_bounds(world_point: Vector3, mirror: Mirror3D) -> bool:
	if mirror._mirror_quad == null:
		return false
	var local_point: Vector3 = mirror._mirror_quad.global_transform.affine_inverse() * world_point
	return (
		absf(local_point.x) <= mirror.size.x * 0.5
		and absf(local_point.y) <= mirror.size.y * 0.5
	)


func _reflect_point(point: Vector3, normal: Vector3, plane_origin: Vector3) -> Vector3:
	var distance: float = (point - plane_origin).dot(normal)
	return point - 2.0 * distance * normal


func _mirror_quad_aabb() -> AABB:
	var half := Vector3(_mirror.size.x * 0.5, _mirror.size.y * 0.5, 0.05)
	var local_aabb := AABB(-half, half * 2.0)
	return _mirror_quad.global_transform * local_aabb


func _reflected_entity_aabb_for_chain(entity: PigmentEntity, chain: Array) -> AABB:
	var current_aabb: AABB = entity.get_world_aabb()

	for m: Mirror3D in chain:
		var corners: Array[Vector3] = [
			current_aabb.position,
			current_aabb.position + Vector3(current_aabb.size.x, 0.0, 0.0),
			current_aabb.position + Vector3(0.0, current_aabb.size.y, 0.0),
			current_aabb.position + Vector3(0.0, 0.0, current_aabb.size.z),
			current_aabb.position + Vector3(current_aabb.size.x, current_aabb.size.y, 0.0),
			current_aabb.position + Vector3(current_aabb.size.x, 0.0, current_aabb.size.z),
			current_aabb.position + Vector3(0.0, current_aabb.size.y, current_aabb.size.z),
			current_aabb.position + current_aabb.size,
		]
		var mirror_normal: Vector3 = m.get_mirror_normal()
		var mirror_origin: Vector3 = m.get_mirror_origin()
		var next_aabb := AABB()
		var first: bool = true
		for corner: Vector3 in corners:
			var reflected: Vector3 = _reflect_point(corner, mirror_normal, mirror_origin)
			if first:
				next_aabb = AABB(reflected, Vector3.ZERO)
				first = false
			else:
				next_aabb = next_aabb.expand(reflected)
		current_aabb = next_aabb

	return current_aabb


func _is_aabb_in_camera_frustum(aabb: AABB) -> bool:
	if not is_instance_valid(_mirror.player_cam):
		return false
	# Frustum plane normals point outward; a point is inside when
	# distance_to(point) <= 0 for every plane.
	var planes: Array[Plane] = _mirror.get_camera_frustum_planes(_mirror.player_cam)
	for plane: Plane in planes:
		# n-vertex: AABB corner with the minimum signed distance (against the
		# outward normal). If that corner is still outside, the AABB is out.
		var negative := Vector3(
			aabb.position.x if plane.normal.x >= 0.0 else aabb.end.x,
			aabb.position.y if plane.normal.y >= 0.0 else aabb.end.y,
			aabb.position.z if plane.normal.z >= 0.0 else aabb.end.z
		)
		if plane.distance_to(negative) > 0.0:
			return false
	return true


func _is_point_in_frustum(point: Vector3, planes: Array[Plane]) -> bool:
	for plane: Plane in planes:
		if plane.distance_to(point) > 0.0:
			return false
	return true


func _refresh_tracked_entities() -> void:
	_tracked_entities.clear()
	var seen: Dictionary = {}

	for node: Node in get_tree().get_nodes_in_group(PigmentEntity.GROUP_NAME):
		if node is PigmentEntity:
			_track_entity(node as PigmentEntity, seen)


func _track_entity(entity: PigmentEntity, seen: Dictionary) -> void:
	if seen.has(entity):
		return
	seen[entity] = true
	_tracked_entities.append(entity)
	if not _stagger_index.has(entity):
		_stagger_index[entity] = _next_stagger_index
		_next_stagger_index = (_next_stagger_index + 1) % STAGGER_GROUP_SIZE
	_exclude_rids[entity] = _build_exclude_rids(entity)
	var on_colliders_rebuilt: Callable = _on_entity_colliders_rebuilt.bind(entity)
	if not entity.colliders_rebuilt.is_connected(on_colliders_rebuilt):
		entity.colliders_rebuilt.connect(on_colliders_rebuilt)
	if not _linked_cache.has(entity):
		_linked_cache[entity] = false
	if not _linked_chains_cache.has(entity):
		_linked_chains_cache[entity] = []


func _build_base_exclude_rids() -> Array:
	var rids: Array = []
	if is_instance_valid(_mirror.player):
		rids.append(_mirror.player.get_rid())
	Pigments.append_mirror_collision_rids(_mirror, rids)
	return rids


func _build_exclude_rids(entity: PigmentEntity) -> Array:
	var rids: Array = []
	rids.append_array(entity.get_collision_rids())
	for base_rid: Variant in _base_exclude_rids:
		if not rids.has(base_rid):
			rids.append(base_rid)
	return rids


func _build_segment0_exclude_rids(entity: PigmentEntity, inner_mirror: Mirror3D) -> Array:
	if inner_mirror == _mirror:
		return _exclude_rids.get(entity, _base_exclude_rids)
	var rids: Array = []
	rids.append_array(entity.get_collision_rids())
	if is_instance_valid(_mirror.player):
		var player_rid: RID = _mirror.player.get_rid()
		if not rids.has(player_rid):
			rids.append(player_rid)
	Pigments.append_mirror_collision_rids(inner_mirror, rids)
	return rids


func _build_single_mirror_exclude_rids(mirror: Mirror3D) -> Array:
	var rids: Array = []
	if is_instance_valid(_mirror.player):
		rids.append(_mirror.player.get_rid())
	Pigments.append_mirror_collision_rids(mirror, rids)
	return rids


func _build_mirror_pair_exclude_rids(mirror_a: Mirror3D, mirror_b: Mirror3D) -> Array:
	var rids: Array = []
	if is_instance_valid(_mirror.player):
		rids.append(_mirror.player.get_rid())
	Pigments.append_mirror_collision_rids(mirror_a, rids)
	Pigments.append_mirror_collision_rids(mirror_b, rids)
	return rids


func _on_tree_node_added(node: Node) -> void:
	if node is PigmentEntity:
		# Defer until after PigmentEntity._ready() adds the node to the group
		# and resolves its geometry and collider bodies.
		call_deferred("_refresh_tracked_entities")


func _on_entity_colliders_rebuilt(entity: PigmentEntity) -> void:
	if is_instance_valid(entity) and _exclude_rids.has(entity):
		_exclude_rids[entity] = _build_exclude_rids(entity)


func _on_tree_node_removed(node: Node) -> void:
	if node is PigmentEntity:
		var entity := node as PigmentEntity
		_tracked_entities.erase(entity)
		_linked_cache.erase(entity)
		_linked_chains_cache.erase(entity)
		_stagger_index.erase(entity)
		_exclude_rids.erase(entity)


#region SIGNALS
func _on_mirror_notifier_screen_entered() -> void:
	is_mirror_visible = true


func _on_mirror_notifier_screen_exited() -> void:
	is_mirror_visible = false
#endregion
