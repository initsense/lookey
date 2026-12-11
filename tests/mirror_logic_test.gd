extends GdUnitTestSuite
## Pigment tables, mirror cull masks, mirror shots, occlusion, and the move between the mirror and the world.


const MIRROR_SCENE := preload("res://entities/mirror/mirror.tscn")
const PLAYER_SCENE := preload("res://entities/player/player.tscn")
const PIGMENT_ENTITY_SCRIPT := preload("res://scripts/pigment_entity.gd")


func after_test() -> void:
	# Tests change the render depth and editor-mode flag on the MirrorManager autoload, so put them back.
	MirrorManager.render_depth = MirrorManager.DEFAULT_RENDER_DEPTH
	MirrorManager._editor_hint_override = 0


func test_tables() -> void:
	for pigment: Pigments.Pigment in Pigments.Pigment.values():
		assert_bool(Pigments.LAYERS.has(pigment)).is_true()
		assert_bool(Pigments.COLORS.has(pigment)).is_true()


func test_shot_hint_shows_which_way_the_reflection_will_move() -> void:
	var root := Node3D.new()
	add_child(root)
	var player: CharacterBody3D = PLAYER_SCENE.instantiate()
	player.name = "Player"
	root.add_child(player)
	player.global_position = Vector3(0.0, 0.0, -2.0)
	player.rotation = Vector3.ZERO
	var camera: Camera3D = player.get_node("CamHolder/Camera3D") as Camera3D
	camera.make_current()
	var entity: PigmentEntity = _spawn_object(root, Pigments.Pigment.BLUE, true, Vector3(0.0, 1.2, 0.5))
	var mirror: Mirror3D = MIRROR_SCENE.instantiate()
	mirror.name = "Mirror"
	mirror.pigment = Pigments.Pigment.BLUE
	mirror.size = Vector2(3.0, 2.5)
	mirror.always_active = true
	root.add_child(mirror)
	_place_mirror_glass(mirror, Vector3(0.0, 1.5, 3.0), Vector3(0.0, PI, 0.0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	var hint: ShotHint = player.get_node("Crosshair/ShotHint") as ShotHint
	var shooter: Node = player.get_node("MirrorShooter")
	var saved := camera.global_transform
	camera.look_at_from_position(camera.global_position, mirror.reflect_point(entity.get_world_center()), Vector3.UP)
	shooter.call(&"refresh_shot_hint")
	assert_int(hint.aim).is_equal(ShotHint.Aim.INTO_WORLD)
	assert_that(hint.pigment_color).is_equal(Pigments.COLORS[Pigments.Pigment.BLUE])

	# Step the object off the camera-to-glass line before it becomes solid, or its real body blocks the shot.
	entity.global_position = Vector3(1.6, 1.2, 1.0)
	entity.make_manifest()
	await get_tree().physics_frame
	camera.look_at_from_position(camera.global_position, mirror.reflect_point(entity.get_world_center()), Vector3.UP)
	shooter.call(&"refresh_shot_hint")
	assert_int(hint.aim).is_equal(ShotHint.Aim.INTO_MIRROR)

	entity.global_position = Vector3(40.0, 1.2, 0.5)
	await get_tree().physics_frame
	shooter.call(&"refresh_shot_hint")
	assert_int(hint.aim).is_equal(ShotHint.Aim.NONE)
	camera.global_transform = saved
	root.free()


func test_pigment_material_files_match_pigment_colors() -> void:
	for pigment: Pigments.Pigment in Pigments.Pigment.values():
		assert_bool(PigmentEntity.PIGMENT_MATERIALS.has(pigment)).is_true()
		var material: StandardMaterial3D = PigmentEntity.PIGMENT_MATERIALS[pigment]
		assert_that(material.albedo_color).is_equal(Pigments.COLORS[pigment])


func test_entity_layers() -> void:
	assert_int(Pigments.LAYERS[Pigments.Pigment.WHITE]).is_equal(9)
	for pigment: Pigments.Pigment in Pigments.Pigment.values():
		var manifest: int = Pigments.get_entity_layer(pigment, false)
		var hidden: int = Pigments.get_entity_layer(pigment, true)
		assert_int(manifest).is_greater_equal(3)
		assert_int(manifest).is_less_equal(9)
		assert_int(hidden).is_equal(manifest + Pigments.INVISIBLE_SHIFT)
		assert_int(hidden).is_greater_equal(13)
		assert_int(hidden).is_less_equal(19)
		assert_int(manifest).is_not_equal(Pigments.WORLD_GEOMETRY_LAYER)
		assert_int(manifest).is_not_equal(Pigments.PLAYER_LAYER)
		assert_int(manifest).is_not_equal(Pigments.ENTITY_COLLIDER_LAYER)
		assert_int(hidden).is_not_equal(Pigments.WORLD_GEOMETRY_LAYER)
		assert_int(hidden).is_not_equal(Pigments.PLAYER_LAYER)
		assert_int(hidden).is_not_equal(Pigments.ENTITY_COLLIDER_LAYER)


func test_set_layer_bit() -> void:
	var ray := RayCast3D.new()
	ray.collision_mask = 0
	LayerUtils.set_layer_bit(ray, &"collision_mask", 3, true)
	assert_int(ray.collision_mask).is_equal(0b100)
	LayerUtils.set_layer_bit(ray, &"collision_mask", 1, true)
	assert_int(ray.collision_mask).is_equal(0b101)
	LayerUtils.set_layer_bit(ray, &"collision_mask", 3, false)
	assert_int(ray.collision_mask).is_equal(0b001)
	ray.free()


func test_mirror_transform() -> void:
	var mirror_transform: Transform3D = Mirror3D.get_mirror_transform(Vector3(0, 0, 1), Vector3(0, 0, 5))
	assert_vector(mirror_transform * Vector3(1, 2, 3)).is_equal(Vector3(1, 2, 7))
	assert_vector(mirror_transform * (mirror_transform * Vector3(1, 2, 3))).is_equal(Vector3(1, 2, 3))
	mirror_transform = Mirror3D.get_mirror_transform(Vector3(1, 0, 0), Vector3(2, 0, 0))
	assert_vector(mirror_transform * Vector3(5, 1, 1)).is_equal(Vector3(-1, 1, 1))


func test_pigment_compatibility() -> void:
	assert_bool(Pigments.is_compatible(Pigments.Pigment.YELLOW, Pigments.Pigment.YELLOW)).is_true()
	assert_bool(Pigments.is_compatible(Pigments.Pigment.YELLOW, Pigments.Pigment.WHITE)).is_true()
	assert_bool(Pigments.is_compatible(Pigments.Pigment.YELLOW, Pigments.Pigment.BLUE)).is_false()
	assert_bool(Pigments.is_compatible(Pigments.Pigment.WHITE, Pigments.Pigment.RED)).is_true()
	assert_bool(Pigments.is_compatible(Pigments.Pigment.WHITE, Pigments.Pigment.WHITE)).is_true()
	assert_bool(Pigments.is_compatible(Pigments.Pigment.BLUE, Pigments.Pigment.WHITE)).is_true()
	for pigment: Pigments.Pigment in Pigments.Pigment.values():
		assert_bool(Pigments.is_compatible(Pigments.Pigment.WHITE, pigment)).is_true()
		assert_bool(Pigments.is_compatible(pigment, Pigments.Pigment.WHITE)).is_true()


func test_pigment_mixing() -> void:
	# Primary + Primary -> Secondary (commutative)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.RED, Pigments.Pigment.YELLOW)).is_equal(Pigments.Pigment.ORANGE)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.YELLOW, Pigments.Pigment.RED)).is_equal(Pigments.Pigment.ORANGE)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.YELLOW, Pigments.Pigment.BLUE)).is_equal(Pigments.Pigment.GREEN)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.BLUE, Pigments.Pigment.YELLOW)).is_equal(Pigments.Pigment.GREEN)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.RED, Pigments.Pigment.BLUE)).is_equal(Pigments.Pigment.VIOLET)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.BLUE, Pigments.Pigment.RED)).is_equal(Pigments.Pigment.VIOLET)

	# Same + Same -> Same
	for pigment: Pigments.Pigment in Pigments.Pigment.values():
		assert_int(Pigments.mix_pigments(pigment, pigment)).is_equal(pigment)

	# Secondary + constituent Primary -> same Secondary
	assert_int(Pigments.mix_pigments(Pigments.Pigment.GREEN, Pigments.Pigment.YELLOW)).is_equal(Pigments.Pigment.GREEN)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.GREEN, Pigments.Pigment.BLUE)).is_equal(Pigments.Pigment.GREEN)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.ORANGE, Pigments.Pigment.RED)).is_equal(Pigments.Pigment.ORANGE)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.VIOLET, Pigments.Pigment.BLUE)).is_equal(Pigments.Pigment.VIOLET)

	# Complementary / 3-primary combinations -> WHITE
	assert_int(Pigments.mix_pigments(Pigments.Pigment.RED, Pigments.Pigment.GREEN)).is_equal(Pigments.Pigment.WHITE)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.YELLOW, Pigments.Pigment.VIOLET)).is_equal(Pigments.Pigment.WHITE)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.BLUE, Pigments.Pigment.ORANGE)).is_equal(Pigments.Pigment.WHITE)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.ORANGE, Pigments.Pigment.GREEN)).is_equal(Pigments.Pigment.WHITE)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.GREEN, Pigments.Pigment.VIOLET)).is_equal(Pigments.Pigment.WHITE)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.ORANGE, Pigments.Pigment.VIOLET)).is_equal(Pigments.Pigment.WHITE)
	assert_int(Pigments.mix_pigments(Pigments.Pigment.WHITE, Pigments.Pigment.YELLOW)).is_equal(Pigments.Pigment.WHITE)


func test_mirror_chain_pigment_mixing() -> void:
	var red := Mirror3D.new()
	var yellow := Mirror3D.new()
	var blue := Mirror3D.new()
	red.pigment = Pigments.Pigment.RED
	yellow.pigment = Pigments.Pigment.YELLOW
	blue.pigment = Pigments.Pigment.BLUE

	assert_int(Pigments.mix_mirror_chain_pigment([])).is_equal(Pigments.Pigment.WHITE)
	# A directly viewed mirror keeps its own pigment.
	assert_int(Pigments.mix_mirror_chain_pigment([yellow])).is_equal(Pigments.Pigment.YELLOW)
	assert_int(Pigments.mix_mirror_chain_pigment([yellow, blue])).is_equal(Pigments.Pigment.GREEN)
	assert_int(Pigments.mix_mirror_chain_pigment([red, yellow])).is_equal(Pigments.Pigment.ORANGE)
	assert_int(Pigments.mix_mirror_chain_pigment([yellow, yellow])).is_equal(Pigments.Pigment.YELLOW)
	# All three primaries along a 3-bounce chain mix to white.
	assert_int(Pigments.mix_mirror_chain_pigment([red, yellow, blue])).is_equal(Pigments.Pigment.WHITE)
	# Two distinct secondary hues along a chain also cover all three primaries.
	var green := Mirror3D.new()
	var violet := Mirror3D.new()
	var orange := Mirror3D.new()
	green.pigment = Pigments.Pigment.GREEN
	violet.pigment = Pigments.Pigment.VIOLET
	orange.pigment = Pigments.Pigment.ORANGE
	assert_int(Pigments.mix_mirror_chain_pigment([green, violet])).is_equal(Pigments.Pigment.WHITE)
	assert_int(Pigments.mix_mirror_chain_pigment([orange, violet])).is_equal(Pigments.Pigment.WHITE)
	assert_int(Pigments.mix_mirror_chain_pigment([blue, yellow, blue])).is_equal(Pigments.Pigment.GREEN)

	for mirror: Mirror3D in [red, yellow, blue, green, violet, orange]:
		mirror.free()


func test_mirror_cull_mask_shows_only_compatible_hidden_layers() -> void:
	var yellow: int = Pigments.compute_mirror_cull_mask(Pigments.Pigment.YELLOW)
	assert_bool(_has_layer(yellow, 1)).is_true()
	assert_bool(_has_layer(yellow, 2)).is_true()
	for layer: int in range(3, 10):
		assert_bool(_has_layer(yellow, layer)).is_false()
	# Yellow and white hidden layers (16 and 19).
	assert_bool(_has_layer(yellow, 16)).is_true()
	assert_bool(_has_layer(yellow, 19)).is_true()
	for layer: int in [13, 14, 15, 17, 18]:
		assert_bool(_has_layer(yellow, layer)).is_false()

	var white: int = Pigments.compute_mirror_cull_mask(Pigments.Pigment.WHITE)
	for layer: int in range(3, 10):
		assert_bool(_has_layer(white, layer)).is_false()
	for layer: int in range(13, 20):
		assert_bool(_has_layer(white, layer)).is_true()

	var blue_shot: int = Pigments.compute_shot_mask(Pigments.Pigment.BLUE)
	assert_bool(_has_layer(blue_shot, 1)).is_true()
	assert_bool(_has_layer(blue_shot, 4)).is_true()
	assert_bool(_has_layer(blue_shot, 9)).is_true()
	assert_bool(_has_layer(blue_shot, 14)).is_true()
	assert_bool(_has_layer(blue_shot, 19)).is_true()
	assert_bool(_has_layer(blue_shot, 3)).is_false()
	assert_bool(_has_layer(blue_shot, 13)).is_false()


