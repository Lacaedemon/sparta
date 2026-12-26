class_name GoesIn
extends RefCounted
## A file whose leader has no foe before him, while one stands near at hand beside the fight, goes in
## on him. The Roman soldier is "equally in condition whether he has to fight together with the whole
## army or with a part of it or in maniples or singly" (Polybius 18.32.11), and each has room of his
## own to use his arms in (18.30.6-8). The phalanx soldier can be of service "neither in detachments
## nor singly" (18.32.9): a unit of such men (Unit.fights_singly false) keeps its line, and those with
## no foe before them wait in their places.
## The leader makes up his mind from where he and the foe stand, and the men of his file follow the
## man ahead. He goes back to his place in the front once no foe is near it.


## Whether the men of `unit` may leave their line to go in on a foe near them this tick: men who fight
## singly, in a fight, on foot, in a line no closer than its usual order, and under no order to stand
## or to give ground.
static func may(unit: Unit) -> bool:
	return unit.fights_singly and unit.state == Unit.State.FIGHTING and not unit.is_cavalry \
			and unit.go_in_within > 0.0 \
			and unit.formation_mode in [Unit.FORMATION_NORMAL, Unit.FORMATION_LOOSE] \
			and not unit.order_mode in [Unit.ORDER_HOLD, Unit.ORDER_BRACE, Unit.ORDER_GIVE_GROUND] \
			and not unit.is_maneuver_turning() and not GivingGround.under_way(unit)


## Set in `targets` where each man of `unit` who goes in heads for, and return which do (one byte a
## man, empty when none does): a file leader for his foe, to stand `Unit.go_in_stand_frac` of his own
## reach off him, and each man behind him for his rank's distance behind the man ahead.
static func step(unit: Unit, targets: PackedVector2Array, files: int) -> PackedByteArray:
	var going := PackedByteArray()
	if unit._foes_beside.is_empty():
		return going
	var n: int = targets.size()
	going.resize(n)
	var beside: Array[PackedInt32Array] = SoldierFileNeighbours.compute(unit, n, files)
	var stand: float = unit.soldier_reach() * unit.go_in_stand_frac
	var pitch: float = unit.rank_pitch_wu()
	for i in range(n):
		if beside[0][i] >= 0:
			continue
		var foe: Vector2 = _his_foe(unit, unit._sim_soldier_pos[i], targets[i])
		if foe == Vector2.INF:
			continue
		targets[i] = foe + (unit._sim_soldier_pos[i] - foe).limit_length(stand)
		going[i] = 1
		var ahead: int = i
		var next: int = beside[1][i]
		while next >= 0 and going[next] == 0:
			var from: Vector2 = unit._sim_soldier_pos[ahead]
			targets[next] = from + (unit._sim_soldier_pos[next] - from).limit_length(pitch)
			going[next] = 1
			ahead = next
			next = beside[1][next]
	return going if going.has(1) else PackedByteArray()


## The foe a file leader at `at` goes in on: the nearest to him of those before the front and within
## `Unit.go_in_within` of his `place`. None (INF) when one of them and he are in reach of each other
## there: he is in the fight already.
static func _his_foe(unit: Unit, at: Vector2, place: Vector2) -> Vector2:
	var best := Vector2.INF
	for man in unit._foes_beside:
		var f := Vector2(man.x, man.y)
		var place_sq: float = place.distance_squared_to(f)
		if place_sq <= man.z * man.z:
			return Vector2.INF
		if place_sq <= unit.go_in_within ** 2 and (f - place).dot(unit.facing) > 0.0 \
				and at.distance_squared_to(f) < at.distance_squared_to(best):
			best = f
	return best


## Note on each unit of `units` that may go in (Unit._foes_beside) the living men of its formed foes who
## stand near enough to its own men to be gone in on, as they all stand before any man steps this tick.
static func look(units: Array) -> void:
	for unit: Unit in units:
		unit._foes_beside = PackedVector3Array()
		if not may(unit) or unit._sim_soldier_pos.is_empty():
			continue
		var box: Rect2 = _box(unit).grow(unit.go_in_within)
		for foe: Unit in units:
			if foe.team == unit.team or foe._sim_soldier_pos.is_empty() \
					or foe.state != Unit.State.FIGHTING or not box.intersects(_box(foe)):
				continue
			var reach: float = maxf(unit.soldier_reach(), foe.soldier_reach())
			for j in range(foe._sim_soldier_pos.size()):
				var at: Vector2 = foe._sim_soldier_pos[j]
				if foe._sim_soldier_hp[j] > 0.0 and box.has_point(at):
					unit._foes_beside.push_back(Vector3(at.x, at.y, reach))


## The box round the men of `unit`.
static func _box(unit: Unit) -> Rect2:
	var box := Rect2(unit._sim_soldier_pos[0], Vector2.ZERO)
	for p in unit._sim_soldier_pos:
		box = box.expand(p)
	return box
