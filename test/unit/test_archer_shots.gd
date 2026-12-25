extends GutTest
## ArcherShots: each living archer with a foe in reach looses his own arrow, with a chance of his
## own to find a man, so a block shoots as hard as the men it has left.

const VOLLEYS := 400
const VOLLEY_HITS := 9.0   # what a full block lands on average: each of 90 men has 1 in 10


func _block(team: int, at: Vector2, men: int, files: int) -> Unit:
	var u: Unit = Unit.new()
	u.team = team
	u.max_soldiers = men
	u.is_ranged = team == 0
	add_child_autofree(u)
	u.position = at
	u.facing = Vector2.DOWN if team == 0 else Vector2.UP
	u.frontage_override = files
	u.seed_sim_soldiers()
	return u


## The mean arrows a volley lands, over VOLLEYS volleys drawn from one seeded stream.
func _mean_hits(shooter: Unit, target: Unit) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2241
	var found: int = 0
	for n in range(VOLLEYS):
		found += ArcherShots.hits(shooter, target, VOLLEY_HITS, rng)
	return float(found) / VOLLEYS


func test_a_full_block_lands_the_whole_volley_and_nine_men_a_tenth_of_it() -> void:
	var foe := _block(1, Vector2(0, 90), 60, 20)
	assert_almost_eq(_mean_hits(_block(0, Vector2.ZERO, 90, 30), foe), 9.0, 0.5, "90 archers")
	assert_almost_eq(_mean_hits(_block(0, Vector2.ZERO, 9, 9), foe), 0.9, 0.15, "9 archers")


func test_the_dead_loose_nothing() -> void:
	var foe := _block(1, Vector2(0, 90), 20, 10)
	var archers := _block(0, Vector2.ZERO, 10, 10)
	for i in [0, 3, 4]:
		archers._sim_soldier_hp[i] = 0.0
	assert_eq(ArcherShots.distances(archers, foe).size(), 7, "one arrow for each man alive")
	for k in range(foe._sim_soldier_hp.size()):
		foe._sim_soldier_hp[k] = 0.0
	assert_eq(ArcherShots.distances(archers, foe).size(), 0, "and none at a field of dead")


func test_an_archer_the_foe_is_out_of_reach_of_looses_nothing() -> void:
	var foe := _block(1, Vector2(0, 150), 1, 1)
	var archers := _block(0, Vector2.ZERO, 2, 2)
	archers._sim_soldier_pos = PackedVector2Array([Vector2(0, 0), Vector2(0, -60)])
	assert_eq(archers.missile_range, 160.0, "the bow's reach")
	var off: PackedFloat32Array = ArcherShots.distances(archers, foe)
	assert_eq(off.size(), 1, "the man in front has a foe in reach, the man far behind him has none")
	assert_almost_eq(off[0], 150.0, 1.0, "and his foe is as far off as he stands")


func test_the_farther_archer_aims_worse_with_a_weapon_that_loses_aim() -> void:
	var foe := _block(1, Vector2(0, 100), 1, 1)
	var near := _block(0, Vector2.ZERO, 1, 1)
	var far := _block(0, Vector2(0, -180), 1, 1)
	for u in [near, far]:
		assert_true(u.equip_missile(LoadoutRegistry.MISSILE_PILUM), "a pilum, reach 300 wu")
		u.missile_volley_men = 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var hits := [0, 0]
	for n in range(VOLLEYS):
		hits[0] += ArcherShots.hits(near, foe, 0.5, rng)
		hits[1] += ArcherShots.hits(far, foe, 0.5, rng)
	assert_almost_eq(hits[0] / float(VOLLEYS), 0.5 * near.missile_accuracy(100.0), 0.07, "near")
	assert_almost_eq(hits[1] / float(VOLLEYS), 0.5 * far.missile_accuracy(280.0), 0.07, "far")


func test_four_archers_no_longer_shoot_as_hard_as_ninety() -> void:
	# UnitCombat.shoot itself, with no projectile field: an arrow that finds a man fells him.
	assert_null(ProjectileField.active, "arrows land at once")
	Replay.rng.seed = 7
	var fallen := {}
	for men in [4, 90]:
		var archers := _block(0, Vector2(men * 20.0, 0), men, mini(men, 30))
		archers.attack = 10
		var foe := _block(1, Vector2(men * 20.0, 120), 200, 25)
		foe.defense = 6
		foe.state = Unit.State.FIGHTING
		for n in range(20):
			UnitCombat.shoot(archers, foe)
		fallen[men] = 200 - foe.soldiers
	assert_between(fallen[90], 35, 80, "20 volleys of 2.8 arrows each from a full block")
	assert_lt(fallen[4], 10, "and a few men in all from four archers")
