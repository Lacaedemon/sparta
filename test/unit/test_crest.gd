extends GutTest
## A rise hides the men behind it (Crest): from a regiment (Perception), and from one man (ManSight, ManScan).

const PerceptionRef = preload("res://scripts/Perception.gd")
const Sight = preload("res://scripts/ManSight.gd")
const WU: float = preload("res://scripts/WorldScale.gd").WU_PER_M

# 2 m high with its top at (600, 500), 20 m from side to side, and a man 11 m from it on either hand.
const ENTRY := {"rect": [400, 200, 400, 600], "height_m": 2.0, "crown": 0.1}
const WEST := Vector2(380, 500)
const TOP := Vector2(600, 500)
const EAST := Vector2(820, 500)
const FAR: float = 500.0


func after_each() -> void:
	GroundField.active = null


func _rises(entries: Array) -> Array[Rise]:
	var out: Array[Rise] = []
	out.assign(Rise.parse(entries)["rises"])
	return out


func _lay(entries: Array) -> void:
	GroundField.active = GroundField.new(GroundTypes.default_ground())
	GroundField.active.rises = _rises(entries)


func test_the_top_hides_who_stands_beyond_it() -> void:
	var hill: Array[Rise] = _rises([ENTRY])
	assert_true(Crest.hides(WEST, EAST, hill), "from foot to foot")
	assert_true(Crest.hides(EAST, WEST, hill), "and the other way")
	assert_false(Crest.hides(TOP, EAST, hill), "from the top he is in view")
	assert_false(Crest.hides(EAST, TOP, hill), "and the man on the top stands out")
	assert_false(Crest.hides(WEST, WEST + Vector2(60, 0), hill), "on the near side of the slope")
	assert_false(Crest.hides(Vector2(380, 150), Vector2(820, 150), hill), "past its end")


func test_a_swell_no_higher_than_his_eyes_hides_nobody() -> void:
	var low: Dictionary = ENTRY.merged({"height_m": 1.5}, true)
	assert_false(Crest.hides(WEST, EAST, _rises([low])))
	assert_true(Crest.tall(_rises([low])).is_empty(), "so no look is taken at it")
	var half: Dictionary = ENTRY.merged({"height_m": 1.0}, true)
	assert_eq(Crest.tall(_rises([half, half])).size(), 2, "but two that meet may be high enough")
	assert_true(Crest.hides(WEST, EAST, _rises([half, half])), "as they are here")
	assert_true(Crest.hides(WEST, EAST, _rises([low]), 1.0 * WU, 1.0 * WU), "and for men who crouch")


func test_men_on_a_high_hill_see_past_a_low_one() -> void:
	var two: Array[Rise] = _rises([ENTRY.merged({"rect": [0, 200, 500, 600], "height_m": 3.0}, true),
			ENTRY.merged({"rect": [620, 300, 300, 400], "height_m": 1.8}, true)])
	assert_false(Crest.hides(Vector2(250, 500), Vector2(960, 500), two), "down over its top")
	assert_true(Crest.hides(Vector2(580, 500), Vector2(960, 500), two), "where a man below it cannot")


func test_regiments_and_single_men_are_hidden_alike() -> void:
	assert_true(PerceptionRef.perceives(WEST, FAR, EAST), "on level ground they see each other")
	_lay([ENTRY])
	assert_false(PerceptionRef.perceives(WEST, FAR, EAST), "not over the hill")
	assert_true(PerceptionRef.perceives(TOP, FAR, EAST), "but from its top")
	var near: Dictionary = Sight.near(Sight.compile([], null), WEST, FAR)
	assert_false(Sight.line_of_sight(WEST, FAR, EAST, near), "nor does one man see another over it")
	assert_true(Sight.line_of_sight(TOP, FAR, EAST, near))
	assert_true((Sight.near(Sight.compile([], null), Vector2(-900, 500), FAR)["rises"] as Array).is_empty(),
			"a hill out of his sight is left out")
