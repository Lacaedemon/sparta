extends GutTest
## A man on his way back to his place by himself goes round the rock in his way (WayHome), a rider from
## a chase and a man of a rallied unit alike, and counts as home at the edge of rock his place lies in.

const COUNT := 12
const TICK := 1.0 / 60.0
const MAN := 4
const FIELD := Rect2(0, 0, 1000, 1000)

var _tick: int


func before_each() -> void:
	_tick = SoldierFlight.tick


func after_each() -> void:
	SoldierFlight.tick = _tick
	PathField.active = null


func _rock(at: Rect2) -> PathField:
	var field := PathField.new(FIELD)
	field.block_rect(at)
	return field


## Twelve men in their places at (500, 500) facing up the field, one of them, `man`, sent back from `at`.
func _unit(horse: bool, at: Vector2, man: int = MAN) -> Unit:
	var u := Unit.new()
	add_child_autofree(u)
	u.is_cavalry = horse
	u.max_soldiers = COUNT
	u.soldiers = COUNT
	u.position = Vector2(500, 500)
	u.facing = Vector2.UP
	SoldierBodies.seed(u)
	u._sim_riding_back = PackedByteArray()
	u._sim_riding_back.resize(COUNT)
	u._sim_riding_back[man] = 1
	u._sim_soldier_pos[man] = at
	return u


func _home_after(u: Unit, ticks: int, man: int = MAN) -> int:
	for t in range(ticks):
		SoldierFlight.tick += 1
		SoldierBodies.step(u, TICK)
		SoldierPursuitStep.come_back(u, COUNT, u.soldier_world_slots(COUNT))
		if not SoldierPursuitStep.riding_back(u, man):
			return t
	return -1


func test_a_man_goes_round_the_rock_between_him_and_his_place() -> void:
	for horse in [true, false]:
		PathField.active = _rock(Rect2(400, 300, 260, 40))
		# Afoot a man of the second rank: the others keep on the man who leads the right-hand file.
		var man: int = MAN if horse else 6
		var u: Unit = _unit(horse, Vector2(500, 180), man)
		var place: Vector2 = u.soldier_world_slots(COUNT)[man]
		assert_ne(SoldierKeepingGuide.guide_of(u) if not horse else -1, man, "setup: he is not the guide")
		assert_gt(_home_after(u, 3000, man), 0, "he comes home, on a horse: %s" % horse)
		assert_lt(u._sim_soldier_pos[man].distance_to(place), u.soldier_body_radius() + 1.0,
				"and stands in his place")
		assert_true(u._sim_rounds.is_empty(), "nobody is on his way, so nothing is kept of it")


func test_a_place_inside_rock_is_reached_at_its_edge() -> void:
	var u: Unit = _unit(true, Vector2(500, 180))
	var place: Vector2 = u.soldier_world_slots(COUNT)[MAN]
	var rock := Rect2(place - Vector2(60, 30), Vector2(120, 70))
	PathField.active = _rock(rock)
	var edge: Vector2 = WayHome.open_ground(u, PathField.active, place)
	assert_false(rock.has_point(edge), "the ground he makes for is open")
	u._sim_soldier_pos[MAN] = edge
	assert_true(WayHome.is_home(u, MAN, place), "standing there he is home")
	u._sim_soldier_pos[MAN] = edge + Vector2(0, -40)
	assert_false(WayHome.is_home(u, MAN, place), "and short of it he is not")


func test_open_ground_changes_nothing() -> void:
	var u: Unit = _unit(true, Vector2(500, 180))
	var place: Vector2 = u.soldier_world_slots(COUNT)[MAN]
	var straight := Vector2(1, 2)
	PathField.active = null
	assert_eq(WayHome.leg(u, MAN, place, straight), straight, "no field")
	PathField.active = _rock(Rect2(20, 20, 50, 50))
	SoldierFlight.tick = u.rout_reaction_ticks() * 50 - MAN
	assert_eq(WayHome.leg(u, MAN, place, straight), straight, "rock, but not in his way")
	u._sim_riding_back[MAN] = 0
	PathField.active = _rock(Rect2(400, 300, 260, 40))
	assert_eq(WayHome.leg(u, MAN, place, straight), straight, "nor is a man in the ranks led round it")


func test_he_looks_for_his_way_once_a_reaction_time() -> void:
	PathField.active = _rock(Rect2(400, 300, 260, 40))
	var u: Unit = _unit(true, Vector2(500, 180))
	var place: Vector2 = u.soldier_world_slots(COUNT)[MAN]
	var straight: Vector2 = place - u._sim_soldier_pos[MAN]
	SoldierFlight.tick = u.rout_reaction_ticks() * 50 - MAN + 1
	assert_eq(WayHome.leg(u, MAN, place, straight), straight, "between looks he rides on as he was")
	SoldierFlight.tick = u.rout_reaction_ticks() * 51 - MAN
	var leg: Vector2 = WayHome.leg(u, MAN, place, straight)
	var corner: Vector2 = u._sim_rounds[MAN]
	assert_ne(corner, WayHome.STRAIGHT, "when he looks he finds the corner")
	assert_gt(leg.length(), straight.length(), "the way he has left is longer than the straight one")
	SoldierFlight.tick += 1
	assert_eq(WayHome.leg(u, MAN, place, straight), leg, "and he keeps to it")
	u._sim_soldier_pos[MAN] = corner
	WayHome.leg(u, MAN, place, straight)
	assert_ne(u._sim_rounds[MAN], corner, "at the corner he looks for the next leg at once")
	WayHome.sets_off(u, MAN)
	assert_eq(u._sim_rounds[MAN], WayHome.STRAIGHT, "a man who sets off anew has not looked yet")


func test_a_man_with_no_way_home_steers_straight() -> void:
	var wall: PathField = _rock(Rect2(0, 300, 1000, 40))
	assert_eq(WayHome.next_corner(wall, Vector2(500, 180), Vector2(500, 500), 5.0), WayHome.STRAIGHT)


func test_men_who_join_wipe_nobodys_way() -> void:
	PathField.active = _rock(Rect2(400, 300, 260, 40))
	var u: Unit = _unit(false, Vector2(500, 180))
	var place: Vector2 = u.soldier_world_slots(COUNT)[MAN]
	SoldierFlight.tick = u.rout_reaction_ticks() * 50 - MAN
	WayHome.leg(u, MAN, place, Vector2.DOWN)
	var corner: Vector2 = u._sim_rounds[MAN]
	assert_ne(corner, WayHome.STRAIGHT, "setup: he has a corner to go round")
	u._sim_soldier_pos.append(Vector2(500, 600))   # a man of a reserve joins
	SoldierFlight.tick += 1
	WayHome.leg(u, MAN, place, Vector2.DOWN)
	assert_eq(u._sim_rounds[MAN], corner, "he keeps to it")
	assert_eq(u._sim_rounds[COUNT], WayHome.STRAIGHT, "and the newcomer has none")
