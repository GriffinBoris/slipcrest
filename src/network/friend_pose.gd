extends RefCounted
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const Sand = preload("res://src/simulation/terrain/sand.gd")
const Codec = preload("res://src/network/PoseCodec.cs")

# The low nibble identifies the model. A schema change also invalidates
# historical terrain sweeps using a different contact solver.
const PREVIOUS_MAGIC := 0x53435030
const MAGIC := 0x53435040
const LIMIT := 2. * Sand.PERIOD
const ALTITUDE_LIMIT := 768.
const WHEEL_WORDS := 18
const RUT_WORD := 30


static func byte_count(m: Machine) -> int:
	return Codec.Bytes(m.physics)


static func valid_basis(basis: Basis) -> bool:
	return basis.is_finite() and basis.is_conformal() and absf(basis.determinant() - 1.) <= .001


static func encode(m: Machine) -> PackedByteArray:
	var basis := m.basis
	if not valid_basis(basis):
		return PackedByteArray()
	return Codec.Encode(m.physics, MAGIC | m.kind, basis.get_rotation_quaternion())


static func apply(m: Machine, data: PackedByteArray, blend: float, check_only := false) -> bool:
	return Codec.Apply(m.physics, m.sand.soil, MAGIC | m.kind, data, blend, check_only)
