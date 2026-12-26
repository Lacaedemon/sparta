extends GutTest
## File-doubling (duplicatio / explicatio) in a LIVE battle: instantiate the real Battle
## scene, spawn the armies, and drive the maneuver through the recorded order path
## (Battle.enqueue_file_double) exactly as the hotkey does. Steps the full simulation tick
## by tick and asserts the resulting frontage AND that the soldier bodies ease into the
## reshaped slots at velocity -- no body teleports. A duplicatio keeps the regiment centre
## where it was; an explicatio is a drill (Unit._begin_explicatio) whose front rank stays on its
## line, and whose centre is read off the men as the block grows shallower.

# The regiment centre couples toward its soldiers' body centroid (SoldierBodies.couple),
# so reshaping the block shifts the centre by the small amount the centroid moves as the
# ranks re-lay-out -- a deepening (duplicatio) settles a touch more than a widening. This
# bounds that one-time settle well below a real "the unit walked off" regression (tens of px).
# Peel corridor transit during explicatio (widening) incurs ~12.3px transient shift.
const CENTRE_SETTLE_TOLERANCE_PX := 15.0


func _bbox(ps: PackedVector2Array) -> Vector2:
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for p in ps:
		mn.x = minf(mn.x, p.x); mn.y = minf(mn.y, p.y)
		mx.x = maxf(mx.x, p.x); mx.y = maxf(mx.y, p.y)
	return mx - mn


