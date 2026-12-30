extends GutTest
## The two echelon scenes the tier ranges are judged by (tools/benchmark/README.md, "Tuning the
## tier thresholds"). Each must stage what its comment says, or a benchmark run on it says
## nothing about the ranges: no man stands inside another, the two fronts are fought man by man,
## and the reserves stand on the right side of FormationTier.DEMOTE_RANGE.

const BattleScene := preload("res://scenes/Battle.tscn")
const BodyOverlap := preload("res://tools/benchmark/BodyOverlap.gd")

const DEEP := "res://benchmarks/scenarios/echelon-battle.json"
const SHALLOW := "res://benchmarks/scenarios/echelon-battle-shallow.json"

## Each scene's order: two fronts of six blocks, then the five blocks held back.
const FRONT_BLOCKS := 12
const FRONT_MEN := 1380
const ALL_MEN := 1990
## The benchmark's own staging check reads deeper pairs than this as overlapping.
const TOUCHING := 0.5  # tuned in wu


func after_each() -> void:
	Replay.forced_seed = -1


## The scene's blocks after `ticks` steps of its battle, in the scene's order.
func _blocks(path: String, ticks: int) -> Array:
	var scene: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	Replay.forced_seed = int(scene["seed"])
	var battle: Node2D = BattleScene.instantiate()
	battle.scenario = scene["scenario"]
	add_child_autofree(battle)
	for _i in ticks:
		await get_tree().physics_frame
	var blocks: Array = get_tree().get_nodes_in_group("units").filter(
		func(u: Unit) -> bool: return battle.is_ancestor_of(u))
	blocks.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return blocks


func _men_at(blocks: Array, tier: int) -> int:
	var men := 0
	for u: Unit in blocks:
		men += u.soldiers if u.tier == tier else 0
	return men


func _overlaps(blocks: Array) -> Dictionary:
	var groups: Array = []
	for u: Unit in blocks:
		if u.tier == FormationTier.CLOSE:
			groups.append({"team": u.team, "radius": u.soldier_body_radius(), "pos": u._sim_soldier_pos})
	return BodyOverlap.count_pairs(groups, TOUCHING)


func test_reserves_beyond_the_demote_range_leave_only_the_fronts_man_by_man() -> void:
	var blocks: Array = await _blocks(DEEP, 2)
	assert_eq(_men_at(blocks, FormationTier.CLOSE) + _men_at(blocks, FormationTier.FAR), ALL_MEN)
	assert_eq(_men_at(blocks.slice(0, FRONT_BLOCKS), FormationTier.CLOSE), FRONT_MEN, "both fronts")
	assert_eq(_men_at(blocks.slice(FRONT_BLOCKS), FormationTier.CLOSE), 0, "no reserve")
	var seen: Dictionary = _overlaps(blocks)
	assert_eq(seen["bodies"], FRONT_MEN, "every man of the fronts was looked at")
	assert_eq([seen["foe_pairs"], seen["friend_pairs"]], [0, 0], "no man stands inside another")


func test_reserves_inside_the_band_keep_every_man_simulated() -> void:
	var blocks: Array = await _blocks(SHALLOW, 2)
	assert_eq(_men_at(blocks, FormationTier.CLOSE), ALL_MEN)
	var seen: Dictionary = _overlaps(blocks)
	assert_eq(seen["bodies"], ALL_MEN, "every man was looked at")
	assert_eq([seen["foe_pairs"], seen["friend_pairs"]], [0, 0], "no man stands inside another")
