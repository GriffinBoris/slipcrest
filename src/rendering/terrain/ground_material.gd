extends RefCounted

# Imported independently per layer to avoid mip bleed. Share these resources
# across every rider, including both halves of a local split-screen game.
const AGGREGATE = preload("res://assets/ground/aggregate.png")
const RELIEF = preload("res://assets/ground/relief.png")

static func bind(material:ShaderMaterial):
	material.set_shader_parameter("aggregate_map",AGGREGATE)
	material.set_shader_parameter("relief_map",RELIEF)

# A bounded set of nearby column bases feeds each view. Rebuild only when
# the field crosses a 32 m cell or the set of streamed landmarks changes.
const LIMIT := 12
var region := Vector2i.MAX
var revision := -2
var seed_id := -2
var count := -1

func update(chart, center: Vector3, bed: ShaderMaterial, gravel: ShaderMaterial):
	var key:=Vector2i(floori(center.x/32.),floori(center.z/32.))
	var rev:int=chart.revision if chart else -1
	if rev==revision and key==region and (not chart or seed_id==chart.world_seed):
		return
	region=key
	revision=rev
	var origin:=(Vector2(key)+Vector2(.5,.5))*32.
	var bases:=PackedVector4Array()
	if chart:
		seed_id=chart.world_seed
		for site in chart.active.values():
			if site.rocks.is_empty() or origin.distance_squared_to(site.center)>144.*144.:
				continue
			for item in site.landmarks:
				var frame:Transform3D=item[1]
				var scale:=frame.basis.x.length()
				if item[0]=="arch":
					for side in [-1.,1.]:
						column(bases,origin,frame*Vector3(side*13.4,0.,0.),7.3*scale)
						column(bases,origin,frame*Vector3(side*20.8,0.,0.),5.7*scale)
				elif item[0]=="spire":
					column(bases,origin,frame.origin,6.7*scale)
	if bases.is_empty() and count==0:
		return
	# Full size is required by Godot for a uniform array.
	bases.sort()
	count=mini(LIMIT,bases.size())
	bases.resize(LIMIT)
	for mat in [bed,gravel]:
		mat.set_shader_parameter("column_count",count)
		mat.set_shader_parameter("columns",bases)

static func column(bases: PackedVector4Array,origin: Vector2,at: Vector3,radius: float):
	var distance:=origin.distance_squared_to(Vector2(at.x,at.z))
	if distance<98.*98.:
		bases.append(Vector4(distance,at.x,at.z,radius))
