extends GutTest
## A unit looking round the field skips what cannot change the answer: the foe it picks
## (UnitTargeting.nearest_enemy_to), the contact it finds (Unit._refresh_enemy_contact) and the distance its tier
## is judged by (TierGaps.nearest) are those of asking every foe everything, on many fields drawn at random.

const FIELDS := 45

var _rng := RandomNumberGenerator.new()


func before_each() -> void:
	_rng.seed = 40404


## Units of both teams, some far blocks with no men out, some routing, horse and archers among them, close
## enough together that many are in reach of each other. `spread` is how wide the field is (wu). With
## `unmarked`, nobody's men were marked this tick: every pair is measured between the regiments.
func _field(spread: float, unmarked: bool = false) -> Array[Unit]:
	var out: Array[Unit] = []
	for k in range(10):
		var u := Unit.new()
		u.team = k % 2
		u.max_soldiers = [6, 24, 90][_rng.randi_range(0, 2)]
		u.attack_range = [20.0, 45.0, 90.0][_rng.randi_range(0, 2)]
		u.is_cavalry = _rng.randf() < 0.2
		u.is_ranged = not u.is_cavalry and _rng.randf() < 0.3
		u.detection_range = [40.0, 150.0][_rng.randi_range(0, 1)]
		u.frontage_override = [0, 5][_rng.randi_range(0, 1)]   # some stand deep
		add_child_autofree(u)
		u.position = Vector2(_rng.randf_range(0.0, spread), _rng.randf_range(0.0, spread))
		# Half of them face the foe's side, as two lines meeting do; the rest stand any way.
		u.facing = [Vector2.DOWN, Vector2.UP][u.team] if _rng.randf() < 0.5 else Vector2.from_angle(_rng.randf_range(0.0, TAU))
		if _rng.randf() < 0.5:
			u.tier = FormationTier.FAR
			u._sim_soldier_pos = PackedVector2Array()
		else:
			u.seed_sim_soldiers()
		if _rng.randf() < 0.2:
			u.state = Unit.State.ROUTING
		out.append(u)
	if not unmarked:
		ManContact.mark(out)
	return out


func _clear(units: Array[Unit]) -> void:
	for u in units:
		u.remove_from_group("units")
		u.remove_from_group("routers")


## The foe nearest_enemy picks for `u`, asking every one of `units` everything: one whose formed men are met
## first, then the nearest in sight, then the nearest of those in reach further off.
func _picked(u: Unit, units: Array[Unit]) -> Unit:
	var nearest: Array = [null, null, null]
	var at: Array[float] = [INF, INF, INF]
	for o in units:
		if o.team == u.team:
			continue
		var d_sq: float = u.position.distance_squared_to(o.position)
		var reach: float = UnitTargeting.melee_contact_distance(maxf(u.attack_range, o.attack_range), Unit.RADIUS, o)
		var held: bool = u.in_melee_contact(o, reach, d_sq, UnitTargeting.melee_contact_attacker_radius(Unit.RADIUS, o)) \
				or u.is_ranged and u.has_missile_ammo() and MissileReach.within(u, o, u.missile_range)
		var counts: Array[bool] = [u.meets_formed_men(o), d_sq < u.detection_range * u.detection_range, held]
		for k in range(3):
			if counts[k] and d_sq < at[k]:
				at[k] = d_sq
				nearest[k] = o
	return nearest[0] if nearest[0] != null else nearest[1] if nearest[1] != null else nearest[2]


func test_the_foe_picked_is_the_one_a_full_look_round_finds() -> void:
	var found: int = 0
	var beyond_sight: int = 0
	for f in range(FIELDS):
		var units: Array[Unit] = _field([150.0, 300.0, 1200.0][f % 3], f % 2 == 1)
		for u in units:
			var want: Unit = _picked(u, units)
			assert_eq(UnitTargeting.nearest_enemy(u), want, "field %d, unit %d" % [f, units.find(u)])
			found += int(want != null)
			beyond_sight += int(want != null and u.position.distance_to(want.position) >= u.detection_range)
		_clear(units)
	assert_between(found, 1, FIELDS * 10 - 1, "setup: some find a foe and some do not")
	assert_gt(beyond_sight, 0, "setup: some are held by a foe beyond their sight")