func test_manifest_and_hidden_state_layers_ghost_and_collider() -> void:
	var root := Node3D.new()
	add_child(root)
	var entity: PigmentEntity = _spawn_object(root, Pigments.Pigment.YELLOW, true, Vector3.ZERO)
	await get_tree().physics_frame

	assert_bool(entity.is_hidden_entity()).is_true()
	assert_bool(entity.is_collidable()).is_false()
	assert_int(entity.reflection_ghost_count()).is_equal(0)
	assert_int(entity.mesh_instance.layers).is_equal(1 << (Pigments.get_entity_layer(Pigments.Pigment.YELLOW, true) - 1))

	var refreshes_before: int = entity.get_refresh_count()
	entity.toggle_manifest_state()
	await get_tree().process_frame
	assert_bool(entity.is_hidden_entity()).is_false()
	assert_bool(entity.is_collidable()).is_true()
	assert_int(entity.mesh_instance.layers).is_equal(1 << (Pigments.get_entity_layer(Pigments.Pigment.YELLOW, false) - 1))
	assert_int(entity.reflection_ghost_count()).is_equal(1)
	var ghost: MeshInstance3D = null
	for child: Node in entity.mesh_instance.get_children(true):
		if child is MeshInstance3D and child.has_meta(PigmentEntity.REFLECTION_GHOST_META):
			ghost = child as MeshInstance3D
	assert_that(ghost).is_not_null()
	assert_int(ghost.layers).is_equal(1 << (Pigments.get_entity_layer(Pigments.Pigment.YELLOW, true) - 1))
	assert_int(ghost.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_float(ghost.transparency).is_equal_approx(PigmentEntity.DEFAULT_IN_WORLD_REFLECTION_TRANSPARENCY, 1e-4)
	assert_bool(entity.geometries.has(ghost)).is_false()

	entity.toggle_manifest_state()
	await get_tree().process_frame
	assert_bool(entity.is_hidden_entity()).is_true()
	assert_bool(entity.is_collidable()).is_false()
	assert_int(entity.reflection_ghost_count()).is_equal(0)
	# Toggling twice must not loop refreshes. Each toggle refreshes once.
	assert_int(entity.get_refresh_count() - refreshes_before).is_equal(2)

	root.queue_free()


func test_manifest_exit_holds_while_overlapping_non_player_entity() -> void:
	var root := Node3D.new()
	add_child(root)
	var entity_a: PigmentEntity = _spawn_object(root, Pigments.Pigment.BLUE, false, Vector3(0, 1, 0))
	var entity_b: PigmentEntity = _spawn_object(root, Pigments.Pigment.RED, false, Vector3(0, 1, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	entity_a.make_hidden()
	assert_bool(entity_a.is_collidable()).is_false()

	entity_a.make_manifest()
	await get_tree().physics_frame
	assert_bool(entity_a.is_collidable()).is_false()

	entity_b.global_position = Vector3(5, 1, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(entity_a.is_collidable()).is_true()

	root.queue_free()


func test_manifest_exit_pushes_overlapping_player() -> void:
	var root := Node3D.new()
	add_child(root)
	var player: CharacterBody3D = PLAYER_SCENE.instantiate()
	root.add_child(player)
	player.global_position = Vector3(0, 0, 0)

	var entity: PigmentEntity = _spawn_object(root, Pigments.Pigment.BLUE, false, Vector3(0, 1, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	entity.make_hidden()
	player.global_position = Vector3(0, 0.5, 0)
	var entity_origin: Vector3 = entity.global_position

	entity.make_manifest()
	await get_tree().physics_frame
	await get_tree().physics_frame

	assert_bool(entity.is_collidable()).is_true()
	assert_vector(entity.global_position).is_equal(entity_origin)
	assert_bool(player.global_position.distance_to(Vector3(0, 0.5, 0)) > 0.01).is_true()

	root.queue_free()


func test_hiding_while_overlap_restore_is_pending_stays_non_solid() -> void:
	var root := Node3D.new()
	add_child(root)
	var entity_a: PigmentEntity = _spawn_object(root, Pigments.Pigment.BLUE, false, Vector3(0, 1, 0))
	var entity_b: PigmentEntity = _spawn_object(root, Pigments.Pigment.RED, false, Vector3(0, 1, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	entity_a.make_hidden()
	entity_a.make_manifest()
	await get_tree().physics_frame
	assert_bool(entity_a.is_collidable()).is_false()

	entity_a.make_hidden()
	entity_b.global_position = Vector3(5, 1, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(entity_a.is_hidden_entity()).is_true()
	assert_bool(entity_a.is_collidable()).is_false()

	root.queue_free()


func test_compatible_entity_blocks_a_shot_and_incompatible_does_not() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var hidden: PigmentEntity = root.get_node("Hidden")
	var front: PigmentEntity = root.get_node("Front")

	# Keep both off the camera-to-glass line so only the bounced ray meets them.
	# Off to the side, so the ray to the glass is not the ray through the real object.
	hidden.global_position = Vector3(2.2, 1.2, 1.0)
	front.global_position = Vector3(2.2, 1.2, 2.0)
	front.scale = Vector3.ONE

	mirror.pigment = Pigments.Pigment.BLUE
	mirror.size = Vector2(5, 4)
	mirror._apply_pigment()
	front.pigment = Pigments.Pigment.BLUE
	front.hidden_entity = false
	hidden.pigment = Pigments.Pigment.BLUE
	hidden.hidden_entity = true
	front._apply_layers_and_material()
	hidden._apply_layers_and_material()
	front._update_real_world_collider()
	hidden._update_real_world_collider()

	await get_tree().physics_frame
	# The blue object in the world is in front of the blue object in the mirror, so the shot hits it.
	assert_bool(_shot_hits(root, front)).is_true()
	assert_bool(_shot_hits(root, hidden)).is_false()

	front.pigment = Pigments.Pigment.RED
	front._apply_layers_and_material()
	front._update_real_world_collider()
	await get_tree().physics_frame
	# A red object is not part of a blue mirror, so the shot passes through it.
	assert_bool(_shot_hits(root, hidden)).is_true()

	root.queue_free()


func test_hidden_entity_does_not_occlude_real_world_segment() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var hidden: PigmentEntity = root.get_node("Hidden")
	var front: PigmentEntity = root.get_node("Front")
	var interaction: Node = mirror.get_node("Interaction")

	mirror.pigment = Pigments.Pigment.YELLOW
	mirror._apply_pigment()
	hidden.pigment = Pigments.Pigment.YELLOW
	hidden.hidden_entity = true
	hidden.global_position = Vector3(0, 1.2, 0.5)
	front.global_position = Vector3(8, 1, 8)
	hidden._apply_layers_and_material()
	hidden._update_real_world_collider()

	# A hidden entity between the camera and the glass must not stop the shot.
	# It sits on the way to the mirror, and behind the target on the way back.
	var blocker: PigmentEntity = _spawn_object(
		root,
		Pigments.Pigment.YELLOW,
		true,
		Vector3(0, 1.2, -0.6)
	)
	blocker.scale = Vector3(2.0, 2.0, 0.5)
	interaction.is_mirror_visible = true

	await get_tree().physics_frame
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, hidden)).is_true()
	assert_that(blocker).is_not_null()

	root.queue_free()


func test_mirror_dual_viewport_and_layer_isolation() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	MirrorManager.refresh_now()

	assert_int(mirror._mirror_quad.layers).is_equal(1 << (Mirror3D.DIRECT_MIRROR_LAYER - 1))
	assert_that(mirror._reflected_quad).is_not_null()
	assert_int(mirror._reflected_quad.layers).is_equal(1 << (Mirror3D.REFLECTED_MIRROR_LAYER - 1))
	assert_that(mirror._reflected_camera).is_not_null()
	assert_int(mirror._reflected_camera.keep_aspect).is_equal(Camera3D.KEEP_WIDTH)
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.REFLECTED_MIRROR_LAYER)).is_true()
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.DIRECT_MIRROR_LAYER)).is_false()

	root.queue_free()


func test_mirror_glass_never_casts_shadows() -> void:
	# A shadow-casting ReflectedQuad drops a huge rectangular shadow onto the floor
	# inside the outer mirror's reflected-world whenever nested reflection is active.
	var packed_mirror: Mirror3D = MIRROR_SCENE.instantiate()
	var packed_quad: MeshInstance3D = packed_mirror.get_node("Quad")
	var packed_reflected_quad: MeshInstance3D = packed_mirror.get_node("ReflectedQuad")
	assert_int(packed_quad.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_int(packed_reflected_quad.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	packed_mirror.free()

	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.YELLOW,
		Pigments.Pigment.BLUE
	)
	for mirror_name: String in ["InnerMirror", "OuterMirror"]:
		var mirror: Mirror3D = root.get_node(mirror_name)
		assert_int(mirror._mirror_quad.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		assert_int(mirror._reflected_quad.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	root.queue_free()


func test_shadow_casters_survive_off_axis_mirror_culling() -> void:
	# Godot culls directional shadow casters with a centered frustum that ignores the mirror
	# camera's frustum offset, so casters need an extra cull margin to keep their shadows in the glass.
	assert_bool(
		ProjectSettings.get_setting("rendering/lights_and_shadows/tighter_shadow_caster_culling", true)
	).is_false()

	var root := await _build_link_scene()
	var front: PigmentEntity = root.get_node("Front")
	var casters: Array[Node] = front.find_children("*", "GeometryInstance3D", true, false)
	var checked: int = 0
	for node: Node in casters:
		var geom: GeometryInstance3D = node as GeometryInstance3D
		if geom.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		assert_float(geom.extra_cull_margin).is_greater_equal(MirrorManager.OFF_AXIS_SHADOW_CASTER_MARGIN)
		checked += 1
	assert_int(checked).is_greater(0)

	root.queue_free()


func test_mirror_sun_copies_its_parent_and_uses_one_cascade() -> void:
	var root := Node3D.new()
	add_child(root)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.8, 0.6)
	sun.light_energy = 1.4
	sun.light_indirect_energy = 0.7
	sun.light_volumetric_fog_energy = 0.3
	sun.light_specular = 0.4
	sun.light_angular_distance = 0.5
	sun.light_negative = false
	sun.light_cull_mask = 512
	sun.shadow_caster_mask = 7
	sun.shadow_enabled = true
	sun.shadow_bias = 0.08
	sun.shadow_normal_bias = 1.5
	sun.shadow_transmittance_bias = 0.04
	sun.shadow_blur = 1.2
	sun.shadow_opacity = 0.9
	sun.shadow_reverse_cull_face = true
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sun.layers = 512
	sun.rotation = Vector3(-0.6, 0.4, 0.0)
	root.add_child(sun)

	var mirror_sun: MirrorSun = preload("res://entities/mirror/mirror_sun.tscn").instantiate()
	sun.add_child(mirror_sun)
	await get_tree().process_frame

	assert_int(mirror_sun.layers).is_equal(1 << (Mirror3D.MIRROR_SUN_LAYER - 1))
	assert_int(mirror_sun.directional_shadow_mode).is_equal(DirectionalLight3D.SHADOW_ORTHOGONAL)
	assert_float(mirror_sun.directional_shadow_max_distance).is_equal_approx(MirrorSun.SHADOW_MAX_DISTANCE, 0.01)
	assert_float(mirror_sun.directional_shadow_fade_start).is_equal_approx(MirrorSun.SHADOW_FADE_START, 0.001)
	assert_int(sun.directional_shadow_mode).is_not_equal(DirectionalLight3D.SHADOW_ORTHOGONAL)
	assert_that(mirror_sun.light_color).is_equal(sun.light_color)
	assert_float(mirror_sun.light_energy).is_equal_approx(sun.light_energy, 0.001)
	assert_float(mirror_sun.light_indirect_energy).is_equal_approx(sun.light_indirect_energy, 0.001)
	assert_float(mirror_sun.light_volumetric_fog_energy).is_equal_approx(sun.light_volumetric_fog_energy, 0.001)
	assert_float(mirror_sun.light_specular).is_equal_approx(sun.light_specular, 0.001)
	assert_float(mirror_sun.light_angular_distance).is_equal_approx(
		maxf(sun.light_angular_distance, MirrorSun.MIN_ANGULAR_DISTANCE),
		0.001
	)
	assert_bool(mirror_sun.light_negative).is_equal(sun.light_negative)
	assert_int(mirror_sun.light_cull_mask).is_equal(sun.light_cull_mask)
	assert_int(mirror_sun.shadow_caster_mask).is_equal(sun.shadow_caster_mask)
	assert_bool(mirror_sun.shadow_enabled).is_true()
	assert_float(mirror_sun.shadow_bias).is_equal_approx(sun.shadow_bias, 0.001)
	assert_float(mirror_sun.shadow_normal_bias).is_equal_approx(sun.shadow_normal_bias, 0.001)
	assert_float(mirror_sun.shadow_transmittance_bias).is_equal_approx(sun.shadow_transmittance_bias, 0.001)
	assert_float(mirror_sun.shadow_blur).is_equal_approx(sun.shadow_blur, 0.001)
	assert_float(mirror_sun.shadow_opacity).is_equal_approx(sun.shadow_opacity, 0.001)
	assert_bool(mirror_sun.shadow_reverse_cull_face).is_true()
	assert_int(mirror_sun.sky_mode).is_equal(DirectionalLight3D.SKY_MODE_LIGHT_ONLY)
	assert_bool(mirror_sun.global_basis.is_equal_approx(sun.global_basis)).is_true()
	var near_sun: DirectionalLight3D = mirror_sun.get_node("MirrorSunNear")
	assert_int(near_sun.layers).is_equal(1 << (Mirror3D.MIRROR_SUN_NEAR_LAYER - 1))
	assert_int(near_sun.directional_shadow_mode).is_equal(DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	assert_float(near_sun.directional_shadow_split_1).is_equal_approx(MirrorSun.NEAR_SPLIT_1, 0.001)
	assert_float(near_sun.light_angular_distance).is_equal_approx(sun.light_angular_distance, 0.001)
	assert_bool(near_sun.directional_shadow_blend_splits).is_false()

	sun.light_energy = 0.35
	sun.light_angular_distance = 0.2
	sun.shadow_enabled = false
	sun.rotation = Vector3(-0.2, 1.1, 0.0)
	await get_tree().process_frame
	assert_float(mirror_sun.light_energy).is_equal_approx(0.35, 0.001)
	assert_float(mirror_sun.light_angular_distance).is_equal_approx(MirrorSun.MIN_ANGULAR_DISTANCE, 0.001)
	assert_float(near_sun.light_angular_distance).is_equal_approx(0.2, 0.001)
	assert_bool(mirror_sun.shadow_enabled).is_false()
	assert_int(mirror_sun.directional_shadow_mode).is_equal(DirectionalLight3D.SHADOW_ORTHOGONAL)
	assert_bool(mirror_sun.global_basis.is_equal_approx(sun.global_basis)).is_true()

	sun.visible = false
	await get_tree().process_frame
	assert_bool(mirror_sun.visible).is_true()
	assert_bool(mirror_sun.is_visible_in_tree()).is_false()
	sun.visible = true
	await get_tree().process_frame
	assert_bool(mirror_sun.is_visible_in_tree()).is_true()

	var orphan := MirrorSun.new()
	root.add_child(orphan)
	var orphan_warnings := orphan._get_configuration_warnings()
	assert_int(orphan_warnings.size()).is_equal(1)
	assert_bool(orphan_warnings[0].contains("child of the level")).is_true()

	sun.layers = 1
	mirror_sun._last_warning_state = -1
	mirror_sun._refresh_warnings()
	var overlap_warnings := mirror_sun._get_configuration_warnings()
	assert_int(overlap_warnings.size()).is_equal(1)
	assert_bool(overlap_warnings[0].contains("lit twice")).is_true()
	sun.layers = 512
	var clear_warnings := mirror_sun._get_configuration_warnings()
	assert_int(clear_warnings.size()).is_equal(0)

	root.queue_free()


func test_tutorial_sun_lights_the_room_and_mirror_sun_lights_mirrors() -> void:
	var packed: PackedScene = load("res://world/scenes/tutorial/tutorial.tscn")
	var root: Node = packed.instantiate()
	add_child(root)
	var sun: DirectionalLight3D = root.get_node("DirectionalLight3D")
	var mirror_sun: MirrorSun = sun.get_node("MirrorSun")
	await get_tree().process_frame

	assert_int(sun.layers).is_equal(1 << (Mirror3D.DIRECT_MIRROR_LAYER - 1))
	assert_int(mirror_sun.layers).is_equal(1 << (Mirror3D.MIRROR_SUN_LAYER - 1))
	assert_int(mirror_sun.directional_shadow_mode).is_equal(DirectionalLight3D.SHADOW_ORTHOGONAL)
	assert_bool(mirror_sun.shadow_enabled).is_equal(sun.shadow_enabled)
	assert_bool(mirror_sun.global_basis.is_equal_approx(sun.global_basis)).is_true()
	var player_cam: Camera3D = root.get_node("Player/CamHolder/Camera3D")
	assert_bool(_has_layer(player_cam.cull_mask, Mirror3D.DIRECT_MIRROR_LAYER)).is_true()
	assert_bool(_has_layer(player_cam.cull_mask, Mirror3D.MIRROR_SUN_LAYER)).is_false()
	assert_bool(_has_layer(player_cam.cull_mask, Mirror3D.MIRROR_SUN_NEAR_LAYER)).is_false()
	var near_sun: DirectionalLight3D = mirror_sun.get_node("MirrorSunNear")
	assert_int(near_sun.layers).is_equal(1 << (Mirror3D.MIRROR_SUN_NEAR_LAYER - 1))
	assert_int(near_sun.directional_shadow_mode).is_equal(DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)

	root.queue_free()


func test_mirror_cameras_see_the_mirror_sun_without_changing_far() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var player_cam: Camera3D = root.get_node("Player/CamHolder/Camera3D")
	mirror.size = Vector2(5.0, 4.0)
	var observer := Vector3(0.0, 2.0, -2.0)
	_place_mirror_glass(mirror, Vector3(0.0, 2.0, 0.0), Vector3(0.0, PI, 0.0))
	assert_bool(mirror._configure_mirror_camera(mirror._mirror_camera, observer, mirror.cull_mask, true)).is_true()
	# 2 m in front of a 5 m mirror is already a wide view, so the close-up sun keeps the shadow sharp.
	assert_float(mirror._mirror_camera.far).is_equal_approx(2.0 + mirror.cull_far, 0.02)
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.MIRROR_SUN_NEAR_LAYER)).is_true()
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.MIRROR_SUN_LAYER)).is_false()
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.DIRECT_MIRROR_LAYER)).is_false()
	assert_bool(_has_layer(player_cam.cull_mask, Mirror3D.MIRROR_SUN_LAYER)).is_false()

	mirror._apply_mirror_config()
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.MIRROR_SUN_LAYER)).is_true()
	assert_float(mirror._mirror_camera.far).is_equal_approx(2.0 + mirror.cull_far, 0.02)

	mirror.configure_reflected_view(observer, mirror.cull_mask)
	var reflected: Camera3D = mirror._reflected_cameras[0]
	assert_bool(_has_layer(reflected.cull_mask, Mirror3D.MIRROR_SUN_NEAR_LAYER)).is_true()
	assert_bool(_has_layer(reflected.cull_mask, Mirror3D.MIRROR_SUN_LAYER)).is_false()
	assert_float(reflected.far).is_equal_approx(2.0 + mirror.cull_far, 0.02)

	var close := Vector3(0.0, 2.0, -0.35)
	assert_bool(mirror._configure_mirror_camera(mirror._mirror_camera, close, mirror.cull_mask, true)).is_true()
	assert_float(mirror._mirror_camera.far).is_equal_approx(0.35 + mirror.cull_far, 0.02)
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.MIRROR_SUN_NEAR_LAYER)).is_true()
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.MIRROR_SUN_LAYER)).is_false()

	var distant := Vector3(0.0, 2.0, -12.0)
	assert_bool(mirror._configure_mirror_camera(mirror._mirror_camera, distant, mirror.cull_mask, true)).is_true()
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.MIRROR_SUN_LAYER)).is_true()
	assert_bool(_has_layer(mirror._mirror_camera.cull_mask, Mirror3D.MIRROR_SUN_NEAR_LAYER)).is_false()
	assert_float(mirror._mirror_camera.far).is_equal_approx(12.0 + mirror.cull_far, 0.02)

	root.queue_free()


func test_single_cascade_covers_off_axis_mirror_views() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	mirror.size = Vector2(5.0, 4.0)
	mirror.global_position = Vector3(0.0, 2.0, 0.0)
	mirror.rotation = Vector3(0.0, PI, 0.0)
	var viewport_size := Vector2i(
		int(ProjectSettings.get_setting("display/window/size/viewport_width", 2560)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 1440))
	)
	mirror._mirror_viewport.size = viewport_size
	# Views like the reported screenshots: straight on from 12 m, and 6 m to the side.
	var observers: Array[Vector3] = [
		Vector3(0.0, 2.0, -12.0),
		Vector3(6.0, 2.0, -12.0),
		Vector3(6.0, 2.5, -8.0),
	]
	for observer: Vector3 in observers:
		assert_bool(
			mirror._configure_mirror_camera(mirror._mirror_camera, observer, mirror.cull_mask, true)
		).is_true()
		_assert_shadow_corners_inside_cascade(mirror, mirror._mirror_camera, viewport_size, observer)
		mirror.configure_reflected_view(observer, mirror.cull_mask)
		var reflected_viewport: SubViewport = mirror._reflected_viewports[0]
		reflected_viewport.size = viewport_size
		_assert_shadow_corners_inside_cascade(
			mirror,
			mirror._reflected_cameras[0],
			viewport_size,
			observer
		)

	root.queue_free()


func test_mirror_matches_camera_resolution_up_close_and_caps_distant_small_footprint() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var player: CharacterBody3D = root.get_node("Player")
	mirror.size = Vector2(5.0, 4.0)
	mirror.full_resolution_distance = 3.0
	mirror.min_resolution_distance = 30.0
	mirror.max_resolution_scale = 1.0
	mirror.min_resolution_scale = 0.25

	var expected_cam_vp: Vector2i = mirror._get_camera_viewport_size(mirror.player_cam)

	# Standing 1.0 m in front of a 5x4 m mirror (including laterally off-center):
	# closest surface distance <= 3.0 m and the mirror fills the screen -> exact 1:1 camera resolution.
	player.global_position = Vector3(1.1, 0.5, 2.0)
	await get_tree().process_frame
	MirrorManager.refresh_now()
	assert_float(mirror._distance_to_mirror_surface(mirror.player_cam.global_position)).is_less(2.0)
	assert_float(mirror._current_resolution_scale).is_equal_approx(1.0, 1e-4)
	assert_that(mirror._target_viewport_size).is_equal(expected_cam_vp)
	assert_that(mirror._mirror_viewport.size).is_equal(expected_cam_vp)

	# Even when standing right near the outer edge (x = 2.3 on a 5m-wide mirror) so half the screen shows the
	# room beside the mirror, the mirror's surface distance is still <= 3.0 m (full_resolution_scale = 1.0).
	player.global_position = Vector3(2.3, 0.5, 2.0)
	await get_tree().process_frame
	MirrorManager.refresh_now()
	assert_float(mirror._distance_to_mirror_surface(mirror.player_cam.global_position)).is_less(2.0)
	assert_float(mirror._current_resolution_scale).is_equal_approx(1.0, 1e-4)

	# A small 1x1 m mirror 2.8 m away is still within full_resolution_distance,
	# yet covers a fraction of the screen, so its SubViewport is capped to its screen footprint.
	mirror.size = Vector2(1.0, 1.0)
	player.global_position = Vector3(0.0, 0.5, 0.2)
	await get_tree().process_frame
	MirrorManager.refresh_now()
	assert_float(mirror._current_resolution_scale).is_equal_approx(1.0, 1e-4)
	assert_int(mirror._target_viewport_size.x).is_less(expected_cam_vp.x)
	assert_int(mirror._target_viewport_size.y).is_less(expected_cam_vp.y)

	root.queue_free()


func test_dynamic_resolution_steps_hysteresis_and_inspector_overrides() -> void:
	var mirror: Mirror3D = MIRROR_SCENE.instantiate()
	# Custom tight Inspector settings must NOT be overwritten in _ready().
	mirror.full_resolution_distance = 1.5
	mirror.min_resolution_distance = 11.5
	mirror.max_resolution_scale = 1.0
	mirror.min_resolution_scale = 0.2
	mirror.resolution_steps = 5
	add_child(mirror)

	assert_float(mirror.full_resolution_distance).is_equal_approx(1.5, 1e-4)
	assert_float(mirror.min_resolution_distance).is_equal_approx(11.5, 1e-4)
	assert_int(mirror.resolution_steps).is_equal(5)

	# 5 steps between 1.0 and 0.2 -> scales [1.0, 0.8, 0.6, 0.4, 0.2] at t = [0, 0.25, 0.5, 0.75, 1.0].
	assert_float(mirror._update_resolution_scale(1.0)).is_equal_approx(1.0, 1e-4)
	assert_int(mirror._current_step_index).is_equal(0)

	# t = (2.9 - 1.5) / 10 = 0.14 -> continuous_step = 0.56 (< 0.65 hysteresis threshold): stays on step 0.
	assert_float(mirror._update_resolution_scale(2.9)).is_equal_approx(1.0, 1e-4)
	assert_int(mirror._current_step_index).is_equal(0)

	# t = (3.3 - 1.5) / 10 = 0.18 -> continuous_step = 0.72 (> 0.65): transitions to step 1 (0.8).
	assert_float(mirror._update_resolution_scale(3.3)).is_equal_approx(0.8, 1e-4)
	assert_int(mirror._current_step_index).is_equal(1)

	# Walking slightly back toward the mirror (continuous_step = 0.44, which is >= 1 - 0.65 = 0.35):
	# hysteresis prevents ping-ponging back to step 0.
	assert_float(mirror._update_resolution_scale(2.6)).is_equal_approx(0.8, 1e-4)
	assert_int(mirror._current_step_index).is_equal(1)

	# Beyond min_resolution_distance -> clamps to min_resolution_scale (0.2).
	assert_float(mirror._update_resolution_scale(25.0)).is_equal_approx(0.2, 1e-4)
	assert_int(mirror._current_step_index).is_equal(4)

	# Inverted / extreme Inspector settings are guarded safely and capped at MAX_VIEWPORT_DIMENSION.
	mirror.min_resolution_distance = 0.5
	mirror.full_resolution_distance = 5.0
	mirror.min_resolution_scale = 0.9
	mirror.max_resolution_scale = 10.0
	mirror.resolution_steps = 0
	assert_float(mirror._update_resolution_scale(2.0)).is_equal_approx(4.0, 1e-4)
	var huge: Vector2i = mirror._compute_quantized_direct_size(Vector2i(2560, 1440), Vector2(2560, 1440), true, true)
	assert_int(huge.x).is_less_equal(Mirror3D.MAX_VIEWPORT_DIMENSION)
	assert_int(huge.y).is_less_equal(Mirror3D.MAX_VIEWPORT_DIMENSION)

	mirror.queue_free()


func test_fixed_resolution_fallback_uses_pixels_per_unit_and_full_uv() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	mirror.size = Vector2(3.0, 2.0)
	mirror.pixels_per_unit = 300
	mirror.dynamic_resolution = false
	MirrorManager.refresh_now()

	assert_that(mirror._target_viewport_size).is_equal(Vector2i(900, 600))
	assert_that(mirror._reflected_viewport_size).is_equal(Vector2i(900, 600))
	assert_that(mirror._pending_direct_uv_rect).is_equal(Mirror3D.FULL_UV_RECT)
	var shader_rect: Vector4 = mirror._shader_material.get_shader_parameter(&"direct_uv_rect")
	assert_that(shader_rect).is_equal(Vector4(0.0, 0.0, 1.0, 1.0))

	root.queue_free()


