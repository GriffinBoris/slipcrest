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
	return preload("res://src/simulation/terrain/TerrainField.cs").Ground(x,z)
