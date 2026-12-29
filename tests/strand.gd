extends SceneTree

const CoastalFixture = preload("res://tests/CoastalFixture.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
var failures := 0
var checks := 0


func _initialize():
	run.call_deferred()


func expect(ok:bool, label:String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)


func run():
	var args=OS.get_cmdline_user_args()
	var lab=CoastalFixture.new()
	var sand=Sand.Create(412)
	for x in range(-940,941,2):
		for d in [9,16,22]:
			var p:Vector2=CoastalFixture.Strand(x,d)
			var zone:Vector2=lab.MaterialAt(p)
			var normal:Vector3=sand.normal(p.x,p.y,1.)
			expect(zone.x>=-.025 and normal.y>.95 and absf(zone.y-d)<1.1,"through line %s"%p)
	var bluff:=preload("res://tests/BluffFixture.cs").new()
	var face:Vector4=bluff.Triangle(Vector3(0,.22,0),Vector3.BACK,.7,.4)
	expect(face.is_equal_approx(Vector4(0,1,0,.18)),"over flat rock")
	var roof:Vector4=bluff.Triangle(Vector3(0,-.38,0),Vector3.DOWN,.14,.36)
	expect(roof.is_equal_approx(Vector4(0,-1,0,.12)),"roof from below")
	var tip:Vector4=bluff.Triangle(Vector3(0,0,4),Vector3.FORWARD,.81,.24)
	expect(tip.is_equal_approx(Vector4(0,0,1,.05)),"ledge corner")
	var edge:Vector4=bluff.Triangle(Vector3(0,.15,-3.2),Vector3.RIGHT,.5,.4)
	expect(edge.is_equal_approx(Vector4(0,.6,-.8,.15)),"long edge")
	var clear:Vector4=bluff.Triangle(Vector3(0,-1,0),Vector3.BACK,.7,.46)
	expect(clear==Vector4.ZERO,"room under shelf")
	var problem:String=bluff.Compare("--stress" in args or "--survey" in args)
	expect(problem.is_empty(),problem)
	if "--stress" in args:
		for id in 6:
			var east:bool=not ("--west" in args)
			var result:String=lab.Traverse(id,east,12 if east else 19)
			expect(result.is_empty(),result)
	print("Kestrel strand: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures>0))
