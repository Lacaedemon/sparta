class_name OwnGeneral
extends RefCounted
## The player's own general, who leads the units the player hands to him (Ctrl+Shift+G): all of them, or some. He
## plans as the enemy's does, by the same rules (General, WingsSent, FollowsInReserve) and after the player's own
## doctrine: he forms the line, keeps a reserve, goes round a flank. Each unit's officer then carries it out.
##
## A unit so handed over is in a delegated group of its own (PlayerDelegation), and as with any other, an order
## the player gives it takes it back. The general goes on with those he still has.
##
## Where orders travel, his do as the player's own: each officer acts on the last word he had (`word`), and one
## handed over during the battle waits for his first.

const GROUP := 10   # past the ten groups the number keys make

var pursue_routers: bool = true   # what he last decided about men who run
var reserve: Array = []           # those he last held back
var word := HeldDirectives.new()  # what each of his officers last had from him, where orders travel
var _wings := WingsSent.new()
var _in_reserve := FollowsInReserve.new()


## Those of `units` he leads.
static func led(units: Array) -> Array:
	return units.filter(func(u: Unit) -> bool: return u.player_group_id == GROUP)


## {uid: directive} for the officers of `units`, all of them his, with the foes he knows of among `known`.
func directives(units: Array, known: Array, doctrine: Dictionary, field: Rect2) -> Dictionary:
	var decision: Dictionary = General.decide_army(units, known, doctrine)
	pursue_routers = decision["pursue_routers"]
	var round_flank: Dictionary = _wings.directives(decision, known, doctrine, field)
	reserve = decision["reserve_units"]
	var out: Dictionary = _in_reserve.directives(reserve, General.followed_by_reserves(decision),
			General.RESERVE_TRAIL_DISTANCE)
	out.merge(round_flank)
	for group: Array in decision["groups"]:
		out.merge(Subcommander.decide_group(group, known, decision["plan"], decision["skirmisher_screen"]), true)
	return out


## One of his officers, `asker`, asks for help: he sends one he holds back to him, if he has one to spare and the man
## is worse off than his doctrine lets a line get. Returns what he has the man told (CallsForHelp.ANSWERS).
func answers(asker: Unit, calls: CallsForHelp, doctrine: Dictionary) -> String:
	var helper: Unit = calls.helper_for(asker, reserve,
			float(doctrine.get("reserve_commit_morale_threshold", 0.0)))
	if helper == null:
		return CallsForHelp.DIRECTIVE_NO
	calls.send(helper, asker, General.RESERVE_TRAIL_DISTANCE)
	return CallsForHelp.DIRECTIVE_COMING


## {uid: directive} for those of `units`, all of them his, whom he now sends word to of his `directives`. One he no
## longer leads forgets what he was told. A man new to him gets word in any case, if only to do as he sees fit.
func word_for(units: Array, directives: Dictionary, moved: float) -> Dictionary:
	var uids: Array = units.map(func(u: Unit) -> int: return u.uid)
	for uid in word.sent.keys().filter(func(uid: int) -> bool: return not uids.has(uid)):
		word.sent.erase(uid)
		word.held.erase(uid)
	var first: Dictionary = {}
	for uid: int in uids:
		if word.opened and not word.sent.has(uid):
			first[uid] = directives.get(uid, {})
	word.sent.merge(first)
	return word.changed(units, directives, moved).merged(first)


func to_snapshot_dict() -> Dictionary:
	return {"wings": _wings.wings.duplicate(true), "told": _in_reserve.told.duplicate(true),
			"word": word.to_snapshot_dict()}


func apply_snapshot_dict(d: Dictionary) -> void:
	_wings.wings = d.get("wings", []).duplicate(true)
	_in_reserve.told = d.get("told", {}).duplicate(true)
	if d.has("word"):
		word.apply_snapshot_dict(d["word"])
