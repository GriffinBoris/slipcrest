extends RefCounted
# Call only after a headless suite has released its scenes and simulation fixtures.
# Let Godot flush deferred releases before the managed wrappers disappear.
# Children held by those wrappers become collectible on the second pass.
static func drain(tree: SceneTree) -> void:
	var managed = preload("res://tests/ManagedMetrics.cs").new()
	for pass_index in 2:
		await tree.process_frame
		managed.DrainFinalizers()
	await tree.process_frame


# The caller returns immediately and releases its local references. Suspending
# the test itself here would keep its last vehicle and terrain alive.
static func finish(tree: SceneTree, status: int) -> void:
	await drain(tree)
	tree.quit(status)
