class_name FoeComeRound
## Which foe has come round a unit's friends: the events an officer in reserve can be told to watch for
## (StandingInstructions). `front` is the way he himself faced behind the line as he was told, which is
## taken for the way the army's front lies, whichever way a friend has since turned to meet a foe.
##
## "Surrounded" can be read two ways, and each is an event of its own:
##   FRIENDS_SURROUNDED      a friend is pressed from two sides at once, one of them his flank or rear.
##   FRIENDS_TAKEN_IN_FLANK  a foe has attacked a friend from beside or behind, though no other presses
##                           him. A friend who has himself taken that foe in flank is not in trouble.

const FRIENDS_SURROUNDED := "friends_surrounded"
const FRIENDS_TAKEN_IN_FLANK := "friends_taken_in_flank"
const HORSE_ROUND_THE_WING := "horse_round_the_wing"   # enemy horse are past the end of the line
const EVENTS := [FRIENDS_SURROUNDED, FRIENDS_TAKEN_IN_FLANK, HORSE_ROUND_THE_WING]

# A foe this far off a man's front (as a cosine), or farther, is beside or behind him.
const BESIDE := UnitLeader.FLANK_DOT_THRESHOLD


## The foe nearest `u` of those `in_view` that bring about `event`; null when none does. `reserve` has the
## uid of every unit of his army held back from the line. `sees` tells whether a unit has another in its
## own sight.
static func nearest(u: Unit, event: String, in_view: Array, reserve: Dictionary, front: Vector2,
		sees: Callable) -> Unit:
	var standing: Array = in_view.filter(is_up)
	var line: Array = standing.filter(func(o: Unit) -> bool:
		return o.team == u.team and not reserve.has(o.uid))
	var foes: Array = []
	if event == HORSE_ROUND_THE_WING:
		foes = standing.filter(func(o: Unit) -> bool:
			return o.team != u.team and o.is_cavalry and _is_round(o, line, front, sees))
	else:
		for friend: Unit in standing:
			if friend != u and friend.team == u.team:
				foes += _come_round(friend, standing, front, event == FRIENDS_SURROUNDED)
	var best: Unit = null
	for foe: Unit in foes:
		if best == null or u.position.distance_squared_to(foe.position) \
				< u.position.distance_squared_to(best.position):
			best = foe
	return best


## Whether `u` is still in the fight.
static func is_up(u: Unit) -> bool:
	return u.state != Unit.State.DEAD and u.state != Unit.State.ROUTING


## The foes in contact with `friend` who are beside or behind him: if `on_two_sides`, those with another
## of their own pressing him from a different side, else those who have him before them.
static func _come_round(friend: Unit, standing: Array, front: Vector2, on_two_sides: bool) -> Array:
	var at_him: Array = standing.filter(func(o: Unit) -> bool:
		return o.team != friend.team and friend.in_physical_contact(o,
				friend.attack_range + Unit.RADIUS + o.RADIUS,
				friend.position.distance_squared_to(o.position)))
	return at_him.filter(func(foe: Unit) -> bool:
		var bearing: Vector2 = MeleeFrontLine.toward(friend, foe).normalized()
		if front.dot(bearing) >= BESIDE:
			return false
		if not on_two_sides:
			return foe.facing.dot(-bearing) >= BESIDE
		return at_him.any(func(other: Unit) -> bool:
			return MeleeFrontLine.toward(friend, other).normalized().dot(bearing) < BESIDE))


## Whether `foe` has got round the end of `line`, drawn up facing `front`: he is out past the last unit
## at that end, is level with it or behind it, and it has him in sight.
static func _is_round(foe: Unit, line: Array, front: Vector2, sees: Callable) -> bool:
	return [front.orthogonal(), -front.orthogonal()].any(func(out: Vector2) -> bool:
		var end: Unit = null
		for u: Unit in line:
			if end == null or out.dot(u.position) > out.dot(end.position):
				end = u
		return end != null and out.dot(foe.position - end.position) > 0.0 \
				and front.dot(foe.position - end.position) <= 0.0 and sees.call(end, foe))
