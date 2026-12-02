class_name GrabCrosshair
extends Control
## The pickup mark in the middle of the view. The mouse ignores it.
## The circle sizes below are for a 1080-tall window. A taller or shorter window scales them.

## Hollow circle, the same circle filled, or that filled circle plus an outer ring.
enum Mark { HOLLOW, FILLED, HELD }

## Window height the radius and line thickness are designed for. Taller windows draw a larger mark.
const REFERENCE_HEIGHT: float = 1080.0

## Radius shared by the hollow circle and the filled circle, on a 1080-tall window.
@export var inner_radius: float = 11.0
## Radius of the ring drawn outside the filled circle while something is held, on a 1080-tall window.
@export var outer_radius: float = 20.0
## Thickness of the hollow circle and the outer ring, on a 1080-tall window.
@export var line_width: float = 2.5

var mark: Mark = Mark.HOLLOW

const _MARK_COLOR := Color.WHITE
const _OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.9)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not resized.is_connected(queue_redraw):
		resized.connect(queue_redraw)
	if editor_description.is_empty():
		editor_description = (
			"A hollow circle that grows with the window. It fills when you look at something you can pick up, "
			+ "and a ring appears outside it while you are holding something."
		)


## Switches the mark. The filled circle stays the same size as the hollow one.
func set_mark(next: Mark) -> void:
	if mark == next:
		return
	mark = next
	queue_redraw()


## How much to grow the mark for the current window. 1.0 on a 1080-tall window.
func resolution_scale() -> float:
	if size.y < 2.0:
		return 1.0
	return size.y / REFERENCE_HEIGHT


func _draw() -> void:
	var factor := resolution_scale()
	var center := size * 0.5
	var inner := inner_radius * factor
	var width := maxf(line_width * factor, 1.0)
	var rim := width + 2.0 * factor
	if mark == Mark.HOLLOW:
		_draw_ring(center, inner, rim, _OUTLINE_COLOR)
		_draw_ring(center, inner, width, _MARK_COLOR)
		return
	draw_circle(center, inner + factor, _OUTLINE_COLOR, true, -1.0, true)
	draw_circle(center, inner, _MARK_COLOR, true, -1.0, true)
	if mark == Mark.HELD:
		var outer := outer_radius * factor
		_draw_ring(center, outer, rim, _OUTLINE_COLOR)
		_draw_ring(center, outer, width, _MARK_COLOR)


func _draw_ring(center: Vector2, radius: float, width: float, color: Color) -> void:
	draw_arc(center, radius, 0.0, TAU, 64, color, width, true)