func test_inspector_validate_property_marks_overridden_options_read_only() -> void:
	var mirror := Mirror3D.new()
	var usage_for := func(prop_name: String) -> int:
		for prop: Dictionary in mirror.get_property_list():
			if prop.get("name", "") == prop_name:
				return int(prop.get("usage", 0))
		return 0

	# Default: dynamic_resolution = true, use_distortion = false.
	assert_bool((usage_for.call("pixels_per_unit") & PROPERTY_USAGE_READ_ONLY) != 0).is_true()
	assert_bool((usage_for.call("pixels_per_unit") & PROPERTY_USAGE_STORAGE) != 0).is_true()
	assert_bool((usage_for.call("distortion") & PROPERTY_USAGE_READ_ONLY) != 0).is_true()
	assert_bool((usage_for.call("distortion_texture") & PROPERTY_USAGE_READ_ONLY) != 0).is_true()
	assert_bool((usage_for.call("cull_mask") & PROPERTY_USAGE_READ_ONLY) != 0).is_true()
	assert_bool((usage_for.call("cull_mask") & PROPERTY_USAGE_STORAGE) != 0).is_true()

	for active_prop: String in [
		"use_linear_filter",
		"dynamic_resolution",
		"full_resolution_distance",
		"min_resolution_distance",
		"max_resolution_scale",
		"min_resolution_scale",
		"resolution_steps",
		"reflected_resolution_scale",
		"use_distortion",
	]:
		assert_bool((usage_for.call(active_prop) & PROPERTY_USAGE_READ_ONLY) == 0).is_true()

	# Flip both toggles: fixed density & distortion become editable, dynamic scaling becomes read-only.
	mirror.dynamic_resolution = false
	mirror.use_distortion = true
	assert_bool((usage_for.call("pixels_per_unit") & PROPERTY_USAGE_READ_ONLY) == 0).is_true()
	assert_bool((usage_for.call("distortion") & PROPERTY_USAGE_READ_ONLY) == 0).is_true()
	assert_bool((usage_for.call("distortion_texture") & PROPERTY_USAGE_READ_ONLY) == 0).is_true()
	assert_bool((usage_for.call("cull_mask") & PROPERTY_USAGE_READ_ONLY) != 0).is_true()

	for dyn_prop: String in [
		"full_resolution_distance",
		"min_resolution_distance",
		"max_resolution_scale",
		"min_resolution_scale",
		"resolution_steps",
		"reflected_resolution_scale",
	]:
		assert_bool((usage_for.call(dyn_prop) & PROPERTY_USAGE_READ_ONLY) != 0).is_true()

	mirror.free()


func test_resolution_edits_bypass_hysteresis_and_support_sub_64px_and_rounded_fixed_density() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var player: CharacterBody3D = root.get_node("Player")
	mirror.size = Vector2(2.9, 2.0)
	player.global_position = Vector3(0.0, 0.5, -1.5)
	await get_tree().process_frame
	MirrorManager.refresh_now()

	var full_size: Vector2i = mirror._mirror_viewport.size
	assert_int(full_size.x).is_greater(256)

	# Lower max_resolution_scale slightly so the desired pixel delta is smaller than the 96 px runtime
	# camera-motion hysteresis; explicit property edits must bypass hysteresis and resize immediately.
	mirror.min_resolution_scale = 0.01
	mirror.max_resolution_scale = 0.88
	MirrorManager.refresh_now()
	assert_int(mirror._target_viewport_size.x).is_less(full_size.x)
	assert_that(mirror._mirror_viewport.size).is_equal(mirror._target_viewport_size)

	# Very low dynamic scale (0.02) drops cleanly below the 64 px normal bucket without snapping up to cap,
	# while staying >= MIN_VIEWPORT_DIMENSION (32 px) for Forward+ SSAO 5-mipmap allocation.
	mirror.max_resolution_scale = 0.02
	MirrorManager.refresh_now()
	assert_int(mirror._target_viewport_size.x).is_less(Mirror3D.RESOLUTION_PIXEL_STEP)
	assert_int(mirror._target_viewport_size.y).is_less(Mirror3D.RESOLUTION_PIXEL_STEP)
	assert_int(mirror._target_viewport_size.x).is_greater_equal(Mirror3D.MIN_VIEWPORT_DIMENSION)
	assert_int(mirror._target_viewport_size.y).is_greater_equal(Mirror3D.MIN_VIEWPORT_DIMENSION)
	assert_that(mirror._mirror_viewport.size).is_equal(mirror._target_viewport_size)

	# Fixed density rounds 2.9 * 25 = 72.5 -> 73 (instead of truncating to 72), and scales ultra-low
	# pixels_per_unit = 1 proportionally up to the 32 px minimum floor while keeping 2.9:2.0 aspect.
	mirror.dynamic_resolution = false
	mirror.pixels_per_unit = 25
	MirrorManager.refresh_now()
	assert_that(mirror._target_viewport_size).is_equal(Vector2i(73, 50))
	assert_that(mirror._mirror_viewport.size).is_equal(Vector2i(73, 50))

	mirror.pixels_per_unit = 1
	MirrorManager.refresh_now()
	assert_that(mirror._target_viewport_size).is_equal(Vector2i(46, 32))
	assert_that(mirror._mirror_viewport.size).is_equal(Vector2i(46, 32))

	root.queue_free()


func test_editor_footprint_sizing_preserves_aspect_scales_monotonically_and_detects_off_frustum() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var player: CharacterBody3D = root.get_node("Player")
	mirror.size = Vector2(2.9, 2.0)
	player.global_position = Vector3(0.0, 0.5, -1.5)
	await get_tree().process_frame
	MirrorManager.refresh_now()

	var cam_vp := Vector2i(1920, 1080)
	var expected_aspect: float = 2.9 / 2.0

	# Grazing horizontal angle (narrow X pixel span, normal Y pixel span): editor SubViewport keeps
	# world_size aspect ratio so uncropped KEEP_WIDTH projection never squashes vertically.
	var grazing_100: Vector2i = mirror._compute_editor_footprint_size(
		cam_vp,
		Vector2(55.0, 260.0),
		Vector2.ONE,
		1.0,
		true
	)
	assert_float(float(grazing_100.x) / float(grazing_100.y)).is_equal_approx(expected_aspect, 0.03)
	assert_int(grazing_100.x).is_less(cam_vp.x)
	assert_int(grazing_100.y).is_less(cam_vp.y)

	# Lowering scale monotonically shrinks the editor SubViewport below 64 px down to the 32 px SSAO floor.
	var grazing_50: Vector2i = mirror._compute_editor_footprint_size(
		cam_vp,
		Vector2(55.0, 260.0),
		Vector2.ONE,
		0.5,
		true
	)
	var grazing_20: Vector2i = mirror._compute_editor_footprint_size(
		cam_vp,
		Vector2(55.0, 260.0),
		Vector2.ONE,
		0.2,
		true
	)
	var grazing_02: Vector2i = mirror._compute_editor_footprint_size(
		cam_vp,
		Vector2(55.0, 260.0),
		Vector2.ONE,
		0.02,
		true
	)
	assert_int(grazing_50.y).is_less(grazing_100.y)
	assert_int(grazing_20.y).is_less(grazing_50.y)
	assert_int(grazing_20.y).is_less(Mirror3D.RESOLUTION_PIXEL_STEP)
	assert_int(grazing_02.y).is_less(grazing_20.y)
	assert_int(grazing_02.y).is_equal(Mirror3D.MIN_VIEWPORT_DIMENSION)
	assert_float(float(grazing_02.x) / float(grazing_02.y)).is_equal_approx(expected_aspect, 0.03)

	# Frustum check reports in_frustum == true when facing the mirror and false when looking away.
	var cam: Camera3D = mirror.player_cam
	var facing_clip: Dictionary = mirror._compute_raw_visible_uv_and_footprint(cam, cam.global_position, cam_vp)
	assert_bool(bool(facing_clip["in_frustum"])).is_true()

	player.rotation.y = PI
	await get_tree().process_frame
	var away_clip: Dictionary = mirror._compute_raw_visible_uv_and_footprint(cam, cam.global_position, cam_vp)
	assert_bool(bool(away_clip["in_frustum"])).is_false()

	root.queue_free()


func test_cropped_frustum_matches_uncropped_world_projection_on_standard_and_mirrored_transforms() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var player: CharacterBody3D = root.get_node("Player")
	mirror.size = Vector2(5.0, 4.0)

	# Test 1: Front-facing off-center close-up on a non-square 5x4 m mirror.
	player.global_position = Vector3(1.1, 0.2, 1.6)
	player.rotation = Vector3(0.0, -0.22, 0.0)
	await get_tree().process_frame
	MirrorManager.refresh_now()
	_assert_cropped_and_uncropped_sample_same_point(mirror, Vector3(0.6, 1.8, -1.5))

	# Test 2: Back-facing off-center close-up (camera on the opposite side of the mirror plane).
	mirror.rotation = Vector3.ZERO
	await get_tree().process_frame
	MirrorManager.refresh_now()
	_assert_cropped_and_uncropped_sample_same_point(mirror, Vector3(0.6, 1.8, -1.5))

	# Test 3: Negative-determinant mirror transform (mirrored X scale = -1, flipping winding/FRONT_FACING).
	mirror.global_transform = Transform3D(
		Basis(
			Vector3(1.0, 0.0, 0.0),
			Vector3(0.0, 1.0, 0.0),
			Vector3(0.0, 0.0, -1.0)
		),
		Vector3(0.0, 1.5, 3.0)
	)
	assert_float(mirror._mirror_quad.global_basis.determinant()).is_less(0.0)
	player.global_position = Vector3(0.9, 0.3, 1.6)
	player.rotation = Vector3(0.0, -0.18, 0.0)
	await get_tree().process_frame
	MirrorManager.refresh_now()
	_assert_cropped_and_uncropped_sample_same_point(mirror, Vector3(0.5, 1.7, -1.5))

	root.queue_free()


func test_small_camera_rotation_keeps_viewport_size_stable_and_paused_frame_keeps_uv_rect() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var player: CharacterBody3D = root.get_node("Player")
	mirror.size = Vector2(2.0, 2.0)
	player.global_position = Vector3(0.0, 0.5, -1.0)
	await get_tree().process_frame
	MirrorManager.refresh_now()

	var initial_vp_size: Vector2i = mirror._mirror_viewport.size
	# Small 1.5-degree yaw rotation: footprint shifts by a few pixels, which pixel-bucket hysteresis absorbs.
	player.rotation.y = deg_to_rad(1.5)
	await get_tree().process_frame
	MirrorManager.refresh_now()
	assert_that(mirror._mirror_viewport.size).is_equal(initial_vp_size)

	# Off-screen always_active mirror falls back to uncropped FULL_UV_RECT (aspect-expanded) without collapsing.
	player.rotation.y = PI
	await get_tree().process_frame
	MirrorManager.refresh_now()
	assert_float(mirror._pending_direct_uv_rect.size.x).is_greater_equal(1.0 - 1e-4)
	assert_float(mirror._pending_direct_uv_rect.size.y).is_greater_equal(1.0 - 1e-4)

	# When set_direct_viewport_active(false) skips rendering, direct_uv_rect on the shader stays untouched.
	var applied_before: Rect2 = mirror._applied_direct_uv_rect
	mirror._pending_direct_uv_rect = Rect2(0.2, 0.2, 0.4, 0.4)
	mirror.set_direct_viewport_active(false)
	assert_that(mirror._applied_direct_uv_rect).is_equal(applied_before)

	root.queue_free()


func test_reflected_viewport_preserves_mirror_aspect_and_resizes_lazily() -> void:
	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.YELLOW,
		Pigments.Pigment.BLUE
	)
	var inner_mirror: Mirror3D = root.get_node("InnerMirror")
	var outer_mirror: Mirror3D = root.get_node("OuterMirror")
	inner_mirror.size = Vector2(1.5, 3.0)
	inner_mirror.reflected_resolution_scale = 0.5
	MirrorManager.refresh_now()

	# InnerMirror is 1.5x3.0 (aspect 0.5): its reflected viewport size must match aspect ~0.5.
	var refl_aspect: float = float(inner_mirror._reflected_viewport_size.x) / float(inner_mirror._reflected_viewport_size.y)
	assert_float(refl_aspect).is_equal_approx(0.5, 0.02)

	var active_slot: int = inner_mirror.get_reflected_slot(Mirror3D.reflected_view_key([outer_mirror]))
	assert_int(active_slot).is_greater_equal(0)
	assert_that(inner_mirror._reflected_viewports[active_slot].size).is_equal(inner_mirror._reflected_viewport_size)

	# Unused reflected slots remain at their initial 400x400 size instead of wasting VRAM.
	var unused_slot: int = 7
	assert_int(unused_slot).is_not_equal(active_slot)
	assert_that(inner_mirror._reflected_viewports[unused_slot].size).is_equal(Vector2i(400, 400))

	# Cropping on outer_mirror must never alter outer_mirror._mirror_camera.global_position or basis.
	var expected_obs: Vector3 = outer_mirror.reflect_point(outer_mirror._reflection_observer_position(outer_mirror.player_cam))
	assert_vector(outer_mirror._mirror_camera.global_position).is_equal_approx(expected_obs, Vector3(1e-4, 1e-4, 1e-4))

	root.queue_free()


func _assert_cropped_and_uncropped_sample_same_point(mirror: Mirror3D, world_target: Vector3) -> void:
	var obs_pos: Vector3 = mirror._reflection_observer_position(mirror.player_cam)
	var quad_pos: Vector3 = mirror._mirror_quad.global_position
	var quad_right: Vector3 = mirror._mirror_quad.global_basis.x.normalized()
	var quad_up: Vector3 = mirror._mirror_quad.global_basis.y.normalized()
	var mirror_normal: Vector3 = mirror._mirror_quad.global_basis.z.normalized()
	var world_size: Vector2 = mirror.get_world_size()

	# Ray from reflected observer (mirror camera) to world_target intersects the mirror plane at bounce_pt.
	var cam_pos: Vector3 = mirror.reflect_point(obs_pos)
	var ray_dir: Vector3 = world_target - cam_pos
	var denom: float = ray_dir.dot(mirror_normal)
	assert_bool(absf(denom) > 1e-4).is_true()
	var t_hit: float = (quad_pos - cam_pos).dot(mirror_normal) / denom
	var bounce_pt: Vector3 = cam_pos + ray_dir * t_hit
	var rel_bounce: Vector3 = bounce_pt - quad_pos
	var lx: float = rel_bounce.dot(quad_right)
	var ly: float = rel_bounce.dot(quad_up)

	var signed_dist: float = (obs_pos - quad_pos).dot(mirror_normal)
	var front: bool = mirror._is_observer_front_facing(signed_dist)
	# Shader uv at bounce_pt on the mirror quad:
	var shader_uv := Vector2(
		(0.5 - lx / world_size.x) if front else (0.5 + lx / world_size.x),
		0.5 - ly / world_size.y
	)

	# Configure mirror camera with the cropped rect and verify world_size aspect match.
	var crop_rect: Rect2 = mirror._pending_direct_uv_rect
	var expected_vp_aspect: float = float(mirror._target_viewport_size.x) / float(mirror._target_viewport_size.y)
	var actual_world_aspect: float = (crop_rect.size.x * world_size.x) / (crop_rect.size.y * world_size.y)
	assert_float(actual_world_aspect).is_equal_approx(expected_vp_aspect, 1e-3)

	assert_bool(mirror._configure_mirror_camera(mirror._mirror_camera, obs_pos, mirror.cull_mask, true, crop_rect)).is_true()
	var cropped_cam_pos: Vector3 = mirror._mirror_camera.global_position
	var cropped_cam_basis: Basis = mirror._mirror_camera.global_basis

	# Compare against uncropped FULL_UV_RECT camera transform & projection:
	var cam_uv_cropped: Vector2 = _project_through_frustum_camera(
		mirror._mirror_camera,
		expected_vp_aspect,
		world_target
	)
	var shader_sample_uv := Vector2(
		(shader_uv.x - crop_rect.position.x) / crop_rect.size.x,
		(shader_uv.y - crop_rect.position.y) / crop_rect.size.y
	)
	assert_vector(Vector3(cam_uv_cropped.x, cam_uv_cropped.y, 0.0)).is_equal_approx(
		Vector3(shader_sample_uv.x, shader_sample_uv.y, 0.0),
		Vector3(1e-3, 1e-3, 1e-3)
	)

	# Verify camera position and perpendicular basis never change between cropped and uncropped.
	assert_bool(mirror._configure_mirror_camera(mirror._mirror_camera, obs_pos, mirror.cull_mask, true, Mirror3D.FULL_UV_RECT)).is_true()
	assert_vector(cropped_cam_pos).is_equal_approx(mirror._mirror_camera.global_position, Vector3(1e-5, 1e-5, 1e-5))
	assert_vector(cropped_cam_basis.z).is_equal_approx(mirror._mirror_camera.global_basis.z, Vector3(1e-5, 1e-5, 1e-5))


func _project_through_frustum_camera(cam: Camera3D, vp_aspect: float, world_pt: Vector3) -> Vector2:
	var local: Vector3 = cam.global_transform.affine_inverse() * world_pt
	var depth: float = -local.z
	var scale_to_near: float = cam.near / depth
	var near_x: float = local.x * scale_to_near
	var near_y: float = local.y * scale_to_near
	var near_w: float = cam.size
	var near_h: float = near_w / vp_aspect
	var u: float = (near_x - cam.frustum_offset.x) / near_w + 0.5
	var v: float = 0.5 - (near_y - cam.frustum_offset.y) / near_h
	return Vector2(u, v)


func test_observer_on_mirror_plane_pauses_reflection() -> void:
	# An observer a couple of centimeters from the mirror plane makes the off-axis frustum degenerate,
	# which triggers create_frustum_points errors in Godot's light culler.
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var origin: Vector3 = mirror.get_mirror_origin()
	var normal: Vector3 = mirror.get_mirror_normal()
	var on_plane: Vector3 = origin + normal * 0.02
	var in_front: Vector3 = origin + normal * 2.0

	assert_bool(mirror._configure_mirror_camera(mirror._mirror_camera, on_plane, mirror.cull_mask, true)).is_false()
	assert_bool(mirror._configure_mirror_camera(mirror._mirror_camera, in_front, mirror.cull_mask, true)).is_true()

	mirror.configure_reflected_view(on_plane, mirror.cull_mask)
	assert_int(mirror._reflected_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	mirror.configure_reflected_view(in_front, mirror.cull_mask)
	assert_int(mirror._reflected_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)

	root.queue_free()


func test_inactive_direct_viewport_stays_paused() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")

	# Even before its first render, a mirror the player cannot see must not render.
	mirror._has_rendered_direct = false
	mirror.set_direct_viewport_active(false)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)

	mirror.set_direct_viewport_active(true)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)

	root.queue_free()


func test_nested_reveal_mirror_cull_mask_and_camera() -> void:
	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.YELLOW,
		Pigments.Pigment.BLUE
	)
	var inner_mirror: Mirror3D = root.get_node("InnerMirror")
	var outer_mirror: Mirror3D = root.get_node("OuterMirror")
	MirrorManager.refresh_now()

	var yellow_hidden_layer: int = Pigments.get_entity_layer(Pigments.Pigment.YELLOW, true)
	var blue_hidden_layer: int = Pigments.get_entity_layer(Pigments.Pigment.BLUE, true)
	var green_hidden_layer: int = Pigments.get_entity_layer(Pigments.Pigment.GREEN, true)

	# Directly, the yellow inner mirror reveals yellow hidden entities.
	# Reflected inside the blue outer mirror, Yellow + Blue mixes to Green:
	# its reflected glass reveals green hidden entities (not yellow or blue) and has a green border.
	assert_bool(_has_layer(inner_mirror._mirror_camera.cull_mask, yellow_hidden_layer)).is_true()
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, yellow_hidden_layer)).is_false()
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, blue_hidden_layer)).is_false()
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, green_hidden_layer)).is_true()
	assert_that(
		_reflected_border_color(inner_mirror, 0)
	).is_equal(Pigments.COLORS[Pigments.Pigment.GREEN])

	var expected_pos: Vector3 = inner_mirror.reflect_point(outer_mirror._mirror_camera.global_position)
	assert_bool(inner_mirror._reflected_camera.global_position.distance_to(expected_pos) < 0.01).is_true()

	# Red + Yellow mixes to Orange.
	inner_mirror.pigment = Pigments.Pigment.RED
	outer_mirror.pigment = Pigments.Pigment.YELLOW
	inner_mirror._apply_pigment()
	outer_mirror._apply_pigment()
	MirrorManager.refresh_now()

	var orange_hidden_layer: int = Pigments.get_entity_layer(Pigments.Pigment.ORANGE, true)
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, orange_hidden_layer)).is_true()
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, yellow_hidden_layer)).is_false()
	assert_that(
		_reflected_border_color(inner_mirror, 0)
	).is_equal(Pigments.COLORS[Pigments.Pigment.ORANGE])

	root.queue_free()


