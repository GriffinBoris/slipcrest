extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var FieldGamesApi = load("res://src/delivery/FieldGames.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Machine=preload("res://src/simulation/vehicles/Machine.cs")
const Sand=preload("res://src/simulation/terrain/Sand.cs")
func _initialize():
	var sand=Sand.new()
	for k in 7:
		for n in [2,3,6]:
			sand.reseed(0)
			var v=spec.FieldGamesDefault.duplicate()
			v[0]=k
			v[1]=n
			v[2]=n
			var m=MachineApi.Create(sand,mini(k,5),[1,1,0,1,0] if k==6 else [])
			FieldGamesApi.tune(m,v)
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
			print("%s %d%% 0-60 %.3f peak %.2f mph gear limit %.2f distance %.1f crashes %d"%[spec.FieldGamesFleet[k],80+10*n,sixty,best,FieldGamesApi.redline(m),m.p.z+640.,m.crash_count])
	quit()
