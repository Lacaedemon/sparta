extends GutTest
## Archers caught hand to hand fight man by man, each with his sidearm: a man can be hurt only
## by an archer who has him in reach, and he is wounded before he falls. The regiment formula
## they used before took whole men off the enemy at every blow, wherever those men stood, so a
## handful of archers could cut down a squadron.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
const SEED: int = 2240
## Blows enough for a sidearm to draw blood; one archer blow in several finds its man.
const BLOWS: int = 40
## Where the far half of the enemy stands: far out of any weapon's reach.
const FAR_OFF: float = 40.0 * WorldScaleRef.WU_PER_M
## Ticks two dozen men a side are given to fight it out.
const DUEL_BUDGET: int = 900


func before_each() -> void:
	Replay.rng.seed = SEED


func after_each() -> void:
	Replay.forced_seed = -1
	get_tree().paused = false


func _unit(uid: int, team: int, n: int, pos: Vector2, face: Vector2, archers: bool) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = n
	u.is_ranged = archers
	add_child_autofree(u)
	u.uid = uid
	u.team = team
	u.position = pos
	u.facing = face
	u.attack_range = LoadoutRegistry.weapon(LoadoutRegistry.WEAPON_SIDEARM).reach_wu
	u.set_formation(Unit.FORMATION_TIGHT)
	u.seed_sim_soldiers()
	u.state = Unit.State.FIGHTING
	return u


## Four archers with four foot men within a sidearm's reach, and four more of that regiment far off.
func _caught_archers() -> Array[Unit]:
	var archers: Unit = _unit(1, 1, 4, Vector2.ZERO, Vector2.RIGHT, true)
	var foot: Unit = _unit(2, 0, 8, Vector2.ZERO, Vector2.LEFT, false)
	for i in 4:
		foot._sim_soldier_pos[i] = archers._sim_soldier_pos[i] + Vector2(10.0, 0.0)
		foot._sim_soldier_pos[i + 4] = archers._sim_soldier_pos[i] + Vector2(FAR_OFF, 0.0)
	return [archers, foot]


func test_one_blow_from_a_few_archers_fells_nobody() -> void:
	var pair: Array[Unit] = _caught_archers()
	UnitCombat.strike(pair[0], pair[1])
	assert_eq(pair[1].soldiers, 8, "a sidearm does not fell a fresh man at one blow")


func test_only_men_in_reach_are_hurt() -> void:
	var pair: Array[Unit] = _caught_archers()
	var archers: Unit = pair[0]
	var foot: Unit = pair[1]
	var full: float = foot._sim_soldier_hp[7]
	for _k in BLOWS:
		UnitCombat.strike(archers, foot)
		if foot.soldiers < 8:
			break
	var hurt_near: int = 0
	var hurt_far: int = 0
	var far_men: int = 0
	for i in foot._sim_soldier_pos.size():
		var far: bool = foot._sim_soldier_pos[i].x > FAR_OFF * 0.5
		far_men += int(far)
		if foot._sim_soldier_hp[i] < full:
			hurt_far += int(far)
			hurt_near += int(not far)
	assert_gt(hurt_near + 8 - foot.soldiers, 0, "the archers do draw blood within reach")
	assert_gte(foot.soldiers, 7, "one man at most has fallen when the first man falls")
	assert_eq(far_men, 4, "every man far off still stands")
	assert_eq(hurt_far, 0, "and none of them has a scratch")


func test_an_archer_pressed_against_a_horse_can_strike_its_rider() -> void:
	var archers: Unit = _unit(1, 1, 1, Vector2.ZERO, Vector2.RIGHT, true)
	var horse: Unit = _unit(2, 0, 1, Vector2.ZERO, Vector2.LEFT, false)
	horse.is_cavalry = true
	var touch: float = archers.soldier_body_radius() + horse.soldier_body_radius()
	assert_gt(touch, archers.soldier_reach(), "the horse keeps him further off than his blade is long")
	var full: float = horse._sim_soldier_hp[0]
	horse._sim_soldier_pos[0] = archers._sim_soldier_pos[0] + Vector2(touch + 1.0, 0.0)
	for _k in BLOWS:
		UnitCombat.strike(archers, horse)
	assert_eq(horse._sim_soldier_hp[0], full, "a step off, he strikes air")
	horse._sim_soldier_pos[0] = archers._sim_soldier_pos[0] + Vector2(touch - 0.1, 0.0)
	for _k in BLOWS:
		if horse.soldiers < 1 or horse._sim_soldier_hp[0] < full:
			break
		UnitCombat.strike(archers, horse)
	assert_true(horse.soldiers < 1 or horse._sim_soldier_hp[0] < full, "pressed against it, he draws blood")


func test_archers_lose_to_foot_who_reach_them() -> void:
	Replay.forced_seed = SEED
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 500, "y": 400, "count": 24, "facing": [0, 1]},
		{"team": 1, "type": "Archers", "x": 500, "y": 500, "count": 24, "facing": [0, -1]},
	]
	add_child_autofree(battle)
	var foot: Unit = battle.unit_by_uid(0)
	var archers: Unit = battle.unit_by_uid(1)
	foot.target_enemy = archers
	while battle.current_tick() < DUEL_BUDGET and is_instance_valid(archers) \
			and is_instance_valid(foot) and archers.state != Unit.State.ROUTING \
			and archers.soldiers > 0:
		await get_tree().physics_frame
	assert_true(is_instance_valid(foot), "the foot are still on the field")
	if not is_instance_valid(foot):
		return
	var left: int = archers.soldiers if is_instance_valid(archers) else 0
	assert_gt(foot.soldiers, left, "the foot come out of it with more men than the archers")
	assert_gt(foot.soldiers, 18, "and have lost few")