func test_the_contact_found_is_the_one_a_full_look_round_finds() -> void:
	var touching: int = 0
	var extended: int = 0   # in contact only by how deep the two blocks are
	for f in range(FIELDS):
		var units: Array[Unit] = _field([150.0, 400.0][f % 2], f % 3 == 0)
		for u in units:
			var want: bool = u.reads_men_this_frame() and u._men_in_reach(ManContact.ROUTED_IN_REACH | ManContact.HELD)
			for o in units:
				if o.team != u.team and u._no_men_between(o):
					var base: float = maxf(u.attack_range, o.attack_range) + 2.0 * Unit.RADIUS
					var d_sq: float = u.position.distance_squared_to(o.position)
					var near: bool = MeleeFrontLine.within_contact(u, o, base, d_sq)
					extended += int(near and not want and d_sq > base * base)
					want = want or near
			u._refresh_enemy_contact()
			assert_eq(u._in_enemy_contact, want, "field %d, unit %d" % [f, units.find(u)])
			touching += int(want)
		_clear(units)
	assert_between(touching, 1, FIELDS * 10 - 1, "setup: some are in contact and some are not")
	assert_gt(extended, 0, "setup: some only by their depth")


func test_the_gap_a_tier_is_judged_by_is_that_to_every_foe() -> void:
	var by_edge: int = 0
	for f in range(FIELDS):
		var units: Array[Unit] = _field([300.0, 2000.0][f % 2])
		var gaps := TierGaps.new(units, 50)
		for i in range(units.size()):
			var want: float = INF
			for j in range(units.size()):
				if units[j].team == units[i].team:
					continue
				var between: Vector2 = units[j].position - units[i].position
				var gap: float = between.length()
				if units[i].max_soldiers <= 50:
					gap = FormationTier.edge_gap(gap,
							FormationTier.support_reach(gaps.halves[i], gaps.angles[i], between),
							FormationTier.support_reach(gaps.halves[j], gaps.angles[j], -between))
					by_edge += int(gap > 0.0)
				want = minf(want, gap)
			assert_eq(gaps.nearest(i), want, "field %d, unit %d" % [f, i])
		_clear(units)
	assert_gt(by_edge, 0, "setup: some are judged by their edges")


## A block with no men out holds no ground, as its box says; one whose men stand there does.
func test_a_far_block_holds_no_ground() -> void:
	var units: Array[Unit] = [Unit.new(), Unit.new()]
	for u in units:
		u.max_soldiers = 12
		add_child_autofree(u)
		u.seed_sim_soldiers()
	FriendsGround.take(units)
	assert_true(units[0]._ground_box.has_area() and units[1]._ground_box.has_area(), "both stand there")
	units[0]._sim_soldier_pos = PackedVector2Array()
	units[0]._march_box = Rect2(0, 0, 5, 5)
	FriendsGround.take(units)
	assert_false(units[0]._ground_box.has_area(), "its men are off the field")
	assert_false(units[0]._march_box.has_area(), "nor does it march over any")
	assert_true(units[1]._ground_box.has_area(), "the other still stands")


## A foe whose distance is not a number is in nobody's reach.
func test_a_foe_who_is_nowhere_is_not_in_contact() -> void:
	var units: Array[Unit] = [Unit.new(), Unit.new()]
	for u in units:
		u.team = units.find(u)
		u.max_soldiers = 12
		add_child_autofree(u)
	units[0]._refresh_enemy_contact()
	assert_true(units[0]._in_enemy_contact, "setup: one who stands on him is")
	units[1].position = Vector2(NAN, 0.0)
	units[0]._refresh_enemy_contact()
	assert_false(units[0]._in_enemy_contact, "one who is nowhere is not")


## Two deep blocks of foot met front to front, their men unmarked, are in contact further apart than a shallow
## pair would be, and beyond their sight: each finds the other. Horse take no such part, and find nobody.
func test_deep_blocks_find_each_other_by_their_depth() -> void:
	for horse in [false, true]:
		var units: Array[Unit] = [Unit.new(), Unit.new()]
		for u in units:
			u.team = units.find(u)
			u.max_soldiers = 90
			u.frontage_override = 5
			u.is_cavalry = horse
			u.attack_range = 20.0
			u.detection_range = 40.0
			add_child_autofree(u)
			u.facing = [Vector2.DOWN, Vector2.UP][u.team]
			u.tier = FormationTier.CLOSE
		units[1].position = Vector2(0.0, 2.0 * MeleeFrontProfile.of(units[0]).depth)
		var apart: float = units[0].position.distance_to(units[1].position)
		assert_gt(apart, units[0].attack_range + 2.0 * Unit.RADIUS, "setup: further apart than they reach")
		for u in units:
			u._refresh_enemy_contact()
			assert_eq(u._in_enemy_contact, not horse, "in contact: %s" % u.is_cavalry)
			assert_eq(UnitTargeting.nearest_enemy(u), null if horse else units[1 - u.team], "and finds him")
		_clear(units)
