extends RefCounted
# Keep the practice line familiar. The seventh drop follows the seed anywhere
# in the open desert, on a high shoulder with a clear runout downwind (+Z).
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const WILD := 6
const Scout = preload("res://src/gameplay/DropScout.cs")


static func scout(sand) -> Vector2:
	return Scout.Scout(sand.soil, sand.world_seed, Machine.SITES[4])
