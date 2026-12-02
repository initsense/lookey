class_name Pigments
extends RefCounted
## Single source of truth for the pigment system: the pigment→layer and
## pigment→color tables shared by Mirror3D and PigmentEntity, plus
## compatibility and mirror cull-mask helpers.


enum Pigment { WHITE, RED, BLUE, GREEN, YELLOW, VIOLET, ORANGE }

## Layer shift for the hidden-entity variant of a pigment.
const INVISIBLE_SHIFT: int = 10

const WORLD_GEOMETRY_LAYER: int = 1
const PLAYER_LAYER: int = 2
const ENTITY_COLLIDER_LAYER: int = 12

## Manifest pigment layers 3..9 (red..white).
const MANIFEST_PIGMENT_MASK: int = (
	(1 << 2) | (1 << 3) | (1 << 4) | (1 << 5) | (1 << 6) | (1 << 7) | (1 << 8)
)

## Hidden pigment layers 13..19.
const HIDDEN_PIGMENT_MASK: int = (
	(1 << 12) | (1 << 13) | (1 << 14) | (1 << 15) | (1 << 16) | (1 << 17) | (1 << 18)
)

## Both manifest and hidden pigment layers (3..9 and 13..19).
const ALL_PIGMENT_LAYERS_MASK: int = MANIFEST_PIGMENT_MASK | HIDDEN_PIGMENT_MASK

## Bitmask for the shared solid entity collider layer (layer 12).
const ENTITY_COLLIDER_MASK: int = 1 << (ENTITY_COLLIDER_LAYER - 1)

## Default endpoint inset (in meters) used by segment occlusion raycasts.
const DEFAULT_OCCLUSION_EPSILON: float = 0.01

## Safety cap on non-blocking pigment bodies skipped along a single raycast segment.
const MAX_OCCLUSION_PASSTHROUGH_HITS: int = 16

## Layers 1–20 with the hidden-entity layers removed. Real-world cameras use this
## so a hidden-entity is invisible in the room and shows up only inside a compatible mirror.
const REAL_WORLD_CAMERA_CULL_MASK: int = 0xFFFFF & ~HIDDEN_PIGMENT_MASK

## Real-world occlusion: world geometry + manifest pigment layers.
const REAL_WORLD_OCCLUSION_MASK: int = (1 << (WORLD_GEOMETRY_LAYER - 1)) | MANIFEST_PIGMENT_MASK

## Reflected-world occlusion candidate bits (intersected with mirror.cull_mask).
const REFLECTED_OCCLUSION_MASK: int = (
	(1 << (WORLD_GEOMETRY_LAYER - 1)) | MANIFEST_PIGMENT_MASK | HIDDEN_PIGMENT_MASK
)


## Base render/collision layer of each pigment (without INVISIBLE_SHIFT).
const LAYERS: Dictionary[Pigment, int] = {
	Pigment.WHITE: 9,
	Pigment.RED: 3,
	Pigment.BLUE: 4,
	Pigment.GREEN: 5,
	Pigment.YELLOW: 6,
	Pigment.VIOLET: 7,
	Pigment.ORANGE: 8,
}


## Albedo color of each pigment material.
const COLORS: Dictionary[Pigment, Color] = {
	Pigment.WHITE: Color(1, 1, 1),
	Pigment.RED: Color(1, 0, 0),
	Pigment.BLUE: Color(0, 0, 1),
	Pigment.GREEN: Color(0, 1, 0),
	Pigment.YELLOW: Color(1, 1, 0),
	Pigment.VIOLET: Color(1, 0, 1),
	Pigment.ORANGE: Color(1, 0.5, 0),
}


## 3-bit RYB primary color mask for each pigment (Red = 1, Yellow = 2, Blue = 4).
const PRIMARY_BITS: Dictionary[Pigment, int] = {
	Pigment.RED: 0b001,
	Pigment.YELLOW: 0b010,
	Pigment.BLUE: 0b100,
	Pigment.ORANGE: 0b011,
	Pigment.GREEN: 0b110,
	Pigment.VIOLET: 0b101,
	Pigment.WHITE: 0b111,
}


