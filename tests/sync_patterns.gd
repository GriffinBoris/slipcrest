extends "res://tests/sync_link.gd"

# One shard of tools/sync-patterns. Each trial includes both observers.
func run():
	var args:=OS.get_cmdline_user_args()
	var ms:=int(args[0])
	var loss:=int(args[1])
	var kind:=int(args[2])
	for pattern in range(int(args[3]),int(args[4])):
		var errors=drive(ms,loss,kind,false,Errors.new(),Errors.new(),pattern)
		print("TRIAL ",pattern," ",int(agrees(errors[0]))," ",int(agrees(errors[1])),
			" ",errors[0].x," ",errors[0].y," ",errors[1].x," ",errors[1].y)
	print("Sync patterns: %d checks, %d failures" % [checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
