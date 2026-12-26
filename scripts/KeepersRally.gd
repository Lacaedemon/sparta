class_name KeepersRally
extends RefCounted
## How a rallied block whose men keep on each other (SoldierKeeping) re-forms on the leader they rally on
## (RallyLeaders): he stands where he pulls up, at the head of his file, and is guide, so the files to both
## sides dress on him. The right-hand file's leader is guide again once he stands in his own place in line
## (SoldierKeepingGuide.give_to_the_right). No source read so far tells how a scattered body fell in on a
## man in its midst: it is the sim's own reading.


## Man `leader` of `unit`, whose men have been dealt their files, leads his own file and is its guide. The
## man who was to lead it takes the place `leader` was dealt.
static func form_on(unit: Unit, leader: int) -> void:
	var n: int = unit.soldiers
	if not unit.can_keep_relationally() or unit._sim_soldier_file.size() < n:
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


## Where `unit` stands while its men are still coming to the leader they rally on: where he has his own place
## in it, and until he has pulled up, where it was laid for him. Each man who has come to his place is back.
static func stand(unit: Unit, n: int) -> Vector2:
	var leader: int = unit._sim_riding_back.find(SoldierPursuitStep.LEADS)
	var local: PackedVector2Array = unit.formation_slots(n, false, false)
	if unit.pulling_up(leader) or local.size() != n:
		return unit.position
	var turn: float = unit.soldier_block_world_angle()
	var at: Vector2 = unit._sim_soldier_pos[leader] - local[leader].rotated(turn)
	SoldierPursuitStep.come_back(unit, n, Transform2D(turn, at) * local)
	return at
