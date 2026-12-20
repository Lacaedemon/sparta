class_name DealUnderWay
extends UncrossedDeal
## The deal (UncrossedDeal) of a unit's men, worked out at once or, for a block too big for that, over
## the ticks after. Every pair of men is looked at, so the time goes by the square of their number. A
## big block looks at so many pairs a tick, and its men stand fast until it is done, as a long line
## waits for a word passed down it: no source we hold says for how long, so the count below sets it.
## What the block does before then settles what becomes of the men:
## - It goes (a march, an attack, a support, once it answers the order), has a foe in contact or routs:
##   they keep the lateral deal it began with, and go round each other where that crosses them.
## - It forms square, or a reserve files into it: they take the places that gives them.
## - It holds to re-form before a march, turns to march, wheels or is fresh from a fight: they wait on.
##   Only a block given other files with no hold to re-form can wheel or turn about by itself.
## - It is ordered onto other files, or reverses its ranks, turned about, to bring a full one to the
##   front: a new deal begins. A man falls: those behind him step up.

## The largest block dealt at once.
const MOST_MEN: int = 500
## How many pairs a bigger one looks at in a tick: every pair of the largest block dealt at once. A
## count and not a clock's reading, so that a replay deals as the battle did.
const PAIRS_A_TICK: int = MOST_MEN * (MOST_MEN - 1) / 2

var men: PackedInt32Array   # who each man of the block now is, of the men it began with, in order


## Set the deal `unit` has just made its men, who stood at `stood`, right: at once, or begin to.
static func begin(unit: Unit, stood: PackedVector2Array) -> void:
	var deal := DealUnderWay.new(stood, unit._sim_soldier_file, unit._sim_soldier_rank,
			unit.file_pitch_wu(), unit.rank_pitch_wu())
	deal.men = PackedInt32Array(range(stood.size()))
	unit._deal_dropped = false
	if stood.size() > MOST_MEN:
		unit._deal_under_way = deal
	elif deal.go_on(EVERY_PAIR):
		deal._hand_out(unit)


## Whether the men of `unit` are standing fast until their places are dealt. One ordered to re-form on
## the march still reads as marching until it answers.
static func waited_for(unit: Unit) -> bool:
	var deal: DealUnderWay = unit._deal_under_way
	return deal != null and deal.men.size() == unit.soldiers and not unit.in_square() \
			and not unit._in_enemy_contact and not unit.state in [Unit.State.FIGHTING, Unit.State.ROUTING] \
			and (unit.state != Unit.State.MOVING or unit._order_response_timer > 0.0 \
					or unit._reform_holding())


## Go on for a tick with the deal `unit` waits for, or drop it if it no longer does.
static func step(unit: Unit) -> void:
	var deal: DealUnderWay = unit._deal_under_way
	if not waited_for(unit):
		drop(unit)
	elif deal.go_on(PAIRS_A_TICK):
		deal._hand_out(unit)


## Leave the men of `unit` the places they have, and note it if a deal was still to set them right.
static func drop(unit: Unit) -> void:
	unit._deal_dropped = unit._deal_dropped or unit._deal_under_way != null
	unit._deal_under_way = null


## Give the men of `unit` the places dealt, each file closed up over the men fallen since it began.
func _hand_out(unit: Unit) -> void:
	for i in range(here.size() - 1, -1, -1):
		var now: int = men.bsearch(i)
		if now == men.size() or men[now] != i:
			ranks = UnitFormation.drop_rank_assignment(ranks, files, i)
			files.remove_at(i)
	unit._deal_under_way = null   # done, not dropped
	unit._sim_soldier_file = files
	unit._sim_soldier_rank = ranks
	unit.note_file_assignment_changed()


## What a snapshot carries of the deal, or that it was dropped, and the deal made again from it.
static func saved(deal: DealUnderWay, dropped: bool = false) -> Dictionary:
	if deal == null:
		return {"dropped": true} if dropped else {}
	return {"here": deal.here, "files": deal.files.duplicate(),
			"ranks": deal.ranks.duplicate(), "file_pitch": deal.file_pitch,
			"rank_pitch": deal.rank_pitch, "last_pass": deal.last_pass.duplicate(),
			"turn": deal.turn, "next": deal.next, "crossed": deal.crossed, "men": deal.men.duplicate()}


static func restored(d: Dictionary) -> DealUnderWay:
	if not d.has("here"):
		return null
	var deal := DealUnderWay.new(d["here"], d["files"], d["ranks"], d["file_pitch"], d["rank_pitch"])
	for key in ["last_pass", "men"]:
		deal.set(key, d[key].duplicate())
	for key in ["turn", "next", "crossed"]:
		deal.set(key, d[key])
	return deal


## Whether the men of `unit` are walking to the places such a deal gave them: the hold of an order
## re-forms it on other files. Not when the deal was dropped: two may then be sent past each other.
static func walked(unit: Unit) -> bool:
	return unit._reform_holding() and unit._effective_file_major_reform() and not unit.in_square() \
			and not unit._deal_dropped and unit.active_leaf().reform_settle_eps == Unit.REFORM_SETTLE_EPS_RESHAPE
