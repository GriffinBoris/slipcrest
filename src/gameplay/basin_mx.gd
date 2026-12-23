extends RefCounted

# Two full laps. Positive Z down the east straight, then counterclockwise
# in XZ. Gate zero is also the finish. Check the swept line at physics rate.
const CENTER := Vector2(149.,-123.)
const START := CENTER+Vector2(42.,-53.)
const COUNT := 16
const LAPS := 2
const TOTAL := COUNT*LAPS
const WIDTH := 13.
const TAG_CENTER := Vector2(-111.,41.)
const TAG_RADIUS := 87.
const Run = preload("res://src/gameplay/BasinCircuit.cs")


static func gate(index: int) -> Vector2:
	return Run.Gate(index)


static func tangent(index: int) -> Vector2:
	return Run.Tangent(index)


static func grid(seat: int) -> Vector2:
	return Run.Grid(seat)


const Field = preload("res://src/simulation/terrain/TerrainField.cs")
static func prepared(p:Vector2) -> float:
	return Field.Prepared(p)

static func surface(p:Vector2,h:float) -> float:
	return Field.Basin(p,h)
