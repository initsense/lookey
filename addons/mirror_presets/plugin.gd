@tool
## Registers the Mirror preset Inspector drop-row when editing scenes in Godot.
extends EditorPlugin

const PresetInspector := preload("res://addons/mirror_presets/preset_inspector.gd")

var _preset_inspector: PresetInspector


func _enter_tree() -> void:
	_preset_inspector = PresetInspector.new()
	_preset_inspector.undo_redo = get_undo_redo()
	add_inspector_plugin(_preset_inspector)


func _exit_tree() -> void:
	if _preset_inspector:
		remove_inspector_plugin(_preset_inspector)
		_preset_inspector = null
