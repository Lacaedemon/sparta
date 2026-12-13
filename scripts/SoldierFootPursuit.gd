class_name SoldierFootPursuit
extends RefCounted
## How far a foot unit follows a rout it has broken. In the sim foot keep their ranks and follow it
## as a block (horse ride it down man by man, SoldierPursuitStep); how far is a named variant
## (Unit.foot_pursuit).

## FOLLOW: the sim's choice, the default; the block follows its routed target for as long as it
## has one, as any attack does. SHORT: the block breaks off a rout it has fought once the runners
## are out of its reach, as the Spartans pursued for a short time and not far (Thucydides 5.73.4).
enum Mode { FOLLOW, SHORT }


## Record that unit `u` stands in contact with its target `t` itself (Unit._fought_uids): the rout
## it may later break off is one it has fought, not one that broke before it closed while `u`
## fought another.
static func note_contact(u: Unit, t: Unit) -> void:
	if t == null or not u._in_enemy_contact or u._fought_uids.has(t.uid):
		return
	if in_contact_with(u, t):
		u._fought_uids.append(t.uid)


## Whether foot unit `u` breaks off following its routed target `t` (UnitTargeting.current_target):
## under SHORT, once it is out of contact with that rout itself, having fought it, whatever else
## it fights; never for horse or under FOLLOW.
static func breaks_off(u: Unit, t: Unit) -> bool:
	# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
	return u.foot_pursuit == Mode.SHORT and not u.is_cavalry and t.state == Unit.State.ROUTING \
			and u._fought_uids.has(t.uid) and not in_contact_with(u, t)


## Whether `u` and `t` stand in contact with each other (Unit.in_physical_contact): while a man of
## each stands within the longer reach of the other, on either side's marks, a runner who only
## runs included, so the block has not broken off a rout one of whose men still runs within its
## reach; between the regiments for a pair with no men to read.
static func in_contact_with(u: Unit, t: Unit) -> bool:
	var c_dist: float = maxf(u.attack_range, t.attack_range) + u.RADIUS + t.RADIUS
	return u.in_physical_contact(t, c_dist, u.position.distance_squared_to(t.position))


## Whether foot unit `u`, under SHORT, may take enemy `e` up (UnitTargeting.nearest_enemy's
## predicate): anything but a rout it has fought and broken off.
static func may_take_up(u: Unit, e: Unit) -> bool:
	# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
	return e.state != Unit.State.ROUTING or not u._fought_uids.has(e.uid)
