class_name StandingInstructions
extends RefCounted
## What a general tells the officers of his reserve before the battle: what to watch for (FoeComeRound),
## and to go and meet the foe who brings it about. Those in reserve as the battle opens are told, for the
## whole of it. Off unless the doctrine gives any (DoctrineRegistry's "reserve_instructions").
##
## The sources give two ways of setting such an order off, and both are here:
##   GO_ON_OWN_SIGHT  the officer goes when he sees it himself, with no further word. At Gaugamela
##                    the commanders of the second line had directions to wheel round and receive the
##                    enemy "if they should see their own comrades surrounded" (Arrian, Anabasis
##                    3.12, Chinnock's translation).
##   GO_ON_SIGNAL     he knows what he is to do, and waits for the general's signal. At Pharsalus
##                    Caesar showed the six cohorts of his fourth line what he wanted beforehand
##                    (Civil War 3.89), and gave them the signal when the enemy's horse came round
##                    his wing (3.93). A signal can be a trumpet call or a flag: it says only "go",
##                    once, and from then on the officer finds the foe with his own eyes.
## Arrian's second line receives the attack; here it goes to meet it, there being no order to turn and
## stand facing a foe.

const GO_ON_OWN_SIGHT := "own_sight"
const GO_ON_SIGNAL := "signal"
const WAYS := [GO_ON_OWN_SIGHT, GO_ON_SIGNAL]

const DIRECTIVE_GO := "go_as_told"   # the general's signal
const DIRECTIVE_STRIKE := "strike"   # what the officer then sets himself: attack the foe "foe_uid"

var told: Dictionary = {}   # uid -> the instructions its officer was given
var fronts: Dictionary = {}   # uid -> the way it faced as he was told
var sounded: Dictionary = {}   # uid -> true once the general has given it the signal
var heard: Dictionary = {}   # uid -> true once its officer has that signal
var sent: Dictionary = {}   # uid -> the foe he has gone to meet, whom he sees off before another
var lost: Dictionary = {}   # uid -> the last foe he went to meet who then fled, fell or left his sight
var opened: bool = false


## Tell the officers of `reserve` their `instructions`, once, as the battle opens.
func give(reserve: Array, instructions: Array) -> void:
	if not opened and not instructions.is_empty():
		for u: Unit in reserve:
			told[u.uid] = instructions
			fronts[u.uid] = u.facing
	opened = true


## The uids of those of `units` to whom the general now gives the signal they wait for, on what he knows
## of (`known`). `sees` tells whether a unit has another in its own sight.
func sound(units: Array, known: Array, sees: Callable) -> Array:
	var to: Array = units.filter(func(u: Unit) -> bool:
		return not sounded.has(u.uid) and _foe_for(u, GO_ON_SIGNAL, known, sees) != null)
	return to.map(func(u: Unit) -> int:
		sounded[u.uid] = true
		return u.uid)


## What `u`'s officer sets himself to do this tick, from what he himself sees of `all_units` and `word`,
## his general's last directive to him; else `word`. One whose foe has gone breaks off to go by that.
func acts_on(u: Unit, word: Dictionary, all_units: Array, sees: Callable) -> Dictionary:
	if not told.has(u.uid):
		return word
	var in_view: Array = all_units.filter(func(o: Unit) -> bool: return o == u or sees.call(u, o))
	var foe: Unit = null
	for o: Unit in in_view:
		if o.uid == sent.get(u.uid, -1) and FoeComeRound.is_up(o):
			foe = o
	if foe == null and sent.has(u.uid):
		lost[u.uid] = sent[u.uid]
		sent.erase(u.uid)
	if foe == null:
		foe = _foe_for(u, GO_ON_OWN_SIGHT, in_view, sees)
	if foe == null and heard.has(u.uid):
		foe = _foe_for(u, GO_ON_SIGNAL, in_view, sees)
	if foe != null:
		sent[u.uid] = foe.uid
		return {"type": DIRECTIVE_STRIKE, "foe_uid": foe.uid}
	if not word.is_empty() and u.target_enemy != null and u.target_enemy.uid == lost.get(u.uid, -1):
		return word.merged({"break_off": true})
	return word


## The nearest foe `in_view` for whom `u`'s officer was told to go in this `way`; null when none is there.
func _foe_for(u: Unit, way: String, in_view: Array, sees: Callable) -> Unit:
	for instruction: Dictionary in told.get(u.uid, []):
		if instruction["go"] == way:
			var foe: Unit = FoeComeRound.nearest(
					u, instruction["when"], in_view, told, fronts[u.uid], sees)
			if foe != null:
				return foe
	return null


func to_snapshot_dict() -> Dictionary:
	return {"told": told.duplicate(true), "fronts": fronts.duplicate(), "sent": sent.duplicate(),
			"lost": lost.duplicate(), "sounded": sounded.duplicate(), "heard": heard.duplicate(),
			"opened": opened}


func apply_snapshot_dict(d: Dictionary) -> void:
	for key in ["told", "fronts", "sent", "lost", "sounded", "heard"]:
		set(key, (d[key] as Dictionary).duplicate(true))
	opened = bool(d["opened"])
