class_name RunnerAhead
extends RefCounted
## Whom a unit goes after as it follows a rout, and how fast: foot in their ranks (SoldierFootPursuit), or a
## troop of horse behind its leader. A rout is no formation: its men part round a hill, and the middle of them
## all can lie in the rock where none of them runs. So the man who leads the unit picks one runner he sees,
## and the unit goes after that one. When he has lost him he goes on to where he saw him last, and picks
## another once he can see that place and his man is not there. The riders of a troop who see no runner
## themselves ride behind him, at the canter (rides_on). The sources reached do not say whom a unit that kept
## its ranks steered for; this is the sim's reading.

## What Unit._runner_at holds while the leader has picked nobody.
const NOBODY := Vector2.INF


## The leaders of those `units` that are after a rout look for their men, each once a reaction time
## (Unit.rout_reaction_ticks) on a tick of his own. Battle calls it once a tick while some unit routs, when
## what men see is bound for the tick (SoldierFlight.prepare) and before the bodies step.
static func look(units: Array) -> void:
	var by_uid: Dictionary = {}
	for u: Unit in units:
		by_uid[u.uid] = u
	for u: Unit in units:
		if u._runner_uid < 0:
			continue
		var foe: Unit = by_uid.get(u._runner_uid)
		if foe == null or not follows(u, foe):
			let_go(u)
		elif u._runner_at == NOBODY or (SoldierFlight.tick + u.uid) % u.rout_reaction_ticks() == 0:
			u._runner_at = _pick(u, foe)


## Whether `u` goes after a runner of `foe`, who is routed: foot while both have men to read, and horse whose
## leader rides on (Unit.leader_rides_on), near or far. A pursuit stance has its own way: the troop makes for
## the rout itself.
static func follows(u: Unit, foe: Unit) -> bool:
	# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
	var can: bool = u.leader_rides_on and not u._pursuit_stance() if u.is_cavalry else \
			not u._sim_soldier_pos.is_empty() and not foe._sim_soldier_pos.is_empty()
	return can and foe.state == Unit.State.ROUTING \
			and u.state != Unit.State.ROUTING and u.state != Unit.State.DEAD


## Where `u` heads as it closes on `foe`: for the runner its leader has his eye on, or, against a foe who
## stands or before the leader has looked, for that unit itself. A troop whose side has not seen the foe break
## cannot tell that he runs, so its leader looks for nobody.
static func mark(u: Unit, foe: Unit) -> Vector2:
	if not follows(u, foe) or u.is_cavalry and u._runner_uid != foe.uid and not u._enemy_is_perceived(foe):
		let_go(u)
	elif u._runner_uid != foe.uid:
		u._runner_uid = foe.uid
		u._runner_at = NOBODY
	return foe.position if u._runner_at == NOBODY else u._runner_at


## `u`'s leader has nobody to go after.
static func let_go(u: Unit) -> void:
	u._runner_uid = -1
	u._runner_at = NOBODY


## Whether `u` is horse whose leader is after a runner of `foe`, or makes for the place he saw him last.
static func rides_on(u: Unit, foe: Unit) -> bool:
	return foe != null and u.is_cavalry and u._runner_uid == foe.uid and follows(u, foe)


## The pace (wu/s) of `u` as it closes on `foe`, whose order asks `wanted` of it: foot after a rout go no
## faster than Unit.foot_chase_pace, or their jog while that is negative. At their fastest run they could not
## keep their ranks, since one who had fallen behind could not run faster still to come up.
static func pace(u: Unit, foe: Unit, wanted: float) -> float:
	if foe == null or u.is_cavalry or not follows(u, foe):
		return wanted
	return minf(wanted, u.foot_chase_pace if u.foot_chase_pace >= 0.0 else u.jog_speed)


## Where the man that `u`'s leader goes after stands now, as far as he can tell. The leader is the man of
## the front rank nearest the middle file (SoldierTakeUp). NOBODY while either has no men to read.
static func _pick(u: Unit, foe: Unit) -> Vector2:
	var cells: Array[PackedInt32Array] = SoldierTakeUp.files_and_ranks(u,
			mini(u.soldiers, u._sim_soldier_pos.size()))
	if cells.is_empty() or foe._sim_soldier_pos.is_empty():
		return NOBODY
	var leader: int = SoldierTakeUp.front_middle(cells[0], cells[1])
	var here: Vector2 = u._sim_soldier_pos[leader]
	var eyes: RefCounted = RouterSight.perception()
	var near: Dictionary = eyes.sight_near(u, leader)
	var sees := func(at: Vector2) -> bool: return eyes.sees_from(near, u, leader, at)
	if u._runner_at != NOBODY:
		# He knows him again by where he can have run to since the last look.
		var ran: float = foe.flee_speed() * u.rout_reaction_time + foe.soldier_body_radius()
		var same: Vector2 = _nearest(foe, u._runner_at, ran, sees)
		if same != NOBODY:
			return same
		if not sees.call(u._runner_at):
			return u._runner_at
	var next: Vector2 = _nearest(foe, here, INF, sees)
	# Where he sees none of them, he was sent after them all the same: he goes the way the nearest one ran.
	return next if next != NOBODY else _nearest(foe, here, INF, func(_at: Vector2) -> bool: return true)


## Where the man of `foe` nearest `to` stands, of those within `reach` of it who pass `sees`.
static func _nearest(foe: Unit, to: Vector2, reach: float, sees: Callable) -> Vector2:
	var best := NOBODY
	var best_sq: float = reach * reach
	for man in foe._sim_soldier_pos:
		var sq: float = man.distance_squared_to(to)
		if sq < best_sq and sees.call(man):
			best = man
			best_sq = sq
	return best