func test_inner_mirror_seen_by_two_outer_mirrors_gets_one_reflected_view_each() -> void:
	# A blue mirror shown inside a yellow and a red mirror at the same time must render one view per
	# outer mirror (green from the yellow one, violet from the red one), each from that outer mirror's
	# viewpoint. A single shared view shows the wrong pigment and a distorted image in one of them.
	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.BLUE,
		Pigments.Pigment.YELLOW
	)
	var inner_mirror: Mirror3D = root.get_node("InnerMirror")
	var yellow_outer: Mirror3D = root.get_node("OuterMirror")
	# Two narrow outer mirrors side by side, each showing part of the inner mirror.
	yellow_outer.size = Vector2(1.0, 3.0)
	yellow_outer.global_position = Vector3(0.4, 1.5, 3.0)
	var red_outer: Mirror3D = _add_mirror(
		root, "RedOuterMirror", Pigments.Pigment.RED, Vector3(1.6, 1.5, 3.0)
	)
	await get_tree().physics_frame
	MirrorManager.refresh_now()

	var yellow_slot: int = inner_mirror.get_reflected_slot(Mirror3D.reflected_view_key([yellow_outer]))
	var red_slot: int = inner_mirror.get_reflected_slot(Mirror3D.reflected_view_key([red_outer]))
	assert_int(yellow_slot).is_greater_equal(0)
	assert_int(red_slot).is_greater_equal(0)
	assert_int(red_slot).is_not_equal(yellow_slot)
	if yellow_slot < 0 or red_slot < 0 or yellow_slot == red_slot:
		root.free()
		return

	var expected := {
		yellow_slot: [yellow_outer, Pigments.Pigment.GREEN],
		red_slot: [red_outer, Pigments.Pigment.VIOLET],
	}
	for slot: int in expected:
		var outer: Mirror3D = expected[slot][0]
		var mixed: Pigments.Pigment = expected[slot][1]
		var camera: Camera3D = inner_mirror._reflected_cameras[slot]
		assert_bool(_has_layer(camera.cull_mask, Pigments.get_entity_layer(mixed, true))).is_true()
		assert_bool(_has_layer(camera.cull_mask, Pigments.get_entity_layer(Pigments.Pigment.BLUE, true))).is_false()
		var expected_pos: Vector3 = inner_mirror.reflect_point(outer._mirror_camera.global_position)
		assert_bool(camera.global_position.distance_to(expected_pos) < 0.01).is_true()
		assert_int(inner_mirror._reflected_viewports[slot].render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)

		# The glass shader picks the view whose stored viewpoint matches the outer mirror camera drawing it.
		var observer: Vector3 = _reflected_observer(inner_mirror, slot)
		assert_bool(observer.distance_to(outer._mirror_camera.global_position) < 0.001).is_true()
		assert_that(_reflected_border_color(inner_mirror, slot)).is_equal(Pigments.COLORS[mixed])

	# Slots stay put across frames so the views never swap between outer mirrors.
	MirrorManager.refresh_now()
	assert_int(inner_mirror.get_reflected_slot(Mirror3D.reflected_view_key([yellow_outer]))).is_equal(yellow_slot)
	assert_int(inner_mirror.get_reflected_slot(Mirror3D.reflected_view_key([red_outer]))).is_equal(red_slot)

	root.queue_free()


func test_mirror_inside_nested_glass_gets_three_mirror_view() -> void:
	# A red dissolve-mirror seen inside a blue mirror, itself seen inside a yellow mirror, must be drawn
	# inside the blue mirror's (green) glass. Its view is rendered from the blue mirror's reflected camera,
	# with the three-way mix (red + blue + yellow = white) and the red mirror's own DISSOLVE type.
	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.BLUE,
		Pigments.Pigment.YELLOW
	)
	var middle: Mirror3D = root.get_node("InnerMirror")
	var outer: Mirror3D = root.get_node("OuterMirror")
	var innermost: Mirror3D = _add_mirror(
		root, "InnermostMirror", Pigments.Pigment.RED, Vector3(2.5, 1.5, 1.0)
	)
	await get_tree().physics_frame
	MirrorManager.refresh_now()

	var has_chain: bool = false
	for chain: Array in MirrorManager.get_drawn_chains(outer):
		if chain.size() == 3 and chain[0] == innermost and chain[1] == middle:
			has_chain = true
	assert_bool(has_chain).is_true()
	var middle_slot: int = middle.get_reflected_slot(Mirror3D.reflected_view_key([outer]))
	var slot: int = innermost.get_reflected_slot(Mirror3D.reflected_view_key([outer, middle]))
	assert_int(middle_slot).is_greater_equal(0)
	assert_int(slot).is_greater_equal(0)
	if not has_chain or middle_slot < 0 or slot < 0:
		root.free()
		return

	# The blue mirror's view for the yellow mirror draws other mirrors' glass, so the red mirror shows up in it.
	var middle_camera: Camera3D = middle._reflected_cameras[middle_slot]
	assert_bool(_has_layer(middle_camera.cull_mask, Mirror3D.REFLECTED_MIRROR_LAYER)).is_true()

	var camera: Camera3D = innermost._reflected_cameras[slot]
	assert_bool(_reflected_observer(innermost, slot).distance_to(middle_camera.global_position) < 0.001).is_true()
	var expected_pos: Vector3 = innermost.reflect_point(middle_camera.global_position)
	assert_bool(camera.global_position.distance_to(expected_pos) < 0.01).is_true()
	assert_int(innermost._reflected_viewports[slot].render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_that(_reflected_border_color(innermost, slot)).is_equal(Pigments.COLORS[Pigments.Pigment.WHITE])
	# A white dissolve-mirror hides every manifest hue entity. Reflections stop at three mirrors deep.
	for hue: Pigments.Pigment in Pigments.Pigment.values():
		assert_bool(_has_layer(camera.cull_mask, Pigments.get_entity_layer(hue, false))).is_false()
	assert_bool(_has_layer(camera.cull_mask, Mirror3D.REFLECTED_MIRROR_LAYER)).is_false()

	# Slots stay put across frames.
	MirrorManager.refresh_now()
	assert_int(innermost.get_reflected_slot(Mirror3D.reflected_view_key([outer, middle]))).is_equal(slot)
	assert_int(middle.get_reflected_slot(Mirror3D.reflected_view_key([outer]))).is_equal(middle_slot)

	# Once the red mirror leaves the blue mirror's glass, its view stops and the blue mirror's view
	# no longer draws other mirrors' glass.
	innermost.global_position = Vector3(40.0, 1.5, 1.0)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	assert_int(innermost.get_reflected_slot(Mirror3D.reflected_view_key([outer, middle]))).is_equal(-1)
	assert_bool(_has_layer(middle_camera.cull_mask, Mirror3D.REFLECTED_MIRROR_LAYER)).is_false()

	root.queue_free()


func test_render_depth_setting_is_clamped_and_registered() -> void:
	assert_bool(ProjectSettings.has_setting(MirrorManager.RENDER_DEPTH_SETTING)).is_true()
	assert_int(int(ProjectSettings.get_setting(MirrorManager.RENDER_DEPTH_SETTING))).is_equal(
		MirrorManager.DEFAULT_RENDER_DEPTH
	)
	MirrorManager.render_depth = 0
	assert_int(MirrorManager.render_depth).is_equal(1)
	MirrorManager.render_depth = 99
	assert_int(MirrorManager.render_depth).is_equal(MirrorManager.MAX_RENDER_DEPTH)


func test_render_depth_limits_how_deep_mirrors_are_drawn() -> void:
	# Blue mirror seen in a yellow one, and a red mirror seen in the blue glass. The two parallel mirrors
	# (blue and red) also reflect each other, which gives a 4-mirror chain [blue, red, blue, yellow].
	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.BLUE,
		Pigments.Pigment.YELLOW
	)
	var blue: Mirror3D = root.get_node("InnerMirror")
	var yellow: Mirror3D = root.get_node("OuterMirror")
	var red: Mirror3D = _add_mirror(
		root, "RedMirror", Pigments.Pigment.RED, Vector3(2.5, 1.5, 1.0)
	)
	await get_tree().physics_frame

	var two_deep: String = Mirror3D.reflected_view_key([yellow])
	var three_deep: String = Mirror3D.reflected_view_key([yellow, blue])
	var four_deep: String = Mirror3D.reflected_view_key([yellow, blue, red])

	# Depth 1: only the mirror the player looks at is drawn, no mirror shows up inside another.
	MirrorManager.render_depth = 1
	MirrorManager.refresh_now()
	assert_int(blue.get_reflected_slot(two_deep)).is_equal(-1)
	assert_int(red.get_reflected_slot(three_deep)).is_equal(-1)

	# Depth 2 draws a mirror inside a mirror, and no chain longer than that.
	MirrorManager.render_depth = 2
	MirrorManager.refresh_now()
	assert_int(blue.get_reflected_slot(two_deep)).is_greater_equal(0)
	assert_int(red.get_reflected_slot(three_deep)).is_equal(-1)
	assert_bool(_has_chain(yellow, [red, blue, yellow])).is_false()
	assert_bool(_has_layer(blue._reflected_cameras[blue.get_reflected_slot(two_deep)].cull_mask, Mirror3D.REFLECTED_MIRROR_LAYER)).is_false()

	# Depth 3: one more level, and the blue view now draws the red mirror's glass.
	MirrorManager.render_depth = 3
	MirrorManager.refresh_now()
	assert_int(red.get_reflected_slot(three_deep)).is_greater_equal(0)
	assert_int(blue.get_reflected_slot(Mirror3D.reflected_view_key([yellow, blue, red]))).is_equal(-1)
	assert_bool(_has_chain(yellow, [blue, red, blue, yellow])).is_false()
	assert_bool(_has_layer(blue._reflected_cameras[blue.get_reflected_slot(two_deep)].cull_mask, Mirror3D.REFLECTED_MIRROR_LAYER)).is_true()

	# Depth 4: the blue mirror appears again inside the red glass, drawn from the red mirror's view.
	MirrorManager.render_depth = 4
	MirrorManager.refresh_now()
	assert_bool(_has_chain(yellow, [blue, red, blue, yellow])).is_true()
	var slot: int = blue.get_reflected_slot(four_deep)
	var red_slot: int = red.get_reflected_slot(three_deep)
	assert_int(slot).is_greater_equal(0)
	assert_int(red_slot).is_greater_equal(0)
	if slot >= 0 and red_slot >= 0:
		var red_camera: Camera3D = red._reflected_cameras[red_slot]
		assert_bool(_has_layer(red_camera.cull_mask, Mirror3D.REFLECTED_MIRROR_LAYER)).is_true()
		assert_bool(_reflected_observer(blue, slot).distance_to(red_camera.global_position) < 0.001).is_true()
		assert_that(_reflected_border_color(blue, slot)).is_equal(Pigments.COLORS[Pigments.Pigment.WHITE])
		assert_int(blue._reflected_viewports[slot].render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)

	root.queue_free()


func test_nested_dissolve_mirror_cull_mask_and_camera() -> void:
	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.RED,
		Pigments.Pigment.BLUE
	)
	var inner_mirror: Mirror3D = root.get_node("InnerMirror")
	var outer_mirror: Mirror3D = root.get_node("OuterMirror")
	MirrorManager.refresh_now()

	var red_manifest_layer: int = Pigments.get_entity_layer(Pigments.Pigment.RED, false)
	var violet_manifest_layer: int = Pigments.get_entity_layer(Pigments.Pigment.VIOLET, false)

	# A mirror never draws manifest layers. Red + Blue mixes to violet, so the nested view shows violet's hidden layer.
	assert_bool(_has_layer(inner_mirror._mirror_camera.cull_mask, red_manifest_layer)).is_false()
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, red_manifest_layer)).is_false()
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, violet_manifest_layer)).is_false()
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, Pigments.get_entity_layer(Pigments.Pigment.VIOLET, true))).is_true()
	assert_that(
		_reflected_border_color(inner_mirror, 0)
	).is_equal(Pigments.COLORS[Pigments.Pigment.VIOLET])

	# When the inner mirror is a Blue Reveal mirror reflected inside a Red Dissolve mirror,
	# the nested mirror keeps the inner mirror's REVEAL type (Violet Reveal) so manifest entities stay visible.
	inner_mirror.pigment = Pigments.Pigment.BLUE
	outer_mirror.pigment = Pigments.Pigment.RED
	inner_mirror._apply_pigment()
	outer_mirror._apply_pigment()
	MirrorManager.refresh_now()

	var violet_hidden_layer: int = Pigments.get_entity_layer(Pigments.Pigment.VIOLET, true)
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, violet_manifest_layer)).is_false()
	assert_bool(_has_layer(inner_mirror._reflected_camera.cull_mask, violet_hidden_layer)).is_true()

	root.queue_free()


func test_nested_reveal_linking_and_collider_across_two_mirrors() -> void:
	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.YELLOW,
		Pigments.Pigment.BLUE
	)
	var inner_mirror: Mirror3D = root.get_node("InnerMirror")
	var outer_mirror: Mirror3D = root.get_node("OuterMirror")
	var inner_interaction: Node = inner_mirror.get_node("Interaction")
	var outer_interaction: Node = outer_mirror.get_node("Interaction")

	# Position the hidden object so 1-bounce misses OuterMirror,
	# and only the 2-bounce path (Object -> InnerMirror -> OuterMirror -> Player) reaches the camera.
	var hidden_obj: PigmentEntity = _spawn_object(
		root,
		Pigments.Pigment.YELLOW,
		true,
		Vector3(3.0, 1.5, 2.0)
	)
	inner_interaction.is_mirror_visible = false
	outer_interaction.is_mirror_visible = true
	MirrorManager.refresh_now()

	await _wait_for_link_eval(outer_interaction)

	# Yellow through a blue mirror mixes to green, so a yellow object cannot be shot.
	assert_bool(_shot_hits(root, hidden_obj)).is_false()
	assert_bool(hidden_obj.is_collidable()).is_false()

	# Green matches the mixed pigment, so the shot hits it. It stays in the mirror, so it stays non-solid.
	hidden_obj.pigment = Pigments.Pigment.GREEN
	hidden_obj._apply_layers_and_material()
	hidden_obj._update_real_world_collider()
	MirrorManager.refresh_now()

	await _wait_for_link_eval(outer_interaction)

	# This placement is beside the straight crosshair path, so the shot does not reach it.
	assert_bool(_shot_hits(root, hidden_obj)).is_false()
	assert_bool(hidden_obj.is_collidable()).is_false()

	root.queue_free()


func test_nested_dissolve_linking_and_collider_across_two_mirrors() -> void:
	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.RED,
		Pigments.Pigment.BLUE
	)
	var inner_mirror: Mirror3D = root.get_node("InnerMirror")
	var outer_mirror: Mirror3D = root.get_node("OuterMirror")
	var inner_interaction: Node = inner_mirror.get_node("Interaction")
	var outer_interaction: Node = outer_mirror.get_node("Interaction")

	var manifest_obj: PigmentEntity = _spawn_object(
		root,
		Pigments.Pigment.RED,
		false,
		Vector3(3.0, 1.5, 2.0)
	)
	inner_interaction.is_mirror_visible = false
	outer_interaction.is_mirror_visible = true
	MirrorManager.refresh_now()

	await _wait_for_link_eval(outer_interaction)

	# Red through a blue mirror mixes to violet, so a red object cannot be shot. It stays solid.
	assert_bool(_shot_hits(root, manifest_obj)).is_false()
	assert_bool(manifest_obj.is_collidable()).is_true()

	# Violet matches, so the shot hits it. It is in the world, so it stays solid until it is shot.
	manifest_obj.pigment = Pigments.Pigment.VIOLET
	manifest_obj._apply_layers_and_material()
	manifest_obj._update_real_world_collider()
	MirrorManager.refresh_now()

	await _wait_for_link_eval(outer_interaction)

	# This placement is beside the straight crosshair path, so the shot does not reach it.
	assert_bool(_shot_hits(root, manifest_obj)).is_false()
	assert_bool(manifest_obj.is_collidable()).is_true()

	root.queue_free()


func test_legacy_is_invisible_property_sets_hidden_entity() -> void:
	var entity: PigmentEntity = _make_object()
	entity.set(&"is_invisible", true)
	assert_bool(entity.hidden_entity).is_true()
	assert_bool(entity.is_hidden_entity()).is_true()
	entity.free()


func test_mesh_only_hidden_entity_generates_collider() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var interaction: Node = mirror.get_node("Interaction")
	(root.get_node("Front") as Node3D).global_position = Vector3(40, 1, 0)
	(root.get_node("Hidden") as Node3D).global_position = Vector3(-40, 1, 0)

	var crate := _make_mesh_instance("Crate", BoxMesh.new(), Vector3.ZERO)
	var entity := _attach_pigment_entity(crate, Pigments.Pigment.BLUE, true)
	root.add_child(crate)
	crate.global_position = Vector3(0, 1, 0.5)

	var collider: StaticBody3D = crate.get_node_or_null("Collider") as StaticBody3D
	assert_that(collider).is_not_null()
	assert_bool(collider.get_node("CrateShape").shape is ConvexPolygonShape3D).is_true()
	var hidden_layer: int = Pigments.get_entity_layer(Pigments.Pigment.BLUE, true)
	assert_int(crate.layers).is_equal(1 << (hidden_layer - 1))
	assert_bool(_has_layer(collider.collision_layer, hidden_layer)).is_true()
	assert_bool(entity.is_collidable()).is_false()

	# Seen in the mirror, but still in the mirror, so it stays non-solid until it is shot.
	await get_tree().physics_frame
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, entity)).is_true()
	assert_bool(entity.is_collidable()).is_false()
	assert_int(crate.layers).is_equal(1 << (hidden_layer - 1))

	# Out of the mirror's reflected-world: no longer linked, no longer solid.
	crate.global_position = Vector3(30, 1, 0.5)
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, entity)).is_false()
	assert_bool(entity.is_collidable()).is_false()

	root.queue_free()


func test_grouped_manifest_entity_applies_pigment_to_all_geometry() -> void:
	var root := Node3D.new()
	add_child(root)

	var shelf := Node3D.new()
	shelf.name = "Shelf"
	shelf.add_child(_make_mesh_instance("Left", BoxMesh.new(), Vector3(-1, 0, 0)))
	shelf.add_child(_make_mesh_instance("Right", SphereMesh.new(), Vector3(1, 0, 0)))
	var top := CSGBox3D.new()
	top.name = "Top"
	top.size = Vector3(3, 0.2, 1)
	top.position = Vector3(0, 0.6, 0)
	shelf.add_child(top)
	var entity := _attach_pigment_entity(shelf, Pigments.Pigment.YELLOW, false)
	shelf.scale = Vector3(2, 1, 1)
	root.add_child(shelf)
	shelf.global_position = Vector3(0, 1, 0)
	await _wait_frames(PigmentEntity.MAX_CSG_BAKE_FRAMES)

	assert_int(entity.geometries.size()).is_equal(3)
	var manifest_layer: int = Pigments.get_entity_layer(Pigments.Pigment.YELLOW, false)
	for geometry: GeometryInstance3D in entity.geometries:
		assert_int(geometry.layers).is_equal(1 << (manifest_layer - 1))
		assert_object(geometry.material_override).is_same(PigmentEntity.PIGMENT_MATERIALS[Pigments.Pigment.YELLOW])

	var collider: StaticBody3D = shelf.get_node_or_null("Collider") as StaticBody3D
	assert_that(collider).is_not_null()
	assert_int(collider.get_child_count()).is_equal(3)
	for shape_name: String in ["LeftShape", "RightShape", "TopShape"]:
		assert_that(collider.get_node_or_null(shape_name)).is_not_null()
	# Collision shapes never inherit the entity's non-uniform scale.
	assert_bool(collider.global_basis.get_scale().is_equal_approx(Vector3.ONE)).is_true()

	# Link sampling covers all geometry, including the detailed sphere through its convex hull.
	var points: PackedVector3Array = entity.get_link_sample_points()
	assert_int(points.size()).is_greater(0)
	var bounds: AABB = entity.get_world_aabb().grow(0.01)
	for point: Vector3 in points:
		assert_bool(bounds.has_point(point)).is_true()

	assert_bool(entity.is_collidable()).is_true()
	entity.make_hidden()
	for body: CollisionObject3D in entity.bodies:
		assert_bool(_has_layer(body.collision_layer, Pigments.ENTITY_COLLIDER_LAYER)).is_false()

	root.queue_free()


