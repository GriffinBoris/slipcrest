extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var BasinMxApi = load("res://src/gameplay/BasinMx.cs")
const Play=preload("res://src/delivery/FieldGames.cs")
const MX=preload("res://src/gameplay/BasinMx.cs")
const PATH="res://build/copper-test-garage.json"
var failures:=0
var checks:=0
func check(ok:bool,notice:String):
	checks+=1
	if not ok:
		printerr("FAIL ",notice)
		failures+=1

func _initialize():
	var g:=Play.new()
	var c = g.circuit
	var axis = BasinMxApi.tangent(1)
	var next = BasinMxApi.gate(1)
	for offset in [0.,spec.BasinMxWidth+1.]:
		var p:Vector2=next+axis.orthogonal()*offset
		c.Reset(p-axis*7.)
		check(not c.Advance(p+axis*7.,.01,true),"teleport")
		check(not c.Advance(p-axis,.01,true),"wrong direction")
		check(not c.Advance(p+axis,.01,offset>0.),"bypassed flag or invalid pose")
	c.Reset(BasinMxApi.grid(2))
	for i in range(1,spec.BasinMxTotal+1):
		axis=BasinMxApi.tangent(i)
		next=BasinMxApi.gate(i)
		c.Advance(next-axis,2.,true)
		check(c.Advance(next+axis,.5,true),"gate %d"%i)
	check(c.done and absf(c.elapsed-79.75)<.001,"interpolated finish time")
	check(absf(c.splits[0]+c.splits[1]-c.elapsed)<.001,"lap splits")
	check(not c.Advance(next+axis,.1,true),"finish locked")
	c.Reset(next)
	check(is_equal_approx(c.best,79.75) and c.passed==0,"record across restarts")
	if not "--read" in OS.get_cmdline_user_args():
		g.storage=PATH
		g.car=6
		for i in g.builds.size():
			g.builds[i][1]=i
			g.builds[i][2]=7-i
		g.dirty=true
		check(g.save() and not g.dirty,"profile commit")
	if not "--write" in OS.get_cmdline_user_args():
		var other:=Play.new()
		other.restore(PATH)
		check(other.car==6 and is_equal_approx(other.circuit.best,79.75),"selection and MX record")
		for i in other.builds.size():
			check(other.builds[i][1]==i and other.builds[i][2]==7-i,"independent vehicle %d"%i)
		var invalid = other.builds.duplicate(true)
		for value in [-1,8,1.2,null,"1",true]:
			invalid[3][1]=value
			var file:=FileAccess.open(PATH,FileAccess.WRITE)
			file.store_string(JSON.stringify({"version":1,"selected":6,"garage":invalid}))
			file.close()
			var clean:=Play.new()
			clean.restore(PATH)
			check(clean.car==0 and clean.builds[0][1]==3,"skip invalid build")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	print("Copper profile: ",checks," checks, ",failures," failures")
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures>0))
