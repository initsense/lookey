# SPDX-License-Identifier: GPL-3.0-or-later
#
# Exportello: shared materials for Godot 4.
#
# A .glb carries its own copy of every material, so 100 assets that share one
# material in Blender import as 100 separate materials, each with its own texture.
# This import script swaps every material for one shared resource with the same
# name, saved at MATERIALS_DIR/<material name>.tres:
#
#   - The first asset that uses a material creates its .tres (a copy of the
#     imported material). Every later asset, and every re-import, uses that file.
#   - Edit the .tres in Godot to change the material on all assets at once.
#     Re-importing never overwrites it.
#   - To rebuild a material from Blender's version, delete its .tres and
#     re-import one asset that uses it.
#
# Setup: see "Shared materials in Godot" in the Exportello README.
@tool
extends EditorScenePostImport

## Where the shared materials are saved. Change it to suit your project.
const MATERIALS_DIR := "res://materials/"


func _post_import(scene: Node) -> Object:
	DirAccess.make_dir_recursive_absolute(MATERIALS_DIR)
	_share_materials(scene)
	return scene


func _share_materials(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var mesh: Mesh = node.mesh
		for i in mesh.get_surface_count():
			var shared := _shared_material(mesh.surface_get_material(i))
			if shared != null:
				mesh.surface_set_material(i, shared)
	for child in node.get_children():
		_share_materials(child)


func _shared_material(material: Material) -> Material:
	if material == null or material.resource_name.is_empty():
		return null
	var path := MATERIALS_DIR + material.resource_name.validate_filename() + ".tres"
	if not ResourceLoader.exists(path):
		var err := ResourceSaver.save(material.duplicate(), path)
		if err != OK:
			push_warning("Exportello: could not save shared material %s (error %d)" % [path, err])
			return null
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE) as Material
