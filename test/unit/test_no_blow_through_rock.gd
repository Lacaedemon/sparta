extends GutTest
## A weapon does not pass through impassable ground: a man strikes the nearest foe with open ground
## between them, and two units with rock between all their men are not in contact
## (GrownRock.bare_rock, read by SoldierMelee.resolve_men and ManReach).

const AT := Vector2(500, 500)
const FIELD := Rect2(0, 0, 1000, 1000)
## A wall 10 wu thick that lies 5 wu ahead of a man at AT.
const WALL := Rect2(400, 485, 200, 10)

var _field_before: PathField


func before_each() -> void:
	_field_before = PathField.active


func after_each() -> void:
	PathField.active = _field_before


func _lay_rock(rect: Rect2) -> void:
	PathField.active = PathField.new(FIELD)
	PathField.active.block_rect(rect)


## A unit of one man at each of `men`, or with none given a block of `count` in its ranks at AT.
func _unit(team: int, men: Array[Vector2], count: int = 0) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = maxi(count, men.size())
	u.team = team
	add_child_autofree(u)
	u.position = AT
	u.facing = Vector2.UP
	u.seed_sim_soldiers()
	for i in range(men.size()):
		u._sim_soldier_pos[i] = men[i]
	return u


## Man 0 of `u` strikes at `foe` 40 times, long enough for some blow to land. Whether he struck.
func _strikes(u: Unit, foe: Unit) -> bool:
	var foes: Array[Unit] = [foe]
	var any := false
	for _k in range(40):
		any = SoldierMelee.resolve_men(u, PackedInt32Array([0]), foes) or any
	return any


func test_a_man_strikes_no_foe_beyond_a_thin_wall() -> void:
	var man := _unit(0, [AT])
	var foe := _unit(1, [AT + Vector2(0, -24)])
	assert_gt(man.soldier_reach(), 24.0, "setup: the foe stands within his reach")
	_lay_rock(WALL)
	var before: float = foe._sim_soldier_hp[0]
	assert_false(_strikes(man, foe), "rock lies between them")
	assert_eq(foe._sim_soldier_hp[0], before, "the foe takes no wound")
	PathField.active = null
	assert_true(_strikes(man, foe), "on open ground he strikes him")


func test_a_man_passes_over_a_nearer_foe_behind_the_wall() -> void:
	var man := _unit(0, [AT])
	var foe := _unit(1, [AT + Vector2(0, -20), AT + Vector2(0, 24)])
	foe._sim_soldier_hp[0] = 1000.0
	foe._sim_soldier_hp[1] = 1000.0
	_lay_rock(WALL)
	assert_true(_strikes(man, foe))
	assert_eq(foe._sim_soldier_hp[0], 1000.0, "the nearer one stands behind the wall")
	assert_lt(foe._sim_soldier_hp[1], 1000.0, "the one in the open is struck")


func test_men_pressed_against_the_same_rock_face_still_fight() -> void:
	var man := _unit(0, [AT])
	var foe := _unit(1, [AT + Vector2(20, 0)])
	_lay_rock(Rect2(400, 480, 200, 20))   # both stand on its near face
	assert_true(_strikes(man, foe), "the line between them runs along the rock, not through it")


func test_men_do_not_strike_a_foe_walled_off_inside_their_own_ranks() -> void:
	var block := _unit(0, [] as Array[Vector2], 40)
	block.frontage_override = 4   # ten ranks deep, so its middle lies behind the men who strike
	block.state = Unit.State.FIGHTING
	block.tick_engaged(0.1)
	block.seed_sim_soldiers()
	var mid: Vector2 = InteriorStrikeFootprint.live_centre(block)
	var foe := _unit(1, [mid + Vector2(1.0, 1.0)])
	foe.position = mid
	var foes: Array[Unit] = [foe]
	var front: PackedInt32Array = block.engaged_soldier_indices(block._sim_soldier_pos.size())
	var none := PackedVector2Array()
	_lay_rock(Rect2(mid - Vector2(3, 3), Vector2(8, 8)))
	assert_false(SoldierMelee.resolve_men(block, front, foes, none), "rock lies all round him")
	PathField.active = null
	assert_true(SoldierMelee.resolve_men(block, front, foes, none), "in the open they strike him")


func test_units_with_a_wall_between_their_men_are_not_in_contact() -> void:
	var ours := _unit(0, [AT])
	var foe := _unit(1, [AT + Vector2(0, -24)])
	foe.position = AT + Vector2(0, -24)
	_lay_rock(WALL)
	ManContact.mark([ours, foe])
	assert_false(ours.in_melee_contact(foe, 100.0, 576.0), "no man can reach another")
	ours._refresh_enemy_contact()
	assert_false(ours._in_enemy_contact)
	PathField.active = null
	ManContact.mark([ours, foe])
	assert_true(ours.in_melee_contact(foe, 100.0, 576.0), "on open ground they are")
