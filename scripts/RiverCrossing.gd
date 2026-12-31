class_name RiverCrossing
extends RefCounted
## Where rivers stop a battle's men: water deeper than a man on foot can wade, or than a horse can, or that runs too
## fast for him to keep his feet in it, is closed to him (PathField), and he routes to a ford (FordPassage). Horsemen get a field of their own (PathField.active_mounted)
## only when some water stops one and not the other. A block with no ford it could pass halts on its own bank: its
## officer sees none as he gives the order, or its men stop as the first of them reaches the depth he can wade to.

const MAN_KG := 75.0   # the man whose footing sets how fast a stream may run, without armour


## Close `rivers`' deep water in the live PathField, to the depths the named `limit` of
## data/wading.json gives ("" for its default), and to where a man without armour, or his horse under him, would
## be carried off his feet. `terrain` and `field` are the battle's own.
static func lay(rivers: Array[River], terrain: Array, field: Rect2, limit: String) -> void:
	PathField.active_mounted = null
	var table: Dictionary = WadingTable.shipped()
	var depths: Dictionary = table["limits"][limit if limit != "" else table["default_limit"]]
	var man: Dictionary = Wading.body(false, MAN_KG, 0.0)
	var horse: Dictionary = Wading.body(true, LoadoutRegistry.mount(LoadoutRegistry.MOUNT_WARHORSE).mass_kg, MAN_KG)
	var on_foot: Array[Rect2] = []
	var mounted: Array[Rect2] = []
	var fords: Array[Dictionary] = []
	var horse_fords: Array[Dictionary] = []
	for river in rivers:
		on_foot.append_array(river.too_deep(depths["foot"], man))
		mounted.append_array(river.too_deep(depths["mounted"], horse))
		fords.append_array(river.crossings(depths["foot"], man))
		horse_fords.append_array(river.crossings(depths["mounted"], horse))
	if mounted != on_foot:
		PathField.active_mounted = PathField.new(field)
		for patch in terrain:
			if patch.get("kind", "block") == "slow":
				PathField.active_mounted.set_speed_rect(patch["rect"], GroundTypes.pace_on(patch))
			else:
				PathField.active_mounted.block_rect(patch["rect"])
		for rect in mounted:
			PathField.active_mounted.block_rect(rect, false)
		PathField.active_mounted.crossings = horse_fords
	for rect in on_foot:
		PathField.active.block_rect(rect, false)
	PathField.active.crossings = fords


## Where `unit` halts on its march to `dest`: `dest` where it could pass on some front, else the last
## point on the straight way at which its footprint (`axis`, `half`, as OrderFootprint.clamp_destination
## takes them) is clear of the water, probing every `stride`.
static func halt_short(unit: Unit, dest: Vector2, axis: Vector2, half: Vector2, stride: float) -> Vector2:
	var deep: Array[Rect2] = FordPassage.water(unit)
	if not FordPassage.bars(unit, dest) or not deep.any(func(r: Rect2) -> bool: return r.has_point(dest)) \
			and _passes(unit, dest):
		return dest
	var held := PathField.new(Rect2())
	for r in deep:
		held.block_rect(r)
	var on: Vector2 = unit.position.direction_to(dest)
	var gone: float = stride
	while gone < unit.position.distance_to(dest) and not held.footprint_blocked(unit.position + on * gone, axis, half):
		gone += stride
	return unit.position + on * (gone - stride)


## Whether some way leads `unit` to `dest`, on its own front or the narrowest it could fall back to.
static func _passes(unit: Unit, dest: Vector2) -> bool:
	var files := PackedInt32Array([unit.formation_files(unit.soldiers)])
	while unit._effective_file_major_reform() and files[-1] > 1 \
			and FilesFallBack.middle(files[-1]) >= maxi(1, unit.least_gap_files):
		files.append(FilesFallBack.middle(files[-1]))
	return Array(files).any(func(n: int) -> bool:
			return not (WaysPast.lay(unit, [] as Array[Unit], n)[0] as RouteRoundBoxes).find(unit.position, dest).is_empty())


## Whether the next step of a body's radius along `dir` would take a man of `unit` into the deep.
static func at_the_brink(unit: Unit, dir: Vector2) -> bool:
	var reach: float = unit.soldier_body_radius()
	var deep: Array[Rect2] = []
	deep.assign(FordPassage.water(unit).map(func(r: Rect2) -> Rect2: return r.grow(reach)))
	return Array(unit._sim_soldier_pos).any(func(p: Vector2) -> bool: return PathField.inside_any_rect(p + dir * reach, deep))


## Whether `unit`, on its march to `mark`, stands at the water's edge with no way on, or gives ground before a foe
## (Unit._fighting_withdrawal_step) and has come back to it.
static func at_bay(unit: Unit, mark: Vector2) -> bool:
	if not FordPassage.bars(unit, mark) or not at_the_brink(unit, unit.position.direction_to(mark)):
		return false
	return unit._kept_way.get("points", [mark]).is_empty() or unit._withdrawal_peeling or unit._fighting_withdrawal_eligible() \
			or unit.marches_on_guide() and GuideWay.ways(unit).find(GuideWay.middle(unit), mark).is_empty()


## Whether its march is over there: neither a fight, ranks still turning square, nor its turn to come keeps it from
## the drill a ford wants.
static func ends_march(unit: Unit, mark: Vector2) -> bool:
	return not unit._in_enemy_contact and not unit.is_engaged() and at_bay(unit, mark) \
			and cos(unit.grid_fold() - FordPassage.fold(unit)) > cos(PI * 0.25) and FordTurn.waits_for(unit, mark) == null
