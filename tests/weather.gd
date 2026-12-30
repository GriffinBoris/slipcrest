extends SceneTree

func _initialize():
	var weather = preload("res://tests/WeatherFixture.cs").new()
	var args := OS.get_cmdline_user_args()
	if args.size():
		weather.Timeline(int(args[0]))
		quit()
	else:
		quit(weather.Check())
