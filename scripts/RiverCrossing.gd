class_name RiverCrossing
extends RefCounted
## Where rivers stop a battle's men: water deeper than a man on foot can wade, or than a horse
## can, is closed to him (PathField), and he routes to a ford. Horsemen get a field of their
## own (PathField.active_mounted) only when some water stops one and not the other.


## Close `rivers`' deep water in the live PathField, to the depths the named `limit` of
## data/wading.json gives ("" for its default). `terrain` and `field` are the battle's own.
static func lay(rivers: Array[River], terrain: Array, field: Rect2, limit: String) -> void:
	PathField.active_mounted = null
	var table: Dictionary = WadingTable.shipped()
	var depths: Dictionary = table["limits"][limit if limit != "" else table["default_limit"]]
	var on_foot: Array[Rect2] = []
	var mounted: Array[Rect2] = []
	for river in rivers:
		on_foot.append_array(river.too_deep(depths["foot"]))
		mounted.append_array(river.too_deep(depths["mounted"]))
	if mounted != on_foot:
		PathField.active_mounted = PathField.new(field)
		for patch in terrain:
			if patch.get("kind", "block") == "slow":
				PathField.active_mounted.set_speed_rect(patch["rect"], float(patch["speed"]))
			else:
				PathField.active_mounted.block_rect(patch["rect"])
		for rect in mounted:
			PathField.active_mounted.block_rect(rect, false)
	for rect in on_foot:
		PathField.active.block_rect(rect, false)
