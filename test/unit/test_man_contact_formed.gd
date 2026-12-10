extends GutTest
## Contact between two formed units, read off the men (ManContact, Unit._refresh_enemy_contact): a
## unit is in contact while a foe man stands within the longer of the two men's weapon reach of one
## of its men, or touches him, wherever the two regiments' centres stand.

const AT := Vector2(500, 500)
## Far enough apart that the regiments' own contact range never reaches: only the men can decide.
const APART := Vector2(0, 600)


func _unit(team: int, at: Vector2, man_at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 1
	add_child_autofree(u)
	u.team = team
	u.position = at
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] = man_at
	return u


func _contact(u: Unit) -> bool:
	u._refresh_enemy_contact()
	return u._in_enemy_contact


## Whether the pair, with the foe man `d` wu straight ahead of ours, is in contact as each side reads
## it, marked afresh: [ours, foe].
func _at(ours: Unit, foe: Unit, d: float) -> Array[bool]:
	foe._sim_soldier_pos[0] = ours._sim_soldier_pos[0] + Vector2(0, d)
	ManContact.mark([ours, foe])
	return [_contact(ours), _contact(foe)]


func test_two_front_ranks_in_reach_are_in_contact_however_far_apart_the_centres() -> void:
	# The gentle case: two blocks closing at a walk, their front men just inside a spear's reach
	# while the centres of the two deep blocks still stand far apart.
	var ours := _unit(0, AT, AT + APART * 0.5)
	var foe := _unit(1, AT + APART, AT + APART)
	var reach: float = maxf(ours.soldier_reach(), foe.soldier_reach())
	assert_eq(_at(ours, foe, reach + 1.0), [false, false] as Array[bool], "a wu past the reach, neither is")
	assert_eq(_at(ours, foe, reach - 1.0), [true, true] as Array[bool], "a wu inside it, both are")
	assert_false(ours._holds_rout, "and a formed man holding a formed man holds no rout")
	assert_false(foe._holds_rout, "either way round")


func test_contact_switches_once_at_the_longer_reach_whichever_way_the_men_move() -> void:
	# Monotone and memoryless: stepping the foe man out from touching to twice the reach and back in,
	# contact holds up to the longer of the two reaches and not past it, the same answer at each
	# distance on the way out and on the way in (no hysteresis), and the same for both sides.
	var ours := _unit(0, AT, AT + APART * 0.5)
	var foe := _unit(1, AT + APART, AT + APART)
	ours.attack_range = 26.0
	foe.attack_range = 48.0
	var reach: float = maxf(maxf(ours.soldier_reach(), foe.soldier_reach()),
			ours.soldier_body_radius() + foe.soldier_body_radius())
	var out: Array[bool] = []
	var d: float = 0.0
	while d <= 2.0 * reach:
		var seen: Array[bool] = _at(ours, foe, d)
		assert_eq(seen[0], seen[1], "both sides read the pair alike at %.1f wu" % d)
		assert_eq(seen[0], d <= reach, "in contact at %.1f wu exactly when within the reach %.1f" % [d, reach])
		out.append(seen[0])
		d += 0.5
	for i in range(out.size() - 1, -1, -1):
		assert_eq(_at(ours, foe, i * 0.5)[0], out[i], "the same answer at %.1f wu on the way back" % (i * 0.5))
