extends SceneTree

static var DropsApi = load("res://src/gameplay/Drops.cs")
var game


func _initialize():
	play.call_deferred()


func shot(file):
	for i in 7:
		await process_frame
	await RenderingServer.frame_post_draw
	var img = root.get_texture().get_image()
	img.save_png("res://build/" + file + ".png")


func play():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.selection = [2, 3]
	game.world_seed = 74105
	game.sand.reseed(game.world_seed)
	game.wild = DropsApi.scout(game.sand)
	game.showcase()
	await shot("sand-rail")
	game.home.enter(game,"Multiplayer")
	game.home.enter(game,"Split screen")
	game.home.enter(game,"Ride setup")
	game.cursor = game.rows().find("Dune seed")
	await shot("overlook")
	game.press(-2, "back")
	game.cursor = game.rows().find("Ride")
	await shot("dual-setup")
	game.cursor = game.rows().find("Workshop")
	game.press(-2, "ok")
	for title in ["Motor", "Power", "Suspension", "Tires"]:
		game.cursor = game.rows().find(title)
		game.press(-2, "right")
	await shot("shop-rail")
	game.cursor = game.rows().find("Rider")
	game.press(-2, "right")
	game.cursor = game.rows().find("Tires")
	game.press(-2, "right")
	await shot("shop-twin")
	game.press(-2, "back")
	game.cursor = game.rows().find("Ride")
	game.press(-2, "ok")
	game.press(-3, "ok")
	await shot("new-pair")
	for i in 245:
		game.advance(1. / 120., [[1., 0., 0., 0., 0., false], [1., 0., 0., 0., 0., false]])
	await shot("new-ride")
	for player in [-2, -3]:
		game.press(player, "cam")
		game.press(player, "cam")
	await shot("new-helmet")
	game.free()
	await create_timer(.4).timeout
	print("WORKSHOP PASS")
	quit()
