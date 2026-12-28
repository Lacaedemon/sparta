class_name FoeComeRound
## Which foe has come round a unit's friends: the events an officer in reserve can be told to watch for
## (StandingInstructions). Beside and behind are judged from `front`, the way the army's front lay as he
## was told, whichever way a friend has since turned.

const FRIENDS_SURROUNDED := "friends_surrounded"       # one is fighting a friend from beside or behind
const HORSE_ROUND_THE_WING := "horse_round_the_wing"   # enemy horse are round the end of the line
const EVENTS := [FRIENDS_SURROUNDED, HORSE_ROUND_THE_WING]


## The foe nearest `u` of those among `standing` that bring about `event`; null when none does. `line` is
## the part of his army that is not in reserve. `sees` tells whether a unit has another in its own sight.
static func nearest(u: Unit, event: String, standing: Array, line: Array, front: Vector2,
		sees: Callable) -> Unit:
	var foes: Array = []
	if event == FRIENDS_SURROUNDED:
		for friend: Unit in standing:
			if friend != u and friend.team == u.team:
				foes.append(UnitLeader._flank_threat(friend, standing, Vector2.ZERO, front))
		foes = foes.filter(func(foe: Unit) -> bool: return foe != null)
	else:
		foes = standing.filter(func(o: Unit) -> bool:
			return o.team != u.team and o.is_cavalry and _is_round(o, line, front, sees))
	return _nearest_to(u, foes)


## Whether `foe` has got round the end of `line`: the unit of it nearest him has him in sight, and has
## him beside or behind it, not before it.
static func _is_round(foe: Unit, line: Array, front: Vector2, sees: Callable) -> bool:
	var end: Unit = _nearest_to(foe, line)
	return end != null and sees.call(end, foe) \
			and front.dot(end.position.direction_to(foe.position)) < UnitLeader.FLANK_DOT_THRESHOLD


static func _nearest_to(u: Unit, others: Array) -> Unit:
	var best: Unit = null
	for o: Unit in others:
		if best == null or u.position.distance_squared_to(o.position) \
				< u.position.distance_squared_to(best.position):
			best = o
	return best
