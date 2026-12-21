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


## Who is on his way to his place (1). Of a block that keeps its files (`by_file`): every man of one
## that walks to places dealt it, and otherwise each man who was not on his place when he last
## stepped, by his own reading: his way to it then (Unit._sim_to_place) was longer than a step at his
## walking pace over `delta`, as PushBackDoubt._on_place reads a man on his place. Of a square or a
## block that keeps its ranks, the men an about-face on its ground sends round its flank: the others
## stand where they are to stay.
static func of(unit: Unit, by_file: bool, delta: float) -> PackedByteArray:
	if not by_file:
		return unit._sim_soldier_reflect_walker if unit._reform_holding() else PackedByteArray()
	var out := PackedByteArray()
	out.resize(unit.soldiers)
	if to_places_dealt(unit):
		out.fill(1)
		return out
	var way: PackedVector2Array = unit._sim_to_place
	for i in range(mini(unit.soldiers, way.size())):
		out[i] = 1 if way[i].length() > unit.walk_speed * delta else 0
	return out
