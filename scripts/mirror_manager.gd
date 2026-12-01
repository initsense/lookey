extends Node
## Coordinates all mirrors in the current scene.
## Gates off-screen, back-facing, occluded, and beyond-opaque-distance mirrors first,
## builds reflection chains only from visible outer mirrors, and schedules nested
## reflection cameras with additive RYB pigment mixing.

## Project setting (Project Settings > Lookey > Mirrors) that picks how many mirrors deep nested
## mirrors are drawn. 1 draws no nested mirrors, 2 draws a mirror inside a mirror, 3 draws one more level, and so on.
const RENDER_DEPTH_SETTING: String = "lookey/mirrors/max_render_depth"
## Render depth used when the project setting is missing.
const DEFAULT_RENDER_DEPTH: int = 3
## Deepest render depth that can be picked. Each mirror has Mirror3D.MAX_REFLECTED_VIEWS reflected views to share,
## and every extra level adds more views to render, so deeper settings cost a lot of GPU time.
const MAX_RENDER_DEPTH: int = 5
## Chains of mirrors this deep are always built for linking, even when fewer levels are drawn,
## so a graphics setting never changes which entities are linked.
const MIN_LINK_DEPTH: int = 3
const PLANE_EPSILON: float = 0.001
## Extra visibility margin (in meters) applied to shadow casters so off-axis mirror cameras
## never cull shadow casters whose shadows fall onto the mirror glass.
const OFF_AXIS_SHADOW_CASTER_MARGIN: float = 25.0
## Normalized half-extent offsets sampled across a mirror's glass to check player sightlines
## (center first so unoccluded mirrors finish in one raycast).
const DIRECT_SIGHTLINE_SAMPLES: Array[Vector2] = [
	Vector2(0.0, 0.0),
	Vector2(-0.9, -0.9),
	Vector2(0.9, -0.9),
	Vector2(0.9, 0.9),
	Vector2(-0.9, 0.9),
	Vector2(-0.9, 0.0),
	Vector2(0.9, 0.0),
	Vector2(0.0, -0.9),
	Vector2(0.0, 0.9),
	Vector2(-0.45, 0.0),
	Vector2(0.45, 0.0),
	Vector2(0.0, -0.45),
	Vector2(0.0, 0.45),
]
## Normalized half-extent offsets sampled on consecutive mirrors along a reflection chain.
const CHAIN_SIGHTLINE_SAMPLES: Array[Vector2] = [
	Vector2(0.0, 0.0),
	Vector2(-0.85, -0.85),
	Vector2(0.85, -0.85),
	Vector2(0.85, 0.85),
	Vector2(-0.85, 0.85),
]

## How many mirrors deep nested mirrors are drawn (1 to MAX_RENDER_DEPTH). Starts from the
## project setting and can be changed while the game runs.
var render_depth: int = DEFAULT_RENDER_DEPTH:
	set(value):
		render_depth = clampi(value, 1, MAX_RENDER_DEPTH)
		_invalidate_frame_cache()

var _mirrors: Array[Mirror3D] = []
var _chains_by_outer: Dictionary[Mirror3D, Array] = {}
var _last_process_frame: int = -1
var _chains_built_process_frame: int = -1
var _chains_built_physics_frame: int = -1
var _tree_connected: bool = false


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	render_depth = int(ProjectSettings.get_setting(RENDER_DEPTH_SETTING, DEFAULT_RENDER_DEPTH))
	var tree := get_tree()
	if tree != null and not _tree_connected:
		tree.node_added.connect(_on_scene_node_added)
		_tree_connected = true
	call_deferred("_configure_scene_shadow_casters")


func _on_scene_node_added(node: Node) -> void:
	if node is GeometryInstance3D:
		_apply_shadow_caster_margin(node as GeometryInstance3D)


func _configure_scene_shadow_casters() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	for node: Node in tree.root.find_children("*", "GeometryInstance3D", true, false):
		_apply_shadow_caster_margin(node as GeometryInstance3D)


