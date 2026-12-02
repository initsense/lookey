class_name ShotHint
extends Control
## A colored ring around the crosshair when a mirror shot would hit a colored object.
## The ring uses that object's pigment. The white circle in the middle is the grab mark,
## and it stays hollow or filled on its own. The mouse ignores this layer.

## What the next shot would do. NONE means the crosshair is not on a reflection that can be shot.
enum Aim { NONE, INTO_WORLD, INTO_MIRROR }

## The current hover. NONE hides the ring.
var aim: Aim = Aim.NONE
## Pigment color of the object under the crosshair.
var pigment_color: Color = Color.WHITE

const _OUTLINE := Color(0.0, 0.0, 0.0, 0.9)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not resized.is_connected(queue_redraw):
		resized.connect(queue_redraw)
	if editor_description.is_empty():
		editor_description = (
			"A ring in the object's color while you point at its reflection. "
			+ "The white circle in the middle stays the grab mark."
		)


## Shows or hides the hover. The color is the object's pigment.
func set_aim(next: Aim, color: Color) -> void:
	var changed := aim != next or not pigment_color.is_equal_approx(color)
	aim = next
	pigment_color = color
	if changed:
		queue_redraw()


func _draw() -> void:
	if aim == Aim.NONE:
		return
	var factor := _window_scale()
	var center := size * 0.5
	var inner := _crosshair_radius() * factor
	var width := maxf(2.4 * factor, 1.0)
	var rim := width + 2.0 * factor
	var radius := inner + 7.0 * factor
	draw_arc(center, radius, 0.0, TAU, 64, _OUTLINE, rim, true)
	draw_arc(center, radius, 0.0, TAU, 64, pigment_color, width, true)


func _window_scale() -> float:
	var mark := get_node_or_null("../Mark") as GrabCrosshair
	if mark != null:
		return mark.resolution_scale()
	if size.y < 2.0:
		return 1.0
	return size.y / GrabCrosshair.REFERENCE_HEIGHT


func _crosshair_radius() -> float:
	var mark := get_node_or_null("../Mark") as GrabCrosshair
	if mark != null:
		return mark.inner_radius
	return 11.0
