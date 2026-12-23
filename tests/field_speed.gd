extends SceneTree
const Machine=preload("res://src/simulation/vehicles/machine.gd")
const Play=preload("res://src/delivery/field_games.gd")
const Sand=preload("res://src/simulation/terrain/sand.gd")
func _initialize():
	var sand=Sand.new()
	for k in 7:
		for n in [2,3,6]:
			sand.reseed(0)
			var v=Play.DEFAULT.duplicate()
			v[0]=k
			v[1]=n
			v[2]=n
			var m=Machine.new(sand,mini(k,5),[1,1,0,1,0] if k==6 else [])
			Play.tune(m,v)
			m.spawn(Vector2(11469,-640))
			var best:=0.
			var sixty:=0.
			var elapsed:=0.
			for i in 120*19:
				m.step(1./120.,1.,0.,0.,0.,0.,false)
				sand.settle(1./120.)
				sand.wind_near([m])
				elapsed+=1./120.
				best=maxf(best,m.speed()*.621371)
				if not sixty and best>=60.:sixty=elapsed
				if m.p.z>575.:break
			print("%s %d%% 0-60 %.3f peak %.2f mph gear limit %.2f distance %.1f crashes %d"%[Play.FLEET[k],80+10*n,sixty,best,Play.redline(m),m.p.z+640.,m.crash_count])
	quit()
