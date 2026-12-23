extends "res://tests/copper_online.gd"

# Ten real WebSockets on the loopback relay. Exercise every option in the
# roster, host transfer and a burst of exits while the score is live.
func full(expected:int)->bool:
	for c in clients:
		if not c.live or c.compatible.size()!=expected-1 or c.game.session.peers.size()!=expected-1:return false
	return true

func agree(count:int)->bool:
	for c in clients:
		var r=c.game.session.rally
		if r.roster.size()!=count or r.phase!=spec.RallyLive:return false
	return true

func go():
	var a=rider("",0)
	if not await until(func():return a.live,"opened"):return finish()
	var code=a.game.session.room.invite
	for i in 9:
		var b=rider(code,(i+1)%7)
		if not await until(func():return b.live,"seat %d"%(i+2)):return finish()
	if not await until(func():return full(10),"ten poses and setups",12.):return finish()
	for c in clients:
		for id in c.game.session.peers:
			var p=c.game.session.peers[id]
			check(p.setup_key.size()==10 and p.model.p.is_finite(),"valid vehicle at every peer")
	var owner=a.game.session.room.you
	a.change(0,0)
	if not await until(func():return clients.all(func(c):return c.game.session.rally.owner==owner),"ten invites"):return finish()
	for c in clients:
		if c!=a:c.change(0,0)
	if not await until(func():return a.game.session.rally.roster.size()==10,"ten ready"):return finish()
	a.change(0,0)
	if not await until(func():return agree(10),"ten timers",10.):return finish()
	if not await until(func():return clients.all(func(c):return c.game.session.rally.extra.carrier==owner and c.game.session.rally.roster.values().max()>.33),"same carrier and scores"):return finish()
	for i in 4:leave(clients[2])
	if not await until(func():return full(6) and agree(6),"six stay in game"):return finish()
	leave(a)
	if not await until(func():return full(5) and clients.all(func(c):return c.game.session.rally.owner==0 and not c.route.outside),"five continue after organizer leaves"):return finish()
	var b=rider(code,6)
	if not await until(func():return b.live and full(6),"replacement seat"):return finish()
	var successor=clients[0]
	successor.event=2
	successor.change(0,0)
	if not await until(func():return b.game.session.rally.owner==successor.game.session.room.you and b.game.session.rally.kind==spec.RallyStunt,"new organizer can open stunt jam"):return finish()
	print("CROWD COMPLETE")
	finish()
