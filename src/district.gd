extends RefCounted
# Fast travel stops approach from -Z. The service lane and foundry road
# are open down the middle. Heights match district_floor in the GPU field.
const GARAGE := Vector2(-214,-238)
const MINE := Vector2(338,370)
const PARK := Vector2(-484,390)
const SITES := [GARAGE-Vector2(0,38),MINE-Vector2(0,42),PARK]
const NAMES := ["Copper Wells", "Iron Cut", "Six Pack"]
const SHOPS := [Vector2(-15,-18),Vector2(-15,0),Vector2(-15,18),Vector2(16,-18),Vector2(16,18)]
const CRUSHERS := [Vector2(-17,-11),Vector2(-17,11),Vector2(17,11)]


static func ground(x: float,z: float) -> float:
	if x>=-283. and x<=-145. and z>=-307. and z<=-169.:
		return 1.-smoothstep(39.,69.,Vector2(x,z).distance_to(GARAGE))
	if x>=269. and x<=407. and z>=301. and z<=439.:
		return .79*(1.-smoothstep(36.,69.,Vector2(x,z).distance_to(MINE)))
	return 0.


static func shape(p: Vector2, terrain, h: float) -> float:
	for center: Vector2 in [GARAGE,MINE]:
		var d := p.distance_squared_to(center)
		if d<7744.:
			return lerpf(terrain._dunes(center.x,center.y),h,smoothstep(43.,88.,sqrt(d)))
	var off := p-PARK
	if absf(off.x)<52. and off.y>-30. and off.y<420.:
		var lane := (1.-smoothstep(11.,52.,absf(off.x)))*smoothstep(-30.,12.,off.y)*(1.-smoothstep(365.,420.,off.y))
		var section := clampi(floori((off.y-18.)/57.),0,5)
		var along := off.y-18.-section*57.
		var lip := smoothstep(0.,16.,along)*(1.-smoothstep(16.,27.,along))
		var landing := smoothstep(27.,38.,along)*(1.-smoothstep(38.,56.,along))
		var ramp := (lip+.67*landing)*(2.9+.34*section)
		return lerpf(h,terrain._dunes(PARK.x,PARK.y)+ramp,lane)
	return h


static func obstacle(p: Vector2) -> Vector2:
	var shop := p.distance_squared_to(GARAGE)<2209.
	if not shop and p.distance_squared_to(MINE)>2209.:
		return Vector2.ZERO
	var at := p-(GARAGE if shop else MINE)
	for center: Vector2 in (SHOPS if shop else CRUSHERS):
		var d := at-center
		var overlap := (Vector2(6.6,5.6) if shop else Vector2(4.1,4.1))-d.abs()
		if minf(overlap.x,overlap.y)>0.:
			if overlap.x<overlap.y:
				return Vector2(overlap.x*(1. if d.x>=0. else -1.),0.)
			return Vector2(0.,overlap.y*(1. if d.y>=0. else -1.))
	return Vector2.ZERO
