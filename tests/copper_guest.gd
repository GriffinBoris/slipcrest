extends "res://tests/copper_online.gd"

# The graphical host provides a code for the local test server.
func go():
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("Run tools/check-copper-rooms copper_menu to start the guest with an invite.")
		quit(1)
		return
	var code := args[0]
	var guest=rider(code,6)
	if not await until(func():return guest.live,"graphical host",12.):return finish()
	var race=guest.game.session.rally
	if not await until(func():return race.phase==spec.RallyOpen,"grid open",12.):return finish()
	guest.change(0,0)
	if not await until(func():return race.owner==0,"back to open riding",12.):return finish()
	finish()
