extends GutTest
## SoldierComradeCells: the cells SoldierComrades.ahead() scans instead of every man of the unit give exactly the
## comrades, in the same order, that the full scan gives, men on cell boundaries included.


func _crowd(count: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	add_child_autofree(u)
	u.position = Vector2(500, 500)
	u.seed_sim_soldiers()
	return u


func test_the_cell_scan_finds_exactly_the_comrades_the_full_scan_finds() -> void:
	var u := _crowd(120)
	var r: float = u.rout_herd_radius
	var rng := RandomNumberGenerator.new()
	rng.seed = 1949
	var at: Vector2 = u.position
	for j in range(u._sim_soldier_pos.size()):
		u._sim_soldier_pos[j] = at + Vector2(rng.randf_range(-3.0, 3.0), rng.randf_range(-3.0, 3.0)) * r
	# Men standing on cell boundaries and exactly a radius apart (500 is 5 cells of the default 100).
	u._sim_soldier_pos[0] = Vector2(5.0 * r, 5.0 * r)
	u._sim_soldier_pos[1] = Vector2(5.0 * r, 4.0 * r)
	u._sim_soldier_pos[2] = Vector2(6.0 * r, 5.0 * r)
	u._sim_soldier_pos[3] = Vector2(5.0 * r - 0.0001, 6.0 * r)
	var cells: Dictionary = SoldierComradeCells.grid(u)
	assert_false(cells.is_empty(), "setup: the men are bucketed")
	var perceive: bool = SoldierFlight.perceive_threats
	SoldierFlight.perceive_threats = false   # within his sight is seen, so the radius decides
	var frame: int = -1
	var found: int = 0
	for own in [Vector2.UP, Vector2.RIGHT, Vector2(-0.6, 0.8), Vector2(0.8, 0.6)]:
		for i in range(u._sim_soldier_pos.size()):
			var full: PackedInt32Array = SoldierComrades.ahead(u, i, own, frame)
			var near: PackedInt32Array = SoldierComrades.ahead(u, i, own, frame, cells)
			assert_eq(near, full, "man %d along %s: the same comrades, in the same order" % [i, own])
			found += full.size()
	SoldierFlight.perceive_threats = perceive
	assert_gt(found, 0, "setup: some comrades were found")


func test_a_radius_of_zero_leaves_the_full_scan() -> void:
	var u := _crowd(4)
	u.rout_herd_radius = 0.0
	assert_true(SoldierComradeCells.grid(u).is_empty(), "no cells to bucket into")
