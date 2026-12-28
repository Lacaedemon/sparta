class_name LineOfFoes
## The enemy's line as an officer sent round its end sees it (RoundTheFlank, WingsSent): who stands in it,
## which unit is the last of it to one hand, and how far it reaches; and
## which way his own side fronts it.


## The foes of `team` among `all_units` who make up the line: those on their feet beyond `from` along `ahead`,
## the line he set out from, so that nobody who has come past it is taken for the end. Archers, who go out
## before a line and back behind it, count only where there is nobody else, and so do men who have come past.
static func of(all_units: Array, team: int, ahead: Vector2, from: float) -> Array:
	var foes: Array = standing(all_units).filter(func(e: Unit) -> bool: return e.team != team)
	for picked: Callable in [func(e: Unit) -> bool: return not e.is_ranged,
			func(e: Unit) -> bool: return e.position.dot(ahead) > from]:
		var some: Array = foes.filter(picked)
		foes = foes if some.is_empty() else some
	return foes


static func standing(units: Array) -> Array:
	return units.filter(func(u: Unit) -> bool: return u.state != Unit.State.DEAD and u.state != Unit.State.ROUTING)


## How far it is from `at` to the edge of `field` going toward `way`; 0 from outside it.
static func room(at: Vector2, way: Vector2, field: Rect2) -> float:
	var far: float = INF
	for axis in 2:
		if not is_zero_approx(way[axis]):
			far = minf(far, ((field.end if way[axis] > 0.0 else field.position)[axis] - at[axis]) / way[axis])
	return maxf(0.0, far)


## How far out toward `out` the middle of `u`'s block may stand and be whole in the field, all the way it has
## still to go: from where it is, or from `near` along `ahead` if that is further on, until level with `end`.
static func furthest_out(u: Unit, end: Unit, out: Vector2, ahead: Vector2, near: float, field: Rect2) -> float:
	var to_go: float = minf(0.0, maxf(near, u.position.dot(ahead)) - end.position.dot(ahead))
	return end.position.dot(out) + minf(room(end.position, out, field),
			room(end.position + ahead * to_go, out, field)) - u.tier_half_extents().x


## The unit of `line` that reaches furthest toward `way`.
static func end_of(line: Array, way: Vector2) -> Unit:
	var end: Unit = null
	for u: Unit in line:
		if end == null or reach([u], way) > reach([end], way):
			end = u
	return end


## How far toward `way` the outermost edge of any of `units` lies.
static func reach(units: Array, way: Vector2) -> float:
	var furthest: float = -INF
	for u: Unit in units:
		furthest = maxf(furthest, u.position.dot(way) + half_along(u, way))
	return furthest


## Half the ground `u`'s block covers along `way`.
static func half_along(u: Unit, way: Vector2) -> float:
	var half: Vector2 = u.tier_half_extents()
	return half.x * absf(u.facing.orthogonal().dot(way)) + half.y * absf(u.facing.dot(way))


## The way the line fronts, by the men in it, so long as that is toward the foe (`to_foe`).
static func front_of(active: Array, to_foe: Vector2) -> Vector2:
	var faced := Vector2.ZERO
	for u: Unit in active:
		faced += u.facing
	return faced.normalized() if to_foe != Vector2.ZERO and absf(faced.angle_to(to_foe)) < PI * 0.25 else to_foe
