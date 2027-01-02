class_name OnHisWay
## Which men of a block are on their way to their places, for those who may change places as they go
## (NeighboursTrade), and whether they walk straight there (SoldierBodies).


## Whether the men of `unit` are walking to the places a deal gave them, in the hold of an order: one
## that re-forms it on other files, or any other given to men who waited for their places
## (DealUnderWay) and had yet to walk there. Or to those on the front it takes at its mark (WidensAtMark).
static func to_places_dealt(unit: Unit) -> bool:
	return WidensAtMark.forming(unit) or unit._reform_holding() and (unit._deal_given \
			or unit.active_leaf().reform_settle_eps == Unit.REFORM_SETTLE_EPS_RESHAPE)


## Whether they walk straight to them, since the deal sends no two of them past each other. Not when it
## was dropped: two may then be.
static func straight_in(unit: Unit) -> bool:
	return to_places_dealt(unit) and unit._effective_file_major_reform() and not unit.in_square() \
			and not unit._deal_dropped


## Whether `unit` stands with nothing to do, or waits its turn at a ford, so that men the last fight left out of
## their ranks can fall in again as those of a block on the move do. Not while men walk to places a drill,
## an order for its front or a reserve come in among them gave them: there each man's file and rank are
## what was ordered.
static func stands_about(unit: Unit) -> bool:
	if not waits_its_turn(unit) and (unit.state != Unit.State.IDLE or unit.has_move_target):
		return false
	return not unit._drill_opening and not unit.couple_transit_active(unit.soldiers) \
			and not unit.position_anchor_held() \
			and not unit.is_engaged() and not unit._in_enemy_contact \
			and not unit.is_maneuver_turning() and not unit._reform_holding()


## Whether `unit` stands on its march till a friend has come over a ford (FordTurn). Not one whose men
## keep on each other as they wait: it goes with its guide, not after its men. Nor one halted only for its own
## men, as before a gap it goes through by files: that one goes back toward a man it left behind its friends.
static func waits_its_turn(unit: Unit) -> bool:
	return unit.state == Unit.State.MOVING and unit.has_move_target and not unit.keeps_relationally(unit.soldiers) \
			and unit._current_speed == 0.0 and unit._approach_velocity == Vector2.ZERO \
			and FordTurn.stands_by(unit, unit.move_target)


## Whether `unit` rides off from a charge to charge again (Unit._cycle_charge_tick). Its riders come out of
## the fight mixed, so one can find a comrade before him in the row that is his.
static func draws_off(unit: Unit) -> bool:
	return unit._cycle_recharging and unit.state == Unit.State.MOVING and not unit.in_square()


## Who is on his way to his place (1): every man of a block that keeps its files (`by_file`) and
## walks to places dealt it, marches, or stands with nothing to do, and every rider of a troop that draws
## off for its next charge (draws_off), whichever way it keeps its men. So is every man of a square that
## closes up, marches or stands: its men touch on every side, and none can go round another. Nobody else of
## a block that keeps its ranks.
## Nor is the leader a rallied block forms on: he stands where he is.
static func of(unit: Unit, by_file: bool) -> PackedByteArray:
	if not by_file and not draws_off(unit) and not unit.in_square():
		return PackedByteArray()
	var out := PackedByteArray()
	out.resize(unit.soldiers)
	out.fill(1 if (unit.state == Unit.State.MOVING and (unit.has_move_target or draws_off(unit))) \
			or to_places_dealt(unit) or stands_about(unit) else 0)
	var leader: int = unit._sim_riding_back.find(SoldierPursuitStep.LEADS)
	if leader >= 0 and leader < out.size():
		out[leader] = 0
	return out
