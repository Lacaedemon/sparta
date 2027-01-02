class_name HoldsTheBank
## How an army that defends holds the bank of a river between it and the foe. Its officers stand behind the
## fords, clear of the water, and go for the foe as his first men come out of it, while the rest of them still
## wade. So Caesar's men waited with a marsh between them and the Belgae, "ready in arms to attack them while
## disordered, if the first attempt to pass should be made by them" (Gallic War 2.9, McDevitte and Bohn). An
## officer to whose own ford nobody is coming goes to help at another. Nobody goes into the water after a foe who
## turns back. Pure functions.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
## How far behind the water's edge a front rank stands. Our choice: a few strides, to be on the foe before
## many of his men are out.
const STAND_BACK: float = 4.0 * WorldScaleRef.WU_PER_M
## The room between two blocks side by side behind a ford.
const BESIDE: float = 2.0 * WorldScaleRef.WU_PER_M
## A foe is coming out once as many of his men as make one rank are this near the edge of our bank, or past it.
## Our choice: so far that those who meet them stand on dry ground themselves.
const NEAR_THE_EDGE: float = 0.5 * WorldScaleRef.WU_PER_M


## The river of `rivers` with fords beside which the middle of `ours` stands, and which the middle of `foes` is
## not over yet: {river, back (the way from it to our side), edge (how far along that our bank begins)}, or {}.
static func between(ours: Array, foes: Array, rivers: Array[River]) -> Dictionary:
	if ours.is_empty() or foes.is_empty():
		return {}
	for river in rivers:
		var back := Vector2.ZERO
		back[1 - river.flow] = signf((_middle(ours) - river.rect.get_center())[1 - river.flow])
		var edge: float = maxf(river.rect.position.dot(back), river.rect.end.dot(back))
		if not river.fords.is_empty() and _middle(ours).dot(back) >= edge and _middle(foes).dot(back) < edge:
			return {"river": river, "back": back, "edge": edge}
	return {}


## {uid: directive} for `units`, who hold the bank against those of `known` who are their foes: to strike one who is
## coming out of the water, or to stand behind a ford. {} where no river of `rivers` lies between them.
static func directives(units: Array, known: Array, rivers: Array[River], stand_back: float = STAND_BACK,
		beside: float = BESIDE, edge_reach: float = NEAR_THE_EDGE) -> Dictionary:
	var ours: Array = LineOfFoes.standing(units)
	var foes: Array = LineOfFoes.standing(known).filter(
			func(e: Unit) -> bool: return not ours.is_empty() and e.team != ours[0].team)
	var bank: Dictionary = between(ours, foes, rivers)
	if bank.is_empty():
		return {}
	var river: River = bank["river"]
	var is_out := func(e: Unit) -> bool: return _first_rank(e, bank["back"]) >= bank["edge"] - edge_reach
	var out: Dictionary = _places(ours, river, bank["back"], bank["edge"] + stand_back, beside)
	for u: Unit in ours:
		var mine: Array = foes.filter(func(e: Unit) -> bool: return _ford_of(e, river) == out[u.uid]["ford"])
		var strike: Array = (foes if mine.is_empty() else mine).filter(is_out)
		if not strike.is_empty():
			var off: Array = strike.map(func(e: Unit) -> float: return u.position.distance_squared_to(e.position))
			out[u.uid] = {"type": StandingInstructions.DIRECTIVE_STRIKE, "foe_uid": strike[off.find(off.min())].uid}
	return out


## To stand with its front rank `front` out along `back`, for each of `units`: {uid: directive}, with the `ford` it
## stands behind. They share the fords evenly, in the order they stand along the river, side by side.
static func _places(units: Array, river: River, back: Vector2, front: float, beside: float) -> Dictionary:
	var along: Vector2 = back.orthogonal().abs()
	var row: Array = units.duplicate()
	row.sort_custom(func(a: Unit, b: Unit) -> bool: return a.position.dot(along) < b.position.dot(along))
	var out: Dictionary = {}
	for f in range(river.fords.size()):
		var here: Array = row.slice(ceili(float(f) * row.size() / river.fords.size()),
				ceili(float(f + 1) * row.size() / river.fords.size()))
		var wide: float = here.reduce(func(sum: float, u: Unit) -> float:
			return sum + 2.0 * u.tier_half_extents().x + beside, -beside)
		var at: float = (river.fords[f]["from"] + river.fords[f]["to"] - wide) * 0.5
		for u: Unit in here:
			var half: Vector2 = u.tier_half_extents()
			var place: Vector2 = along * (at + half.x) + back * (front + half.y)
			out[u.uid] = {"type": Subcommander.DIRECTIVE_HOLD_LINE, "x": place.x, "y": place.y, "ford": f,
					"break_off": true, "mode": Unit.ORDER_HOLD, "face": (-back).angle()}
			at += 2.0 * half.x + beside
	return out


static func _middle(units: Array) -> Vector2:
	return units.reduce(func(sum: Vector2, u: Unit) -> Vector2: return sum + u.position, Vector2.ZERO) / units.size()


## How far toward `way` the men of `unit` have come who would fill its first rank, or its front without men to read.
static func _first_rank(unit: Unit, way: Vector2) -> float:
	var on: Array = Array(unit._sim_soldier_pos).map(func(p: Vector2) -> float: return p.dot(way))
	on.sort()
	return LineOfFoes.reach([unit], way) if on.is_empty() else on[maxi(0, on.size() - unit.formation_files(on.size()))]


## Which of `river`'s fords is nearest `unit`.
static func _ford_of(unit: Unit, river: River) -> int:
	var at: float = unit.position[river.flow]
	var off: Array = river.fords.map(func(f: Dictionary) -> float: return maxf(0.0, maxf(f["from"] - at, at - f["to"])))
	return off.find(off.min())