func test_existing_static_body_is_reused() -> void:
	var root := Node3D.new()
	add_child(root)

	var pillars := Node3D.new()
	pillars.name = "Pillars"
	for pillar_name: String in ["West", "East"]:
		var pillar := _make_mesh_instance(pillar_name, BoxMesh.new(), Vector3(-1 if pillar_name == "West" else 1, 0, 0))
		var body := StaticBody3D.new()
		var shape_node := CollisionShape3D.new()
		shape_node.shape = BoxShape3D.new()
		body.add_child(shape_node)
		pillar.add_child(body)
		pillars.add_child(pillar)
	var entity := _attach_pigment_entity(pillars, Pigments.Pigment.RED, false)
	root.add_child(pillars)
	await get_tree().physics_frame

	assert_that(pillars.get_node_or_null("Collider")).is_null()
	assert_int(entity.geometries.size()).is_equal(2)
	assert_int(entity.bodies.size()).is_equal(2)
	var manifest_layer: int = Pigments.get_entity_layer(Pigments.Pigment.RED, false)
	for body: CollisionObject3D in entity.bodies:
		assert_bool(_has_layer(body.collision_layer, manifest_layer)).is_true()
		assert_bool(_has_layer(body.collision_layer, Pigments.ENTITY_COLLIDER_LAYER)).is_true()

	# Sending the entity into the mirror disables every collider body.
	entity.make_hidden()
	for body: CollisionObject3D in entity.bodies:
		assert_bool(_has_layer(body.collision_layer, Pigments.ENTITY_COLLIDER_LAYER)).is_false()

	root.queue_free()


func test_nested_pigment_entity_stays_separate() -> void:
	var root := Node3D.new()
	add_child(root)

	var cabinet := Node3D.new()
	cabinet.name = "Cabinet"
	var cabinet_body := _make_mesh_instance("Body", BoxMesh.new(), Vector3.ZERO)
	cabinet.add_child(cabinet_body)
	var handle := _make_mesh_instance("Handle", BoxMesh.new(), Vector3(0, 0, 0.7))
	handle.scale = Vector3(0.3, 0.3, 0.3)
	cabinet.add_child(handle)
	var handle_entity := _attach_pigment_entity(handle, Pigments.Pigment.BLUE, false)
	var cabinet_entity := _attach_pigment_entity(cabinet, Pigments.Pigment.RED, false)
	root.add_child(cabinet)
	await get_tree().physics_frame

	assert_int(cabinet_entity.geometries.size()).is_equal(1)
	assert_object(cabinet_entity.geometries[0]).is_same(cabinet_body)
	assert_int(handle_entity.geometries.size()).is_equal(1)
	assert_int(cabinet_body.layers).is_equal(1 << (Pigments.get_entity_layer(Pigments.Pigment.RED, false) - 1))
	assert_int(handle.layers).is_equal(1 << (Pigments.get_entity_layer(Pigments.Pigment.BLUE, false) - 1))

	assert_int(cabinet.get_node("Collider").get_child_count()).is_equal(1)
	assert_int(handle_entity.bodies.size()).is_equal(1)
	assert_bool(cabinet_entity.bodies.has(handle_entity.bodies[0])).is_false()

	root.queue_free()


func test_csg_hidden_entity_links_through_reveal_mirror() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var interaction: Node = mirror.get_node("Interaction")
	(root.get_node("Front") as Node3D).global_position = Vector3(40, 1, 0)
	(root.get_node("Hidden") as Node3D).global_position = Vector3(-40, 1, 0)

	var block := CSGBox3D.new()
	block.name = "Block"
	block.use_collision = true
	var entity := _attach_pigment_entity(block, Pigments.Pigment.BLUE, true)
	root.add_child(block)
	# Start outside the mirror's reflected-world: the collider is generated a frame later, once the CSG mesh exists.
	block.global_position = Vector3(30, 1, 0.5)
	await _wait_frames(PigmentEntity.MAX_CSG_BAKE_FRAMES)
	await _wait_for_link_eval(interaction)

	assert_bool(block.use_collision).is_false()
	var collider: StaticBody3D = block.get_node_or_null("Collider") as StaticBody3D
	assert_that(collider).is_not_null()
	assert_bool(_shot_hits(root, entity)).is_false()
	assert_bool(entity.is_collidable()).is_false()

	# The late collider must not occlude its own entity's link.
	block.global_position = Vector3(0, 1, 0.5)
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, entity)).is_true()
	assert_bool(entity.is_collidable()).is_false()

	root.queue_free()


func test_dissolve_exit_pushes_player_out_of_convex_collider() -> void:
	var root := Node3D.new()
	add_child(root)
	var player: CharacterBody3D = PLAYER_SCENE.instantiate()
	root.add_child(player)
	player.global_position = Vector3(0, 0, 0)

	var cylinder := CylinderMesh.new()
	cylinder.height = 1.0
	var barrel := _make_mesh_instance("Barrel", cylinder, Vector3.ZERO)
	var entity := _attach_pigment_entity(barrel, Pigments.Pigment.BLUE, false)
	root.add_child(barrel)
	barrel.global_position = Vector3(0, 1, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool((entity.static_body.get_child(0) as CollisionShape3D).shape is ConvexPolygonShape3D).is_true()

	entity.make_hidden()
	player.global_position = Vector3(0, 0.5, 0)

	entity.make_manifest()
	await get_tree().physics_frame
	await get_tree().physics_frame

	assert_bool(entity.is_collidable()).is_true()
	assert_vector(barrel.global_position).is_equal(Vector3(0, 1, 0))
	assert_bool(player.global_position.distance_to(Vector3(0, 0.5, 0)) > 0.01).is_true()

	root.queue_free()


func test_child_pigment_entity_paints_parent_mesh() -> void:
	var root := Node3D.new()
	add_child(root)

	var crate := _make_mesh_instance("Crate", BoxMesh.new(), Vector3.ZERO)
	var entity := _add_pigment_child(crate, Pigments.Pigment.RED, false)
	root.add_child(crate)
	await get_tree().process_frame
	await get_tree().physics_frame

	assert_that(crate.get_script()).is_null()
	assert_object(entity.get_parent()).is_same(crate)
	var manifest_layer: int = Pigments.get_entity_layer(Pigments.Pigment.RED, false)
	assert_object(crate.material_override).is_same(PigmentEntity.PIGMENT_MATERIALS[Pigments.Pigment.RED])
	assert_int(crate.layers).is_equal(1 << (manifest_layer - 1))
	var collider: StaticBody3D = crate.get_node_or_null("Collider") as StaticBody3D
	assert_that(collider).is_not_null()
	assert_bool(_has_layer(collider.collision_layer, manifest_layer)).is_true()
	assert_bool(_has_layer(collider.collision_layer, Pigments.ENTITY_COLLIDER_LAYER)).is_true()
	assert_bool(entity.is_collidable()).is_true()

	root.queue_free()


func test_surface_material_overrides_shared_pigment_material() -> void:
	var root := Node3D.new()
	add_child(root)

	var block := _make_mesh_instance("Block", BoxMesh.new(), Vector3.ZERO)
	var entity := _attach_pigment_entity(block, Pigments.Pigment.BLUE, true)
	root.add_child(block)
	await get_tree().physics_frame

	var custom := StandardMaterial3D.new()
	custom.albedo_color = Color(0.4, 0.2, 0.1)
	entity.surface_material = custom
	entity._apply_layers_and_material()
	var hidden_layer: int = Pigments.get_entity_layer(Pigments.Pigment.BLUE, true)
	assert_object(block.material_override).is_same(custom)
	assert_int(block.layers).is_equal(1 << (hidden_layer - 1))

	# A custom look survives moving the entity between the mirror and the world.
	entity.make_manifest()
	entity.make_hidden()
	assert_object(block.material_override).is_same(custom)

	entity.pigment = Pigments.Pigment.RED
	entity._apply_layers_and_material()
	assert_object(block.material_override).is_same(custom)
	assert_int(block.layers).is_equal(1 << (Pigments.get_entity_layer(Pigments.Pigment.RED, true) - 1))

	entity.surface_material = null
	entity._apply_layers_and_material()
	assert_object(block.material_override).is_same(PigmentEntity.PIGMENT_MATERIALS[Pigments.Pigment.RED])

	root.queue_free()


func test_plain_parent_pigment_child_paints_links_and_restores() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var interaction: Node = mirror.get_node("Interaction")
	(root.get_node("Front") as Node3D).global_position = Vector3(40, 1, 0)
	(root.get_node("Hidden") as Node3D).global_position = Vector3(-40, 1, 0)

	var host := Node3D.new()
	host.name = "Prop"
	root.add_child(host)
	# Start outside the mirror's reflection so the hidden entity is unlinked first.
	host.global_position = Vector3(40, 1, 0)
	var mesh := _make_mesh_instance("Crate", BoxMesh.new(), Vector3.ZERO)
	var original_layers: int = mesh.layers
	var original_material: Material = mesh.material_override
	host.add_child(mesh)
	var entity := _add_pigment_child(host, Pigments.Pigment.BLUE, true)
	await get_tree().process_frame
	await get_tree().physics_frame

	assert_object(entity.get_parent()).is_same(host)
	var hidden_layer: int = Pigments.get_entity_layer(Pigments.Pigment.BLUE, true)
	assert_object(mesh.material_override).is_same(PigmentEntity.PIGMENT_MATERIALS[Pigments.Pigment.BLUE])
	assert_int(mesh.layers).is_equal(1 << (hidden_layer - 1))
	var collider: StaticBody3D = host.get_node_or_null("Collider") as StaticBody3D
	assert_that(collider).is_not_null()
	assert_bool(entity.is_collidable()).is_false()

	host.global_position = Vector3(0, 1, 0.5)
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, entity)).is_true()
	assert_bool(entity.is_collidable()).is_false()
	assert_bool(_has_layer(collider.collision_layer, Pigments.ENTITY_COLLIDER_LAYER)).is_false()

	host.remove_child(entity)
	entity.free()
	assert_object(mesh.material_override).is_same(original_material)
	assert_int(mesh.layers).is_equal(original_layers)
	assert_that(host.get_node_or_null("Collider")).is_same(collider)
	assert_int(collider.collision_layer).is_equal(1)
	assert_int(collider.collision_mask).is_equal(1)

	root.queue_free()


func test_later_pigment_sibling_does_not_repaint() -> void:
	var root := Node3D.new()
	add_child(root)
	var mesh := _make_mesh_instance("Crate", BoxMesh.new(), Vector3.ZERO)
	root.add_child(mesh)
	var first := _add_pigment_child(root, Pigments.Pigment.RED, false)
	var second := _add_pigment_child(root, Pigments.Pigment.BLUE, false)
	await get_tree().process_frame
	await get_tree().physics_frame

	assert_object(mesh.material_override).is_same(PigmentEntity.PIGMENT_MATERIALS[Pigments.Pigment.RED])
	var warnings := second._get_configuration_warnings()
	assert_int(warnings.size()).is_equal(1)
	assert_bool(warnings[0].contains("already colors")).is_true()

	root.queue_free()


class MockSelfCollidingMesh extends MeshInstance3D:
	enum CollisionMode { NONE = 0, CONVEX = 1 }

	var collision_mode: int = CollisionMode.NONE:
		set(value):
			collision_mode = value
			if is_inside_tree():
				call_deferred(&"refresh_collision")

	var collision_layer: int = 1:
		set(value):
			collision_layer = value
			var body := get_node_or_null("_UBCollision") as StaticBody3D
			if body != null:
				body.collision_layer = collision_layer

	var collision_mask: int = 1:
		set(value):
			collision_mask = value
			var body := get_node_or_null("_UBCollision") as StaticBody3D
			if body != null:
				body.collision_mask = collision_mask

	func _ready() -> void:
		refresh_collision()

	func refresh_collision() -> void:
		var existing := get_node_or_null("_UBCollision") as StaticBody3D
		if collision_mode == CollisionMode.NONE:
			if existing != null:
				remove_child(existing)
				existing.free()
			return
		if not is_inside_tree():
			return
		if existing == null:
			existing = StaticBody3D.new()
			existing.name = "_UBCollision"
			var shape := CollisionShape3D.new()
			shape.shape = BoxShape3D.new()
			existing.add_child(shape)
			add_child(existing)
		if is_instance_valid(existing):
			existing.collision_layer = collision_layer
			existing.collision_mask = collision_mask


func test_unibuilder_mesh_uses_pigment_layers_and_links() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var interaction: Node = mirror.get_node("Interaction")
	(root.get_node("Front") as Node3D).global_position = Vector3(40, 1, 0)
	(root.get_node("Hidden") as Node3D).global_position = Vector3(-40, 1, 0)

	var carved := MockSelfCollidingMesh.new()
	carved.name = "Carved"
	carved.mesh = BoxMesh.new()
	carved.collision_mode = MockSelfCollidingMesh.CollisionMode.CONVEX
	var entity := _add_pigment_child(carved, Pigments.Pigment.BLUE, true)
	root.add_child(carved)
	# Start outside the mirror's reflection so the hidden entity is unlinked first.
	carved.global_position = Vector3(40, 1, 0)
	await get_tree().physics_frame

	assert_bool(carved.get_script() != PIGMENT_ENTITY_SCRIPT).is_true()
	assert_object(entity.get_parent()).is_same(carved)
	assert_object(carved.material_override).is_same(PigmentEntity.PIGMENT_MATERIALS[Pigments.Pigment.BLUE])
	var hidden_layer: int = Pigments.get_entity_layer(Pigments.Pigment.BLUE, true)
	assert_bool(_has_layer(carved.layers, hidden_layer)).is_true()
	assert_bool(_has_layer(carved.collision_layer, hidden_layer)).is_true()
	assert_bool(_has_layer(carved.collision_layer, 1)).is_false()
	assert_bool(_has_layer(carved.collision_layer, Pigments.ENTITY_COLLIDER_LAYER)).is_false()

	var body: StaticBody3D = carved.get_node_or_null("_UBCollision") as StaticBody3D
	assert_that(body).is_not_null()
	assert_bool(_has_layer(body.collision_layer, hidden_layer)).is_true()
	assert_bool(_has_layer(body.collision_layer, 1)).is_false()
	assert_that(carved.get_node_or_null("Collider")).is_null()
	assert_bool(entity.is_collidable()).is_false()

	carved.global_position = Vector3(0, 1, 0.5)
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, entity)).is_true()
	assert_bool(entity.is_collidable()).is_false()
	assert_bool(_has_layer(carved.collision_layer, Pigments.ENTITY_COLLIDER_LAYER)).is_false()
	assert_bool(_has_layer(body.collision_layer, Pigments.ENTITY_COLLIDER_LAYER)).is_false()
	assert_bool(_has_layer(carved.collision_layer, 1)).is_false()
	assert_bool(_has_layer(body.collision_layer, 1)).is_false()

	root.queue_free()


func test_entity_placed_after_mirror_in_scene_tree_tracks_and_dissolves() -> void:
	# Build the whole subtree before adding it to the scene tree, matching a .tscn
	# where an earlier entity sits above Mirrors and another prop sits below Mirrors.
	var root := Node3D.new()

	var player: CharacterBody3D = PLAYER_SCENE.instantiate()
	player.name = "Player"
	player.position = Vector3(0, 0, -2)
	root.add_child(player)

	var earlier := Node3D.new()
	earlier.name = "EarlierProp"
	earlier.position = Vector3(40, 1, 0)
	earlier.add_child(_make_mesh_instance("Mesh", BoxMesh.new(), Vector3.ZERO))
	_add_pigment_child(earlier, Pigments.Pigment.BLUE, false)
	root.add_child(earlier)

	var mirror: Mirror3D = MIRROR_SCENE.instantiate()
	mirror.name = "Mirror"
	mirror.pigment = Pigments.Pigment.BLUE
	mirror.always_active = true
	mirror.size = Vector2(4, 3)
	root.add_child(mirror)

	var later := Node3D.new()
	later.name = "LaterProp"
	later.position = Vector3(0, 1, 0.5)
	later.add_child(_make_mesh_instance("Mesh", BoxMesh.new(), Vector3.ZERO))
	var later_body := StaticBody3D.new()
	var later_shape := CollisionShape3D.new()
	later_shape.shape = BoxShape3D.new()
	later_body.add_child(later_shape)
	later.add_child(later_body)
	var later_entity := _add_pigment_child(later, Pigments.Pigment.BLUE, true)
	root.add_child(later)

	add_child(root)
	_place_mirror_glass(mirror, Vector3(0, 1.5, 3), Vector3(0.0, PI, 0.0))
	var player_cam := player.get_node("CamHolder/Camera3D") as Camera3D
	player_cam.make_current()
	var interaction: Node = mirror.get_node("Interaction")
	interaction.is_mirror_visible = true

	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, later_entity)).is_true()
	assert_bool(later_entity.is_collidable()).is_false()

	root.queue_free()


func test_mirror_finds_player_without_exports() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var player: CharacterBody3D = root.get_node("Player")
	var hidden: PigmentEntity = root.get_node("Hidden")
	var interaction: Node = mirror.get_node("Interaction")
	(root.get_node("Front") as Node3D).global_position = Vector3(40, 1, 0)

	mirror.player = null
	mirror.player_cam = null
	mirror._resolve_player_and_camera()
	assert_object(mirror.player).is_same(player)
	assert_object(mirror.player_cam).is_same(player.get_node("CamHolder/Camera3D"))

	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, hidden)).is_true()

	root.queue_free()


func test_wall_between_player_and_mirror_blocks_linking_and_pauses_viewport() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var hidden: PigmentEntity = root.get_node("Hidden")
	var front: PigmentEntity = root.get_node("Front")
	var interaction: Node = mirror.get_node("Interaction")
	front.global_position = Vector3(40, 1, 0)
	hidden.pigment = Pigments.Pigment.BLUE
	hidden.hidden_entity = true
	hidden.global_position = Vector3(0, 1.4, 1.5)
	hidden._apply_layers_and_material()
	hidden._update_real_world_collider()

	mirror.pigment = Pigments.Pigment.BLUE
	mirror.always_active = true
	mirror.size = Vector2(4.0, 3.0)
	mirror._apply_pigment()

	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_bool(_shot_hits(root, hidden)).is_true()
	assert_bool(hidden.is_collidable()).is_false()

	# Place a solid Layer-1 wall between the player (z = -2) and the mirror (z = 3),
	# leaving hidden (z = 1.5) on the mirror side of the wall (z = 0).
	var wall := _make_solid_box_body("Wall", Vector3(6.0, 5.0, 0.3), 1, Vector3(0.0, 1.5, 0.0))
	root.add_child(wall)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)

	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_bool(_shot_hits(root, hidden)).is_false()
	assert_bool(hidden.is_collidable()).is_false()

	# Shift the wall left so it still blocks the mirror's center (x = 0) while leaving
	# the right half of the glass (x in [0.5 .. 2.0]) exposed to the player.
	wall.global_position = Vector3(-2.5, 1.5, 0.0)
	var exposed_hidden: PigmentEntity = _spawn_object(root, Pigments.Pigment.BLUE, true, Vector3(2.2, 1.4, 1.5))
	var blocked_hidden: PigmentEntity = _spawn_object(root, Pigments.Pigment.BLUE, true, Vector3(-1.5, 1.4, 1.5))
	hidden.global_position = Vector3(40, 1, 0)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)

	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_bool(_shot_hits(root, exposed_hidden)).is_true()
	assert_bool(exposed_hidden.is_collidable()).is_false()
	assert_bool(_shot_hits(root, blocked_hidden)).is_false()
	assert_bool(blocked_hidden.is_collidable()).is_false()

	root.queue_free()


