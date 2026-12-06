extends GutTest
## DemoRelationalFields: expectation fields read off the men against the men they follow. Each
## test lays a block of men directly, derives its relations with DemoRelations.plan, and moves
## or turns men to build one known reading.

const PITCH := 9.0
const RANK := 12.0
const FILES := 4
const RANKS := 3


## Local grid cells (x to the right, y behind), file-major: rank 0 is the front row.
func _local() -> PackedVector2Array:
	var out := PackedVector2Array()
	for r in range(RANKS):
		for f in range(FILES):
			out.push_back(Vector2(f * PITCH, r * RANK))
	return out


## The relations a dump would carry for `local`, as the JSON arrays the analyzer reads.
func _rel(local: PackedVector2Array) -> Dictionary:
	var plan: Dictionary = DemoRelations.plan(local, 1.0, PITCH, RANK)
	var offsets: Array = []
	for o in plan["offsets"]:
		offsets.append([o.x, o.y])
	var dress_offsets: Array = []
	for o in plan["dress_offsets"]:
		dress_offsets.append([o.x, o.y])
	return {"leaders": Array(plan["leaders"]), "offsets": offsets,
			"dress": Array(plan["dress"]), "dress_offsets": dress_offsets}


## The men on `local` turned by `angle` about the origin and shifted by `origin`, as pairs.
func _men(local: PackedVector2Array, angle: float = 0.0, origin := Vector2.ZERO) -> Array:
	var out: Array = []
	for p in local:
		var w: Vector2 = origin + p.rotated(angle)
		out.append([w.x, w.y])
	return out


## Every man facing `angle` off up the screen.
func _facing(n: int, angle: float = 0.0) -> Array:
	var f: Vector2 = Vector2.UP.rotated(angle)
	var out: Array = []
	for i in range(n):
		out.append([f.x, f.y])
	return out


func _read(field: String, pos: Array, facings: Array, rel: Dictionary):
	return DemoRelationalFields.read(field, pos, facings, rel)


func test_a_formed_block_reads_nothing_wherever_it_stands_and_faces() -> void:
	var local := _local()
	var rel := _rel(local)
	var turn: float = deg_to_rad(37.0)
	var pos: Array = _men(local, turn, Vector2(400.0, -120.0))
	for field in DemoRelationalFields.FIELDS:
		assert_almost_eq(float(_read(field, pos, _facing(pos.size(), turn), rel)), 0.0, 0.051,
				"%s reads a formed block turned and shifted as formed" % field)


func test_interval_error_reads_a_man_crowded_onto_his_leader() -> void:
	var local := _local()
	var pos: Array = _men(local)
	pos[9] = [pos[9][0], pos[9][1] - 5.0]
	assert_almost_eq(float(_read("interval_error_max", pos, _facing(pos.size()), _rel(local))),
			5.0, 0.051, "he stands 5 wu nearer his leader than the rank pitch")


func test_file_offset_reads_a_man_sideways_of_his_file_leaders_line() -> void:
	var local := _local()
	var pos: Array = _men(local)
	pos[9] = [pos[9][0] + 4.0, pos[9][1]]
	var facings: Array = _facing(pos.size())
	assert_almost_eq(float(_read("file_offset_max", pos, facings, _rel(local))), 4.0, 0.051,
			"the rear man of file 1 stands 4 wu right of his file leader's line")
	assert_almost_eq(float(_read("rank_offset_max", pos, facings, _rel(local))), 0.0, 0.051,
			"a step sideways leaves him on the line through the man beside him")


func test_rank_offset_reads_a_man_ahead_of_the_line_through_the_man_beside_him() -> void:
	# Man 7 closes rank 1 on the right; the man on his left dresses on him.
	var local := _local()
	var pos: Array = _men(local)
	pos[7] = [pos[7][0], pos[7][1] - 3.0]
	assert_almost_eq(float(_read("rank_offset_max", pos, _facing(pos.size()), _rel(local))), 3.0,
			0.051, "the man on his left stands 3 wu behind the line through him")


func test_rank_off_facing_reads_men_turned_in_place_off_their_ranks() -> void:
	var local := _local()
	var pos: Array = _men(local)
	var turned: Array = _facing(pos.size(), deg_to_rad(40.0))
	assert_almost_eq(float(_read("rank_off_facing", pos, turned, _rel(local))), 40.0, 0.051,
			"men who turned 40 degrees in place stand with their ranks 40 degrees off square")
	var about: Array = _facing(pos.size(), PI)
	assert_almost_eq(float(_read("rank_off_facing", pos, about, _rel(local))), 180.0, 0.051,
			"men faced about stand with their ranks a half-turn off")


