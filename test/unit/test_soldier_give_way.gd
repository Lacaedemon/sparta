extends GutTest
## SoldierGiveWay in the same-unit contact pass (SoldierBodies._standoff_pairs): a man pressed
## against impassable terrain cannot give way, so the man closing on him takes the whole stopping of
## their closing, and a rider galloping up behind him does not ride into him.

const AT := Vector2(500, 500)
const DT := 1.0 / 60.0
const ROCK := Rect2(600, 0, 200, 2000)

var _old_field: PathField


func before_each() -> void:
	_old_field = PathField.active
	var field := PathField.new(Rect2(0, 0, 2000, 2000))
	field.block_rect(ROCK)
	PathField.active = field


func after_each() -> void:
	PathField.active = _old_field


func _riders() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 2
	add_child_autofree(u)
	u.position = AT
	u.is_cavalry = true
	u.seed_sim_soldiers()
	return u


## Man 0 on the rock's face (where the terrain backstop leaves him), man 1 `gap` behind him.
func _place(u: Unit, gap: float) -> void:
	var face: float = ROCK.position.x - u.soldier_body_radius()
	u._sim_soldier_pos[0] = Vector2(face, AT.y)
	u._sim_soldier_pos[1] = Vector2(face - gap, AT.y)


func test_the_man_closing_on_a_man_held_by_terrain_takes_the_whole_stop() -> void:
	var u := _riders()
	_place(u, 0.4 * u.soldier_body_radius())   # inside the contact band
	u._sim_body_vel[0] = Vector2.ZERO
	u._sim_body_vel[1] = Vector2(100.0, 0)   # closing on him
	var shove: PackedVector2Array = SoldierBodies.standoff_free(u, 2, 1000.0)
	assert_almost_eq(shove[0] + shove[1], Vector2(-100.0, 0), Vector2(0.001, 0.001),
			"the held man's half of the stopping passes to the man closing on him")
	u._sim_soldier_pos[0].x -= 1.0   # off the rock's face: he can give way
	u._sim_soldier_pos[1].x -= 1.0
	shove = SoldierBodies.standoff_free(u, 2, 1000.0)
	assert_almost_eq(shove[0] + shove[1], Vector2.ZERO, Vector2(0.001, 0.001),
			"a man free to give way takes his half")


func test_a_rider_galloping_up_behind_a_man_held_by_terrain_stays_off_him() -> void:
	var u := _riders()
	var two: float = 2.0 * u.soldier_body_radius()
	_place(u, 3.0 * two)
	u.state = Unit.State.MOVING   # riding back to places far off: the walking push and the band
	var far := PackedVector2Array([AT + Vector2(-600, 0), AT + Vector2(-600, 40)])
	var cap: float = u.move_speed * u.superphysical_speed_frac
	var closest: float = INF
	for t in range(120):
		u._sim_body_vel[0] = Vector2.ZERO   # standing at the rock's face
		u._sim_body_vel[1] = Vector2(u.move_speed, 0)   # galloping up behind him
		var guard: Dictionary = SoldierBodies._terrain_entry_guard(u, 2)
		var shove: PackedVector2Array = SoldierBodies._separate_same_unit(u, 2, far,
				PackedByteArray(), DT)
		for i in range(2):
			var s: Vector2 = shove[i] if not shove.is_empty() else Vector2.ZERO
			u._sim_soldier_pos[i] += SoldierBodies.with_contact(u._sim_body_vel[i], s, cap) * DT
		SoldierBodies._keep_out_of_terrain(u, 2, guard, DT)
		closest = minf(closest, u._sim_soldier_pos[0].distance_to(u._sim_soldier_pos[1]))
	var floor_gap: float = two * DemoDefects.OVERLAP_BODY_FRAC
	assert_gte(closest, floor_gap,
			"never inside the overlap verdict's floor (%.2f against %.2f)" % [closest, floor_gap])


func test_terrain_holds_a_man_a_hair_inside_its_face_and_either_face_at_a_corner() -> void:
	var inside := ROCK.position + Vector2(0.001, 100.0)   # nearest the west face, a hair in
	assert_eq(SoldierGiveWay.terrain_hold(inside, Vector2.RIGHT, ROCK), 1.0, "held into the face")
	assert_eq(SoldierGiveWay.terrain_hold(inside, Vector2.LEFT, ROCK), 0.0, "free away from it")
	var corner := ROCK.position   # on the west and north faces at once
	assert_eq(SoldierGiveWay.terrain_hold(corner, Vector2.RIGHT, ROCK), 1.0, "the west face holds")
	assert_eq(SoldierGiveWay.terrain_hold(corner, Vector2.DOWN, ROCK), 1.0, "and so does the north")
	assert_eq(SoldierGiveWay.terrain_hold(corner + Vector2(-0.001, 0), Vector2.RIGHT, ROCK), 0.0,
			"off the rect, nothing holds him")
