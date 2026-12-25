class_name SoldierFlight
extends RefCounted
## Where one routed man runs. A routed unit is not a formation: each man flees on his own,
## from the foes he perceives (ManPerception) toward a refuge he knows, and he takes his line
## partly from the comrades of his unit he sees running ahead of him (SoldierComrades): the files
## have broken up, and a man goes with the comrades he sees ahead. SoldierFlightStep moves him.
##
## Sources. Routed men made for a known place of safety, and not all for the same one: after
## Delium "some made for Delium and the sea, some for Oropus, and others for Mount Parnes"
## (Thucydides 4.96.7); they crowded where the way narrowed (Xenophon, Hellenica 4.4.11-12;
## Arrian, Anabasis 2.11.3). The crowd rule is the herding term of D. Helbing, I. Farkas and
## T. Vicsek, "Simulating dynamical features of escape panic", Nature 407 (2000) 487-490. The
## sources fix neither the refuge nor the crowd rule, so each reading is a named variant.

## Refuge readings. EDGE: his own rear edge of the field, where the army's camp lies behind
## its line, straight back from where he stands. LINES: the nearest friendly unit on his camp's side of
## him (the Delium men making for the fort and their friends), falling back to EDGE when there is
## none.
## Both are a place he knows rather than one he sees: he marched out past his own lines and from
## his camp, so he knows where they lie, as he knows the camp edge. That he knows where a friendly
## unit stands now, unseen and after it has moved, is the sim's inference; LINES reads the unit's
## present position. EACH: every man makes up his own mind which (SoldierFlightOwn).
enum Refuge { EDGE, LINES, EACH }
## Crowd readings. HERD: Helbing's mixed direction, toward the mean run of his comrades, read over
## the comrades he sees ahead rather than all round him (the sim's inference, SoldierComrades).
## COLUMN: he falls in one rank pitch behind the nearest of them (SoldierFollow.place), so the
## rout streams in files. ALONE: he takes no line from anyone (Helbing's p = 0).
## EACH: every man makes up his own mind which of the three (SoldierFlightOwn).
enum Follow { HERD, COLUMN, ALONE, EACH }

## Whether routers query ManPerception at all; off, they flee toward refuge alone. The cost
## instrument (test_router_perception_cost.gd) flips it to measure the queries' cost.
static var perceive_threats: bool = true
static var _frame: int = -1
## The routing work done so far, for the cost instrument: how many times a man looked round
## (perceived), and the microseconds spent binding perception (prepare), stepping routed,
## pursuing and pulling-up men, and in their blows and the blows struck at them.
static var looks: int = 0
static var work_usec: int = 0
## Battle ticks run, this one included (Battle._tick + 1, which a seek rewinds): routed men and
## riders look round on ticks of their own phased on it.
static var tick: int = 0


## Bind this frame's perception inputs, as ManPerception.prepare. Battle calls it once a tick
## before the bodies step, and only while some unit is routing.
static func prepare(frame: int, units: Array, terrain: Array, path_field: Object) -> void:
	_frame = frame
	if perceive_threats:
		var t0: int = Time.get_ticks_usec()
		RouterSight.perception().prepare(frame, units, terrain, path_field)
		work_usec += Time.get_ticks_usec() - t0


## What man `i` of `unit` perceives (ManPerception.perceive's answer), out to his unit's whole
## sight_range: a man running from foes still sees the ones ahead of him, so the fog's routing cut
## does not apply. Nothing when perception is off or nothing prepared it this frame. With
## `routed_only`, only routed foes count (a rider riding a rout down), of the unit `of` alone if set.
static func perceived(unit: Unit, i: int, frame: int, routed_only := false, of := -1) -> Dictionary:
	looks += 1
	if not perceive_threats or frame != _frame:
		return {"threat": Vector2.ZERO, "nearest_unit": null, "nearest_index": -1,
				"nearest_distance": INF}
	return RouterSight.perception().perceive(unit, i, frame, routed_only, of)


## The unit direction from `pos` toward the refuge man `man` of `unit` makes for
## (SoldierFlightOwn.refuge; -1: no one man, a unit too far off to have any). Under LINES that is the
## nearest friendly unit standing on his camp's side of him: what he knows is where his camp lies
## and where his friends stand (the Refuge doc), and he makes for friends between him and his camp,
## not for ones he has run past, so a man who reaches and passes his friends runs on for his camp.
static func refuge_direction(unit: Unit, pos: Vector2, man: int = -1) -> Vector2:
	# Team 0 deploys from the top edge and team 1 from the bottom, so a man's camp lies that way.
	var camp: Vector2 = Vector2.UP if unit.team == 0 else Vector2.DOWN
	if SoldierFlightOwn.refuge(unit, man) == Refuge.LINES and unit.is_inside_tree():
		var best: Unit = null
		var best_sq: float = INF
		# TODO(#1996): a friend is read by his regiment's state and place, known unseen and
		# unlimited by sight, not by what his men are seen to do.
		for o in unit.get_tree().get_nodes_in_group("units"):
			var friend: Unit = o as Unit
			if friend == null or friend == unit or friend.team != unit.team \
					or friend.state == Unit.State.DEAD:
				continue
			var to_friend: Vector2 = friend.seen_position() - pos
			if to_friend.dot(camp) <= 0.0:
				continue   # not between him and his camp
			if to_friend.length_squared() < best_sq:
				best_sq = to_friend.length_squared()
				best = friend
		if best != null:
			return (best.seen_position() - pos).normalized()
	return camp


## Man `i`'s way: the one he chose at his last look, else his refuge's (SoldierFlightStep).
static func way_of(unit: Unit, i: int) -> Vector2:
	if i < unit._sim_flight_dir.size():
		return unit._sim_flight_dir[i]
	return refuge_direction(unit, unit._sim_soldier_pos[i], i)