func test_manifest_barrier_blocks_mirror_from_blind_side_and_allows_backward_crossing() -> void:
	var root := await _build_link_scene()
	var player: CharacterBody3D = root.get_node("Player")
	var mirror: Mirror3D = root.get_node("Mirror")
	var interaction: Node = mirror.get_node("Interaction")
	(root.get_node("Front") as Node3D).global_position = Vector3(40, 1, 0)
	(root.get_node("Hidden") as Node3D).global_position = Vector3(-40, 1, 0)

	mirror.pigment = Pigments.Pigment.BLUE
	mirror.always_active = true
	mirror.size = Vector2(3.0, 3.0)
	mirror._apply_pigment()

	# Build an opaque manifest door spanning z in [-0.125 .. +0.125] between player (z = -2) and mirror (z = 3).
	var door_mesh := BoxMesh.new()
	door_mesh.size = Vector3(6.0, 5.0, 0.25)
	var door_node := _make_mesh_instance("Door", door_mesh, Vector3.ZERO)
	var door_body := StaticBody3D.new()
	var door_shape := CollisionShape3D.new()
	var door_box := BoxShape3D.new()
	door_box.size = Vector3(6.0, 5.0, 0.25)
	door_shape.shape = door_box
	door_body.add_child(door_shape)
	door_node.add_child(door_body)
	var door_entity := _add_pigment_child(door_node, Pigments.Pigment.BLUE, false)
	root.add_child(door_node)
	door_node.global_position = Vector3(0.0, 1.5, 0.0)
	await get_tree().physics_frame

	# 1. Blind side (z = -2): the closed door blocks sightlines to the mirror behind it,
	# so it must NOT dissolve itself and the mirror viewport stays paused.
	player.global_position = Vector3(0.0, 0.0, -2.0)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, door_entity)).is_false()
	assert_bool(door_entity.is_collidable()).is_true()
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)

	# 2. Mirror side (z = 1.2, facing +Z toward mirror at z = 3): door at z = 0 reflects in mirror and dissolves.
	player.global_position = Vector3(0.0, 0.0, 1.2)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_bool(_shot_hits(root, door_entity)).is_true()
	assert_bool(door_entity.is_collidable()).is_true()

	# 3. Standing in the doorway does not turn the door non-solid. A shot from inside the shape is not part of this check.
	for interior_z: float in [0.06, -0.06]:
		player.global_position = Vector3(0.0, 0.0, interior_z)
		await get_tree().physics_frame
		await _wait_for_link_eval(interaction)
		assert_bool(door_entity.is_collidable()).is_true()

	# 4. Stepping out the far face (player_cam at z = -0.20 < -0.125 while capsule radius 0.5 still overlaps door):
	# the door blocks the ray, re-solidifies, and pushes the player further onto the -Z side instead of bouncing back.
	player.global_position = Vector3(0.0, 0.0, -0.20)
	await get_tree().physics_frame
	await _wait_for_link_eval(interaction)
	await get_tree().physics_frame
	assert_bool(_shot_hits(root, door_entity)).is_false()
	assert_bool(door_entity.is_collidable()).is_true()
	assert_float(player.global_position.z).is_less(-0.20)

	root.queue_free()


func test_other_mirror_and_solid_layer12_prop_block_mirror_while_revealed_hidden_passes_through() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var hidden: PigmentEntity = root.get_node("Hidden")
	var interaction: Node = mirror.get_node("Interaction")
	(root.get_node("Front") as Node3D).global_position = Vector3(40, 1, 0)

	mirror.pigment = Pigments.Pigment.BLUE
	mirror.size = Vector2(3.0, 3.0)
	mirror._apply_pigment()
	hidden.pigment = Pigments.Pigment.BLUE
	hidden.hidden_entity = true
	hidden.global_position = Vector3(0.0, 1.4, 1.8)
	hidden._apply_layers_and_material()
	hidden._update_real_world_collider()

	# 1. Another Mirror3D (Layer 12 collider) placed between player (z = -2) and target mirror (z = 3) blocks both.
	var blocker_mirror: Mirror3D = _add_mirror(
		root, "BlockerMirror", Pigments.Pigment.RED, Vector3.ZERO
	)
	blocker_mirror.size = Vector2(5.0, 4.0)
	_place_mirror_glass(blocker_mirror, Vector3(0.0, 1.5, 0.5), Vector3.ZERO)
	blocker_mirror._apply_mirror_config()
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_bool(_shot_hits(root, hidden)).is_false()

	_place_mirror_glass(blocker_mirror, Vector3(40.0, 1.5, 0.5), Vector3.ZERO)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_bool(_shot_hits(root, hidden)).is_true()

	# 2. A plain non-pigment solid body on Layer 12 also blocks both viewport and linking.
	var layer12_mask: int = 1 << (Pigments.ENTITY_COLLIDER_LAYER - 1)
	var prop := _make_solid_box_body("SolidProp", Vector3(5.0, 4.0, 0.4), layer12_mask, Vector3(0.0, 1.5, 0.5))
	root.add_child(prop)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_bool(_shot_hits(root, hidden)).is_false()
	prop.global_position = Vector3(40.0, 1.5, 0.5)

	# 3. A revealed hidden-entity (solid on Layer 12, invisible in the real-world) spanning the full
	# sightline between player and mirror must NEVER occlude real-world sightlines or pause the viewport.
	var revealed_hidden: PigmentEntity = _spawn_sized_object(
		root,
		"RevealedWall",
		Pigments.Pigment.BLUE,
		true,
		Vector3(2.6, 2.6, 0.4),
		Vector3(0.0, 1.5, 0.4)
	)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_bool(revealed_hidden.is_collidable()).is_false()
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_bool(_shot_hits(root, hidden)).is_true()
	assert_bool(hidden.is_collidable()).is_false()

	root.queue_free()


func test_mirror_back_face_does_not_link_entities_behind_mirror() -> void:
	var root := await _build_link_scene()
	var mirror: Mirror3D = root.get_node("Mirror")
	var hidden: PigmentEntity = root.get_node("Hidden")
	var interaction: Node = mirror.get_node("Interaction")
	(root.get_node("Front") as Node3D).global_position = Vector3(40, 1, 0)

	mirror.pigment = Pigments.Pigment.BLUE
	mirror._apply_pigment()
	hidden.pigment = Pigments.Pigment.BLUE
	hidden.hidden_entity = true
	hidden.global_position = Vector3(0.0, 1.4, 0.5)
	hidden._apply_layers_and_material()
	hidden._update_real_world_collider()

	# Turn the mirror around so its reflecting normal (+Z) faces away from both player (z = -2) and hidden (z = 0.5).
	_place_mirror_glass(mirror, Vector3(0.0, 1.5, 3.0), Vector3.ZERO)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, hidden)).is_false()
	assert_bool(hidden.is_collidable()).is_false()

	# Turn the mirror back to face -Z toward player and hidden: linking immediately resumes.
	_place_mirror_glass(mirror, Vector3(0.0, 1.5, 3.0), Vector3(0.0, PI, 0.0))
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, hidden)).is_true()
	assert_bool(hidden.is_collidable()).is_false()

	root.queue_free()


