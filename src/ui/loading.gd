extends "res://src/ui/overlay_canvas.gd"

# The same picture as the splash screen of the engine, drawn in the same place,
# so that only the bar appears when the game takes over.
const PICTURE = preload("res://assets/splash.png")

var stage := ""
var progress := 0.


func _process(_delta):
	if visible:
		queue_redraw()


func _draw():
	var screen := get_viewport_rect().size
	var factor := minf(screen.x / 1600., screen.y / 900.)
	var size := screen / factor
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * factor)
	var whole := Vector2(1600, 900) * maxf(size.x / 1600., size.y / 900.)
	draw_texture_rect(PICTURE, Rect2((size - whole) * .5, whole), false)
	gradient(0, size.y - 190, size.x, 190, Color(INK, 0), Color(INK, .88), false)
	var x := 120.
	var w := size.x - 2 * x
	var y := size.y - 46
	box(x, y, w, 5., Color(PAPER, .22))
	box(x, y, w * progress, 5., ORANGE)
	txt(Vector2(x, y - 16.), stage, 24)
	txt(Vector2(x + w, y - 16.), "%d%%" % floori(progress * 100.), 25, PAPER, body, 2)