func test_a_man_dealt_across_the_block_reads_as_far_as_he_has_to_go() -> void:
	# Men 0 and 3 trade places: each now stands across the front rank from his file leader's line
	# and from his dressing man, which is where a deal that sends him through the block leaves him.
	var local := _local()
	var pos: Array = _men(local)
	var swap: Array = pos[0]
	pos[0] = pos[3]
	pos[3] = swap
	var facings: Array = _facing(pos.size())
	var rel := _rel(local)
	assert_almost_eq(float(_read("file_offset_max", pos, facings, rel)), 3.0 * PITCH, 0.051,
			"the men behind them stand three files off their file leader's line")
	assert_gt(float(_read("interval_error_max", pos, facings, rel)), PITCH,
			"and more than a pitch off the interval to their neighbours")
	assert_gt(int(_read("men_out_of_order", pos, facings, rel)), 0,
			"and stand mirrored among their neighbours")


func test_men_out_of_order_ignores_a_turn_in_place_and_counts_a_man_through_his_file() -> void:
	var local := _local()
	var rel := _rel(local)
	var pos: Array = _men(local)
	assert_eq(_read("men_out_of_order", pos, _facing(pos.size(), PI), rel), 0,
			"men faced about where they stand are still in order")
	# Man 5 (rank 1, file 1) walks back through his file to stand behind man 9.
	pos[5] = [pos[5][0], pos[5][1] + 2.0 * RANK]
	assert_gt(int(_read("men_out_of_order", pos, _facing(pos.size()), rel)), 0,
			"a man walked through the rear of his own file stands across his follower")


## Men laid out from `men` (name -> at, leader name or "" and planned offset from that leader,
## and optionally dress name and planned offset to that dressing man) in the roster `order`, as
## [pos, rel].
func _roster(men: Dictionary, order: Array) -> Array:
	var pos: Array = []
	var rel := {"leaders": [], "offsets": [], "dress": [], "dress_offsets": []}
	for name in order:
		var man: Dictionary = men[name]
		pos.append([man["at"].x, man["at"].y])
		rel["leaders"].append(order.find(man["leader"]))
		rel["offsets"].append([man["offset"].x, man["offset"].y])
		var d: Vector2 = man.get("dress_offset", Vector2.ZERO)
		rel["dress"].append(order.find(man.get("dress", "")))
		rel["dress_offsets"].append([d.x, d.y])
	return [pos, rel]


func test_a_leaders_file_runs_to_the_man_he_follows_whatever_the_roster_order() -> void:
	# Two men follow one leader: one in his file, and one a file to the right who stands 18 wu
	# deeper than planned. The leader's file runs to the man ahead of him, so neither follower
	# stands sideways of it, whichever comes first in the roster. Read off the deep follower
	# instead, the file would tip about 20 degrees and put the other 4 wu off it.
	var men := {
		"front": {"at": Vector2.ZERO, "leader": "", "offset": Vector2.ZERO},
		"leader": {"at": Vector2(0.0, RANK), "leader": "front", "offset": Vector2(0.0, RANK)},
		"behind": {"at": Vector2(0.0, 2.0 * RANK), "leader": "leader",
				"offset": Vector2(0.0, RANK)},
		"deep": {"at": Vector2(PITCH, 3.5 * RANK), "leader": "leader",
				"offset": Vector2(PITCH, RANK)},
	}
	for order in [["deep", "behind", "leader", "front"], ["front", "leader", "behind", "deep"]]:
		var laid: Array = _roster(men, order)
		assert_almost_eq(float(_read("file_offset_max", laid[0], [], laid[1])), 0.0, 0.051,
				"no follower stands sideways of his leader's file (roster %s)" % [order])


