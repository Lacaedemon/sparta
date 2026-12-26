class_name KeepersRally
extends RefCounted
## How a rallied block whose men keep on each other (SoldierKeeping) re-forms on the leader they rally on
## (RallyLeaders): he stands where he pulls up, at the head of his file, and is guide, so the files to both
## sides dress on him. The right-hand file's leader is guide again once he stands in his own place in line
## (SoldierKeepingGuide.give_to_the_right). No source read so far tells how a scattered body fell in on a
## man in its midst: it is the sim's own reading.


## Man `leader` of `unit`, whose men have been dealt their files, leads his own file and is its guide. The
## man who was to lead it takes the place `leader` was dealt. Where all will come to a stand in their ranks
## as dealt round him, nobody walks round: the block dresses as it stands.
static func form_on(unit: Unit, leader: int) -> void:
	var n: int = unit.soldiers
	if not unit.can_keep_relationally() or unit._sim_soldier_file.size() < n or leader >= n:
		return
	if _stands_formed(unit, leader):
		form_up(unit)
		return
	unit.write_down_ranks()
	var file: int = unit._sim_soldier_file[leader]
	var head: int = leader
	for i in range(n):
		if unit._sim_soldier_file[i] == file and unit._sim_soldier_rank[i] < unit._sim_soldier_rank[head]:
			head = i
	var rank: int = unit._sim_soldier_rank[leader]
	unit._sim_soldier_rank[leader] = unit._sim_soldier_rank[head]
	unit._sim_soldier_rank[head] = rank
	unit.note_file_assignment_changed()
	unit.guide_path = PackedVector2Array()
	unit.keep_guide_file = file
	unit.guide_awaits_right = true


## Whether every man of `unit` will come to a stand within a rank's depth of his place in the block laid on
## where `leader` will.
static func _stands_formed(unit: Unit, leader: int) -> bool:
	var stops: PackedVector2Array = unit.rally_stops()
	var places: PackedVector2Array = unit.soldier_world_slots(unit.soldiers)
	if stops.size() != places.size():
		return false
	for i in range(stops.size()):
		if (stops[i] - stops[leader]).distance_to(places[i] - places[leader]) \
				> unit.rank_pitch_wu() + unit.soldier_body_radius():
			return false
	return true


## `unit` rallies on no man, or has no room to form on him: the leader of its right-hand file is its guide,
## and goes to his own place in the block as it was laid on clear ground.
static func form_up(unit: Unit) -> void:
	unit.keep_guide_file = -1
	unit.guide_awaits_right = false
	var guide: int = SoldierKeepingGuide.guide_of(unit) if unit.can_keep_relationally() else -1
	var places: PackedVector2Array = unit.soldier_world_slots(unit.soldiers) if guide >= 0 else PackedVector2Array()
	unit.guide_path = PackedVector2Array([places[guide]]) if guide < places.size() and guide >= 0 \
			else PackedVector2Array()


## Where `unit` stands while its men are still coming to the leader they rally on: where he, or if he falls
## the guide after him, has his own place in it, and until he has pulled up, where it was laid for him.
## Each man who has come to his place is back.
static func stand(unit: Unit, n: int) -> Vector2:
	var leader: int = unit._sim_riding_back.find(SoldierPursuitStep.LEADS)
	if leader < 0:
		leader = SoldierKeepingGuide.guide_of(unit)
	var local: PackedVector2Array = unit.formation_slots(n, false, false)
	if local.size() != n or leader < 0 or unit.pulling_up(leader):
		return unit.position
	var turn: float = unit.soldier_block_world_angle()
	var at: Vector2 = unit._sim_soldier_pos[leader] - local[leader].rotated(turn)
	SoldierPursuitStep.come_back(unit, n, Transform2D(turn, at) * local)
	return at
