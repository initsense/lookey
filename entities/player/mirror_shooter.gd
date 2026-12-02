extends Node
## Shoots the reflection under the crosshair, and cycles the color of a mirror that allows it.
## Right mouse button moves a colored object between the mirror and the world.
## C changes the color of the mirror you are looking at, when that mirror allows it.


@onready var _player: CharacterBody3D = get_parent() as CharacterBody3D


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event.is_action_pressed(&"shoot_mirror"):
		shoot()
	elif event.is_action_pressed(&"cycle_mirror_color"):
		cycle_mirror_color()


## Shoots through the mirrors under the crosshair and swaps the entity that is hit.
func shoot() -> void:
	var camera: Camera3D = _camera()
	if camera == null:
		return
	var hit: Dictionary = MirrorManager.trace_shot(camera, _shot_exclude())
	var entity: PigmentEntity = hit.get("entity") as PigmentEntity
	if entity == null:
		return
	entity.toggle_manifest_state()


## Cycles the pigment of the mirror the crosshair is pointing at, when that mirror allows it.
func cycle_mirror_color() -> void:
	var camera: Camera3D = _camera()
	if camera == null:
		return
	var mirror: Mirror3D = MirrorManager.find_mirror_under_crosshair(camera, _shot_exclude())
	if mirror == null or not mirror.can_change_color:
		return
	mirror.cycle_pigment()


func _camera() -> Camera3D:
	if _player == null or not is_instance_valid(_player):
		return null
	return _player.get_node_or_null("CamHolder/Camera3D") as Camera3D


func _shot_exclude() -> Array:
	var exclude: Array = []
	if _player != null and is_instance_valid(_player):
		exclude.append(_player.get_rid())
	var grab: Node = _player.get_node_or_null("Grab") if _player != null else null
	if grab != null and grab.has_method(&"excluded_probe_rids"):
		for rid: RID in grab.call(&"excluded_probe_rids"):
			if not exclude.has(rid):
				exclude.append(rid)
	return exclude
