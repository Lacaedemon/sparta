extends GutTest
## Ground friction in the shove (terrain step 3): each man's push and hold are bounded by
## his own ground's foot friction, read through GroundField.foot_friction_at. Firm ground
## (1.0) leaves every product exactly as it was, so an all-firm map replays bit-identical.

const TOL: float = 1e-4


func before_each() -> void:
	Replay.rng.seed = 12345
	GroundField.active = null


func after_each() -> void:
	GroundField.active = null


func _slick_ground(friction: float) -> Dictionary:
	return {"id": "slick", "name": "slick", "terrain_factor": 1.0, "water_depth": 0.0,
			"obstacle_spacing": 0.0, "foot_friction": friction}


## A field of firm ground with `rect` laid in ground of the given friction.
func _field_with(rect: Rect2, friction: float) -> GroundField:
	var field := GroundField.new(GroundTypes.default_ground())
	field.add_rect(rect, _slick_ground(friction))
	return field


# --- the friction anchor -----------------------------------------------------------------

func test_firm_footing_is_exactly_the_old_anchor() -> void:
	for moving in [false, true]:
		assert_eq(SoldierCombat.anchor_capacity(70.0, 0.4, moving, 1.0),
				SoldierCombat.anchor_capacity(70.0, 0.4, moving), "1.0 changes nothing")
	assert_eq(SoldierCombat.prone_chance(900.0, 70.0, 0.4, false, 1.0),
			SoldierCombat.prone_chance(900.0, 70.0, 0.4, false), "prone chance unchanged on firm ground")


func test_anchor_scales_with_foot_friction() -> void:
	var firm: float = SoldierCombat.anchor_capacity(70.0, 0.0, false, 1.0)
	assert_almost_eq(SoldierCombat.anchor_capacity(70.0, 0.0, false, 0.5), 0.5 * firm, TOL,
			"half the grip holds half the shove")
	assert_eq(SoldierCombat.anchor_capacity(70.0, 0.0, false, -1.0), 0.0,
			"negative friction is treated as none, never a negative anchor")


func test_slick_ground_lets_more_of_a_shove_through() -> void:
	var firm: Array[float] = SoldierCombat.partition_impulse(2000.0, 70.0, 0.0, false, 1.0)
	var slick: Array[float] = SoldierCombat.partition_impulse(2000.0, 70.0, 0.0, false, 0.5)
	assert_lt(slick[0], firm[0], "slick feet anchor less of the blow")
	assert_gt(slick[1], firm[1], "and more of it slides the man")
	assert_gt(SoldierCombat.translational_impulse(2000.0, 70.0, 0.0, false, 0.5),
			SoldierCombat.translational_impulse(2000.0, 70.0, 0.0, false, 1.0),
			"the translational surplus grows as the footing weakens")


func test_slick_ground_fells_a_man_sooner() -> void:
	var firm: float = SoldierCombat.prone_chance(2500.0, 70.0, 0.0, false, 1.0)
	var slick: float = SoldierCombat.prone_chance(2500.0, 70.0, 0.0, false, 0.5)
	assert_gt(slick, firm, "a man in bog goes down from a blow that leaves him standing on firm ground")


# --- reading the ground -------------------------------------------------------------------

func test_foot_friction_is_firm_with_no_battle_ground() -> void:
	assert_eq(GroundField.foot_friction_at(Vector2(5, 5)), 1.0, "no field: firm ground")


func test_foot_friction_reads_the_ground_under_the_man() -> void:
	GroundField.active = _field_with(Rect2(0, 0, 10, 10), 0.4)
	assert_almost_eq(GroundField.foot_friction_at(Vector2(5, 5)), 0.4, TOL, "inside the patch")
	assert_eq(GroundField.foot_friction_at(Vector2(50, 50)), 1.0, "firm ground outside it")


# --- end to end through SoldierMelee.resolve ----------------------------------------------

func _make_engaged_unit(max_soldiers: int, pos: Vector2, face: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = max_soldiers
	add_child_autofree(u)
	u.position = pos
	u.facing = face
	u.set_formation(Unit.FORMATION_TIGHT)
	u.state = Unit.State.FIGHTING
	u.tick_engaged(0.1)
	u.seed_sim_soldiers()
	return u


## Strike once, attacker above facing down and defender below facing up (the
## knockback-focus tests' geometry), and return the defender's fastest body speed.
## `bog` names whose men stand in ground of `friction`: "", "attacker" or "defender".
## The two blocks' ranks interleave in y, so the bog is a small patch under each of
## that side's men rather than one band.
func _shove_speed(bog: String, friction: float, braced: bool) -> float:
	Replay.rng.seed = 12345
	var attacker := _make_engaged_unit(12, Vector2(0, 0), Vector2.DOWN)
	var defender := _make_engaged_unit(12, Vector2(0, 10), Vector2.UP)
	if not braced:
		defender.order_mode = Unit.ORDER_SKIRMISH
	for i in range(defender._sim_soldier_hp.size()):
		defender._sim_soldier_hp[i] = 9999.0
	GroundField.active = null
	if bog != "":
		var field := GroundField.new(GroundTypes.default_ground())
		var side: Unit = attacker if bog == "attacker" else defender
		for p in side._sim_soldier_pos:
			field.add_rect(Rect2(p - Vector2(0.5, 0.5), Vector2(1, 1)), _slick_ground(friction))
		GroundField.active = field
	SoldierMelee.resolve(attacker, [defender])
	GroundField.active = null
	var top: float = 0.0
	for v in defender._sim_body_vel:
		top = maxf(top, v.length())
	return top


func test_a_braced_file_in_bog_holds_less_of_a_shove() -> void:
	var firm: float = _shove_speed("", 1.0, true)
	var boggy: float = _shove_speed("defender", 0.05, true)
	assert_eq(firm, 0.0, "on firm ground the braced file absorbs the blow")
	assert_gt(boggy, firm, "the file's slick footing absorbs less of the same blow")


func test_an_attacker_in_bog_shoves_weakly() -> void:
	var firm: float = _shove_speed("", 1.0, false)
	var boggy: float = _shove_speed("attacker", 0.3, false)
	assert_gt(firm, 0.0, "the strike shoves the unbraced defender on firm ground")
	assert_lt(boggy, firm, "a man with no grip cannot put his weight into the blow")
