extends GutTest
## A block keeping formation on each other heals when a man of it is knocked about on the march:
## no file or rank of it changes places with the next, no man has to go flat out, and its men stand in their
## places again. A hard knock back costs the men behind more ground than the man it falls on, by a
## bounded amount: nobody can stop as short as he was stopped, so each closes on the man ahead of
## him and has to give him his distance again.

const DT := 1.0 / 60.0
## Files and ranks of the block.
const FRONT := 16
## Ticks of the march before the knock, and after it (20 s) for the last rank to be in place again.
const SETTLING := 240
const HEALING := 1200
## How far off his place a man may be at the end (wu): a tenth of the space between ranks.
const OFF := 1.8


## A block marching the way it faces, its guide's mark a long way off.
func _marching(files: int, ranks: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = files * ranks
	u.frontage_override = files
	add_child_autofree(u)
	u.uid = 7
	u.facing = Vector2.DOWN
	u.position = Vector2(300.0, 200.0)
	u.seed_sim_soldiers()
	u.relational_keeping = true
	u.guide_path = PackedVector2Array([u._sim_soldier_pos[_guide(u)] + Vector2(0.0, 2000.0)])
	for _s in range(SETTLING):
		SoldierBodies.step(u, DT)
	return u


func _guide(u: Unit) -> int:
	var n: int = u.max_soldiers
	return SoldierKeepingPlan.plan(u._sim_soldier_file.slice(0, n), u.soldier_ranks(n))["guide"]


## The least any man stands ahead of the man behind him in his file, and to the side of the man of
## the next file in his rank (wu): below zero once two have changed places.
func _closest(u: Unit, ranks: PackedInt32Array, at: Dictionary) -> float:
	var least: float = INF
	for i in range(ranks.size()):
		var here: Vector2 = u._sim_soldier_pos[i]
		var file: int = u._sim_soldier_file[i]
		var behind: int = at.get(Vector2i(file, ranks[i] + 1), -1)
		var beside: int = at.get(Vector2i(file + 1, ranks[i]), -1)
		if behind >= 0:
			least = minf(least, here.y - u._sim_soldier_pos[behind].y)
		if beside >= 0:
			least = minf(least, (here.x - u._sim_soldier_pos[beside].x) * signf(at["way"]))
	return least


func _heals(u: Unit, knock: Vector2) -> void:
	var n: int = u.max_soldiers
	var ranks: PackedInt32Array = u.soldier_ranks(n)
	var at: Dictionary = {}
	for i in range(n):
		at[Vector2i(u._sim_soldier_file[i], ranks[i])] = i
	# Which way the files are numbered across the front.
	at["way"] = u._sim_soldier_pos[at[Vector2i(0, 0)]].x \
			- u._sim_soldier_pos[at.get(Vector2i(1, 0), at[Vector2i(0, 0)])].x
	var guide: int = _guide(u)
	u._sim_body_vel[guide] += knock
	var least: float = INF
	var peak: float = 0.0
	for _s in range(HEALING):
		SoldierBodies.step(u, DT)
		least = minf(least, _closest(u, ranks, at))
		for i in range(n):
			if i != guide:
				peak = maxf(peak, u._sim_body_vel[i].length())
	assert_gt(least, 0.0, "nobody changes places with the next man, knocked %s" % knock)
	assert_lt(peak, u.move_speed, "nobody has to go flat out, knocked %s (%.1f wu/s)" % [knock, peak])
	var places: PackedVector2Array = SoldierKeeping.targets(u, n)["places"]
	var off: float = 0.0
	for i in range(n):
		if i != guide:
			off = maxf(off, u._sim_soldier_pos[i].distance_to(places[i]))
	assert_lt(off, OFF, "every man is in his place again, knocked %s" % knock)


func test_a_block_heals_when_its_guide_is_knocked_back() -> void:
	for speed: float in [20.0, 45.0, 150.0]:
		_heals(_marching(FRONT, FRONT), Vector2(0.0, -speed))


func test_a_block_heals_when_its_guide_is_knocked_sideways() -> void:
	for speed: float in [20.0, 45.0, 150.0]:
		_heals(_marching(FRONT, FRONT), Vector2(speed, 0.0))
		_heals(_marching(FRONT, FRONT), Vector2(-speed, 0.0))
