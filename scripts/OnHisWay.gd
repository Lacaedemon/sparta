class_name OnHisWay
## Which men of a block are on their way to their places, for those who may change places as they go
## (NeighboursTrade), and whether they walk straight there (SoldierBodies).


## Whether the men of `unit` are walking to the places a deal gave them, in the hold of an order: one
## that re-forms it on other files, or any other given to men who waited for their places
## (DealUnderWay) and had yet to walk there.
static func to_places_dealt(unit: Unit) -> bool:
	return unit._reform_holding() and (unit._deal_given \
			or unit.active_leaf().reform_settle_eps == Unit.REFORM_SETTLE_EPS_RESHAPE)


## Whether they walk straight to them, since the deal sends no two of them past each other. Not when it
## was dropped: two may then be.
static func straight_in(unit: Unit) -> bool:
	return to_places_dealt(unit) and unit._effective_file_major_reform() and not unit.in_square() \
			and not unit._deal_dropped


## Who is on his way to his place (1): every man of a block that keeps its files (`by_file`) and
## walks to places dealt it or marches. Of a square or a block that keeps its ranks, the men an about-face
## on its ground sends round its flank: the others stand where they are to stay.
static func of(unit: Unit, by_file: bool) -> PackedByteArray:
	if not by_file:
		return unit._sim_soldier_reflect_walker if unit._reform_holding() else PackedByteArray()
	var out := PackedByteArray()
	out.resize(unit.soldiers)
	out.fill(1 if (unit.has_move_target and unit.state == Unit.State.MOVING) \
			or to_places_dealt(unit) else 0)
	return out
