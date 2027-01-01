class_name ColdWater
extends RefCounted
## What a cold river does to the men who wade it (data/cold_water.json; docs/terrain-design.md, "The cold"). Each
## man's muscles cool toward the water's temperature, faster the more of him is under it, and warm again slowly once
## he is out. What he has lost, in degrees, is Unit._sim_soldier_cold; the colder he is the weaker he strikes and the
## worse he wards a blow off. A map whose rivers name no temperature chills nobody, and every answer there is 1.0.


## The share of a man's skin under water `depth` deep (world units), on foot or `mounted`.
static func share_under(mounted: bool, depth: float) -> float:
	var body: Dictionary = ColdTable.shipped()["bodies"]["mounted" if mounted else "foot"]
	var depths: PackedFloat64Array = body["depths"]
	var shares: PackedFloat64Array = body["shares"]
	for i in range(1, depths.size()):
		if depth < depths[i]:
			return lerpf(shares[i - 1], shares[i], maxf(0.0, depth - depths[i - 1]) / (depths[i] - depths[i - 1]))
	return shares[shares.size() - 1]


## The degrees a man who has lost `lost` of them has lost `seconds` later, with the share `under` of his skin in
## water `colder` degrees below warm muscle: that part of him cools toward the water, the rest warms again.
static func after(lost: float, under: float, colder: float, seconds: float) -> float:
	var table: Dictionary = ColdTable.shipped()
	var cools: float = under / float(table["cools_s"])
	var rate: float = cools + (1.0 - under) / float(table["warms_s"])
	var settles: float = cools * colder / rate
	return settles + (lost - settles) * exp(-rate * seconds)


## The share of his strength a man who has lost `lost` degrees still has.
static func strength(lost: float) -> float:
	return maxf(0.0, 1.0 - float(ColdTable.shipped()["loss_per_c"]) * lost)


## The same for man `i` of `unit`.
static func strength_of(unit: Unit, i: int) -> float:
	return strength(unit._sim_soldier_cold[i]) if i < unit._sim_soldier_cold.size() else 1.0


## Cool and warm the `n` men of `unit` for `delta` seconds, each by the water at his own feet.
static func step(unit: Unit, n: int, delta: float) -> void:
	var field: GroundField = GroundField.active
	var cold: bool = field != null and field.has_cold_river()
	if unit._sim_soldier_cold.is_empty():
		if not cold and unit.far_cold == 0.0:
			return
		unit._sim_soldier_cold.resize(n)   # its men have just stepped out, as cold as the unit was as a whole
		unit._sim_soldier_cold.fill(unit.far_cold)
	unit._sim_soldier_cold.resize(n)   # a man who joins them comes warm
	var mounted: bool = _rides(unit)
	for i in range(n):
		var water: Vector2 = field.river_cold_at(unit._sim_soldier_pos[i]) if cold else Vector2.ZERO
		if water != Vector2.ZERO or unit._sim_soldier_cold[i] > 0.0:
			unit._sim_soldier_cold[i] = after(unit._sim_soldier_cold[i], share_under(mounted, water.x), water.y, delta)


## The same for a unit so far from any foe that its men are not simulated: its middle answers for all of them.
static func step_far(unit: Unit, delta: float) -> void:
	var field: GroundField = GroundField.active
	var water: Vector2 = field.river_cold_at(unit.position) if field != null else Vector2.ZERO
	if water != Vector2.ZERO or unit.far_cold > 0.0:
		unit.far_cold = after(unit.far_cold, share_under(_rides(unit), water.x), water.y, delta)


## The degrees the men of `unit` have lost, on the mean. Before they step out, what they will step out with.
static func mean(unit: Unit) -> float:
	if unit._sim_soldier_cold.is_empty():
		return unit.far_cold
	return UnitStats.mean_sd_living(unit._sim_soldier_cold, unit._sim_soldier_hp).x


## Put `unit` on the field as if its men had come through a river before the battle. `waded` says how: `water_c`,
## `depth_m` and `minutes` in it, then `minutes_since` (0 when left out) on dry land.
static func has_waded(unit: Unit, waded: Dictionary) -> void:
	var colder: float = maxf(0.0, float(ColdTable.shipped()["warm_c"]) - float(waded["water_c"]))
	var under: float = share_under(_rides(unit), ColdTable.WorldScaleRef.m_to_wu(float(waded["depth_m"])))
	var lost: float = after(0.0, under, colder, float(waded["minutes"]) * ColdTable.SECONDS_PER_MINUTE)
	unit.far_cold = after(lost, 0.0, 0.0, float(waded.get("minutes_since", 0.0)) * ColdTable.SECONDS_PER_MINUTE)
	unit._sim_soldier_cold.clear()


static func _rides(unit: Unit) -> bool:
	var mount: Mount = LoadoutRegistry.mount(unit.mount_type_id)
	return mount != null and mount.mass_kg > 0.0
