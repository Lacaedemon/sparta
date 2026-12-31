extends GutTest
## A block shot at from out of reach holds the ground it stands on as its front men fall: the men
## behind each step up to the front rank, and the front rank does not go back to meet them.

const DT := 1.0 / 60.0
const FILES := 6

var _old_path: PathField


func before_each() -> void:
	_old_path = PathField.active
	PathField.active = null


func after_each() -> void:
	PathField.active = _old_path


## A squadron facing down the field, each rider in his place, the middle of its front rank at y 0.
func _squadron(ranks: int) -> Unit:
	var u := Unit.new()
	u.max_soldiers = FILES * ranks
	u.is_cavalry = true
	add_child_autofree(u)
	u.file_pitch = 1.0 * WorldScale.WU_PER_M
	u.rank_pitch = 3.0 * WorldScale.WU_PER_M
	u.facing = Vector2.DOWN
	u.frontage_override = FILES
	u.position = Vector2(0.0, -0.5 * (ranks - 1) * u.rank_pitch_wu())
	u.seed_sim_soldiers()
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(slots.size()):
		u._sim_soldier_pos[i] = slots[i]
	return u


## The riders of the foremost rank of `u`.
func _front_men(u: Unit) -> Array:
	var out: Array = []
	for i in range(u._sim_soldier_pos.size()):
		if u._sim_soldier_pos[i].y > -1.0:
			out.append(i)
	return out


func _shoot(u: Unit, fallen: Array) -> void:
	var bowmen := Unit.new()
	bowmen.max_soldiers = 10
	bowmen.team = 1
	add_child_autofree(bowmen)
	bowmen.seed_sim_soldiers()
	for i: int in fallen:
		u._sim_soldier_hp[i] = 0.0
	SoldierMelee.reap(u, bowmen)


func _foremost(u: Unit) -> float:
	var y := -INF
	for p in u._sim_soldier_pos:
		y = maxf(y, p.y)
	return y


func _hold(u: Unit, ticks: int) -> void:
	for i in range(ticks):
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)


func test_the_front_rank_stands_where_it_stood_as_a_man_steps_up() -> void:
	var u := _squadron(4)
	var stood: Vector2 = u.position
	_shoot(u, [_front_men(u)[2]])
	_hold(u, 300)
	assert_eq(u.soldiers, 4 * FILES - 1, "setup: one has fallen")
	assert_lt(u.position.distance_to(stood), 1.0, "the squadron has not moved")
	assert_eq(_front_men(u).size(), FILES, "another rider has his place in the front rank")
	assert_lt(_foremost(u), 1.0, "and none stands ahead of it")


func test_a_whole_front_rank_lost_is_made_good_from_behind() -> void:
	var u := _squadron(4)
	var stood: Vector2 = u.position
	_shoot(u, _front_men(u))
	assert_lt(_foremost(u), -0.5 * u.rank_pitch_wu(), "setup: the front rank is gone")
	_hold(u, 400)
	assert_eq(_front_men(u).size(), FILES, "the riders behind stand where it stood")
	assert_lt(_foremost(u), 1.0, "and none ahead of it")
	assert_almost_eq(u.position.y - stood.y, 0.5 * u.rank_pitch_wu(), 1.0,
			"so the middle of the shorter squadron lies half a rank nearer the front")


func test_a_shove_still_moves_a_squadron_that_has_lost_a_man() -> void:
	var u := _squadron(4)
	var stood: Vector2 = u.position
	_shoot(u, [_front_men(u)[2]])
	for i in range(u._sim_soldier_pos.size()):
		u._sim_soldier_pos[i] += Vector2(30.0, 0.0)
	_hold(u, 60)
	assert_gt(u.position.x - stood.x, 5.0, "it goes with its men")