func test_l_corner_inner_mirror_behind_wall_renders_and_links_through_outer_mirror() -> void:
	var root := await _build_nested_mirror_scene(
		Pigments.Pigment.YELLOW,
		Pigments.Pigment.BLUE
	)
	var inner_mirror: Mirror3D = root.get_node("InnerMirror")
	var outer_mirror: Mirror3D = root.get_node("OuterMirror")
	var inner_interaction: Node = inner_mirror.get_node("Interaction")
	var outer_interaction: Node = outer_mirror.get_node("Interaction")

	var green_hidden: PigmentEntity = _spawn_object(
		root,
		Pigments.Pigment.GREEN,
		true,
		Vector3(3.2, 2.5, 1.5)
	)
	inner_interaction.is_mirror_visible = false
	outer_interaction.is_mirror_visible = true

	# Place a solid wall at x = 1.0, z in [-3.0 .. 0.0], y in [0.0 .. 6.0] blocking direct sightlines
	# between player (0, 1.7, -2) and InnerMirror's glass (centered at y ~ 3.19), while leaving
	# OuterMirror (1.0, 3.19, 3.0) and the InnerMirror <-> OuterMirror path completely open around the corner.
	var corner_wall := _make_solid_box_body("CornerWall", Vector3(0.2, 6.0, 3.0), 1, Vector3(1.0, 3.0, -1.5))
	root.add_child(corner_wall)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(outer_interaction)

	# InnerMirror's direct viewport pauses behind the wall, while its ReflectedViewport for OuterMirror stays live!
	assert_int(inner_mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_int(outer_mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	var refl_slot: int = inner_mirror.get_reflected_slot(Mirror3D.reflected_view_key([outer_mirror]))
	assert_int(refl_slot).is_greater_equal(0)
	assert_int(inner_mirror._reflected_viewports[refl_slot].render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_bool(_shot_hits(root, green_hidden)).is_true()
	assert_bool(green_hidden.is_collidable()).is_false()

	# A solid wall at z = 0.2, x in [0.95 .. 2.50] sits strictly across every InnerMirror <-> OuterMirror
	# sightline ([0.98 .. 2.48]), severing the nested chain and unlinking green_hidden.
	var mid_wall := _make_solid_box_body("MidWall", Vector3(1.55, 6.0, 0.2), 1, Vector3(1.725, 3.0, 0.2))
	root.add_child(mid_wall)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(outer_interaction)
	assert_bool(_has_chain(outer_mirror, [inner_mirror, outer_mirror])).is_false()
	assert_bool(_shot_hits(root, green_hidden)).is_false()
	assert_bool(green_hidden.is_collidable()).is_false()

	# Replace that solid wall at the exact same spot with a Blue manifest barrier when OuterMirror is a
	# Blue DISSOLVE mirror: OuterMirror dissolves the barrier in its reflected-world (while keeping
	# player -> OuterMirror at x <= 0.82 and green_hidden -> InnerMirror at x >= 2.80 clear), so
	# [InnerMirror, OuterMirror] stays intact and green_hidden links around the corner!
	mid_wall.global_position = Vector3(40.0, 3.0, 0.2)
	outer_mirror._apply_pigment()
	var dissolved_barrier: PigmentEntity = _spawn_sized_object(
		root,
		"DissolvedMidBarrier",
		Pigments.Pigment.BLUE,
		false,
		Vector3(1.55, 6.0, 0.2),
		Vector3(1.725, 3.0, 0.2)
	)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(outer_interaction)
	assert_that(dissolved_barrier).is_not_null()
	assert_bool(_has_chain(outer_mirror, [inner_mirror, outer_mirror])).is_true()

	root.queue_free()


func test_tutorial_world_scene_blocks_mirrors_through_closed_door_and_walls() -> void:
	var packed: PackedScene = load("res://world/scenes/tutorial/world.tscn")
	var root: Node3D = packed.instantiate() as Node3D
	add_child(root)

	var player: CharacterBody3D = root.get_node("Player")
	var player_cam: Camera3D = player.get_node("CamHolder/Camera3D")
	player_cam.make_current()
	var door_entity: PigmentEntity = root.get_node("Pigments/door/PigmentEntity")
	var traphole_entity: PigmentEntity = root.get_node("Level/traphole/PigmentEntity")
	var mirror4: Mirror3D = root.get_node("Mirrors/Mirror4")
	var mirror6: Mirror3D = root.get_node("Mirrors/Mirror6")
	var inter4: Node = mirror4.get_node("Interaction")
	var inter6: Node = mirror6.get_node("Interaction")

	await get_tree().physics_frame
	await get_tree().physics_frame

	# The closed yellow door is in the world. The traphole above this corridor starts in the mirror,
	# so it is invisible and does not block a real-world sightline.
	assert_bool(door_entity.hidden_entity).is_false()
	assert_bool(door_entity.is_collidable()).is_true()
	assert_bool(traphole_entity.hidden_entity).is_true()
	assert_bool(traphole_entity.is_collidable()).is_false()

	# 1. West of the closed door, looking east. The door fills the corridor, and Mirror6
	# (the red mirror on the far wall) is not in this view, so it stays paused.
	player.global_position = Vector3(-10.0, 0.0, 10.0)
	player.rotation = Vector3(0.0, PI * 0.5, 0.0)
	await get_tree().physics_frame
	assert_float((-player_cam.global_basis.z).x).is_greater(0.99)
	MirrorManager.refresh_now()
	await _wait_for_link_eval(inter6)
	assert_int(mirror6._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_bool(_shot_hits(root, door_entity)).is_false()
	assert_bool(door_entity.is_collidable()).is_true()

	# 2. Standing in front of Mirror6. The bay is open, so the mirror renders.
	player.global_position = Vector3(-20.0, 0.0, -8.0)
	player_cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(-20.0, 1.7, -8.0)).looking_at(
		mirror6.get_mirror_origin(),
		Vector3.UP
	)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(inter6)
	assert_int(mirror6._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)

	# 3. Under Mirror4, looking up. The traphole starts in the mirror, so it is not the solid blocker.
	# The ceiling around the hole still keeps Mirror4 paused.
	player.global_position = Vector3(-20.0, 0.0, 10.0)
	player_cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(-20.0, 1.7, 10.0)).looking_at(
		mirror4.get_mirror_origin(),
		Vector3.FORWARD
	)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(inter4)
	assert_int(mirror4._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_bool(traphole_entity.is_collidable()).is_false()

	root.queue_free()


func test_default_mirror_deactivates_off_screen_and_back_face_then_resumes() -> void:
	var hh_packed: PackedScene = load("res://entities/mirror/mirror_hh.tscn")
	var hh_instance: Mirror3D = hh_packed.instantiate() as Mirror3D
	var hh_vp: SubViewport = hh_instance.get_node("Viewport") as SubViewport
	assert_int(hh_vp.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	hh_instance.free()

	var root := Node3D.new()
	add_child(root)

	var player: CharacterBody3D = PLAYER_SCENE.instantiate()
	player.name = "Player"
	root.add_child(player)
	player.global_position = Vector3(0.0, 0.0, -2.0)
	player.rotation = Vector3.ZERO
	var player_cam: Camera3D = player.get_node("CamHolder/Camera3D") as Camera3D
	player_cam.make_current()

	var hidden: PigmentEntity = _spawn_object(root, Pigments.Pigment.BLUE, true, Vector3(0.0, 1.2, 0.5))
	var mirror: Mirror3D = MIRROR_SCENE.instantiate()
	mirror.name = "DefaultMirror"
	mirror.pigment = Pigments.Pigment.BLUE
	mirror.size = Vector2(3.0, 2.5)
	root.add_child(mirror)
	_place_mirror_glass(mirror, Vector3(0.0, 1.5, 3.0), Vector3(0.0, PI, 0.0))

	# Fresh mirror defaults to always_active == false and starts paused with solid inactive_color (mix 0.0).
	assert_bool(mirror.always_active).is_false()
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_float(float(mirror._shader_material.get_shader_parameter(&"reflection_mix"))).is_equal_approx(0.0, 1e-4)

	var interaction: Node = mirror.get_node("Interaction")
	await get_tree().physics_frame
	await get_tree().physics_frame

	# 1. Looking directly at the mirror within fade_start_distance: active viewport, mix 1.0, entity linked.
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_float(float(mirror._shader_material.get_shader_parameter(&"reflection_mix"))).is_equal_approx(1.0, 1e-4)
	assert_bool(MirrorManager.get_drawn_chains(mirror).is_empty()).is_false()
	assert_bool(_shot_hits(root, hidden)).is_true()
	assert_bool(hidden.is_collidable()).is_false()

	# 2. Looking 180 degrees away (off-screen): viewport pauses, chains clear, entity unlinks immediately.
	player.rotation.y = PI
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_bool(MirrorManager.get_drawn_chains(mirror).is_empty()).is_true()
	var look_away: Dictionary = MirrorManager.trace_shot(player_cam, [player.get_rid()])
	assert_object(look_away.get("entity")).is_null()
	assert_bool(hidden.is_collidable()).is_false()

	# 3. Standing behind the mirror's opaque back face (z = 5.0 facing -Z toward z = 3.0):
	# viewport stays paused and reflection_mix drops to 0.0 (opaque inactive_color).
	player.global_position = Vector3(0.0, 0.0, 5.0)
	player.rotation.y = PI
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_float(float(mirror._shader_material.get_shader_parameter(&"reflection_mix"))).is_equal_approx(0.0, 1e-4)
	assert_bool(_shot_hits(root, hidden)).is_false()

	# 4. Returning in front of the mirror even with throttled max_fps renders an immediate fresh frame on re-entry,
	# then throttles subsequent ticks while keeping hidden linked.
	mirror.max_fps = 5.0
	MirrorManager.refresh_now()
	await get_tree().process_frame
	# Mirror is still behind-view / paused here; now step back in front without calling refresh_now()
	# so natural _process re-entry triggers an immediate fresh frame despite max_fps = 5.0.
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	player.global_position = Vector3(0.0, 0.0, -2.0)
	player.rotation.y = 0.0
	await get_tree().process_frame
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_float(float(mirror._shader_material.get_shader_parameter(&"reflection_mix"))).is_equal_approx(1.0, 1e-4)
	# And explicit refresh_now() on the same frame never cancels that scheduled update.
	MirrorManager.refresh_now()
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	await _wait_for_link_eval(interaction)
	assert_bool(_shot_hits(root, hidden)).is_true()
	assert_bool(hidden.is_collidable()).is_false()

	root.queue_free()


func test_activation_distance_fades_to_inactive_color_and_gates_linking_and_inspector() -> void:
	var root := await _build_link_scene()
	var player: CharacterBody3D = root.get_node("Player")
	var mirror: Mirror3D = root.get_node("Mirror")
	var hidden: PigmentEntity = root.get_node("Hidden")
	var interaction: Node = mirror.get_node("Interaction")
	(root.get_node("Front") as Node3D).global_position = Vector3(40.0, 1.0, 0.0)

	mirror.always_active = false
	mirror.pigment = Pigments.Pigment.BLUE
	mirror.use_activation_distance = true
	mirror.fade_start_distance = 10.0
	mirror.opaque_distance = 20.0
	var custom_inactive := Color(0.18, 0.22, 0.31, 1.0)
	mirror.inactive_color = custom_inactive
	mirror._apply_pigment()
	hidden.pigment = Pigments.Pigment.BLUE
	hidden.hidden_entity = true
	hidden._apply_layers_and_material()
	hidden._update_real_world_collider()

	# Alias compatibility: freeze_distance forwards get/set to opaque_distance.
	assert_float(mirror.freeze_distance).is_equal_approx(20.0, 1e-4)
	mirror.freeze_distance = 18.0
	assert_float(mirror.opaque_distance).is_equal_approx(18.0, 1e-4)
	mirror.opaque_distance = 20.0

	# Curve checks across [close, fade_start, midpoint, opaque_distance, beyond].
	assert_float(mirror.compute_reflection_mix(5.0)).is_equal_approx(1.0, 1e-4)
	assert_float(mirror.compute_reflection_mix(10.0)).is_equal_approx(1.0, 1e-4)
	assert_float(mirror.compute_reflection_mix(15.0)).is_equal_approx(0.5, 1e-3)
	assert_float(mirror.compute_reflection_mix(20.0)).is_equal_approx(0.0, 1e-4)
	assert_float(mirror.compute_reflection_mix(25.0)).is_equal_approx(0.0, 1e-4)

	# Mid-fade position (mirror glass at z = 3.0, player at z = -12.0 -> ~15.0 m to glass):
	# reflection stays live, crossfading smoothly toward custom_inactive, and keeps linking.
	player.global_position = Vector3(0.0, 0.0, -12.0)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	var mid_mix: float = float(mirror._shader_material.get_shader_parameter(&"reflection_mix"))
	assert_float(mid_mix).is_greater(0.1)
	assert_float(mid_mix).is_less(0.9)
	assert_that(mirror._shader_material.get_shader_parameter(&"inactive_color")).is_equal(custom_inactive)
	assert_bool(_shot_hits(root, hidden)).is_true()

	# Beyond opaque_distance (player at z = -19.0 -> ~22.0 m >= 20.0 m):
	# mirror becomes 100% opaque (mix 0.0), pauses Viewport, clears chains, and unlinks hidden.
	player.global_position = Vector3(0.0, 0.0, -19.0)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_float(float(mirror._shader_material.get_shader_parameter(&"reflection_mix"))).is_equal_approx(0.0, 1e-4)
	assert_bool(MirrorManager.get_drawn_chains(mirror).is_empty()).is_true()
	assert_bool(_shot_hits(root, hidden)).is_false()
	assert_bool(hidden.is_collidable()).is_false()

	# Disabling use_activation_distance keeps the mirror active and linking even beyond opaque_distance,
	# and marks fade_start_distance / opaque_distance / inactive_color read-only in the Inspector.
	mirror.use_activation_distance = false
	for prop_name: String in ["fade_start_distance", "opaque_distance", "inactive_color"]:
		var prop_dict := {"name": prop_name, "usage": PROPERTY_USAGE_DEFAULT}
		mirror._validate_property(prop_dict)
		assert_bool((int(prop_dict["usage"]) & PROPERTY_USAGE_READ_ONLY) != 0).is_true()

	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(interaction)
	assert_int(mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_float(float(mirror._shader_material.get_shader_parameter(&"reflection_mix"))).is_equal_approx(1.0, 1e-4)
	assert_bool(_shot_hits(root, hidden)).is_true()

	root.queue_free()


func test_nested_mirror_frustum_culling_and_unfolded_opaque_distance() -> void:
	var root := Node3D.new()
	add_child(root)

	var player: CharacterBody3D = PLAYER_SCENE.instantiate()
	player.name = "Player"
	root.add_child(player)
	player.global_position = Vector3(0.0, 0.0, -2.0)
	player.rotation = Vector3.ZERO
	var player_cam: Camera3D = player.get_node("CamHolder/Camera3D") as Camera3D
	player_cam.make_current()

	# Blue outer mirror in front of the player (z = 2.0, facing -Z), default always_active = false.
	var outer_mirror: Mirror3D = MIRROR_SCENE.instantiate()
	outer_mirror.name = "OuterMirror"
	outer_mirror.pigment = Pigments.Pigment.BLUE
	outer_mirror.size = Vector2(2.0, 3.0)
	root.add_child(outer_mirror)
	_place_mirror_glass(outer_mirror, Vector3(0.0, 1.7, 2.0), Vector3(0.0, PI, 0.0))

	# Yellow inner mirror behind the player (z = -4.0, facing +Z toward OuterMirror), default always_active = false.
	var inner_mirror: Mirror3D = MIRROR_SCENE.instantiate()
	inner_mirror.name = "InnerMirror"
	inner_mirror.pigment = Pigments.Pigment.YELLOW
	inner_mirror.size = Vector2(2.0, 2.5)
	root.add_child(inner_mirror)
	_place_mirror_glass(inner_mirror, Vector3(1.4, 1.7, -4.0), Vector3.ZERO)

	# Green hidden object placed off-axis at (2.8, 1.7, 1.0) so it cannot bounce directly off OuterMirror
	# (x in [-1, 1]) and links strictly via the 2-bounce [InnerMirror, OuterMirror] -> Green path.
	var green_hidden: PigmentEntity = _spawn_object(root, Pigments.Pigment.GREEN, true, Vector3(2.8, 1.7, 1.0))

	var outer_inter: Node = outer_mirror.get_node("Interaction")
	var inner_inter: Node = inner_mirror.get_node("Interaction")
	await get_tree().physics_frame
	await get_tree().physics_frame

	# 1. On-screen nested view: InnerMirror is behind the player so its direct Viewport stays UPDATE_DISABLED,
	# while its ReflectedViewport inside OuterMirror is on-screen and UPDATE_ALWAYS, linking green_hidden!
	MirrorManager.refresh_now()
	await _wait_for_link_eval(outer_inter)
	assert_int(outer_mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_int(inner_mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	var view_key: String = Mirror3D.reflected_view_key([outer_mirror])
	var slot: int = inner_mirror.get_reflected_slot(view_key)
	assert_int(slot).is_greater_equal(0)
	assert_int(inner_mirror._reflected_viewports[slot].render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	var mixes: PackedFloat32Array = inner_mirror._reflected_shader_material.get_shader_parameter(&"reflected_mixes")
	assert_float(mixes[slot]).is_equal_approx(1.0, 1e-4)
	assert_bool(_shot_hits(root, green_hidden)).is_true()

	# 2. Widen OuterMirror and slide InnerMirror to x = -16.0 (reflected to z = 8.0, x in [-17, -15], outside
	# the 70-deg 16:9 horizontal frustum [-12.45, +12.45] from z = -2.0 while OuterMirror stays centered on screen):
	# InnerMirror allocates no reflected slot and pauses all ReflectedViewports!
	outer_mirror.size = Vector2(40.0, 3.0)
	_place_mirror_glass(inner_mirror, Vector3(-16.0, 1.7, -4.0), Vector3.ZERO)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	assert_int(outer_mirror._mirror_viewport.render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_int(inner_mirror.get_reflected_slot(view_key)).is_equal(-1)
	for rvp: SubViewport in inner_mirror._reflected_viewports:
		assert_int(rvp.render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)

	# 3. Restore InnerMirror to (1.4, 1.7, -4.0) (unfolded distance ~10.01 m from OuterMirror's reflected observer
	# at z = 6.0) and set InnerMirror.opaque_distance = 8.0 m (< 10.01 m):
	# InnerMirror keeps its slot opaque (reflected_mixes[slot] == 0.0, mixed Green border) with ReflectedViewport
	# paused (UPDATE_DISABLED) and unlinks green_hidden!
	outer_mirror.size = Vector2(2.0, 3.0)
	_place_mirror_glass(inner_mirror, Vector3(1.4, 1.7, -4.0), Vector3.ZERO)
	inner_mirror.fade_start_distance = 5.0
	inner_mirror.opaque_distance = 8.0
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	await _wait_for_link_eval(outer_inter)
	slot = inner_mirror.get_reflected_slot(view_key)
	assert_int(slot).is_greater_equal(0)
	assert_int(inner_mirror._reflected_viewports[slot].render_target_update_mode).is_equal(SubViewport.UPDATE_DISABLED)
	assert_that(inner_mirror.get_rendering_reflected_camera(view_key)).is_null()
	mixes = inner_mirror._reflected_shader_material.get_shader_parameter(&"reflected_mixes")
	assert_float(mixes[slot]).is_equal_approx(0.0, 1e-4)
	assert_that(_reflected_border_color(inner_mirror, slot)).is_equal(Pigments.COLORS[Pigments.Pigment.GREEN])
	assert_bool(_shot_hits(root, green_hidden)).is_false()
	assert_bool(green_hidden.is_collidable()).is_false()

	root.queue_free()


func test_mirror_preset_capture_default_parity_validation_and_apply() -> void:
	var fresh_mirror: Mirror3D = MIRROR_SCENE.instantiate()
	var captured: MirrorPreset = MirrorPreset.capture(fresh_mirror)
	var stock: MirrorPreset = load("res://entities/mirror/presets/default.tres") as MirrorPreset
	assert_that(stock).is_not_null()
	assert_bool(captured.missing_keys().is_empty()).is_true()
	assert_bool(stock.missing_keys().is_empty()).is_true()

	for excluded: String in ["pigment", "can_change_color", "color_cycle", "cull_mask", "size"]:
		assert_bool(MirrorPreset.mirrored_names().has(excluded)).is_false()

	for key: String in MirrorPreset.mirrored_names():
		assert_that(captured.get(key)).is_equal(stock.get(key))

	# The old "Mirror type" category is gone. Pigment stays on the mirror, not in the preset.
	# and read-only flags must track discrete boolean toggles.
	var prop_by_name: Dictionary = {}
	for prop: Dictionary in captured.get_property_list():
		prop_by_name[String(prop["name"])] = prop
	assert_bool(prop_by_name.has("Mirror type")).is_false()
	assert_bool(prop_by_name.has("Pigment")).is_false()
	assert_bool(prop_by_name.has("Cull")).is_true()
	assert_bool(prop_by_name.has("Activation")).is_true()

	var custom := MirrorPreset.new()
	assert_bool(custom.missing_keys().is_empty()).is_true()
	custom.set(&"use_activation_distance", false)
	custom.set(&"dynamic_resolution", false)
	custom.set(&"use_distortion", true)
	var toggled_props: Dictionary = {}
	for prop: Dictionary in custom.get_property_list():
		toggled_props[String(prop["name"])] = int(prop["usage"])
	assert_bool((int(toggled_props["opaque_distance"]) & PROPERTY_USAGE_READ_ONLY) != 0).is_true()
	assert_bool((int(toggled_props["pixels_per_unit"]) & PROPERTY_USAGE_READ_ONLY) == 0).is_true()
	assert_bool((int(toggled_props["distortion"]) & PROPERTY_USAGE_READ_ONLY) == 0).is_true()

	# Apply a custom preset onto a red mirror of custom size that can change color.
	# Preset properties update. Size, pigment, the color-change settings, and the derived cull mask stay.
	custom.set(&"always_active", true)
	custom.set(&"use_activation_distance", true)
	custom.set(&"fade_start_distance", 14.0)
	custom.set(&"opaque_distance", 32.0)
	var preset_inactive := Color(0.25, 0.3, 0.35, 1.0)
	custom.set(&"inactive_color", preset_inactive)
	custom.set(&"pixels_per_unit", 256)
	custom.set(&"max_fps", 30.0)
	custom.set(&"distortion", 7.5)

	fresh_mirror.pigment = Pigments.Pigment.RED
	fresh_mirror.can_change_color = true
	fresh_mirror.color_cycle = [Pigments.Pigment.RED, Pigments.Pigment.BLUE]
	fresh_mirror.size = Vector2(5.0, 1.25)
	fresh_mirror._apply_pigment()
	var expected_mask: int = fresh_mirror.cull_mask

	custom.apply_to(fresh_mirror)
	assert_bool(fresh_mirror.always_active).is_true()
	assert_bool(fresh_mirror.use_activation_distance).is_true()
	assert_float(fresh_mirror.fade_start_distance).is_equal_approx(14.0, 1e-4)
	assert_float(fresh_mirror.opaque_distance).is_equal_approx(32.0, 1e-4)
	assert_that(fresh_mirror.inactive_color).is_equal(preset_inactive)
	assert_bool(fresh_mirror.dynamic_resolution).is_false()
	assert_int(fresh_mirror.pixels_per_unit).is_equal(256)
	assert_float(fresh_mirror.max_fps).is_equal_approx(30.0, 1e-4)
	assert_bool(fresh_mirror.use_distortion).is_true()
	assert_float(fresh_mirror.distortion).is_equal_approx(7.5, 1e-4)
	assert_vector(fresh_mirror.size).is_equal(Vector2(5.0, 1.25))
	assert_int(fresh_mirror.pigment).is_equal(Pigments.Pigment.RED)
	assert_bool(fresh_mirror.can_change_color).is_true()
	assert_int(fresh_mirror.color_cycle.size()).is_equal(2)
	assert_int(fresh_mirror.color_cycle[0]).is_equal(Pigments.Pigment.RED)
	assert_int(fresh_mirror.color_cycle[1]).is_equal(Pigments.Pigment.BLUE)
	assert_int(fresh_mirror.cull_mask).is_equal(expected_mask)

	# Incomplete dictionary reports missing keys and refuses to apply partial changes.
	var broken := MirrorPreset.new()
	broken.set(&"values", {"always_active": false})
	assert_bool(broken.missing_keys().is_empty()).is_false()

	fresh_mirror.free()


func test_editor_hidden_entity_transparency_setting_is_registered_and_clamped() -> void:
	var key: String = PigmentEntity.EDITOR_HIDDEN_TRANSPARENCY_SETTING
	assert_bool(ProjectSettings.has_setting(key)).is_true()
	var original: Variant = ProjectSettings.get_setting(key)
	assert_float(PigmentEntity.get_editor_hidden_transparency()).is_equal_approx(
		PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY,
		1e-4
	)

	ProjectSettings.set_setting(key, -0.4)
	assert_float(PigmentEntity.get_editor_hidden_transparency()).is_equal_approx(
		PigmentEntity.MIN_EDITOR_HIDDEN_TRANSPARENCY,
		1e-4
	)

	ProjectSettings.set_setting(key, 1.5)
	assert_float(PigmentEntity.get_editor_hidden_transparency()).is_equal_approx(
		PigmentEntity.MAX_EDITOR_HIDDEN_TRANSPARENCY,
		1e-4
	)

	ProjectSettings.set_setting(key, original)


func test_editor_hidden_entity_applies_semi_transparency_without_duplicating_materials() -> void:
	var key: String = PigmentEntity.EDITOR_HIDDEN_TRANSPARENCY_SETTING
	var original_setting: Variant = ProjectSettings.get_setting(key)
	ProjectSettings.set_setting(key, PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY)

	var root := Node3D.new()
	add_child(root)

	var group := Node3D.new()
	group.name = "HiddenGroup"
	var mesh := _make_mesh_instance("Mesh", BoxMesh.new(), Vector3.ZERO)
	group.add_child(mesh)
	var csg := CSGBox3D.new()
	csg.name = "CSGBox"
	group.add_child(csg)

	var child := Node3D.new()
	child.name = "Pigment"
	child.set_script(PIGMENT_ENTITY_SCRIPT)
	var entity := child as PigmentEntity
	entity._editor_hint_override = 1
	entity.pigment = Pigments.Pigment.YELLOW
	entity.hidden_entity = false
	group.add_child(child)
	root.add_child(group)
	await get_tree().process_frame

	var shared_yellow: StandardMaterial3D = PigmentEntity.PIGMENT_MATERIALS[Pigments.Pigment.YELLOW]
	assert_float(mesh.transparency).is_equal_approx(0.0, 1e-4)
	assert_float(csg.transparency).is_equal_approx(0.0, 1e-4)
	assert_object(mesh.material_override).is_same(shared_yellow)
	assert_object(csg.material_override).is_same(shared_yellow)
	assert_object(csg.material).is_same(shared_yellow)

	# Toggling hidden_entity in the editor immediately ghosts all shapes without duplicating materials.
	entity.hidden_entity = true
	assert_float(mesh.transparency).is_equal_approx(PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY, 1e-4)
	assert_float(csg.transparency).is_equal_approx(PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY, 1e-4)
	assert_object(mesh.material_override).is_same(shared_yellow)
	assert_object(csg.material_override).is_same(shared_yellow)
	assert_object(csg.material).is_same(shared_yellow)
	assert_float(shared_yellow.albedo_color.a).is_equal_approx(1.0, 1e-4)

	# Updating the project setting live refreshes editor transparency on the next process frame.
	ProjectSettings.set_setting(key, 0.72)
	await get_tree().process_frame
	assert_float(mesh.transparency).is_equal_approx(0.72, 1e-4)
	assert_float(csg.transparency).is_equal_approx(0.72, 1e-4)

	ProjectSettings.set_setting(key, original_setting)
	await get_tree().process_frame
	assert_float(mesh.transparency).is_equal_approx(PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY, 1e-4)
	assert_float(csg.transparency).is_equal_approx(PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY, 1e-4)

	# Toggling hidden_entity back off restores full opacity in the editor.
	entity.hidden_entity = false
	assert_float(mesh.transparency).is_equal_approx(0.0, 1e-4)
	assert_float(csg.transparency).is_equal_approx(0.0, 1e-4)

	root.queue_free()


func test_editor_hidden_entity_preserves_custom_manifest_transparency_and_restores_saved_hidden_look() -> void:
	var key: String = PigmentEntity.EDITOR_HIDDEN_TRANSPARENCY_SETTING
	var original_setting: Variant = ProjectSettings.get_setting(key)
	ProjectSettings.set_setting(key, PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY)

	var root := Node3D.new()
	add_child(root)

	# 1. Pre-existing custom transparency on a manifest mesh is preserved across toggle and removal.
	var custom_mesh := _make_mesh_instance("CustomGlassMesh", BoxMesh.new(), Vector3.ZERO)
	custom_mesh.transparency = 0.25
	var custom_child := Node3D.new()
	custom_child.name = "Pigment"
	custom_child.set_script(PIGMENT_ENTITY_SCRIPT)
	var custom_entity := custom_child as PigmentEntity
	custom_entity._editor_hint_override = 1
	custom_entity.pigment = Pigments.Pigment.BLUE
	custom_entity.hidden_entity = false
	custom_mesh.add_child(custom_child)
	root.add_child(custom_mesh)
	await get_tree().process_frame

	assert_float(custom_mesh.transparency).is_equal_approx(0.25, 1e-4)
	custom_entity.hidden_entity = true
	assert_float(custom_mesh.transparency).is_equal_approx(PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY, 1e-4)
	custom_entity.hidden_entity = false
	assert_float(custom_mesh.transparency).is_equal_approx(0.25, 1e-4)
	custom_entity.hidden_entity = true
	assert_float(custom_mesh.transparency).is_equal_approx(PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY, 1e-4)
	custom_mesh.remove_child(custom_child)
	custom_child.free()
	assert_float(custom_mesh.transparency).is_equal_approx(0.25, 1e-4)

	# 2. A scene saved while hidden under 0.55 and reopened after changing the setting to 0.70
	# still normalizes its baseline look to 0.0 when PigmentEntity is removed.
	ProjectSettings.set_setting(key, 0.70)
	var saved_mesh := _make_mesh_instance("SavedHiddenMesh", BoxMesh.new(), Vector3.ZERO)
	var hidden_red_layer: int = Pigments.get_entity_layer(Pigments.Pigment.RED, true)
	saved_mesh.layers = 1 << (hidden_red_layer - 1)
	saved_mesh.transparency = 0.55
	saved_mesh.material_override = PigmentEntity.PIGMENT_MATERIALS[Pigments.Pigment.RED]
	var saved_child := Node3D.new()
	saved_child.name = "Pigment"
	saved_child.set_script(PIGMENT_ENTITY_SCRIPT)
	var saved_entity := saved_child as PigmentEntity
	saved_entity._editor_hint_override = 1
	saved_entity.pigment = Pigments.Pigment.RED
	saved_entity.hidden_entity = true
	saved_mesh.add_child(saved_child)
	root.add_child(saved_mesh)
	await get_tree().process_frame

	assert_float(saved_mesh.transparency).is_equal_approx(0.70, 1e-4)
	saved_mesh.remove_child(saved_child)
	saved_child.free()
	assert_float(saved_mesh.transparency).is_equal_approx(0.0, 1e-4)

	ProjectSettings.set_setting(key, original_setting)
	root.queue_free()


func test_runtime_resets_saved_editor_hidden_transparency_for_opaque_reveal_reflections() -> void:
	var root := Node3D.new()
	add_child(root)

	# Simulate instantiating a .tscn saved from the editor with hidden_entity = true and transparency = 0.55.
	var saved_mesh := _make_mesh_instance("RuntimeHiddenMesh", BoxMesh.new(), Vector3.ZERO)
	var hidden_green_layer: int = Pigments.get_entity_layer(Pigments.Pigment.GREEN, true)
	saved_mesh.layers = 1 << (hidden_green_layer - 1)
	saved_mesh.transparency = PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY
	var saved_csg := CSGBox3D.new()
	saved_csg.name = "RuntimeHiddenCSG"
	saved_csg.layers = 1 << (hidden_green_layer - 1)
	saved_csg.transparency = PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY

	var holder := Node3D.new()
	holder.name = "SavedHiddenHolder"
	holder.add_child(saved_mesh)
	holder.add_child(saved_csg)
	var entity := _add_pigment_child(holder, Pigments.Pigment.GREEN, true)
	# Default _editor_hint_override (0) uses Engine.is_editor_hint() == false in headless game runs;
	# also verify explicit _editor_hint_override = -1 transition from editor preview.
	root.add_child(holder)
	await get_tree().physics_frame

	assert_float(saved_mesh.transparency).is_equal_approx(0.0, 1e-4)
	assert_float(saved_csg.transparency).is_equal_approx(0.0, 1e-4)
	assert_bool(_has_layer(saved_mesh.layers, hidden_green_layer)).is_true()
	assert_bool(_has_layer(saved_csg.layers, hidden_green_layer)).is_true()
	assert_object(saved_mesh.material_override).is_same(PigmentEntity.PIGMENT_MATERIALS[Pigments.Pigment.GREEN])

	entity._editor_hint_override = 1
	assert_float(saved_mesh.transparency).is_equal_approx(PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY, 1e-4)
	assert_float(saved_csg.transparency).is_equal_approx(PigmentEntity.DEFAULT_EDITOR_HIDDEN_TRANSPARENCY, 1e-4)

	entity._editor_hint_override = -1
	assert_float(saved_mesh.transparency).is_equal_approx(0.0, 1e-4)
	assert_float(saved_csg.transparency).is_equal_approx(0.0, 1e-4)

	root.queue_free()


func _spawn_sized_object(
	parent: Node,
	node_name: String,
	pigment: Pigments.Pigment,
	is_hidden: bool,
	box_size: Vector3,
	world_pos: Vector3
) -> PigmentEntity:
	var host := Node3D.new()
	host.name = node_name
	var box_mesh := BoxMesh.new()
	box_mesh.size = box_size
	host.add_child(_make_mesh_instance("Mesh", box_mesh, Vector3.ZERO))
	var body := StaticBody3D.new()
	var shape_node := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = box_size
	shape_node.shape = box_shape
	body.add_child(shape_node)
	host.add_child(body)
	var entity := _add_pigment_child(host, pigment, is_hidden)
	parent.add_child(host)
	host.global_position = world_pos
	return entity


func _make_solid_box_body(
	node_name: String,
	box_size: Vector3,
	layer_mask: int,
	world_pos: Vector3
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = layer_mask
	body.collision_mask = 0
	body.position = world_pos
	var shape_node := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = box_size
	shape_node.shape = box
	body.add_child(shape_node)
	return body


func _make_mesh_instance(node_name: String, primitive: Mesh, position: Vector3) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	mesh_instance.mesh = primitive
	mesh_instance.position = position
	return mesh_instance


func _attach_pigment_entity(node: Node3D, pigment: Pigments.Pigment, is_hidden: bool) -> PigmentEntity:
	node.set_script(PIGMENT_ENTITY_SCRIPT)
	var entity := node as PigmentEntity
	entity.pigment = pigment
	entity.hidden_entity = is_hidden
	return entity


func _add_pigment_child(host: Node3D, pigment: Pigments.Pigment, is_hidden: bool) -> PigmentEntity:
	var child := Node3D.new()
	child.name = "Pigment"
	child.set_script(PIGMENT_ENTITY_SCRIPT)
	var entity := child as PigmentEntity
	entity.pigment = pigment
	entity.hidden_entity = is_hidden
	host.add_child(child)
	return entity


func _wait_frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().process_frame


func _has_layer(mask: int, layer: int) -> bool:
	return (mask & (1 << (layer - 1))) != 0


## The old object prefab: a pigment entity, a box mesh, a static collider, and an on-screen notifier.
func _make_object() -> PigmentEntity:
	var entity := Node3D.new()
	entity.set_script(PIGMENT_ENTITY_SCRIPT)
	var mesh := MeshInstance3D.new()
	mesh.name = "MeshInstance3D"
	mesh.mesh = BoxMesh.new()
	entity.add_child(mesh)
	var body := StaticBody3D.new()
	body.name = "StaticBody3D"
	body.collision_mask = 2
	mesh.add_child(body)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	body.add_child(shape)
	var notifier := VisibleOnScreenNotifier3D.new()
	notifier.name = "VisibleOnScreenNotifier3D"
	notifier.layers = 1024
	notifier.aabb = AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
	entity.add_child(notifier)
	var pigment_entity := entity as PigmentEntity
	notifier.screen_entered.connect(pigment_entity._on_visible_on_screen_notifier_3d_screen_entered)
	notifier.screen_exited.connect(pigment_entity._on_visible_on_screen_notifier_3d_screen_exited)
	return pigment_entity


func _spawn_object(
	parent: Node,
	pigment: Pigments.Pigment,
	is_hidden: bool,
	position: Vector3
) -> PigmentEntity:
	var entity: PigmentEntity = _make_object()
	entity.pigment = pigment
	entity.hidden_entity = is_hidden
	parent.add_child(entity)
	entity.global_position = position
	return entity


func _build_link_scene() -> Node3D:
	var root := Node3D.new()
	add_child(root)

	var player: CharacterBody3D = PLAYER_SCENE.instantiate()
	root.add_child(player)
	player.name = "Player"
	player.global_position = Vector3(0, 0, -2)
	player.rotation = Vector3.ZERO

	var front: PigmentEntity = _spawn_object(root, Pigments.Pigment.BLUE, false, Vector3(0, 1, 1.5))
	front.name = "Front"
	var hidden: PigmentEntity = _spawn_object(root, Pigments.Pigment.BLUE, true, Vector3(0, 1, 0.5))
	hidden.name = "Hidden"

	var mirror: Mirror3D = MIRROR_SCENE.instantiate()
	mirror.player = player
	root.add_child(mirror)
	mirror.name = "Mirror"
	mirror.always_active = true
	mirror.size = Vector2(4, 3)
	# Face the player (QuadMesh normal is +Z in local space) with glass centered at (0, 1.5, 3).
	_place_mirror_glass(mirror, Vector3(0, 1.5, 3), Vector3(0.0, PI, 0.0))
	mirror.player_cam = player.get_node("CamHolder/Camera3D") as Camera3D
	# CamHolder is pre-rotated 180 deg, so the camera looks toward +Z / the mirror.
	mirror.player_cam.make_current()
	mirror._apply_pigment()

	var interaction: Node = mirror.get_node("Interaction")
	interaction.is_mirror_visible = true

	await get_tree().physics_frame
	await get_tree().physics_frame
	return root


func _place_mirror_glass(mirror: Mirror3D, glass_world_pos: Vector3, euler_rot: Vector3) -> void:
	mirror.rotation = euler_rot
	var quad_offset: Vector3 = (
		mirror.global_basis * mirror._mirror_quad.position
		if mirror._mirror_quad != null
		else Vector3.ZERO
	)
	mirror.global_position = glass_world_pos - quad_offset


func _build_nested_mirror_scene(
	inner_pigment: Pigments.Pigment,
	outer_pigment: Pigments.Pigment
) -> Node3D:
	var root := Node3D.new()
	add_child(root)

	var player: CharacterBody3D = PLAYER_SCENE.instantiate()
	root.add_child(player)
	player.name = "Player"
	player.global_position = Vector3(0, 0, -2)
	player.rotation = Vector3.ZERO

	var player_cam: Camera3D = player.get_node("CamHolder/Camera3D") as Camera3D
	player_cam.make_current()

	var inner_mirror: Mirror3D = MIRROR_SCENE.instantiate()
	inner_mirror.name = "InnerMirror"
	inner_mirror.player = player
	inner_mirror.pigment = inner_pigment
	inner_mirror.always_active = true
	inner_mirror.size = Vector2(1.5, 3.0)
	root.add_child(inner_mirror)
	inner_mirror.global_position = Vector3(2.0, 1.5, -1.0)
	inner_mirror.rotation = Vector3.ZERO
	inner_mirror.player_cam = player_cam
	inner_mirror._apply_pigment()

	var outer_mirror: Mirror3D = MIRROR_SCENE.instantiate()
	outer_mirror.name = "OuterMirror"
	outer_mirror.player = player
	outer_mirror.pigment = outer_pigment
	outer_mirror.always_active = true
	outer_mirror.size = Vector2(1.5, 3.0)
	root.add_child(outer_mirror)
	outer_mirror.global_position = Vector3(1.0, 1.5, 3.0)
	outer_mirror.rotation = Vector3(0.0, PI, 0.0)
	outer_mirror.player_cam = player_cam
	outer_mirror._apply_pigment()

	await get_tree().physics_frame
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	return root


## Adds a mirror facing -z (toward the scene's inner mirror) that the scene's player can see.
func _add_mirror(
	root: Node3D,
	mirror_name: String,
	pigment: Pigments.Pigment,
	position: Vector3
) -> Mirror3D:
	var player: CharacterBody3D = root.get_node("Player")
	var mirror: Mirror3D = MIRROR_SCENE.instantiate()
	mirror.name = mirror_name
	mirror.player = player
	mirror.pigment = pigment
	mirror.always_active = true
	mirror.size = Vector2(1.0, 3.0)
	root.add_child(mirror)
	mirror.global_position = position
	mirror.rotation = Vector3(0.0, PI, 0.0)
	mirror.player_cam = player.get_node("CamHolder/Camera3D") as Camera3D
	mirror._apply_pigment()
	return mirror


func test_cycle_pigment_respects_the_checkbox_and_the_list() -> void:
	var mirror := Mirror3D.new()
	mirror.pigment = Pigments.Pigment.YELLOW
	mirror.can_change_color = false
	mirror.cycle_pigment()
	assert_int(mirror.pigment).is_equal(Pigments.Pigment.YELLOW)

	mirror.can_change_color = true
	mirror.color_cycle = [Pigments.Pigment.RED, Pigments.Pigment.BLUE]
	mirror.cycle_pigment()
	assert_int(mirror.pigment).is_equal(Pigments.Pigment.RED)
	mirror.cycle_pigment()
	assert_int(mirror.pigment).is_equal(Pigments.Pigment.BLUE)
	mirror.cycle_pigment()
	assert_int(mirror.pigment).is_equal(Pigments.Pigment.RED)

	var property: Dictionary = {"name": "color_cycle", "usage": PROPERTY_USAGE_DEFAULT}
	mirror.can_change_color = false
	mirror._validate_property(property)
	assert_bool((int(property["usage"]) & PROPERTY_USAGE_READ_ONLY) != 0).is_true()
	mirror.can_change_color = true
	property["usage"] = PROPERTY_USAGE_DEFAULT
	mirror._validate_property(property)
	assert_bool((int(property["usage"]) & PROPERTY_USAGE_READ_ONLY) == 0).is_true()
	assert_bool(ProjectSettings.has_setting(PigmentEntity.IN_WORLD_REFLECTION_TRANSPARENCY_SETTING)).is_true()
	mirror.free()


func test_tutorial_cubes_start_in_the_mirror_and_color_cycle_mirrors() -> void:
	var packed: PackedScene = load("res://world/scenes/tutorial/world.tscn")
	var root: Node3D = packed.instantiate() as Node3D
	var hidden_cubes: int = 0
	for node: Node in root.find_children("PigmentEntity", "", true, false):
		if not str(node.get_parent().name).begins_with("cube_a"):
			continue
		assert_bool((node as PigmentEntity).hidden_entity).is_true()
		hidden_cubes += 1
	assert_int(hidden_cubes).is_equal(21)
	for mirror_name: String in ["Mirror11", "Mirror13", "Mirror15"]:
		var cycling: Mirror3D = root.get_node("Mirrors/" + mirror_name) as Mirror3D
		assert_bool(cycling.can_change_color).is_true()
	for mirror_name: String in ["Mirror4", "Mirror5", "Mirror6", "Mirror7", "Mirror8", "Mirror12", "Mirror14"]:
		var fixed_mirror: Mirror3D = root.get_node("Mirrors/" + mirror_name) as Mirror3D
		assert_bool(fixed_mirror.can_change_color).is_false()
	root.free()


func test_reflected_slot_resolution_stays_independent_of_the_direct_step() -> void:
	var root := await _build_nested_mirror_scene(Pigments.Pigment.YELLOW, Pigments.Pigment.BLUE)
	var inner_mirror: Mirror3D = root.get_node("InnerMirror")
	var outer_mirror: Mirror3D = root.get_node("OuterMirror")
	inner_mirror.full_resolution_distance = 3.0
	inner_mirror.min_resolution_distance = 30.0
	inner_mirror.resolution_steps = 8
	inner_mirror._current_step_index = 0
	inner_mirror._current_resolution_scale = 1.0
	var camera: Camera3D = outer_mirror.player_cam
	inner_mirror.update_reflected_slot_resolution(0, camera, 24.0)
	assert_int(inner_mirror._current_step_index).is_equal(0)
	assert_float(inner_mirror._current_resolution_scale).is_equal_approx(1.0, 1e-4)
	assert_int(inner_mirror._reflected_slot_steps[0]).is_greater(0)
	var far_size: Vector2i = inner_mirror._reflected_slot_sizes[0]
	inner_mirror.update_reflected_slot_resolution(1, camera, 1.0)
	assert_int(inner_mirror._reflected_slot_steps[1]).is_equal(0)
	assert_int(inner_mirror._current_step_index).is_equal(0)
	assert_that(inner_mirror._reflected_slot_sizes[1]).is_not_equal(far_size)
	root.queue_free()


func test_reflected_viewports_render_before_the_viewport_that_samples_them() -> void:
	var root := await _build_nested_mirror_scene(Pigments.Pigment.BLUE, Pigments.Pigment.YELLOW)
	var middle: Mirror3D = root.get_node("InnerMirror")
	var outer: Mirror3D = root.get_node("OuterMirror")
	var innermost: Mirror3D = _add_mirror(
		root, "InnermostMirror", Pigments.Pigment.RED, Vector3(2.5, 1.5, 1.0)
	)
	await get_tree().physics_frame
	MirrorManager.refresh_now()

	var middle_slot: int = middle.get_reflected_slot(Mirror3D.reflected_view_key([outer]))
	var inner_slot: int = innermost.get_reflected_slot(Mirror3D.reflected_view_key([outer, middle]))
	assert_int(middle_slot).is_greater_equal(0)
	assert_int(inner_slot).is_greater_equal(0)
	assert_that(middle._reflected_slot_parents[middle_slot]).is_equal(outer._mirror_viewport.get_viewport_rid())
	assert_that(innermost._reflected_slot_parents[inner_slot]).is_equal(
		middle._reflected_viewports[middle_slot].get_viewport_rid()
	)

	innermost.global_position = Vector3(40.0, 1.5, 1.0)
	await get_tree().physics_frame
	MirrorManager.refresh_now()
	assert_int(innermost.get_reflected_slot(Mirror3D.reflected_view_key([outer, middle]))).is_equal(-1)
	assert_that(innermost._reflected_slot_parents[inner_slot]).is_equal(innermost.get_viewport().get_viewport_rid())
	root.queue_free()


func test_editor_mode_draws_nested_mirrors_without_showing_the_reflected_quad_node() -> void:
	MirrorManager._editor_hint_override = 1
	var root := Node3D.new()
	add_child(root)
	var player: CharacterBody3D = PLAYER_SCENE.instantiate()
	root.add_child(player)
	player.name = "Player"
	player.global_position = Vector3(0, 0, -2)
	var player_cam: Camera3D = player.get_node("CamHolder/Camera3D") as Camera3D
	player_cam.make_current()

	var inner_mirror: Mirror3D = MIRROR_SCENE.instantiate()
	inner_mirror._editor_hint_override = 1
	inner_mirror.name = "InnerMirror"
	inner_mirror.player = player
	inner_mirror.player_cam = player_cam
	inner_mirror.pigment = Pigments.Pigment.BLUE
	inner_mirror.always_active = true
	root.add_child(inner_mirror)
	inner_mirror.global_position = Vector3(2.0, 1.5, -1.0)

	var outer_mirror: Mirror3D = MIRROR_SCENE.instantiate()
	outer_mirror._editor_hint_override = 1
	outer_mirror.name = "OuterMirror"
	outer_mirror.player = player
	outer_mirror.player_cam = player_cam
	outer_mirror.pigment = Pigments.Pigment.YELLOW
	outer_mirror.always_active = true
	root.add_child(outer_mirror)
	outer_mirror.global_position = Vector3(1.0, 1.5, 3.0)
	outer_mirror.rotation = Vector3(0.0, PI, 0.0)

	await get_tree().physics_frame
	MirrorManager.refresh_now()
	var slot: int = inner_mirror.get_reflected_slot(Mirror3D.reflected_view_key([outer_mirror]))
	assert_int(slot).is_greater_equal(0)
	assert_bool(inner_mirror._reflected_quad.visible).is_false()
	assert_int(inner_mirror._reflected_viewports[slot].render_target_update_mode).is_equal(SubViewport.UPDATE_ALWAYS)
	assert_that(inner_mirror._reflected_slot_parents[slot]).is_equal(outer_mirror._mirror_viewport.get_viewport_rid())
	root.queue_free()


## Aims along the reflection of the entity and reports whether that shot hits it.
## One mirror uses "Mirror". A nested pair uses InnerMirror then OuterMirror.
func _shot_hits(root: Node, entity: PigmentEntity) -> bool:
	var player := root.get_node_or_null("Player") as CharacterBody3D
	if player == null or entity == null or not is_instance_valid(entity):
		return false
	var camera := player.get_node_or_null("CamHolder/Camera3D") as Camera3D
	if camera == null:
		return false
	var mirrors: Array[Mirror3D] = []
	var inner := root.get_node_or_null("InnerMirror") as Mirror3D
	var outer := root.get_node_or_null("OuterMirror") as Mirror3D
	var single := root.get_node_or_null("Mirror") as Mirror3D
	if inner != null and outer != null:
		mirrors = [inner, outer]
	elif single != null:
		mirrors = [single]
	elif outer != null:
		mirrors = [outer]
	if mirrors.is_empty():
		for node: Node in root.find_children("*", "Node3D", true, false):
			if node is Mirror3D:
				mirrors.append(node as Mirror3D)
				break
	if mirrors.is_empty():
		return false
	var virtual: Vector3 = entity.get_world_center()
	for mirror: Mirror3D in mirrors:
		virtual = mirror.reflect_point(virtual)
	var look: Vector3 = virtual - camera.global_position
	if look.length_squared() < 0.000001:
		return false
	var hit: Dictionary = MirrorManager.trace_shot(camera, [player.get_rid()], look)
	return hit.get("entity") == entity


## Returns true when the outer mirror has a reflection chain made of exactly these mirrors (innermost first).
func _has_chain(outer: Mirror3D, expected: Array) -> bool:
	for chain: Array in MirrorManager.get_drawn_chains(outer):
		if chain == expected:
			return true
	return false


func _reflected_border_color(mirror: Mirror3D, slot: int) -> Color:
	var colors: PackedColorArray = mirror._reflected_shader_material.get_shader_parameter(&"reflected_border_colors")
	return colors[slot]


func _reflected_observer(mirror: Mirror3D, slot: int) -> Vector3:
	var observers: PackedVector3Array = mirror._reflected_shader_material.get_shader_parameter(&"reflected_observers")
	return observers[slot]


func _wait_for_link_eval(interaction: Node) -> void:
	interaction.is_mirror_visible = true
	for _i: int in range(STAGGER_WAIT_FRAMES):
		await get_tree().physics_frame


const STAGGER_WAIT_FRAMES: int = 8


## Godot builds one directional shadow cascade from a centered frustum (Projection.get_fov), ignoring
## the mirror camera's frustum offset. These helpers rebuild that cascade the way
## RendererSceneCull::_light_instance_setup_directional_shadow does for MirrorSun's single cascade,
## including the extra map width from MirrorSun's minimum sun angle.
func _assert_shadow_corners_inside_cascade(
	mirror: Mirror3D,
	camera: Camera3D,
	viewport_size: Vector2i,
	observer: Vector3
) -> void:
	var sphere: Dictionary = _orthogonal_cascade_sphere(camera, viewport_size)
	var center: Vector3 = sphere["center"]
	var radius: float = sphere["radius"]
	var proj_distance: float = absf((observer - mirror.get_mirror_origin()).dot(mirror.get_mirror_normal()))
	var behind_glass: float = minf(camera.far - 0.05, proj_distance + 20.0)
	var depths: Array[float] = [camera.near, behind_glass]
	for depth: float in depths:
		for corner: Vector3 in _off_axis_frustum_corners(camera, viewport_size, depth):
			assert_float(corner.distance_to(center)).is_less_equal(radius + 0.05)


func _orthogonal_cascade_sphere(camera: Camera3D, viewport_size: Vector2i) -> Dictionary:
	var aspect: float = float(viewport_size.x) / maxf(float(viewport_size.y), 1.0)
	var keep_width: bool = camera.keep_aspect == Camera3D.KEEP_WIDTH
	var proj := Projection.create_frustum_aspect(
		camera.size,
		aspect,
		camera.frustum_offset,
		camera.near,
		camera.far,
		keep_width
	)
	# The shadow split uses the full camera range because MirrorSun's max distance is farther than far.
	var cascade := Projection.create_perspective(proj.get_fov(), proj.get_aspect(), proj.get_z_near(), proj.get_z_far(), true)
	var z_near: float = cascade.get_z_near()
	var z_far: float = cascade.get_z_far()
	var near_half: Vector2 = cascade.get_viewport_half_extents()
	var far_half: Vector2 = near_half * (z_far / z_near)
	var forward: Vector3 = -camera.global_basis.z
	var right_axis: Vector3 = camera.global_basis.x
	var up_axis: Vector3 = camera.global_basis.y
	var mid_depth: float = (z_near + z_far) * 0.5
	var center: Vector3 = camera.global_position + forward * mid_depth
	var far_corner: Vector3 = (
		camera.global_position
		+ forward * z_far
		+ right_axis * far_half.x
		+ up_axis * far_half.y
	)
	var radius: float = center.distance_to(far_corner)
	var texture_size: float = float(ProjectSettings.get_setting(
		"rendering/lights_and_shadows/directional_shadow/size",
		8192
	))
	radius *= texture_size / (texture_size - 2.0)
	# Godot widens the shadow map by the sun's angular size so the off-axis mirror still lands inside it.
	var z_range: float = radius * 2.0 + MirrorSun.SHADOW_PANCAKE_SIZE
	var expand: float = tan(deg_to_rad(MirrorSun.MIN_ANGULAR_DISTANCE)) * z_range
	return {"center": center, "radius": radius + expand}


func _off_axis_frustum_corners(camera: Camera3D, viewport_size: Vector2i, depth: float) -> PackedVector3Array:
	var aspect: float = float(viewport_size.x) / maxf(float(viewport_size.y), 1.0)
	var half_w: float
	var half_h: float
	if camera.keep_aspect == Camera3D.KEEP_WIDTH:
		half_w = camera.size * 0.5
		half_h = camera.size / aspect * 0.5
	else:
		half_h = camera.size * 0.5
		half_w = camera.size * aspect * 0.5
	var left: float = -half_w + camera.frustum_offset.x
	var right: float = half_w + camera.frustum_offset.x
	var bottom: float = -half_h + camera.frustum_offset.y
	var top: float = half_h + camera.frustum_offset.y
	var scale: float = depth / camera.near
	var forward: Vector3 = -camera.global_basis.z
	var corners := PackedVector3Array()
	var xs := PackedFloat32Array([left, right])
	var ys := PackedFloat32Array([bottom, top])
	for x: float in xs:
		for y: float in ys:
			corners.append(
				camera.global_position
				+ forward * depth
				+ camera.global_basis.x * (x * scale)
				+ camera.global_basis.y * (y * scale)
			)
	return corners
