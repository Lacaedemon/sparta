extends GutTest
## UnitTargeting.nearest_enemy_to asks the dear questions only of a foe who can change its pick. The
## pick is the one it would make by asking them of every foe in turn, as `_plain_pick` below does.

const FIELDS := 150
const ASKED := 6   # how many units of a field look for a foe


## A battle whose side sees only the foes in `seen`, and which counts how often it is asked.
class FoggedBattle extends Node:
	var fog: bool = true
	var seen: Dictionary = {}
	var asked: int = 0

	func is_fog_active() -> bool:
		return fog

	func ai_team_perceives(_team: int, enemy: Unit) -> bool:
		asked += 1
		return not fog or seen.has(enemy.uid)


## The rule itself: every foe is asked about, and the nearest of each kind is kept.
func _plain_pick(u: Unit, center: Vector2, radius: float, include_routing: bool, inclusive: bool,
		predicate: Callable, contact_fallback: bool, contact_unit: Unit) -> Unit:
	var from: Unit = contact_unit if contact_unit != null else u
	var from_u: bool = contact_fallback and center == from.position
	var best: Unit = null
	var held: Unit = null
	var met: Unit = null
	var best_d: float = radius * radius
	var held_d: float = INF
	var met_d: float = INF
	var foes: Array = get_tree().get_nodes_in_group("units")
	if include_routing:
		foes.append_array(get_tree().get_nodes_in_group("routers"))
	for other: Unit in foes:
		if other.team == u.team or other.state == Unit.State.DEAD:
			continue
		if predicate.is_valid() and not predicate.call(other):
			continue
		var d: float = center.distance_squared_to(other.position)
		var base: float = UnitTargeting.melee_contact_distance(maxf(from.attack_range, other.attack_range),
				Unit.RADIUS, other)
		var touches: bool = from.in_melee_contact(other, base, d,
				UnitTargeting.melee_contact_attacker_radius(Unit.RADIUS, other))
		var shoots: bool = from.is_ranged and from.has_missile_ammo() \
				and MissileReach.within(from, other, from.missile_range)
		if from_u and d < met_d and from.meets_formed_men(other):
			met_d = d
			met = other
		if d < best_d or (inclusive and best == null and d <= best_d):
			best_d = d
			best = other
		elif from_u and best == null and d < held_d and d >= radius * radius and (touches or shoots):
			held_d = d
			held = other
	if met != null:
		return met
	return best if best != null else held


## A field made up from `rng`: foot, horse and archers of two sides, near and far, some routing, some
## dead, some without men to read, and here and there two regiments among each other.
func _field(rng: RandomNumberGenerator) -> Array[Unit]:
	var units: Array[Unit] = []
	for k in range(rng.randi_range(4, 14)):
		var u := Unit.new()
		u.max_soldiers = rng.randi_range(6, 60)
		u.is_cavalry = rng.randf() < 0.25
		u.is_ranged = not u.is_cavalry and rng.randf() < 0.25
		if u.is_ranged:
			u.missile_range = rng.randf_range(60.0, 200.0)
		add_child_autofree(u)
		u.uid = k
		u.team = k % 2
		u.facing = Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
		u.position = Vector2(rng.randf_range(0.0, 500.0), rng.randf_range(0.0, 300.0))
		if k > 0 and rng.randf() < 0.4:
			u.position = units[k - 1].position + Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU)) \
					* rng.randf_range(10.0, 90.0)
		u.seed_sim_soldiers()
		var fate: float = rng.randf()
		if fate < 0.15:
			u.state = Unit.State.ROUTING
			u.remove_from_group("units")
			u.add_to_group("routers")
		elif fate < 0.2:
			u.state = Unit.State.DEAD
		elif fate < 0.35:
			u.tier = FormationTier.FAR
		units.append(u)
	ManContact.mark(units)
	return units


func _clear() -> void:
	for group: String in ["units", "routers"]:
		for unit: Node in get_tree().get_nodes_in_group(group):
			unit.free()


