@tool
## Reusable configuration resource for Mirror3D culling, distance opacity, resolution, and visual settings.
## Drop a MirrorPreset onto the "Mirror preset" row at the top of any Mirror3D node's Inspector to apply
## shared settings without changing that mirror's size, pigment, or color-change settings.
class_name MirrorPreset
extends Resource

const MIRROR_SCRIPT := preload("res://entities/mirror/scripts/mirror.gd")
const DEFAULT_DISTORTION_TEXTURE := preload("res://entities/mirror/presets/default_distortion_noise.tres")

## Per-instance puzzle and geometry properties intentionally left untouched when applying a preset.
const EXCLUDED_KEYS: PackedStringArray = [
	"pigment",
	"can_change_color",
	"color_cycle",
	"cull_mask",
	"size",
]

## Discrete toggles that enable or gray out dependent properties in the Inspector.
const DISCRETE_TOGGLE_KEYS: PackedStringArray = [
	"use_activation_distance",
	"dynamic_resolution",
	"use_distortion",
]

static var _export_names := PackedStringArray()
static var _mirror_script_props: Array = []
static var _cached_defaults: Dictionary = {}

var _values: Dictionary = {}


func _init() -> void:
	_values = _default_values().duplicate(true)


## Returns the ordered list of Mirror3D @export property names managed by MirrorPreset.
static func export_names() -> PackedStringArray:
	if not _export_names.is_empty():
		return _export_names
	var names := PackedStringArray()
	for prop: Dictionary in _mirror_props():
		if _is_included_export(prop):
			names.append(String(prop["name"]))
	if not names.is_empty():
		_export_names = names
	return names


## Alias matching GolemPreset's API for listing all keys stored in a preset.
static func mirrored_names() -> PackedStringArray:
	return export_names().duplicate()


## Captures a new MirrorPreset from an existing Mirror3D node's current Inspector values.
static func capture(mirror: Node) -> MirrorPreset:
	var preset := MirrorPreset.new()
	var stored := {}
	for key: String in mirrored_names():
		stored[key] = mirror.get(key)
	preset.values = stored
	return preset


## Returns any expected preset property names missing from this resource's stored dictionary.
func missing_keys() -> PackedStringArray:
	var missing := PackedStringArray()
	for key: String in mirrored_names():
		if not _values.has(key):
			missing.append(key)
	return missing


## Builds the list of {node, property, value} edits needed to apply this preset to mirror.
func changes_for(mirror: Node) -> Array:
	var missing := missing_keys()
	if not missing.is_empty():
		push_error("Mirror preset is missing %s." % ", ".join(missing))
		return []
	var changes: Array = []
	for key: String in mirrored_names():
		changes.append(_change(mirror, key, _values[key]))
	return changes


## Applies all stored preset values directly onto mirror while preserving its size, pigment, and color-change settings.
func apply_to(mirror: Node) -> void:
	for change: Dictionary in changes_for(mirror):
		var node: Object = change["node"]
		node.set(String(change["property"]), change["value"])


func _get_property_list() -> Array[Dictionary]:
	var list: Array[Dictionary] = [{
		"name": "values",
		"type": TYPE_DICTIONARY,
		"hint": PROPERTY_HINT_NONE,
		"hint_string": "",
		"usage": PROPERTY_USAGE_STORAGE,
	}]
	for prop: Dictionary in _script_layout(_mirror_props()):
		var entry: Dictionary = _editor_prop(prop)
		if _is_export(prop) and _is_property_read_only(String(prop["name"])):
			entry["usage"] = int(entry["usage"]) | PROPERTY_USAGE_READ_ONLY
		list.append(entry)
	return list


func _validate_property(property: Dictionary) -> void:
	var prop_name := String(property.get("name", ""))
	if _is_mirrored_key(prop_name) and _is_property_read_only(prop_name):
		property["usage"] = int(property.get("usage", 0)) | PROPERTY_USAGE_READ_ONLY


func _get(property: StringName) -> Variant:
	var key := String(property)
	if key == "values":
		return _values
	if _is_mirrored_key(key):
		if _values.has(key):
			return _values[key]
		return _zero(key)
	return null


func _set(property: StringName, value: Variant) -> bool:
	var key := String(property)
	if key == "values":
		_values = value.duplicate(true) if value is Dictionary else {}
		if Engine.is_editor_hint():
			notify_property_list_changed()
		emit_changed()
		return true
	if not _is_mirrored_key(key):
		return false
	var prev: Variant = _values.get(key)
	_values[key] = value
	if DISCRETE_TOGGLE_KEYS.has(key) and prev != value and Engine.is_editor_hint():
		notify_property_list_changed()
	emit_changed()
	return true


