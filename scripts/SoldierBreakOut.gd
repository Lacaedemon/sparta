class_name SoldierBreakOut
extends RefCounted
## What a routed man cornered by enemy bodies (SoldierCornered) does, a named variant
## (Unit.cornered). No source consulted (Xenophon, Polybius, Arrian) says whether a horseman caught
## inside enemy ranks cuts his way through or stands, so both are the sim's inference. STAND, the
## default: he stands where he is, faces the foe nearest him and strikes at whoever is in his reach
## until a way opens. CUT: he forces his way out where the foes round him stand thinnest, the
## opening nearest the way he wants to run, and strikes only the foe in his way.

enum Mode { CUT, STAND }

## How many ways round him a cornered man weighs, evenly spaced.
const WAYS: int = 16
## The count a way shut by rock takes: more foes than any way can hold, so no way through.
const ROCK: int = 1 << 30


## The way man `i` of `unit` forces out, from the foes he sees within twice his reach: of WAYS
## directions round him, the one with the fewest foe bodies in its sector (a half-width of half a
## way apart either side), and among those the nearest to `own`, the way he wants to run. A way
## shut within his reach by `grown` (impassable rects grown by a body radius) counts as no way at
## all, as rock shuts a way for SoldierCornered. With every way shut by rock there is no way out:
## ZERO, and he stands as STAND does.
static func way_out(unit: Unit, i: int, own: Vector2, grown: Array[Rect2]) -> Vector2:
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var look: float = 2.0 * unit.soldier_reach()
	var cos_half: float = cos(PI / float(WAYS))
	var counts := PackedInt32Array()
	counts.resize(WAYS)
	for k in range(WAYS):
		if GrownRock.rock_between(pos,
				pos + Vector2.RIGHT.rotated(TAU * k / WAYS) * unit.soldier_reach(), grown):
			counts[k] = ROCK
	for foe in SoldierCornered.foes_near(unit, pos, look):
		for p in foe.seen_bodies():
			var to: Vector2 = p - pos
			var d: float = to.length()
			if d > look or d <= 0.0 or GrownRock.rock_between(pos, p, grown):
				continue
			for k in range(WAYS):
				if to.dot(Vector2.RIGHT.rotated(TAU * k / WAYS)) >= cos_half * d:
					counts[k] += 1
	var best: int = 0
	var open: bool = counts[0] < ROCK
	for k in range(1, WAYS):
		open = open or counts[k] < ROCK
		var better: bool = counts[k] < counts[best] or (counts[k] == counts[best] \
				and Vector2.RIGHT.rotated(TAU * k / WAYS).dot(own) \
				> Vector2.RIGHT.rotated(TAU * best / WAYS).dot(own))
		if better:
			best = k
	return Vector2.RIGHT.rotated(TAU * best / WAYS) if open else Vector2.ZERO


## Whether man `i` of `unit`, running along `way` (ZERO: standing), has a foe to strike: within
## his reach with no rock (`grown`) between them, and, while he forces his way out, in his way
## (within SoldierCornered's sector of it).
static func has_foe_to_strike(unit: Unit, i: int, way: Vector2, grown: Array[Rect2]) -> bool:
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var reach: float = unit.soldier_reach()
	var cos_half: float = cos(SoldierCornered.SECTOR_HALF_ANGLE)
	for foe in SoldierCornered.foes_near(unit, pos, reach):
		for p in foe.seen_bodies():
			var to: Vector2 = p - pos
			var d: float = to.length()
			if d <= reach and d > 0.0 and (way == Vector2.ZERO or to.dot(way) >= cos_half * d) \
					and not GrownRock.rock_between(pos, p, grown):
				return true
	return false


## Whether man `i` of routed `unit`, running along `way` (ZERO: standing), fights: he stands
## cornered, or under CUT, cornered when he last looked round (Unit._sim_is_cornered), forces his
## way out with a foe in his way to strike (has_foe_to_strike; `grown` as there). Those who fight
## strike (fight) and are fought (SoldierTouch, SoldierFightingMen.remember_routed).
static func fights(unit: Unit, i: int, way: Vector2, grown: Array[Rect2]) -> bool:
	return way == Vector2.ZERO or (unit.cornered == Mode.CUT and i < unit._sim_is_cornered.size()
			and unit._sim_is_cornered[i] != 0 and has_foe_to_strike(unit, i, way, grown))


## The routed men of `unit` who fight (fights) strike, as a fighting rank does: a man standing at
## the foes within his reach, a man forcing his way out under CUT at a foe in his way only
## (SoldierMelee.resolve_men's sector), each once his own arm is free (SoldierBlowReady). Whether any
## struck.
static func fight(unit: Unit) -> bool:
	var men := PackedInt32Array()
	var ways := PackedVector2Array()
	var grown: Array[Rect2] = GrownRock.grown_rock(unit)
	for i in range(mini(unit._sim_flight_dir.size(), unit._sim_soldier_pos.size())):
		var way: Vector2 = unit._sim_flight_dir[i]
		if SoldierBlowReady.ready(unit, i) and fights(unit, i, way, grown):
			men.push_back(i)
			ways.push_back(way)
	if men.is_empty():
		return false
	var defenders: Array[Unit] = []
	for i in men:
		for foe in SoldierCornered.foes_near(unit, unit._sim_soldier_pos[i], unit.soldier_reach()):
			if not defenders.has(foe):
				defenders.append(foe)
	return SoldierMelee.resolve_men(unit, men, defenders, ways, SoldierCornered.SECTOR_HALF_ANGLE)
