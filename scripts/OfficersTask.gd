class_name OfficersTask
extends RefCounted
## What the player tells the officer of a group he hands over (PlayerDelegation) to do there, where the officer
## would otherwise lead it as he sees fit:
##
##   HOLD_GROUND  Each unit keeps the ground it stands on, or that it marches to as he is told, and receives the
##                foe there. It meets one who comes at its flank, and goes back to its place afterwards.
##   LIE_IN_WAIT  The units stand there and do nothing until a foe near by has his side or back to them, and then
##                all fall on him at once. If a foe comes right up to them first, or strikes one, they are found out
##                and go at once. So Mago's men lay in the bed of a stream at the Trebia until the Romans had gone
##                by to the fight, and then struck them from behind (Polybius 3.71 and 3.74). The woods they stand
##                in hide them, as far as they shorten sight (Perception).

enum Task { AS_HE_SEES_FIT, HOLD_GROUND, LIE_IN_WAIT }

const SAID := {
	Task.AS_HE_SEES_FIT: "Their officer leads them as he sees fit",
	Task.HOLD_GROUND: "Their officer holds this ground",
	Task.LIE_IN_WAIT: "Their officer lies in wait here",
}
const NAMES := {
	Task.AS_HE_SEES_FIT: "as he sees fit", Task.HOLD_GROUND: "hold this ground", Task.LIE_IN_WAIT: "lie in wait",
}

# How near a foe passes, between the edges of the two blocks, when those who lie in wait go for him, and how near one
# who faces them finds them out. No source gives a figure: both are our estimates.
const POUNCES_AT: float = 12.0 * WorldScaleRef.WU_PER_M
const FOUND_OUT_AT: float = 5.0 * WorldScaleRef.WU_PER_M
const TURNED_AWAY: float = 0.25   # a foe has gone by once they stand 75 degrees or more off his front
const CHASES_TO: float = 15.0 * WorldScaleRef.WU_PER_M   # how far from his place one who holds ground follows a foe

const WorldScaleRef = preload("res://scripts/WorldScale.gd")


## Tell `u`'s officer his `task`, for the ground it marches to now or else stands on.
static func tell(u: Unit, task: int) -> void:
	u.officers_task = task
	u.task_post = u.move_target if u.has_move_target else u.position
	u.task_front = INF if u.has_move_target else u.facing.angle()


## {uid: directive} for those of `group` with a task. Those who lie in wait spring together: each goes for the foe who
## gave it cause, or else for the first who gave a friend cause, and is led as its officer sees fit from then on.
## `known` holds the units their side sees.
static func directives(group: Array, known: Array, pounces_at: float = POUNCES_AT,
		found_out_at: float = FOUND_OUT_AT, turned_away: float = TURNED_AWAY,
		chases_to: float = CHASES_TO) -> Dictionary:
	var out: Dictionary = {}
	var hidden: Array = group.filter(func(u: Unit) -> bool: return u.officers_task == Task.LIE_IN_WAIT)
	var prey: Array = hidden.map(func(u: Unit) -> Unit:
			return goes_for(u, known, pounces_at, found_out_at, turned_away))
	var first: Array = prey.filter(func(foe: Unit) -> bool: return foe != null)
	if not first.is_empty() or hidden.any(func(u: Unit) -> bool: return u.is_engaged()):
		for i in hidden.size():
			hidden[i].officers_task = Task.AS_HE_SEES_FIT
			if not first.is_empty():
				out[hidden[i].uid] = {"type": StandingInstructions.DIRECTIVE_STRIKE,
						"foe_uid": (prey[i] if prey[i] != null else first[0]).uid}
	for u: Unit in group:
		if u.officers_task != Task.AS_HE_SEES_FIT:
			out[u.uid] = _to_his_place(u, chases_to)
	return out


## The foe for whom `u`, lying in wait, now springs up: one who passes near with his side or back to it, or has all
## but walked into it. Null when there is none.
static func goes_for(u: Unit, known: Array, pounces_at: float = POUNCES_AT, found_out_at: float = FOUND_OUT_AT,
		turned_away: float = TURNED_AWAY) -> Unit:
	for foe: Unit in known:
		if foe.team == u.team or foe.state == Unit.State.DEAD or foe.state == Unit.State.ROUTING:
			continue
		var gap: float = WordAlongLine.gap_between(u, foe)
		var looks_away: bool = foe.facing.dot((u.position - foe.position).normalized()) < turned_away
		if gap <= found_out_at or (looks_away and gap <= pounces_at):
			return foe
	return null


static func _to_his_place(u: Unit, chases_to: float = CHASES_TO) -> Dictionary:
	var out: Dictionary = {"type": Subcommander.DIRECTIVE_HOLD_LINE, "x": u.task_post.x, "y": u.task_post.y,
			"mode": Unit.ORDER_HOLD}
	if u.task_front != INF:
		out["face"] = u.task_front
	if u.position.distance_to(u.task_post) > chases_to:
		out["break_off"] = true
	return out
