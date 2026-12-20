class_name DealUnderWay
extends UncrossedDeal
## The deal (UncrossedDeal) of a unit's men, worked out at once or, for a block too big for that, over
## the ticks after. Every pair of men is looked at, so the time goes by the square of their number. A
## big block looks at so many pairs a tick, and its men stand fast until it is done, as the men of a
## long line wait for a word passed down it. No source we hold says how long that took: they wait as
## long as the count below makes them.
## A block that marches off, meets the foe or routs before then keeps the lateral deal it began with.
## One whose files are dealt again begins again. A man who falls leaves his place to the men behind
## him in his file, as at any other time.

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
	if stood.size() > MOST_MEN:
		unit._deal_under_way = deal
	elif deal.go_on(EVERY_PAIR):
		deal._hand_out(unit)


## Whether the men of `unit` are standing fast until their places are dealt.
static func waited_for(unit: Unit) -> bool:
	var deal: DealUnderWay = unit._deal_under_way
	return deal != null and deal.men.size() == unit.soldiers and not unit.in_square() \
			and not unit.is_engaged() and not unit.state in [Unit.State.FIGHTING, Unit.State.ROUTING] \
			and not (unit.has_move_target and unit.state == Unit.State.MOVING)


## Go on for a tick with the deal `unit` waits for, or drop it if it no longer does.
static func step(unit: Unit) -> void:
	var deal: DealUnderWay = unit._deal_under_way
	if not waited_for(unit):
		unit._deal_under_way = null
	elif deal.go_on(PAIRS_A_TICK):
		deal._hand_out(unit)


## Give the men of `unit` the places dealt, each file closed up over the men fallen since it began.
func _hand_out(unit: Unit) -> void:
	for i in range(here.size() - 1, -1, -1):
		var now: int = men.bsearch(i)
		if now == men.size() or men[now] != i:
			ranks = UnitFormation.drop_rank_assignment(ranks, files, i)
			files.remove_at(i)
	unit._sim_soldier_file = files
	unit._sim_soldier_rank = ranks
	unit.note_file_assignment_changed()


## What a snapshot carries of the deal under way, and the deal made again from it: {} for none.
static func saved(deal: DealUnderWay) -> Dictionary:
	return {} if deal == null else {"here": deal.here, "files": deal.files.duplicate(),
			"ranks": deal.ranks.duplicate(), "file_pitch": deal.file_pitch,
			"rank_pitch": deal.rank_pitch, "last_pass": deal.last_pass.duplicate(),
			"turn": deal.turn, "next": deal.next, "crossed": deal.crossed, "men": deal.men.duplicate()}


static func restored(d: Dictionary) -> DealUnderWay:
	if d.is_empty():
		return null
	var deal := DealUnderWay.new(d["here"], d["files"], d["ranks"], d["file_pitch"], d["rank_pitch"])
	for key in ["last_pass", "men"]:
		deal.set(key, d[key].duplicate())
	for key in ["turn", "next", "crossed"]:
		deal.set(key, d[key])
	return deal


## Whether the men of `unit` are walking to the places such a deal gave them: the hold of an order
## re-forms it on other files.
static func walked(unit: Unit) -> bool:
	return unit._reform_holding() and unit._effective_file_major_reform() and not unit.in_square() \
			and unit.active_leaf().reform_settle_eps == Unit.REFORM_SETTLE_EPS_RESHAPE
