class_name StandingInstructions
extends RefCounted
## What a general tells the officers of his reserve before the battle: what to watch for, and to go
## and meet the foe who brings it about. The officers told are those in reserve as the battle opens,
## and they keep to it for the whole of it. Off unless the doctrine gives any (DoctrineRegistry's
## "reserve_instructions").
##
## The sources give two ways of setting such an order off, and both are here:
##   GO_ON_OWN_SIGHT  the officer goes when he sees it himself, with no further word. At Gaugamela
##                    the commanders of the second line had directions to wheel round and receive the
##                    enemy "if they should see their own comrades surrounded" (Arrian, Anabasis
##                    3.12, Chinnock's translation).
##   GO_ON_SIGNAL     he knows what he is to do, and waits for the general's signal. At Pharsalus
##                    Caesar showed the six cohorts of his fourth line what he wanted beforehand
##                    (Civil War 3.89), and gave them the signal when the enemy's horse came round
##                    his wing (3.93). A signal can be a trumpet call or a flag, since the men know
##                    already what it means.
## Arrian's second line receives the attack; here it goes to meet it, there being no order to turn and
## stand facing a foe.

const GO_ON_OWN_SIGHT := "own_sight"
const GO_ON_SIGNAL := "signal"
const WAYS := [GO_ON_OWN_SIGHT, GO_ON_SIGNAL]

## The directive an instruction becomes once it is set off: attack the foe named by "foe_uid".
const DIRECTIVE_STRIKE := "strike"

var told: Dictionary = {}   # uid -> the instructions its officer was given
## uid -> the way his army's front lay as he was told. A foe has come round his friends when they have
## him beside or behind them from that front, whichever way they have since turned to meet him.
var fronts: Dictionary = {}
var sent: Dictionary = {}   # uid -> the foe he has gone to meet, whom he sees off before another
var opened: bool = false


## Tell the officers of `reserve` their `instructions`, once, as the battle opens.
func give(reserve: Array, instructions: Array) -> void:
	if not opened and not instructions.is_empty():
		for u: Unit in reserve:
			told[u.uid] = instructions
			fronts[u.uid] = u.facing
	opened = true


## What the general signals this tick: {uid: directive} for those of `units` waiting on his signal, for
## what he sees among `known`. `sees` tells whether a unit has another in its own sight.
func signals(units: Array, known: Array, sees: Callable) -> Dictionary:
	var out: Dictionary = {}
	for u: Unit in units:
		var strike: Dictionary = _called_on(u, GO_ON_SIGNAL, known, sees)
		if not strike.is_empty():
			out[u.uid] = strike
	return out


## What `u`'s officer does of his own accord this tick, from what he himself sees; {} to go by his
## general's word.
func on_own_sight(u: Unit, all_units: Array, sees: Callable) -> Dictionary:
	if not told.has(u.uid):
		return {}
	return _called_on(u, GO_ON_OWN_SIGHT, all_units.filter(func(o: Unit) -> bool:
		return o == u or o.uid == sent.get(u.uid, -1) or sees.call(u, o)), sees)


func _called_on(u: Unit, way: String, in_view: Array, sees: Callable) -> Dictionary:
	for instruction: Dictionary in told.get(u.uid, []):
		if instruction["go"] == way:
			var foe: Unit = _foe_to_meet(u, String(instruction["when"]), in_view, sees)
			if foe != null:
				sent[u.uid] = foe.uid
				return {"type": DIRECTIVE_STRIKE, "foe_uid": foe.uid}
	return {}


## The foe `u` has gone to meet already, while he is up and `in_view`; else the nearest that brings
## about `event` there; null when none does.
func _foe_to_meet(u: Unit, event: String, in_view: Array, sees: Callable) -> Unit:
	var standing: Array = in_view.filter(func(o: Unit) -> bool:
		return o.state != Unit.State.DEAD and o.state != Unit.State.ROUTING)
	for o: Unit in standing:
		if o.uid == sent.get(u.uid, -1):
			return o
	var line: Array = standing.filter(func(o: Unit) -> bool:
		return o.team == u.team and not told.has(o.uid))
	return FoeComeRound.nearest(u, event, standing, line, fronts[u.uid], sees)


func to_snapshot_dict() -> Dictionary:
	return {"told": told.duplicate(true), "fronts": fronts.duplicate(), "sent": sent.duplicate(),
			"opened": opened}


func apply_snapshot_dict(d: Dictionary) -> void:
	told = (d["told"] as Dictionary).duplicate(true)
	fronts = (d["fronts"] as Dictionary).duplicate()
	sent = (d["sent"] as Dictionary).duplicate()
	opened = bool(d["opened"])
