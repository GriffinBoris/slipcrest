extends RefCounted
# Use only in headless fixtures after their last game scene has been freed.
# Let Godot flush deferred releases before the managed wrappers disappear.
# Children held by those wrappers become collectible on the second pass.
static func drain(tree: SceneTree) -> void:
	var managed = preload("res://tests/ManagedMetrics.cs").new()
	for pass_index in 2:
		await tree.process_frame
		managed.DrainFinalizers()
	await tree.process_frame
