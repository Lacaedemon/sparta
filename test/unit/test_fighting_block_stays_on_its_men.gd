extends GutTest
## A block at grips with a foe stands where its men stand (GivingGround.read_off_men): it does not run
## on while they are held up, and the men at blows, sent to other places along its front, do not lead
## it off, nor do the men stepping up behind one who has fallen draw it back (SteppingUp).

const DELTA: float = 1.0 / 60.0


func _block(team: int, n: int, mounted: bool = true) -> Unit:
	var u: Unit = Unit.new()
	u.team = team
	u.is_cavalry = mounted
	u.max_soldiers = n
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	return u


## A troop of 56 fighting two foes who touch the outer end of its front.
func _troop_met_at_one_end() -> Unit:
	var u: Unit = _block(0, 56)
	u.seed_sim_soldiers()
	u.state = Unit.State.FIGHTING
	u.tick_engaged(DELTA)
	var foe: Unit = _block(1, 2, false)
	foe.seed_sim_soldiers()
	var end := Vector2(-INF, -INF)
	for p in u._sim_soldier_pos:
		end = Vector2(maxf(end.x, p.x), maxf(end.y, p.y))
	var off: float = u.soldier_body_radius() + foe.soldier_body_radius()
	foe._sim_soldier_pos = PackedVector2Array([end + Vector2(off, 0.0), end + Vector2(off, -2.0 * off)])
	foe.position = end + Vector2(off, 0.0)
	return u


func test_a_step_its_men_could_not_take_is_taken_back() -> void:
	var u: Unit = _troop_met_at_one_end()
	assert_true(u.is_engaged(), "the troop is at grips")
	var stood: Vector2 = u.position
	u.position += Vector2(3.0, 8.0)
	SoldierBodies.couple(u, DELTA)
	assert_almost_eq(u.position, stood, Vector2(0.01, 0.01), "no man has moved, so the troop has not")


func test_men_sent_along_the_front_do_not_lead_the_block_off() -> void:
	var u: Unit = _troop_met_at_one_end()
	SoldierBodies.step(u, DELTA)
	SoldierBodies.couple(u, DELTA)
	var stood: Vector2 = u.position
	var sent: PackedInt32Array = GivingGround.men_at_blows(u)
	assert_between(sent.size(), 1, u.soldiers - 1, "some of its men are at blows")
	for i in sent:
		u._sim_soldier_pos[i] += Vector2(-20.0, 0.0)
	SoldierBodies.couple(u, DELTA)
	assert_almost_eq(u.position, stood, Vector2(0.5, 0.5), "the rest stand, and the troop with them")


func test_a_block_whose_men_are_all_at_blows_goes_by_all_of_them() -> void:
	var u: Unit = _troop_met_at_one_end()
	var all := PackedInt32Array(range(u.soldiers))
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in all:
		u._sim_soldier_pos[i] += Vector2(4.0, 0.0)
	var stood: Vector2 = u.position
	GivingGround.read_off_men(u, slots, DELTA, Vector2.ZERO, all)
	assert_almost_eq(u.position, stood + Vector2(4.0, 0.0), Vector2(0.01, 0.01))


func test_nobody_is_at_blows_out_of_a_fight() -> void:
	var u: Unit = _block(0, 24, false)
	u.seed_sim_soldiers()
	SoldierBodies.step(u, DELTA)
	assert_eq(GivingGround.men_at_blows(u).size(), 0)


## A front man falls: the men behind him in his file step up, and the block keeps its ground.
func test_a_block_that_loses_a_front_man_keeps_its_ground() -> void:
	var u: Unit = _troop_met_at_one_end()
	SoldierBodies.step(u, DELTA)
	SoldierBodies.couple(u, DELTA)
	var stood: Vector2 = u.position
	var fallen: int = 0
	for i in range(u.soldiers):
		if u._sim_soldier_pos[i].y > u._sim_soldier_pos[fallen].y + 1.0:
			fallen = i   # a man of the front rank
	u._sim_soldier_hp[fallen] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u.soldiers, 55, "he has fallen")
	assert_gte(u._couple_transit.count(1), 5, "the men behind him are stepping up")
	SoldierBodies.couple(u, DELTA)
	assert_almost_eq(u.position, stood, Vector2(0.01, 0.01), "and the troop has not given ground")
	for _t in range(240):
		u.state = Unit.State.FIGHTING
		u.tick_engaged(DELTA)
		SoldierBodies.step(u, DELTA)
		SoldierBodies.couple(u, DELTA)
	assert_eq(u._couple_transit.count(1), 0, "they have all come up")
	assert_almost_eq(u.position, stood, Vector2(0.5, 0.5), "and it stands where it stood")


## The file at one end of the front is lost, last man and all: the middle of the front rank moves along
## it, but nobody left has a new place to go to, and the block goes on by all of them.
func test_nobody_steps_up_as_the_last_man_of_an_end_file_falls() -> void:
	var u: Unit = _block(0, 48, false)
	u.disciplined = true
	u.file_major_reform_mode = Unit.ReformMode.FILE_MAJOR
	u.seed_sim_soldiers()
	var end: float = -INF
	for p in u._sim_soldier_pos:
		end = maxf(end, p.x)
	var file := PackedInt32Array()
	for i in range(u.soldiers):
		if u._sim_soldier_pos[i].x > end - 1.0:
			file.append(i)
	assert_between(file.size(), 2, 12, "setup: one file")
	var before: PackedVector2Array = SteppingUp.places(u, u.soldiers)
	for i in file:
		u._sim_soldier_hp[i] = 0.0
	SoldierMelee.reap(u, null)
	u._couple_transit = PackedByteArray()
	u._couple_transit_until_tick = -1
	SteppingUp.note(u, before, file, 1.0)
	assert_eq(u._couple_transit.count(1), 0)


func test_a_block_that_loses_nobody_has_nobody_stepping_up() -> void:
	var u: Unit = _troop_met_at_one_end()
	assert_false(SteppingUp.has_fallen(u))
	var places: PackedVector2Array = SteppingUp.places(u, u.soldiers)
	SteppingUp.note(u, places, PackedInt32Array(), 1.0)
	assert_eq(u._couple_transit.size(), 0)
	SteppingUp.note(u, places.slice(1), PackedInt32Array(), 1.0)
	assert_eq(u._couple_transit.size(), 0, "nor one whose men are not those counted before")