## Maps a 3-bit RYB primary color mask back to its matching Pigment.
const BITS_TO_PIGMENT: Dictionary[int, Pigment] = {
	0b001: Pigment.RED,
	0b010: Pigment.YELLOW,
	0b100: Pigment.BLUE,
	0b011: Pigment.ORANGE,
	0b110: Pigment.GREEN,
	0b101: Pigment.VIOLET,
	0b111: Pigment.WHITE,
}


## Combines two pigments using RYB additive color mixing (for example, Yellow + Blue = Green).
static func mix_pigments(a: Pigment, b: Pigment) -> Pigment:
	var combined_bits: int = PRIMARY_BITS.get(a, 0b111) | PRIMARY_BITS.get(b, 0b111)
	return BITS_TO_PIGMENT.get(combined_bits, Pigment.WHITE)


## Combines the pigments of all mirrors along a reflection chain [innermost, ..., outer].
static func mix_mirror_chain_pigment(chain: Array) -> Pigment:
	if chain.is_empty():
		return Pigment.WHITE
	var first_mirror: Object = chain[0]
	var mixed: Pigment = first_mirror.get(&"pigment") as Pigment if first_mirror != null else Pigment.WHITE
	for i: int in range(1, chain.size()):
		var next_mirror: Object = chain[i]
		if next_mirror != null:
			mixed = mix_pigments(mixed, next_mirror.get(&"pigment") as Pigment)
	return mixed


## Returns true when the mirror pigment can affect the entity pigment.
static func is_compatible(mirror_pigment: Pigment, entity_pigment: Pigment) -> bool:
	return (
		mirror_pigment == Pigment.WHITE
		or entity_pigment == Pigment.WHITE
		or mirror_pigment == entity_pigment
	)


## Hides every hidden-entity layer from a camera that draws the real world.
static func hide_hidden_entities_from_camera(camera: Camera3D) -> void:
	if camera == null:
		return
	camera.cull_mask &= ~HIDDEN_PIGMENT_MASK


## Returns the 1-based render/collision layer for a pigment entity state.
static func get_entity_layer(pigment: Pigment, is_hidden: bool) -> int:
	var layer: int = LAYERS[pigment]
	if is_hidden:
		layer += INVISIBLE_SHIFT
	return layer


## Builds the SubViewport camera cull mask for a mirror of `mirror_pigment`.
## World geometry, the player, and the hidden layer of every compatible pigment are included.
## Manifest layers are left out, so an entity in the world is drawn by its reflection ghost instead.
static func compute_mirror_cull_mask(mirror_pigment: Pigment) -> int:
	var mask: int = (
		(1 << (WORLD_GEOMETRY_LAYER - 1))
		| (1 << (PLAYER_LAYER - 1))
	)
	for pigment: Pigment in Pigment.values():
		if is_compatible(mirror_pigment, pigment):
			mask |= 1 << (get_entity_layer(pigment, true) - 1)
	return mask


## Physics mask for a mirror shot seen through mirrors of `mirror_pigment`.
## World geometry plus both layers of every compatible pigment. Layer 12 is added by cast_segment.
static func compute_shot_mask(mirror_pigment: Pigment) -> int:
	var mask: int = 1 << (WORLD_GEOMETRY_LAYER - 1)
	for pigment: Pigment in Pigment.values():
		if is_compatible(mirror_pigment, pigment):
			mask |= 1 << (get_entity_layer(pigment, false) - 1)
			mask |= 1 << (get_entity_layer(pigment, true) - 1)
	return mask