func test_a_front_rank_leaders_file_runs_square_to_his_rank_whatever_the_roster_order() -> void:
	# The same two followers on a front-rank leader, who has no man ahead of him: his file runs
	# square to his rank, read off the man he dresses on, not off the deep follower.
	var men := {
		"left": {"at": Vector2.ZERO, "leader": "", "offset": Vector2.ZERO,
				"dress": "right", "dress_offset": Vector2(PITCH, 0.0)},
		"right": {"at": Vector2(PITCH, 0.0), "leader": "", "offset": Vector2.ZERO},
		"behind": {"at": Vector2(0.0, RANK), "leader": "left", "offset": Vector2(0.0, RANK)},
		"deep": {"at": Vector2(PITCH, 2.5 * RANK), "leader": "left",
				"offset": Vector2(PITCH, RANK)},
	}
	for order in [["deep", "behind", "left", "right"], ["right", "left", "behind", "deep"]]:
		var laid: Array = _roster(men, order)
		assert_almost_eq(float(_read("file_offset_max", laid[0], [], laid[1])), 0.0, 0.051,
				"no follower stands sideways of his front-rank leader's file (roster %s)" % [order])


func test_a_rightmost_mans_rank_runs_square_to_his_file_whatever_the_roster_order() -> void:
	# Two men dress on the rightmost man, who dresses on no one: one beside him, and one a rank
	# back who stands 15 wu wider than planned. The rightmost man's rank runs square to his file,
	# read off his leader, so neither dresser stands ahead of or behind it. Read off the wide
	# dresser instead, the rank would tip about 27 degrees and put the other 4 wu off it.
	var men := {
		"front": {"at": Vector2(PITCH, -RANK), "leader": "", "offset": Vector2.ZERO},
		"right": {"at": Vector2(PITCH, 0.0), "leader": "front", "offset": Vector2(0.0, RANK)},
		"beside": {"at": Vector2.ZERO, "leader": "", "offset": Vector2.ZERO,
				"dress": "right", "dress_offset": Vector2(PITCH, 0.0)},
		"wide": {"at": Vector2(-15.0, RANK), "leader": "", "offset": Vector2.ZERO,
				"dress": "right", "dress_offset": Vector2(PITCH, -RANK)},
	}
	for order in [["wide", "beside", "right", "front"], ["front", "right", "beside", "wide"]]:
		var laid: Array = _roster(men, order)
		assert_almost_eq(float(_read("rank_offset_max", laid[0], [], laid[1])), 0.0, 0.051,
				"no dresser stands off the rightmost man's rank (roster %s)" % [order])


func test_men_out_of_order_skips_a_file_and_rank_neighbour_planned_on_one_line() -> void:
	# A man whose leader and dressing man are both planned straight ahead of him has no hand to
	# keep between them, so he cannot be judged.
	var pos: Array = [[0.0, 0.0], [0.0, -RANK], [0.0, -2.0 * RANK]]
	var rel := {"leaders": [1, -1, -1], "offsets": [[0.0, RANK], [0.0, 0.0], [0.0, 0.0]],
			"dress": [2, -1, -1], "dress_offsets": [[0.0, -2.0 * RANK], [0.0, 0.0], [0.0, 0.0]]}
	assert_null(_read("men_out_of_order", pos, [], rel), "no man has a hand to keep")


func test_unreadable_records_read_null() -> void:
	var local := _local()
	var pos: Array = _men(local)
	var rel := _rel(local)
	assert_null(_read("slot_distance_max", pos, _facing(pos.size()), rel), "not one of these fields")
	assert_null(_read("rank_off_facing", pos, _facing(pos.size() - 1), rel),
			"facings out of step with the men")
	assert_not_null(_read("file_offset_max", pos, _facing(pos.size() - 1), rel),
			"the lines are read off the men, so facings out of step do not matter to them")
	assert_null(_read("interval_error_max", pos, _facing(pos.size()), {}), "no relations dumped")
	var garbled: Dictionary = rel.duplicate()
	garbled["leaders"] = 12
	assert_null(_read("file_offset_max", pos, _facing(pos.size()), garbled),
			"relations that are not lists")
	var lone := PackedVector2Array([Vector2.ZERO])
	assert_null(_read("rank_off_facing", [[0.0, 0.0]], _facing(1), _rel(lone)),
			"a man with no dressing man gives no angle")
	assert_null(_read("men_out_of_order", [[0.0, 0.0]], _facing(1), _rel(lone)),
			"a man with no neighbours cannot be judged in or out of order")
	var zeroed: Array = _facing(pos.size())
	zeroed[0] = [0.0, 0.0]
	assert_almost_eq(float(_read("rank_off_facing", pos, zeroed, rel)), 0.0, 0.051,
			"a man with no facing is left out rather than read a quarter-turn off")
