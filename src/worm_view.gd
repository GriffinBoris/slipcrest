extends Node3D
const Worm = preload("res://src/sandworm.gd")
const Shell = preload("res://src/worm_shell.gd")
const Frame = preload("res://src/spray_frame.gd")
const COUNT := 26
var plates := MultiMesh.new()
var claws := MultiMesh.new()
var head := MeshInstance3D.new()
var mist := MultiMesh.new()
var chunks := MultiMesh.new()


func batch(mesh: Mesh, multi: MultiMesh, count: int, dust := false):
	var renderer := MultiMeshInstance3D.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = dust
	multi.mesh = mesh
	multi.instance_count = count
	multi.visible_instance_count = 0
	renderer.multimesh = multi
	if dust:
		renderer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(renderer)


func _ready():
	Shell.new().build()
	head.mesh = Shell.pieces["crown"]
	add_child(head)
	batch(Shell.pieces["plate"], plates, COUNT)
	batch(Shell.pieces["hook"], claws, 6)
	var puff := QuadMesh.new()
	var dust := ShaderMaterial.new()
	dust.shader = preload("res://shaders/plume.gdshader")
	puff.material = dust
	batch(puff, mist, 140, true)
	var clod := SphereMesh.new()
	clod.radial_segments = 5
	clod.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("b67e52")
	clod.material = mat
	batch(clod, chunks, 140)


func cloud(frame: Frame, origin: Vector3, t: float, intensity: float, wind: Vector3, total: int):
	if t <= 0. or t > 3.2:
		return
	for i in total:
		var u := fposmod(i * .618034, 1.)
		var v := fposmod(i * .37373, 1.)
		var a := i * 2.39996
		var life := t - v * .29
		if life <= 0. or life >= 1.85 + .97 * u:
			continue
		var dir := Vector3(cos(a), 0., sin(a))
		var launch := origin + dir * (2.8 + v * 1.9) * intensity
		var f := life / (1.85 + .97 * u)
		var p := launch + (dir * (5. + v * 7.) + Vector3.UP * (2. + u * 8.)) * intensity * (1. - exp(-life * 1.49))
		p += wind * life * .31
		var size := (2.3 + 7.8 * sqrt(f)) * intensity
		frame.add(p, Vector3(size, size * (1. + .47 * v),1.), Color(u,v,f, .92 * (1. - f) * smoothstep(0.,.13,life)))


func display(pose: Array, ground):
	visible = not pose.is_empty()
	if not visible:
		return
	var t: float = pose[0]
	var a: Vector3 = pose[1]
	var b: Vector3 = pose[2]
	var size: float = pose[3]
	var u := t / Worm.BITE
	var p := Worm.path(a,b,size,u)
	var forward := Worm.tangent(a,b,size,u).normalized()
	var right := Vector3.UP.cross(forward).normalized()
	var base := Basis(right, forward.cross(right), forward)
	head.transform = Transform3D(base.scaled(Vector3.ONE * size),p)
	head.visible = t > -.28 and t < Worm.BITE + .41
	claws.visible_instance_count = 6 if head.visible else 0
	if head.visible:
		var spread := smoothstep(-.14,.62,t) * (1. - smoothstep(1.46,1.85,t))
		for j in 6:
			var roll := TAU * j / 6. + .045 * sin(4.*t)
			var frame := base.rotated(forward, roll)
			var arm := frame.rotated(frame.y, -.64 + spread * 1.14)
			claws.set_instance_transform(j, Transform3D(arm.scaled(Vector3.ONE * size),p + size * (frame.x * 4.46 - forward * .69)))
	var n := 0
	for j in COUNT:
		# Equally spaced arc samples let the armored bands overlap at the bend.
		var spacing := 2.48 * size
		var middle := u - .5 * spacing / Worm.tangent(a,b,size,u).length()
		u -= spacing / Worm.tangent(a,b,size,middle).length()
		if u < -.16:
			break
		if u > 1.18:
			continue
		var d := Worm.tangent(a,b,size,u).normalized()
		var ring := Basis(right,d.cross(right),d)
		ring = ring.rotated(d,.13*sin(u*7.+t) + j*.067)
		var taper := 1. - .91 * smoothstep(14.,26.,j)
		ring = ring * Basis.from_scale(Vector3(taper, taper, 1.) * size)
		plates.set_instance_transform(n, Transform3D(ring,Worm.path(a,b,size,u)))
		n += 1
	plates.visible_instance_count = n
	var dust := Frame.new()
	var wind: Vector3 = ground.air
	if t < .68:
		# A roiling ridge converges on the launch point before the breach.
		for i in 12:
			var when := t - i * .074
			if when >= 0. or when < Worm.TRACK:
				continue
			var ridge := a + (a-b).normalized() * (-when * 9.) + right * (sin(when*3.2) * 1.6)
			ridge.y = ground.height(ridge.x,ridge.z)
			cloud(dust,ridge,t - when + .055,.37,wind,4)
	cloud(dust,a,t + .13,size,wind,44)
	cloud(dust,b,t - Worm.BITE + .11,size,wind,44)
	dust.draw(mist)
	var count := 0
	for k in 2:
		var time := t - k * Worm.BITE + .1
		if time < 0. or time > 2.7:
			continue
		for i in 70:
			var v := fposmod(i * .37373, 1.)
			var life := time - v*.33
			if life < 0.:
				continue
			var h := life * (5. + 12. * v - 8.5 * life)
			if h < 0.:
				continue
			var dir := Vector3(cos(i*2.4),0.,sin(i*2.4))
			var at := (a if not k else b) + dir*(4.+life*(4.+i%11)) + Vector3.UP*h
			var r := .075 + .105 * v
			chunks.set_instance_transform(count,Transform3D(Basis(dir,life*6.).scaled(Vector3(r,r*2.6,r)),at))
			count += 1
	chunks.visible_instance_count = count
