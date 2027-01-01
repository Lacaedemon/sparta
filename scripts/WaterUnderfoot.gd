class_name WaterUnderfoot
extends RefCounted
## What the live battle's rivers and rises do to the men on them, each reading the water and the slope
## at his own feet (GroundField, Wading). Every answer is exactly 1.0 on a map with neither.


## `unit`'s men as wading bodies (Wading.body), or {} on a map with no river and no rise: the horse, when
## there is one, carries the rider and his armour; a man on foot carries his own armour. A
## caller with many men to ask for asks once and hands the answer to the lookups below for each.
static func wader(unit: Unit) -> Dictionary:
	if GroundField.active == null or GroundField.active.is_plain():
		return {}
	var man: float = unit.combat_profile()["body_mass_kg"]
	var armour: Armor = LoadoutRegistry.armor(unit.armor_type_id)
	var worn: float = armour.weight_kg if armour != null else 0.0
	var mount: Mount = LoadoutRegistry.mount(unit.mount_type_id)
	if mount != null and mount.mass_kg > 0.0:
		return Wading.body(true, mount.mass_kg, man + worn)
	return Wading.body(false, man, worn)


## The body of a man of `man_kg` alone with an order to carry (OrderBearer), a runner `on_foot` or on the horse
## `mount`, or {}.
static func messenger(on_foot: bool, man_kg: float = 75.0, mount: int = LoadoutRegistry.MOUNT_WARHORSE) -> Dictionary:
	if GroundField.active == null or GroundField.active.is_plain():
		return {}
	return Wading.body(false, man_kg, 0.0) if on_foot else Wading.body(true, LoadoutRegistry.mount(mount).mass_kg, man_kg)


## The share of `pace` a man at `pos` makes going along `dir` (a unit vector).
static func pace_at(who: Dictionary, pos: Vector2, dir: Vector2, pace: float) -> float:
	if who.is_empty():
		return 1.0
	var field: GroundField = GroundField.active
	return Wading.pace_share(who, field.river_depth_at(pos), field.slope_at(pos).dot(dir), pace, _stream(pos, dir))


## The current at `pos` as a man going along `dir` meets it: x along his way, y across it.
static func _stream(pos: Vector2, dir: Vector2) -> Vector2:
	var runs: Vector2 = GroundField.active.river_current_at(pos)
	return Vector2(runs.dot(dir), runs.dot(dir.orthogonal()))


## The share a man at `pos` going at `vel` makes of the pace the same effort would give him on dry level ground.
static func effort_share(who: Dictionary, pos: Vector2, vel: Vector2) -> float:
	var speed: float = vel.length()
	if who.is_empty() or speed <= 0.0:
		return 1.0
	var field: GroundField = GroundField.active
	return speed / Wading.dry_pace(who, field.river_depth_at(pos), field.slope_at(pos).dot(vel / speed), speed,
			_stream(pos, vel / speed))


## The share of `pace` a block on the march makes along `dir`: the water and the slope where the man who leads it
## stands, or at the block's middle, slow it (`at`). The others wade each at his own pace behind him (SoldierBodies).
static func lead_pace(unit: Unit, at: Vector2, dir: Vector2, pace: float) -> float:
	return pace_at(wader(unit), at, dir, pace) if pace > 0.0 else 1.0


## The share of `pace` a block in a fight makes along `dir`, pressing on or giving ground: men packed in their ranks
## go no faster than the one among them the water or the bank slows most. With no men out, its middle answers.
static func block_pace(unit: Unit, dir: Vector2, pace: float) -> float:
	var who: Dictionary = wader(unit)
	if who.is_empty() or pace <= 0.0:
		return 1.0
	var slowest: float = pace_at(who, unit.position, dir, pace) if unit._sim_soldier_pos.is_empty() else 1.0
	for pos in unit._sim_soldier_pos:
		slowest = minf(slowest, pace_at(who, pos, dir, pace))
	return slowest


## How many of `positions` lie in a river, or on its banks.
static func wading(positions: PackedVector2Array) -> int:
	var field: GroundField = GroundField.active
	if field == null or field.rivers.is_empty():
		return 0
	return Array(positions).filter(func(p: Vector2) -> bool:
			return field.rivers.any(func(river: River) -> bool:
					return river.depth_at(p) > 0.0 or river.slope_at(p) != Vector2.ZERO)).size()


## The grip the water leaves the feet of a man at `pos`: the share of his weight still on them, less what it takes
## to stand against the current.
static func grip_at(who: Dictionary, pos: Vector2) -> float:
	return 1.0 if who.is_empty() else Wading.footing(who, GroundField.active.river_depth_at(pos),
			GroundField.active.river_current_at(pos).length())


## The same for a single man of `unit` at `pos`: what his body weighs is worked out only if he stands in water.
static func grip_of(unit: Unit, pos: Vector2) -> float:
	if GroundField.active == null or GroundField.active.river_depth_at(pos) <= 0.0:
		return 1.0
	return grip_at(wader(unit), pos)