func _apply_shadow_caster_margin(geom: GeometryInstance3D) -> void:
	if geom == null or not is_instance_valid(geom):
		return
	if geom.name == &"Quad" or geom.name == &"ReflectedQuad":
		return
	if geom.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		return
	if geom.extra_cull_margin < OFF_AXIS_SHADOW_CASTER_MARGIN:
		geom.extra_cull_margin = OFF_AXIS_SHADOW_CASTER_MARGIN


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	step_frame(delta)


## Registers a mirror when it enters the scene so the manager can update it each frame.
func register_mirror(mirror: Mirror3D) -> void:
	if mirror == null or _mirrors.has(mirror):
		return
	_mirrors.append(mirror)
	_invalidate_frame_cache()


## Removes a mirror when it leaves the scene and clears any cached chains referencing it.
func unregister_mirror(mirror: Mirror3D) -> void:
	_mirrors.erase(mirror)
	_chains_by_outer.erase(mirror)
	for outer: Mirror3D in _chains_by_outer.keys():
		var filtered: Array = []
		for chain: Array in _chains_by_outer[outer]:
			if not chain.has(mirror):
				filtered.append(chain)
		_chains_by_outer[outer] = filtered
	_invalidate_frame_cache()


## Runs the per-frame mirror update and nested reflection scheduler once per process frame.
func step_frame(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var frame: int = Engine.get_process_frames()
	if frame == _last_process_frame:
		return
	_last_process_frame = frame
	_update_all_mirrors(delta)


## Forces an immediate rebuild of mirror cameras, reflection chains, and viewport states.
## Useful in tests or when mirrors move or change pigment mid-frame.
func refresh_now() -> void:
	for m: Mirror3D in _mirrors:
		if m != null and is_instance_valid(m):
			m._time_update_dirty = true
	_invalidate_frame_cache()
	_update_all_mirrors(0.0)


## Returns all valid reflection chains ending at outer_mirror (from 1-bounce up to the chain depth).
## Returns [] when outer_mirror is deactivated by distance, back-face, frustum, or obstacle gates.
func get_chains_for_outer_mirror(outer_mirror: Mirror3D) -> Array:
	if outer_mirror == null or not is_instance_valid(outer_mirror):
		return []

	var proc_frame: int = Engine.get_process_frames()
	var phys_frame: int = Engine.get_physics_frames()
	# Rebuild chains from physics only when neither _process nor physics has built chains yet this frame,
	# and never mutate viewport update timers from physics.
	if _chains_built_process_frame != proc_frame and _chains_built_physics_frame != phys_frame:
		_rebuild_chains_for_physics()
		_chains_built_physics_frame = phys_frame

	return _chains_by_outer.get(outer_mirror, [])


func _invalidate_frame_cache() -> void:
	_last_process_frame = -1
	_chains_built_process_frame = -1
	_chains_built_physics_frame = -1


func _rebuild_chains_for_physics() -> void:
	_prune_invalid_mirrors()
	var visible_outers: Array[Mirror3D] = []
	var candidate_inners: Array[Mirror3D] = []
	for mirror: Mirror3D in _mirrors:
		var active_camera: Camera3D = mirror.prepare_base_state()
		if mirror.is_visible_in_tree() and mirror._mirror_quad != null:
			candidate_inners.append(mirror)
		var gate: Dictionary = _evaluate_outer_gate(mirror, active_camera)
		if bool(gate["visible"]) and mirror.prepare_camera_only():
			visible_outers.append(mirror)
	_rebuild_reflection_chains(visible_outers, candidate_inners)


func _update_all_mirrors(delta: float) -> void:
	_prune_invalid_mirrors()

	var visible_outers: Array[Mirror3D] = []
	var candidate_inners: Array[Mirror3D] = []
	var outer_distances: Dictionary[Mirror3D, float] = {}

	for mirror: Mirror3D in _mirrors:
		var active_camera: Camera3D = mirror.prepare_base_state()
		if mirror.is_visible_in_tree() and mirror._mirror_quad != null:
			candidate_inners.append(mirror)
		var gate: Dictionary = _evaluate_outer_gate(mirror, active_camera)
		var dist_to_glass: float = float(gate["distance_to_glass"])
		if bool(gate["visible"]):
			if mirror.prepare_direct_frame(delta, active_camera, dist_to_glass):
				visible_outers.append(mirror)
				outer_distances[mirror] = dist_to_glass
			else:
				mirror.set_direct_viewport_active(false, false, dist_to_glass, true)
		else:
			mirror.set_direct_viewport_active(
				false,
				false,
				dist_to_glass,
				bool(gate["force_opaque"])
			)

	_rebuild_reflection_chains(visible_outers, candidate_inners)
	_chains_built_process_frame = Engine.get_process_frames()
	_chains_built_physics_frame = Engine.get_physics_frames()
	_schedule_viewports(visible_outers, outer_distances)


## Evaluates outer-mirror visibility gates in cheapest-first order:
## 1) tree visibility + non-degenerate plane + activation distance,
## 2) front-face + exact quad-in-frustum (unless always_active is enabled),
## 3) real-world obstacle sightline.
func _evaluate_outer_gate(mirror: Mirror3D, active_camera: Camera3D) -> Dictionary:
	if (
		mirror == null
		or not mirror.is_visible_in_tree()
		or mirror._mirror_quad == null
		or not is_instance_valid(active_camera)
	):
		return {"visible": false, "distance_to_glass": 0.0, "force_opaque": true}

	var observer_pos: Vector3 = mirror.get_observer_position(active_camera)
	var signed_distance: float = (observer_pos - mirror.get_mirror_origin()).dot(mirror.get_mirror_normal())
	var distance_to_glass: float = mirror.get_distance_to_glass(observer_pos)

	if absf(signed_distance) <= Mirror3D.MIN_PLANE_DISTANCE:
		return {"visible": false, "distance_to_glass": distance_to_glass, "force_opaque": true}
	if not mirror.is_within_activation_distance(distance_to_glass):
		return {"visible": false, "distance_to_glass": distance_to_glass, "force_opaque": true}

	if not mirror.always_active:
		if signed_distance <= Mirror3D.MIN_PLANE_DISTANCE:
			return {"visible": false, "distance_to_glass": distance_to_glass, "force_opaque": true}
		if not mirror.is_quad_in_camera_frustum(active_camera):
			return {"visible": false, "distance_to_glass": distance_to_glass, "force_opaque": false}

	if not _has_unoccluded_sightline_to_mirror(active_camera.global_position, mirror):
		return {"visible": false, "distance_to_glass": distance_to_glass, "force_opaque": false}

	return {"visible": true, "distance_to_glass": distance_to_glass, "force_opaque": false}


func _prune_invalid_mirrors() -> void:
	var idx: int = _mirrors.size() - 1
	while idx >= 0:
		var m: Mirror3D = _mirrors[idx]
		if m == null or not is_instance_valid(m) or not m.is_inside_tree():
			_mirrors.remove_at(idx)
		idx -= 1


func _rebuild_reflection_chains(
	visible_outers: Array[Mirror3D],
	candidate_inners: Array[Mirror3D]
) -> void:
	_chains_by_outer.clear()

	for outer: Mirror3D in visible_outers:
		var chains: Array = []
		var single_chain: Array[Mirror3D] = [outer]
		chains.append(single_chain)

		var cam: Camera3D = outer._get_active_camera()
		if not is_instance_valid(cam):
			_chains_by_outer[outer] = chains
			continue

		var obs_pos: Vector3 = outer.get_observer_position(cam)

		# Longer chains: [inner, ..., outer]. Each chain extends a valid chain one size shorter
		# by putting one more mirror in front of its innermost mirror.
		var shorter_chains: Array = [chains[0]]
		for _chain_size: int in range(2, _get_chain_depth() + 1):
			var longer_chains: Array = []
			for existing: Array in shorter_chains:
				for innermost: Mirror3D in candidate_inners:
					if innermost == existing[0]:
						continue
					var chain: Array[Mirror3D] = [innermost]
					chain.append_array(existing)
					if _is_chain_geometrically_valid(chain, obs_pos):
						longer_chains.append(chain)
			chains.append_array(longer_chains)
			shorter_chains = longer_chains

		_chains_by_outer[outer] = chains


## Longest chain of mirrors built for linking and drawing.
func _get_chain_depth() -> int:
	return maxi(render_depth, MIN_LINK_DEPTH)


func _schedule_viewports(
	visible_outers: Array[Mirror3D],
	outer_distances: Dictionary[Mirror3D, float]
) -> void:
	var visible_outer_set: Dictionary[Mirror3D, bool] = {}
	var sorted_outers: Array[Mirror3D] = visible_outers.duplicate()
	for outer: Mirror3D in sorted_outers:
		visible_outer_set[outer] = true
	# Most centered outer mirrors first, so their views win when a mirror runs out of slots.
	sorted_outers.sort_custom(func(a: Mirror3D, b: Mirror3D) -> bool:
		return _get_outer_mirror_view_alignment(a) > _get_outer_mirror_view_alignment(b)
	)

	# One reflected view per chain [inner, ..., outer] whose reflection is inside the player's frustum,
	# up to render_depth mirrors deep. Shorter chains are listed first so they win slots over longer ones.
	var keys_by_mirror: Dictionary[Mirror3D, PackedStringArray] = {}
	var chains_by_mirror: Dictionary[Mirror3D, Array] = {}
	# Views that must also draw other mirrors' glass, because a longer chain is seen through them.
	var nested_keys_by_mirror: Dictionary[Mirror3D, PackedStringArray] = {}
	for chain_size: int in range(2, render_depth + 1):
		for outer: Mirror3D in sorted_outers:
			for chain: Array in _chains_by_outer.get(outer, []):
				if chain.size() != chain_size:
					continue
				if not _is_chain_reflection_in_player_frustum(chain):
					continue
				var inner_m: Mirror3D = chain[0]
				if not keys_by_mirror.has(inner_m):
					keys_by_mirror[inner_m] = PackedStringArray()
					chains_by_mirror[inner_m] = []
				keys_by_mirror[inner_m].append(Mirror3D.reflected_view_key(_get_view_path(chain)))
				chains_by_mirror[inner_m].append(chain)
				if chain_size >= 3:
					var seen_through: Mirror3D = chain[1]
					if not nested_keys_by_mirror.has(seen_through):
						nested_keys_by_mirror[seen_through] = PackedStringArray()
					nested_keys_by_mirror[seen_through].append(
						Mirror3D.reflected_view_key(_get_view_path(chain.slice(1)))
					)

	# Fast path: no visible outer mirror shows an on-screen nested mirror right now.
	if keys_by_mirror.is_empty():
		for m: Mirror3D in _mirrors:
			m.freeze_reflected_view(false)
		for outer: Mirror3D in sorted_outers:
			outer.set_direct_viewport_active(true, false, outer_distances.get(outer, -1.0), false)
		return

	var slots_by_mirror: Dictionary[Mirror3D, PackedInt32Array] = {}
	var used_slots_by_mirror: Dictionary[Mirror3D, Array] = {}
	for m: Mirror3D in keys_by_mirror:
		slots_by_mirror[m] = m.assign_reflected_slots(keys_by_mirror[m])
		var used: Array[bool] = []
		used.resize(Mirror3D.MAX_REFLECTED_VIEWS)
		used.fill(false)
		used_slots_by_mirror[m] = used

	# Shorter chains first: a view of chain [A, B, ..., outer] is drawn from the camera of B's view for
	# [B, ..., outer], so that view must be placed before A's view can use its camera as the viewpoint.
	for chain_size: int in range(2, render_depth + 1):
		for m: Mirror3D in keys_by_mirror:
			var keys: PackedStringArray = keys_by_mirror[m]
			var chains: Array = chains_by_mirror[m]
			var slots: PackedInt32Array = slots_by_mirror[m]
			for i: int in keys.size():
				var chain: Array = chains[i]
				if chain.size() != chain_size or slots[i] < 0:
					continue
				if _configure_chain_view(
					m,
					chain,
					slots[i],
					nested_keys_by_mirror.get(m, PackedStringArray()),
					keys[i],
					visible_outer_set
				):
					used_slots_by_mirror[m][slots[i]] = true

	for m: Mirror3D in _mirrors:
		if used_slots_by_mirror.has(m):
			var any_used: bool = false
			for slot: int in Mirror3D.MAX_REFLECTED_VIEWS:
				if used_slots_by_mirror[m][slot]:
					any_used = true
				else:
					m.release_reflected_slot(slot)
			if not any_used:
				m.freeze_reflected_view(false)
		else:
			m.freeze_reflected_view(false)
		if visible_outer_set.has(m):
			m.set_direct_viewport_active(true, false, outer_distances.get(m, -1.0), false)


## Returns the mirrors a reflected view of chain[0] is drawn through, outer mirror first:
## [outer] for [inner, outer], [outer, middle] for [inner, middle, outer], and so on.
func _get_view_path(chain: Array) -> Array:
	var path: Array = chain.slice(1)
	path.reverse()
	return path


# Renders one reflected view of chain[0] for the chain [inner, ..., outer].
# The view uses the viewpoint of the camera that draws this glass, combines the pigments of every
# mirror in the chain (RYB additive mixing), and keeps the inner mirror's own reveal/dissolve type.
func _configure_chain_view(
	inner_m: Mirror3D,
	chain: Array,
	slot: int,
	nested_keys: PackedStringArray,
	key: String,
	visible_outer_set: Dictionary[Mirror3D, bool]
) -> bool:
	var observer_pos: Vector3
	if chain.size() == 2:
		observer_pos = _get_reflected_observer_for_outer(chain[1])
	else:
		# The glass is drawn inside the next mirror's own reflected view, so use that view's camera.
		var seen_through: Mirror3D = chain[1]
		var parent_key: String = Mirror3D.reflected_view_key(_get_view_path(chain.slice(1)))
		var parent_camera: Camera3D = seen_through.get_rendering_reflected_camera(parent_key)
		if parent_camera == null:
			return false
		observer_pos = parent_camera.global_position

	var dist_to_glass: float = inner_m.get_distance_to_glass(observer_pos)
	if not visible_outer_set.has(inner_m):
		var outer_cam: Camera3D = (chain[chain.size() - 1] as Mirror3D)._get_active_camera()
		if is_instance_valid(outer_cam):
			inner_m.update_reflected_resolution_for_camera(outer_cam, dist_to_glass)

	var within_range: bool = inner_m.is_within_activation_distance(dist_to_glass)
	var mixed_pigment: Pigments.Pigment = Pigments.mix_mirror_chain_pigment(chain)
	var mixed_mask: int = Pigments.compute_mirror_cull_mask(
		mixed_pigment,
		inner_m.mirror_type == Mirror3D.MirrorType.REVEAL
	)
	inner_m.configure_reflected_view(
		observer_pos,
		mixed_mask,
		within_range and nested_keys.has(key),
		mixed_pigment,
		slot
	)
	return true


func _has_unoccluded_sightline_to_mirror(observer_pos: Vector3, mirror: Mirror3D) -> bool:
	if mirror == null or mirror._mirror_quad == null:
		return false
	var world: World3D = mirror.get_world_3d()
	if world == null or world.direct_space_state == null:
		return true
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state

	var exclude: Array = []
	if is_instance_valid(mirror.player):
		exclude.append(mirror.player.get_rid())
	Pigments.append_mirror_collision_rids(mirror, exclude)

	var half: Vector2 = mirror.get_world_size() * 0.5
	var quad_basis: Basis = mirror._mirror_quad.global_basis.orthonormalized()
	var quad_origin: Vector3 = mirror._mirror_quad.global_position
	var right_vec: Vector3 = quad_basis.x * half.x
	var up_vec: Vector3 = quad_basis.y * half.y

	for sample: Vector2 in DIRECT_SIGHTLINE_SAMPLES:
		var sample_pt: Vector3 = quad_origin + right_vec * sample.x + up_vec * sample.y
		if not Pigments.is_segment_occluded(
			space_state,
			observer_pos,
			sample_pt,
			Pigments.REAL_WORLD_OCCLUSION_MASK,
			exclude
		):
			return true
	return false


## Returns true when chain[0]'s reflected glass across chain[1..k-1] lies inside the outer mirror's player frustum.
func _is_chain_reflection_in_player_frustum(chain: Array) -> bool:
	var count: int = chain.size()
	if count < 2:
		return true
	var outer: Mirror3D = chain[count - 1] as Mirror3D
	if outer == null:
		return false
	if outer.always_active:
		return true
	var cam: Camera3D = outer._get_active_camera()
	if not is_instance_valid(cam):
		return true
	var poly: PackedVector3Array = _get_mirror_quad_corners(chain[0] as Mirror3D)
	if poly.is_empty():
		return false
	for j: int in range(1, count):
		var m: Mirror3D = chain[j] as Mirror3D
		var min_dist: float = maxf(m.cull_near, 0.01)
		poly = _clip_polygon_to_plane(poly, m.get_mirror_origin(), m.get_mirror_normal(), min_dist)
		if poly.is_empty():
			return false
		for p_idx: int in poly.size():
			poly[p_idx] = m.reflect_point(poly[p_idx])
	for plane: Plane in outer.get_camera_frustum_planes(cam):
		poly = outer._clip_poly_against_frustum_plane(poly, plane)
		if poly.is_empty():
			return false
	return true


func _get_outer_mirror_view_alignment(outer: Mirror3D) -> float:
	if outer == null:
		return -1.0
	var cam: Camera3D = outer._get_active_camera()
	if not is_instance_valid(cam):
		return 0.0
	var to_mirror: Vector3 = (outer.get_mirror_origin() - cam.global_position).normalized()
	return (-cam.global_basis.z).dot(to_mirror)


func _get_reflected_observer_for_outer(outer: Mirror3D) -> Vector3:
	if outer._mirror_camera != null:
		return outer._mirror_camera.global_position
	var cam: Camera3D = outer._get_active_camera()
	if is_instance_valid(cam):
		return outer.reflect_point(outer.get_observer_position(cam))
	return outer.get_mirror_origin()


## Checks whether light from chain[0] can bounce sequentially through chain[1..k-1]
## and reach observer_pos across each mirror's reflecting front face without rendered occlusion.
func _is_chain_geometrically_valid(chain: Array[Mirror3D], observer_pos: Vector3) -> bool:
	var count: int = chain.size()
	if count < 2:
		return true

	# 1. Compute unfolded observer positions from outermost mirror down to innermost mirror,
	# requiring every bounce to face the mirror's reflecting front side and every mirror we look
	# through (chain[1..k-1]) to be within its unfolded activation distance.
	var observers: Array[Vector3] = []
	observers.resize(count)
	observers[count - 1] = observer_pos

	var idx: int = count - 1
	while idx >= 1:
		var m: Mirror3D = chain[idx]
		var dist_to_plane: float = (observers[idx] - m.get_mirror_origin()).dot(m.get_mirror_normal())
		if dist_to_plane <= PLANE_EPSILON:
			return false
		if not m.is_within_activation_distance(m.get_distance_to_glass(observers[idx])):
			return false
		observers[idx - 1] = m.reflect_point(observers[idx])
		idx -= 1

	var innermost: Mirror3D = chain[0]
	var innermost_dist: float = (
		(observers[0] - innermost.get_mirror_origin()).dot(innermost.get_mirror_normal())
	)
	if innermost_dist <= PLANE_EPSILON:
		return false

	# 2. Unfold chain[0]'s quad corners across each subsequent mirror in the chain,
	# clipping to each mirror's reflecting front half-space and checking 2D projection overlap.
	var poly: PackedVector3Array = _get_mirror_quad_corners(innermost)
	if poly.is_empty():
		return false

	for j: int in range(1, count):
		var receiving: Mirror3D = chain[j]
		var obs_pos: Vector3 = observers[j]
		var plane_origin: Vector3 = receiving.get_mirror_origin()
		var plane_normal: Vector3 = receiving.get_mirror_normal()
		var obs_signed_dist: float = (obs_pos - plane_origin).dot(plane_normal)
		if obs_signed_dist <= PLANE_EPSILON:
			return false

		var min_dist: float = maxf(receiving.cull_near, 0.01)

		poly = _clip_polygon_to_plane(poly, plane_origin, plane_normal, min_dist)
		if poly.is_empty():
			return false

		if not _any_point_within_distance(poly, plane_origin, receiving.cull_far):
			return false

		var reflected_obs: Vector3 = observers[j - 1]
		if not _projected_polygon_overlaps_quad(poly, reflected_obs, receiving):
			return false

		if j < count - 1:
			for p_idx: int in range(poly.size()):
				poly[p_idx] = receiving.reflect_point(poly[p_idx])

	# 3. Verify that consecutive mirrors have an unoccluded front-face sightline in the
	# reflected-world of the governing sub-chain (so dissolved manifest objects do not block chains).
	for i: int in range(count - 1):
		if not _is_chain_segment_unoccluded(chain, i):
			return false

	return true


func _is_chain_segment_unoccluded(chain: Array[Mirror3D], seg_idx: int) -> bool:
	var mirror_a: Mirror3D = chain[seg_idx]
	var mirror_b: Mirror3D = chain[seg_idx + 1]
	if mirror_a == null or mirror_b == null or mirror_a._mirror_quad == null or mirror_b._mirror_quad == null:
		return false
	var world: World3D = mirror_a.get_world_3d()
	if world == null or world.direct_space_state == null:
		return true
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state

	var sub_chain: Array = chain.slice(seg_idx + 1)
	var governing_mirror: Mirror3D = sub_chain[0] as Mirror3D
	var mixed_pigment: Pigments.Pigment = Pigments.mix_mirror_chain_pigment(sub_chain)
	var is_reveal: bool = governing_mirror.mirror_type == Mirror3D.MirrorType.REVEAL
	var segment_mask: int = (
		Pigments.compute_mirror_cull_mask(mixed_pigment, is_reveal)
		& Pigments.REFLECTED_OCCLUSION_MASK
	)

	var exclude: Array = []
	if is_instance_valid(mirror_a.player):
		exclude.append(mirror_a.player.get_rid())
	elif is_instance_valid(mirror_b.player):
		exclude.append(mirror_b.player.get_rid())
	Pigments.append_mirror_collision_rids(mirror_a, exclude)
	Pigments.append_mirror_collision_rids(mirror_b, exclude)

	var a_origin: Vector3 = mirror_a.get_mirror_origin()
	var a_normal: Vector3 = mirror_a.get_mirror_normal()
	var b_origin: Vector3 = mirror_b.get_mirror_origin()
	var b_normal: Vector3 = mirror_b.get_mirror_normal()
	var samples_a: PackedVector3Array = _get_mirror_sample_points(mirror_a, CHAIN_SIGHTLINE_SAMPLES)
	var samples_b: PackedVector3Array = _get_mirror_sample_points(mirror_b, CHAIN_SIGHTLINE_SAMPLES)

	for pt_a: Vector3 in samples_a:
		if (pt_a - b_origin).dot(b_normal) <= PLANE_EPSILON:
			continue
		for pt_b: Vector3 in samples_b:
			if (pt_b - a_origin).dot(a_normal) <= PLANE_EPSILON:
				continue
			if not Pigments.is_segment_occluded(space_state, pt_a, pt_b, segment_mask, exclude):
				return true

	return false


func _get_mirror_sample_points(mirror: Mirror3D, offsets: Array[Vector2]) -> PackedVector3Array:
	var points := PackedVector3Array()
	if mirror == null or mirror._mirror_quad == null:
		return points
	var half: Vector2 = mirror.get_world_size() * 0.5
	var quad_basis: Basis = mirror._mirror_quad.global_basis.orthonormalized()
	var quad_origin: Vector3 = mirror._mirror_quad.global_position
	var right_vec: Vector3 = quad_basis.x * half.x
	var up_vec: Vector3 = quad_basis.y * half.y
	points.resize(offsets.size())
	for i: int in offsets.size():
		var sample: Vector2 = offsets[i]
		points[i] = quad_origin + right_vec * sample.x + up_vec * sample.y
	return points


func _get_mirror_quad_corners(mirror: Mirror3D) -> PackedVector3Array:
	if mirror == null or mirror._mirror_quad == null:
		return PackedVector3Array()
	var half: Vector2 = mirror.get_world_size() * 0.5
	var quad_basis: Basis = mirror._mirror_quad.global_basis.orthonormalized()
	var quad_origin: Vector3 = mirror._mirror_quad.global_position
	return PackedVector3Array([
		quad_origin + quad_basis * Vector3(-half.x, -half.y, 0.0),
		quad_origin + quad_basis * Vector3(half.x, -half.y, 0.0),
		quad_origin + quad_basis * Vector3(half.x, half.y, 0.0),
		quad_origin + quad_basis * Vector3(-half.x, half.y, 0.0),
	])


func _clip_polygon_to_plane(
	poly: PackedVector3Array,
	plane_origin: Vector3,
	outward_normal: Vector3,
	min_dist: float
) -> PackedVector3Array:
	var result := PackedVector3Array()
	var count: int = poly.size()
	if count == 0:
		return result

	for i: int in range(count):
		var current: Vector3 = poly[i]
		var next: Vector3 = poly[(i + 1) % count]
		var d_curr: float = (current - plane_origin).dot(outward_normal) - min_dist
		var d_next: float = (next - plane_origin).dot(outward_normal) - min_dist

		var curr_inside: bool = d_curr >= 0.0
		var next_inside: bool = d_next >= 0.0

		if curr_inside:
			result.append(current)
		if curr_inside != next_inside:
			var t: float = d_curr / (d_curr - d_next)
			result.append(current.lerp(next, clampf(t, 0.0, 1.0)))

	return result


func _any_point_within_distance(
	poly: PackedVector3Array,
	origin: Vector3,
	max_distance: float
) -> bool:
	var max_sq: float = max_distance * max_distance
	var count: int = poly.size()
	for i: int in range(count):
		if poly[i].distance_squared_to(origin) <= max_sq:
			return true
		var next: Vector3 = poly[(i + 1) % count]
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(origin, poly[i], next)
		if closest.distance_squared_to(origin) <= max_sq:
			return true
	return false


func _projected_polygon_overlaps_quad(
	poly: PackedVector3Array,
	reflected_observer: Vector3,
	receiving: Mirror3D
) -> bool:
	if receiving._mirror_quad == null:
		return false

	var quad_basis: Basis = receiving._mirror_quad.global_basis.orthonormalized()
	var quad_origin: Vector3 = receiving._mirror_quad.global_position
	var inv_plane := Transform3D(quad_basis, quad_origin).affine_inverse()

	var local_obs: Vector3 = inv_plane * reflected_observer
	var min_x: float = INF
	var max_x: float = -INF
	var min_y: float = INF
	var max_y: float = -INF
	var valid_points: int = 0

	for world_pt: Vector3 in poly:
		var local_pt: Vector3 = inv_plane * world_pt
		var dz: float = local_pt.z - local_obs.z
		if absf(dz) <= PLANE_EPSILON:
			continue
		var t: float = -local_obs.z / dz
		if t <= 0.0 or t >= 1.0:
			continue
		var proj_x: float = local_obs.x + t * (local_pt.x - local_obs.x)
		var proj_y: float = local_obs.y + t * (local_pt.y - local_obs.y)
		min_x = minf(min_x, proj_x)
		max_x = maxf(max_x, proj_x)
		min_y = minf(min_y, proj_y)
		max_y = maxf(max_y, proj_y)
		valid_points += 1

	if valid_points == 0:
		return false

	var half: Vector2 = receiving.get_world_size() * 0.5
	return (
		max_x >= -half.x
		and min_x <= half.x
		and max_y >= -half.y
		and min_y <= half.y
	)