func test_the_pick_is_the_plain_rules() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var kinds: Dictionary = {}
	for field in range(FIELDS):
		var units: Array[Unit] = _field(rng)
		var battle := FoggedBattle.new()
		autofree(battle)
		for u: Unit in units:
			u._owning_battle = battle
			if rng.randf() < 0.6:
				battle.seen[u.uid] = true
		for k in range(ASKED):
			var u: Unit = units[rng.randi_range(0, units.size() - 1)]
			battle.fog = rng.randf() < 0.5
			var barred: int = rng.randi_range(0, units.size() - 1)
			var predicate: Callable = [Callable(), u.fresh_pick_allowed, u._enemy_is_perceived,
					func(e: Unit) -> bool: return e.uid % 5 != barred % 5][rng.randi_range(0, 3)]
			var ward: Unit = units[rng.randi_range(0, units.size() - 1)] if rng.randf() < 0.2 else null
			var center: Vector2 = ward.position if ward != null else u.position
			var radius: float = [40.0, 90.0, 200.0, 400.0][rng.randi_range(0, 3)]
			if rng.randf() < 0.2:   # a foe right on the edge
				radius = center.distance_to(units[barred].position)
			var given: Array = [u, center, radius, rng.randf() < 0.6, rng.randf() < 0.5, predicate,
					rng.randf() < 0.7, ward]
			var plain: Unit = _plain_pick.callv(given)
			assert_eq(UnitTargeting.nearest_enemy_to.callv(given), plain, "field %d, look %d" % [field, k])
			if plain == null:
				kinds["none"] = true
			else:
				var past: bool = center.distance_squared_to(plain.position) > radius * radius
				kinds["past the radius" if past else "within it"] = true
		_clear()
	assert_eq(kinds.size(), 3, "a foe within the radius, one past it, and none: %s" % [kinds.keys()])


## What a side sees is worked out for the tick when first asked, so under fog the first foe is always
## asked about; without fog a foe too far to matter is not.
func test_a_foe_who_cannot_matter_is_asked_about_only_under_fog() -> void:
	var units: Array[Unit] = []
	for k in range(4):
		var u := Unit.new()
		add_child_autofree(u)
		u.uid = k
		u.team = mini(k, 1)
		u.position = Vector2(5000.0 * k, 0.0)
		units.append(u)
	var battle := FoggedBattle.new()
	autofree(battle)
	units[0]._owning_battle = battle
	for fog: bool in [true, false]:
		battle.fog = fog
		battle.asked = 0
		UnitTargeting.nearest_enemy_to(units[0], units[0].position, 100.0, true, false,
				units[0]._enemy_is_perceived, true)
		assert_eq(battle.asked, 3 if fog else 0)


## Horse, archers and far-off blocks take no part in a front line's extension, on either side.
func test_a_block_that_takes_no_part_is_told_without_its_profile() -> void:
	for change: Callable in [func(u: Unit) -> void: u.is_cavalry = true,
			func(u: Unit) -> void: u.is_ranged = true, func(u: Unit) -> void: u.tier = FormationTier.FAR,
			func(u: Unit) -> void: u.melee_front_line_scale = 0.0]:
		var u := Unit.new()
		add_child_autofree(u)
		assert_true(MeleeFrontProfile.takes_part(u))
		change.call(u)
		assert_false(MeleeFrontProfile.takes_part(u))
		assert_false(MeleeFrontProfile.of(u).eligible)


## A foe exactly at the radius is found only by a look that takes in its edge.
func test_a_foe_on_the_edge() -> void:
	var units: Array[Unit] = []
	for k in range(2):
		var u := Unit.new()
		add_child_autofree(u)
		u.team = k
		u.position = Vector2(400.0 * k, 0.0)
		units.append(u)
	assert_eq(UnitTargeting.nearest_enemy_to(units[0], Vector2.ZERO, 400.0, false, true), units[1])
	assert_null(UnitTargeting.nearest_enemy_to(units[0], Vector2.ZERO, 400.0, false, false))
