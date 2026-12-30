extends "res://src/ui/overlay_canvas.gd"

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
	box(0, 0, size.x, size.y, INK)
	gradient(0, 0, size.x, size.y, SLATE, INK, false)
	var x := size.x * .5 - 282.
	var y := size.y * .5
	var pulse := Time.get_ticks_msec() * .003
	for i in 3:
		slash(x + i * 22., y - 54., 36., 30., ORANGE.lightened(.18 * sin(pulse - i)), 21.)
	txt(Vector2(x + 91., y - 6.), "SLIPCREST", 120, PAPER, DISPLAY)
	box(x, y + 30., 564., 6., EDGE)
	box(x, y + 30., 564. * progress, 6., ORANGE)
	txt(Vector2(x, y + 82.), stage, 24)
	txt(Vector2(x + 564., y + 82.), "%d%%" % floori(progress * 100.), 25, DIM, body, 2)
