extends GutTest
## As many arrows of a volley arrive whichever side of a regiment they come from, and the
## shields of the men they reach make the difference (UnitCombat.shoot, ProjectileField).

const SEED: int = 90210
const VOLLEYS: int = 12

var _field: ProjectileField


func before_each() -> void:
	_field = ProjectileField.new()


func after_each() -> void:
	ProjectileField.active = null


## The arrows `archers` send at 40 men who face `facing`, the archers standing north of them.
func _sent(facing: Vector2, state: Unit.State = Unit.State.FIGHTING) -> int:
	Replay.rng.seed = SEED
	var archers: Unit = _unit(0, Vector2(0, -120), Vector2.DOWN)
	archers.is_ranged = true
	var target: Unit = _unit(1, Vector2.ZERO, facing)
	target.state = state
	var before: int = target.soldiers
	for _volley in range(VOLLEYS):
		UnitCombat.shoot(archers, target)
	return Array(_field._arrows).reduce(func(a: int, b: int) -> int: return a + b, 0) \
			if ProjectileField.active != null else before - target.soldiers


func _unit(team: int, pos: Vector2, facing: Vector2) -> Unit:
	var u := Unit.new()
	u.max_soldiers = 40
	add_child_autofree(u)
	u.team = team
	u.position = pos
	u.facing = facing
	u.seed_sim_soldiers()
	return u


func test_as_many_arrows_fly_at_a_back_as_at_a_front() -> void:
	ProjectileField.active = _field
	var front: int = _sent(Vector2.UP)
	assert_gt(front, 0, "arrows find men")
	_field = ProjectileField.new()
	ProjectileField.active = _field
	assert_eq(_sent(Vector2.DOWN), front, "from behind")
	_field = ProjectileField.new()
	ProjectileField.active = _field
	assert_eq(_sent(Vector2.RIGHT), front, "from the side")


func test_men_in_flight_are_shot_at_like_any_others() -> void:
	ProjectileField.active = _field
	var front: int = _sent(Vector2.UP)
	_field = ProjectileField.new()
	ProjectileField.active = _field
	assert_eq(_sent(Vector2.DOWN, Unit.State.ROUTING), front, "as many arrows, and each has its flight")


func test_with_no_field_the_side_stands_in_for_the_shields() -> void:
	var front: int = _sent(Vector2.UP)
	assert_gt(_sent(Vector2.DOWN), front, "no shield is tested, so the back counts for more")
