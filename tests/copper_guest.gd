extends "res://tests/copper_online.gd"
# The graphical host provides a code for the local test server.
func go():
	var code:=OS.get_cmdline_user_args()[0]
	var guest=rider(code,6)
	if not await until(func():return guest.live,"graphical host",12.):return finish()
	var race=guest.game.session.rally
	if not await until(func():return race.phase==R.OPEN,"grid open",12.):return finish()
	guest.change(0,0)
	if not await until(func():return race.owner==0,"back to open riding",12.):return finish()
	finish()