func _is_property_read_only(prop_name: String) -> bool:
	var act_dist: bool = bool(_values.get("use_activation_distance", true))
	var dyn_res: bool = bool(_values.get("dynamic_resolution", true))
	var dist_on: bool = bool(_values.get("use_distortion", false))
	match prop_name:
		"fade_start_distance", "opaque_distance", "inactive_color":
			return not act_dist
		"pixels_per_unit":
			return dyn_res
		"full_resolution_distance", "min_resolution_distance", "max_resolution_scale", "min_resolution_scale", "resolution_steps", "reflected_resolution_scale":
			return not dyn_res
		"distortion", "distortion_texture":
			return not dist_on
	return false


static func _is_export(prop: Dictionary) -> bool:
	if int(prop["type"]) == TYPE_NIL:
		return false
	var usage := int(prop["usage"])
	return usage & PROPERTY_USAGE_EDITOR != 0 and usage & PROPERTY_USAGE_SCRIPT_VARIABLE != 0


static func _is_included_export(prop: Dictionary) -> bool:
	return _is_export(prop) and not EXCLUDED_KEYS.has(String(prop["name"]))


static func _editor_prop(prop: Dictionary) -> Dictionary:
	var raw := int(prop["usage"])
	var usage := PROPERTY_USAGE_EDITOR
	if raw & PROPERTY_USAGE_CATEGORY:
		usage = PROPERTY_USAGE_CATEGORY
	elif raw & PROPERTY_USAGE_GROUP:
		usage = PROPERTY_USAGE_GROUP
	elif raw & PROPERTY_USAGE_SUBGROUP:
		usage = PROPERTY_USAGE_SUBGROUP
	return {
		"name": prop["name"],
		"type": prop["type"],
		"hint": prop["hint"],
		"hint_string": prop["hint_string"],
		"usage": usage,
	}


static func _script_layout(props: Array) -> Array:
	var layout: Array = []
	var pending_category: Dictionary = {}
	var pending_group: Dictionary = {}
	var pending_subgroup: Dictionary = {}
	for prop: Dictionary in props:
		var usage := int(prop["usage"])
		if int(prop["type"]) == TYPE_NIL:
			if usage & PROPERTY_USAGE_CATEGORY:
				pending_category = prop
				pending_group = {}
				pending_subgroup = {}
			elif usage & PROPERTY_USAGE_GROUP:
				pending_group = prop
				pending_subgroup = {}
			elif usage & PROPERTY_USAGE_SUBGROUP:
				pending_subgroup = prop
			continue
		if not _is_included_export(prop):
			continue
		if not pending_category.is_empty():
			layout.append(pending_category)
			pending_category = {}
		if not pending_group.is_empty():
			layout.append(pending_group)
			pending_group = {}
		if not pending_subgroup.is_empty():
			layout.append(pending_subgroup)
			pending_subgroup = {}
		layout.append(prop)
	return layout


static func _mirror_props() -> Array:
	if not _mirror_script_props.is_empty():
		return _mirror_script_props
	var temp: Node = MIRROR_SCRIPT.new()
	_mirror_script_props = temp.get_property_list().duplicate(true)
	temp.free()
	return _mirror_script_props


static func _default_values() -> Dictionary:
	if not _cached_defaults.is_empty():
		return _cached_defaults
	var temp: Node = MIRROR_SCRIPT.new()
	var defaults := {}
	for key: String in mirrored_names():
		var val: Variant = temp.get(key)
		if key == "distortion_texture" and val == null:
			val = DEFAULT_DISTORTION_TEXTURE
		defaults[key] = val
	temp.free()
	_cached_defaults = defaults
	return _cached_defaults


static func _change(node: Object, property: String, value: Variant) -> Dictionary:
	return {"node": node, "property": property, "value": value}


func _is_mirrored_key(key: String) -> bool:
	return mirrored_names().has(key)


func _zero(key: String) -> Variant:
	for prop: Dictionary in _mirror_props():
		if String(prop["name"]) != key:
			continue
		match int(prop["type"]):
			TYPE_BOOL:
				return false
			TYPE_INT:
				return 0
			TYPE_FLOAT:
				return 0.0
			TYPE_STRING:
				return ""
			TYPE_VECTOR2:
				return Vector2.ZERO
			TYPE_COLOR:
				return Color.BLACK
	return null
