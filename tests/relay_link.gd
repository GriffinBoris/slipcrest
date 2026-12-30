extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()

const Relay = preload("res://src/network/RelayLink.cs")
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var kit := PackedByteArray([2, 1, 3, 3, 1, 1, 0, 0, 0, 0])
	for invalid in ["", "1234567", "123456789", "-1234567", "+1234567", "1234 678", "12ab5678"]:
		var bad := Relay.new()
		expect(not bad.join(invalid, kit) and bad.ws == null, "reject invalid invite before connecting")
	for notice in ["CODE 1234", "CODE 12345678 extra", "CODE 1234x678", "REQUEST 0123", "READY"]:
		var bad := Relay.new()
		bad.phase = "opening"
		bad._notice(notice)
		expect(bad.phase == "" and bad.reason != "", "reject malformed or early notice")

	var host := Relay.new()
	host.hosting = true
	expect(host.prepare_world(kit, 2, 1), "supported loadout and host world")
	host.phase = "opening"
	host._notice("CODE 00289938")
	expect(host.phase == "hosting" and host.invite == "00289938", "leading zeros in invite")
	host._notice("REQUEST 0037")
	expect(host.phase == "approve" and host.address == "0037", "host must approve")
	var hello: PackedByteArray = PackedByteArray([83, 67, spec.FriendLinkVersion, spec.FriendLinkHello]) + kit + host.revisions()
	host._binary(hello)
	expect(host.phase == "approve" and host.theirs.is_empty(), "ignore early packets")
	host.phase = "syncing"
	var stale := hello.duplicate()
	stale[2] -= 1
	var mismatched := Relay.new()
	mismatched.phase = "syncing"
	mismatched._binary(stale)
	expect(mismatched.phase == "" and "Version mismatch" in mismatched.reason, "explain incompatible releases")
	host._binary(hello)
	expect(host.phase == "riding" and host.theirs == kit, "peer profile after approval")

	var guest := Relay.new()
	guest.phase = "connecting"
	guest._notice("WAIT 0037")
	expect(guest.phase == "starting" and guest.address == host.address, "same match number")
	guest._notice("READY")
	var start = PackedByteArray([83, 67, spec.FriendLinkVersion, spec.FriendLinkStart]) + host.world + kit + guest.revisions()
	guest._binary(start)
	expect(guest.phase == "riding" and guest.world == host.world, "guest loads host world")
	guest._binary(PackedByteArray([83, 67, spec.FriendLinkVersion, spec.FriendLinkLeave]))
	expect(guest.phase == "", "remote exit closes ride")
	print("Relay link: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
