class_name OnHisWay
## Which men of a block are on their way to their places, for those who may change places as they go
## (NeighboursTrade).


## Who is on his way to his place (1): every man of a block that keeps its files (`by_file`) and
## re-forms on others or marches. Of a square or a block that keeps its ranks, the men an about-face
## on its ground sends round its flank: the others stand where they are to stay.
static func of(unit: Unit, by_file: bool) -> PackedByteArray:
	var hold: bool = unit._reform_holding()
	if not by_file:
		return unit._sim_soldier_reflect_walker if hold else PackedByteArray()
	var out := PackedByteArray()
	out.resize(unit.soldiers)
	out.fill(1 if (unit.has_move_target and unit.state == Unit.State.MOVING) or (hold \
			and unit.active_leaf().reform_settle_eps == Unit.REFORM_SETTLE_EPS_RESHAPE) else 0)
	return out