## Returns the first blocking hit along the segment from `from` to `to`, or an empty dictionary
## when nothing blocks it. Pigment bodies whose layer is outside `target_mask` are skipped.
## A non-pigment body on layer 1 or layer 12 blocks. Endpoints are inset by `epsilon`, and
## `hit_from_inside` stays false so a ray started inside a shape matches backface culling.
## When the passthrough cap is hit, the result is `{ "blocked": true }` with no collider.
static func cast_segment(
	space_state: PhysicsDirectSpaceState3D,
	from: Vector3,
	to: Vector3,
	target_mask: int,
	exclude: Array,
	epsilon: float = DEFAULT_OCCLUSION_EPSILON
) -> Dictionary:
	if space_state == null:
		return {}
	var offset: Vector3 = to - from
	var length: float = offset.length()
	if length <= epsilon * 2.0:
		return {}

	var dir: Vector3 = offset / length
	var query := PhysicsRayQueryParameters3D.create(from + dir * epsilon, to - dir * epsilon)
	query.collision_mask = target_mask | ENTITY_COLLIDER_MASK
	query.collide_with_areas = false
	query.hit_from_inside = false
	query.exclude = exclude

	var working_exclude: Array = exclude
	var copied_exclude: bool = false
	for _attempt: int in range(MAX_OCCLUSION_PASSTHROUGH_HITS):
		var hit: Dictionary = space_state.intersect_ray(query)
		if hit.is_empty():
			return {}
		var collider := hit.get("collider") as CollisionObject3D
		if collider == null or not is_instance_valid(collider):
			return {"blocked": true}
		var col_layer: int = collider.collision_layer
		if (col_layer & ALL_PIGMENT_LAYERS_MASK) != 0:
			if (col_layer & target_mask) != 0:
				return hit
			if not copied_exclude:
				working_exclude = exclude.duplicate()
				copied_exclude = true
			working_exclude.append(hit["rid"])
			query.exclude = working_exclude
			continue
		return hit

	return {"blocked": true}


## Returns true when the segment from `from` to `to` is blocked by an obstacle visible under
## `target_mask`, or by a non-pigment solid collider on layer 1 or layer 12.
static func is_segment_occluded(
	space_state: PhysicsDirectSpaceState3D,
	from: Vector3,
	to: Vector3,
	target_mask: int,
	exclude: Array,
	epsilon: float = DEFAULT_OCCLUSION_EPSILON
) -> bool:
	return not cast_segment(space_state, from, to, target_mask, exclude, epsilon).is_empty()


## Appends all live CollisionObject3D RIDs belonging to `mirror` (including any ancestor
## physics body or Grabbable-converted RigidBody3D) into `into` without duplicates.
static func append_mirror_collision_rids(mirror: Node, into: Array) -> void:
	if mirror == null or not is_instance_valid(mirror):
		return
	var ancestor: Node = mirror.get_parent()
	while ancestor != null:
		if ancestor is CollisionObject3D:
			var ancestor_rid: RID = (ancestor as CollisionObject3D).get_rid()
			if not into.has(ancestor_rid):
				into.append(ancestor_rid)
			break
		ancestor = ancestor.get_parent()
	_append_owned_mirror_body_rids(mirror, mirror, into)


static func _append_owned_mirror_body_rids(node: Node, mirror_root: Node, into: Array) -> void:
	for child: Node in node.get_children():
		if not is_instance_valid(child) or child is Viewport:
			continue
		if child != mirror_root and (
			child.is_in_group(&"pigment_entities")
			or (child.get_node_or_null("Interaction") != null and child.get_node_or_null("MirrorNotifier") != null)
		):
			continue
		if child is CollisionObject3D:
			var rid: RID = (child as CollisionObject3D).get_rid()
			if not into.has(rid):
				into.append(rid)
		if child.has_method(&"get_body"):
			var grab_body := child.call(&"get_body") as CollisionObject3D
			if grab_body != null and is_instance_valid(grab_body):
				var grab_rid: RID = grab_body.get_rid()
				if not into.has(grab_rid):
					into.append(grab_rid)
		_append_owned_mirror_body_rids(child, mirror_root, into)
