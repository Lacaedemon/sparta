class_name ChargeGround
extends RefCounted
## Whether a unit has come near enough to run in (Unit.charge_distance). Closing on a foe it is
## judged off the men: they start their charge when the nearest of them stands that near the nearest
## foe man and their files are in order, wherever the two regiments' centres stand. A deep block's
## centre is still hundreds of wu from its foe's when its front rank reaches his, so judged off the
## centres alone it walked all the way in.


## Whether `u`, on its way to `point`, runs now. `foe` is the unit it closes on there, null for any
## other way. A regiment that near the point itself runs whatever its order: its men are on him.
static func reached(u: Unit, point: Vector2, foe: Unit) -> bool:
	if u.position.distance_squared_to(point) <= u.charge_distance * u.charge_distance:
		return true
	return foe != null and u._reads_pair_off_men(foe) \
			and ManReach.any_within(u, foe, u.charge_distance) \
			and (u._current_speed > u.jog_speed or in_order(u))


## Whether the men of `u` follow one another as they should, so that a run will not pull the block
## apart: all but a share of them (Unit.charge_stragglers) stand behind the man they follow, each
## within a rank's pitch of the place one pitch behind him. The front rank follows nobody.
static func in_order(u: Unit) -> bool:
	var n: int = u._sim_soldier_pos.size()
	var ahead: PackedInt32Array = SoldierFileNeighbours.compute(u, n, u.formation_files(n))[0]
	var pitch: float = u.rank_pitch_wu()
	var front: Vector2 = MeleeFrontGeometry.grid_front(u) * pitch
	var astray: int = 0
	for i in range(n):
		if ahead[i] >= 0 and ManReach.alive(u, i) and ManReach.alive(u, ahead[i]) \
				and u._sim_soldier_pos[i].distance_to(u._sim_soldier_pos[ahead[i]] - front) > pitch:
			astray += 1
	return astray <= u.charge_stragglers * n