func _max_step(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var m := 0.0
	for i in range(mini(a.size(), b.size())):
		m = maxf(m, a[i].distance_to(b[i]))
	return m


func _target_unit(tree: SceneTree) -> Unit:
	# The block nearest ~(500, 300) -- the same Spearmen the file-doubling demo exercises.
	var target: Unit = null
	var best := INF
	for u in tree.get_nodes_in_group("units"):
		var unit: Unit = u as Unit
		if unit != null and unit.team == 0:
			var d: float = unit.position.distance_to(Vector2(500, 300))
			if d < best:
				best = d
				target = unit
	return target


## How far ahead along `forward` the front-most of `points` stands.
func _front(points: PackedVector2Array, forward: Vector2) -> float:
	var best: float = -INF
	for p in points:
		best = maxf(best, p.dot(forward))
	return best


func test_explicatio_widens_the_line_without_teleporting_bodies() -> void:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	for _k in range(40):                      # spawn the armies and let the bodies settle
		await get_tree().physics_frame
	var target: Unit = _target_unit(get_tree())
	assert_not_null(target, "found a team-0 unit to reshape")
	if target == null:
		return

	var start_frontage: int = UnitFormation.frontage(target)
	var forward: Vector2 = target.facing
	var start_front: float = _front(target._sim_soldier_pos, forward)
	battle.enqueue_file_double([target.uid], 1)   # explicatio
	assert_eq(UnitFormation.frontage(target), start_frontage * 2,
		"explicatio doubles the frontage")

	# Step the sim: the soldier bodies ease toward the reshaped slots. No body should jump.
	var prev: PackedVector2Array = target._sim_soldier_pos.duplicate()
	var worst_step := 0.0
	for _i in range(90):                      # ~1.5 s to ease into the new block
		await get_tree().physics_frame
		worst_step = maxf(worst_step, _max_step(prev, target._sim_soldier_pos))
		prev = target._sim_soldier_pos.duplicate()

	assert_lt(worst_step, 6.0,
		"bodies ease into the reshaped slots at velocity, no teleport (worst %.3f px)" % worst_step)
	# The explicatio is a drill (Unit._begin_explicatio): the front rank keeps its ground, and the
	# regiment's centre is read off its men as the block grows shallower, not held where it was.
	assert_almost_eq(_front(target._sim_soldier_pos, forward), start_front,
		0.25 * target.rank_pitch_wu(), "the front rank keeps its ground")
	assert_lt(target.position.distance_to(target.explicatio_grid_position()), 0.01,
		"the regiment centre is read off its men")
	# The widened block is broader (more files) and shallower than it started.
	var wide_bbox: Vector2 = _bbox(target._sim_soldier_pos)
	assert_gt(wide_bbox.length(), 0.0, "the reshaped block has a real footprint")


func test_duplicatio_deepens_the_line() -> void:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	for _k in range(40):
		await get_tree().physics_frame
	var target: Unit = _target_unit(get_tree())
	assert_not_null(target, "found a team-0 unit to reshape")
	if target == null:
		return

	var start_frontage: int = UnitFormation.frontage(target)
	var start_pos: Vector2 = target.position
	battle.enqueue_file_double([target.uid], -1)   # duplicatio
	assert_eq(UnitFormation.frontage(target), maxi(1, start_frontage / 2),
		"duplicatio halves the frontage")

	var prev: PackedVector2Array = target._sim_soldier_pos.duplicate()
	var worst_step := 0.0
	for _i in range(90):
		await get_tree().physics_frame
		worst_step = maxf(worst_step, _max_step(prev, target._sim_soldier_pos))
		prev = target._sim_soldier_pos.duplicate()

	assert_lt(worst_step, 6.0,
		"bodies ease into the deeper block, no teleport (worst %.3f px)" % worst_step)
	assert_lt(target.position.distance_to(start_pos), CENTRE_SETTLE_TOLERANCE_PX,
		"the reshape moves the formation, not the regiment centre")


## The block's extreme slot positions along the file axis (world X here, since these units
## face along Y). Geometric, so no assumption about which array index holds which cell --
## see the anchored-flank test below for which of the two is the unit's own right flank.
func _max_slot_x(slots: PackedVector2Array) -> float:
	var best: float = -INF
	for s in slots:
		best = maxf(best, s.x)
	return best


func _min_slot_x(slots: PackedVector2Array) -> float:
	var best: float = INF
	for s in slots:
		best = minf(best, s.x)
	return best


func test_explicatio_right_anchored_holds_the_right_flank_in_place() -> void:
	# The asymmetric variant (Shift+B in SelectionManager): anchoring RIGHT should hold
	# the right-flank SLOT in its world position while the block widens entirely off
	# the LEFT flank, unlike the plain centred explicatio where both flanks move
	# outward symmetrically. Read the target SLOT geometry (soldier_world_slots),
	# not live soldier-body positions -- widening relabels which body occupies which
	# slot index, so a body's own eased position doesn't track "the right flank" the
	# way the slot it's walking toward does.
	#
	# For the same reason the flanks are picked GEOMETRICALLY, as the extreme slot
	# positions along the file axis, rather than by array index. Index frontage-1 named
	# the rightmost slot only while the file assignment was dealt in array order; a
	# reshape now deals it by lateral proximity, so that index is just some interior man.
	# The block's own left and right edges are what "the flank" means here, and they are
	# a property of the grid rather than of who is labelled where.
	# Staged by itself, with the ground its wing opens onto free: in the default battle the next
	# regiment stands on it, and the files stop short of him (LeavesRoom).
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.scenario = [{"team": 0, "type": "Archers", "x": 641.9, "y": 192.0, "count": 90,
			"facing": [0, 1], "formation": Unit.FORMATION_LOOSE}]
	add_child_autofree(battle)
	for _k in range(40):                      # spawn the armies and let the bodies settle
		await get_tree().physics_frame
	var target: Unit = _target_unit(get_tree())
	assert_not_null(target, "found a team-0 unit to reshape")
	if target == null:
		return

	var start_frontage: int = UnitFormation.frontage(target)
	var start_slots := target.soldier_world_slots(target.soldiers)
	# Anchor.RIGHT holds the block's own LOCAL +X edge (UnitFormation.frontage_anchor_shift
	# returns a negative shift for it), and this unit faces along +Y, which maps local +X onto
	# world -X. So the anchored flank is the world MINIMUM x edge, and the free one is the
	# maximum.
	var right_flank_start: float = _min_slot_x(start_slots)
	var left_flank_start: float = _max_slot_x(start_slots)
	battle.enqueue_file_double([target.uid], 1, UnitFormation.Anchor.RIGHT)   # asymmetric explicatio
	var new_frontage: int = UnitFormation.frontage(target)
	assert_eq(new_frontage, start_frontage * 2,
		"anchored explicatio still doubles the frontage like the centred variant")

	# The reshape is instantaneous in slot geometry (only the bodies ease at velocity),
	# so the target slots can be read immediately -- no need to step the sim first.
	# The block also gets SHALLOWER (halving ranks), so the front rank legitimately
	# sits at a different DEPTH (world Y here, since this unit faces along Y) -- that's
	# an expected side effect of ranks changing, not the anchor. The anchor is about
	# the LATERAL axis only, so compare X (the unit's file axis), not the full 2D point.
	var new_slots := target.soldier_world_slots(target.soldiers)
	var right_flank_end: float = _min_slot_x(new_slots)
	var left_flank_end: float = _max_slot_x(new_slots)

	assert_almost_eq(right_flank_end, right_flank_start, 0.5,
		"the anchored (right) flank slot's lateral position stays fixed as the block widens")
	assert_gt(absf(left_flank_end - left_flank_start), CENTRE_SETTLE_TOLERANCE_PX,
		"the opposite (left) flank slot's lateral position moves as the whole widen lands on that side")

	# The bodies still ease toward the new slots at velocity -- no teleport -- exactly
	# like the centred variant.
	var prev: PackedVector2Array = target._sim_soldier_pos.duplicate()
	var worst_step := 0.0
	for _i in range(90):                      # ~1.5 s to ease into the new block
		await get_tree().physics_frame
		worst_step = maxf(worst_step, _max_step(prev, target._sim_soldier_pos))
		prev = target._sim_soldier_pos.duplicate()
	assert_lt(worst_step, 6.0,
		"bodies ease into the anchored slots at velocity, no teleport (worst %.3f px)" % worst_step)


func test_explicatio_right_anchored_settles_with_the_front_held_and_body_centroid_shifted() -> void:
	# Regression test: SoldierBodies.couple() slides `position` toward the soldier bodies'
	# own centroid each tick to correct genuine off-formation drift (friendly-avoidance,
	# knockback). An anchored explicatio/duplicatio makes the TARGET slot centroid itself
	# sit away from `position` on purpose (frontage_anchor_offset) -- not drift to correct.
	# Before the fix, coupling misread that permanent, intentional gap as drift and kept
	# dragging `position` every tick right up until the bodies (separately easing onto the
	# anchored slots) caught up -- so by the time the bodies settled, `position` had been
	# pulled tens of world units off, and the render's selection ring (drawn at `position`)
	# visibly no longer centred on the widened block, even though the immediately-read slot
	# geometry (the sibling test above) looked correct the instant the order was issued.
	# The explicatio is now a drill in which `position` is read off the men rather than coupled
	# to them. This test steps the FULL sim and checks that the front rank stays on its line,
	# that `position` is the men's, and that the body centroid ends up off-centre across the
	# front (proving the widen is actually asymmetric in the live render, not just in the
	# instantaneous target math).
	#
	# The block stands alone, with room on its widening flank: the default battle's target (90
	# Archers in loose order, facing +Y, front line at y = 300), staged by itself in drill mode.
	# In the default battle its widened slots land about 175 wu inside the next regiment, whose
	# ground the widening files keep off (test_widens_beside_friends.gd).
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.scenario = [{"team": 0, "type": "Archers", "x": 641.9, "y": 192.0, "count": 90,
			"facing": [0, 1], "formation": Unit.FORMATION_LOOSE}]
	add_child_autofree(battle)
	for _k in range(40):                      # spawn the block and let the bodies settle
		await get_tree().physics_frame
	var target: Unit = _target_unit(get_tree())
	assert_not_null(target, "found a team-0 unit to reshape")
	if target == null:
		return

	var forward: Vector2 = target.facing
	var start_front: float = _front(target._sim_soldier_pos, forward)
	var start_bbox: Vector2 = _bbox(target._sim_soldier_pos)
	var start_centroid := Vector2.ZERO
	for p in target._sim_soldier_pos:
		start_centroid += p
	start_centroid /= float(target._sim_soldier_pos.size())

	battle.enqueue_file_double([target.uid], 1, UnitFormation.Anchor.RIGHT)   # asymmetric explicatio

	# Settle well past the ~1.5 s a plain widen needs (test above) -- the anchored case has
	# further to travel on the growing flank, so give it a generous margin.
	for _i in range(300):
		await get_tree().physics_frame

	# The explicatio is a drill (Unit._begin_explicatio): the front rank keeps its ground and the
	# regiment centre is read off the men, never dragged after them by the coupling.
	assert_almost_eq(_front(target._sim_soldier_pos, forward), start_front,
		0.25 * target.rank_pitch_wu(), "the front rank keeps its ground through an anchored widen")
	assert_lt(target.position.distance_to(target.explicatio_grid_position()), 0.01,
		"the regiment centre is read off its men")

	var end_centroid := Vector2.ZERO
	for p in target._sim_soldier_pos:
		end_centroid += p
	end_centroid /= float(target._sim_soldier_pos.size())
	var end_bbox: Vector2 = _bbox(target._sim_soldier_pos)

	# The widened block is measurably wider than it started (more files).
	assert_gt(end_bbox.x, start_bbox.x + CENTRE_SETTLE_TOLERANCE_PX,
		"the anchored widen genuinely broadens the block's world footprint")
	# An anchored widen is NOT a plain centred widen: the body centroid must shift ACROSS the
	# front by a real amount (half the width gained, landing on the un-anchored flank). Any
	# explicatio moves the centroid forward as the block grows shallower with its front held,
	# so only the shift across the front tells the anchor's asymmetry apart.
	var across := Vector2(-forward.y, forward.x)
	assert_gt(absf((end_centroid - start_centroid).dot(across)), CENTRE_SETTLE_TOLERANCE_PX,
		"the anchored widen visibly shifts the soldiers' own centroid across the front " +
		"(a plain centred widen would not) -- this is the render-visible asymmetry the " +
		"anchor is FOR")
