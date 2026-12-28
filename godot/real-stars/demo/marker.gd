extends Control
## Draws a small ring around the star the player points at.

var at := Vector2.ZERO
var shown := false


func mark(position_on_screen: Vector2, on: bool) -> void:
	at = position_on_screen
	shown = on
	queue_redraw()


func _draw() -> void:
	if shown:
		draw_arc(at, 13.0, 0.0, TAU, 40, Color(1.0, 0.85, 0.5, 0.9), 1.5, true)
