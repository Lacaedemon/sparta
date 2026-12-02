extends GutTest
## SoldierGiveWay's body hold in the same-unit contact pass: a man that a body of his own unit holds
## on the line of a closing pair passes his share of the stopping to the man closing on him; two
## men held alike split it evenly; a body side-on to the line barely holds him. No terrain here.

const AT := Vector2(500, 500)
const CLOSING := 100.0

var _old_field: PathField


func before_each() -> void:
	_old_field = PathField.active
	PathField.active = null


func after_each() -> void:
	PathField.active = _old_field


## Men 0 and 1 a pair inside the contact band, man 1 behind man 0 (west of him) closing on him at
## CLOSING; the men from index 2 on stand where `others` puts them, still.
func _pair_with(others: PackedVector2Array) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 2 + others.size()
	add_child_autofree(u)
	u.position = AT
	u.is_cavalry = true
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] = AT
	u._sim_soldier_pos[1] = AT + Vector2(-0.4 * u.soldier_body_radius(), 0)
	for k in range(others.size()):
		u._sim_soldier_pos[2 + k] = others[k]
	u._sim_body_vel.fill(Vector2.ZERO)
	return u


## The share of the pair's stopping that man 0 takes: his contact with the closing on, less the
## same contact with everyone still, over the closing.
func _share_0(u: Unit) -> float:
	var n: int = u._sim_soldier_pos.size()
	var still: PackedVector2Array = SoldierBodies.standoff_free(u, n, 1000.0)
	u._sim_body_vel[1] = Vector2(CLOSING, 0)
	var moving: PackedVector2Array = SoldierBodies.standoff_free(u, n, 1000.0)
	return (moving[0] - still[0]).x / CLOSING


## The pass's touching reach (min_sep) for these riders.
func _reach(u: Unit) -> float:
	var pitch: float = minf(u.file_pitch_wu(), u.rank_pitch_wu())
	return SoldierBodies.STANDOFF_MIN_SEP_FRAC * minf(2.0 * u.soldier_body_radius(), pitch)


func test_a_man_held_by_a_body_ahead_passes_his_share_by_how_deep_it_presses() -> void:
	var probe := _pair_with(PackedVector2Array([AT]))
	var reach: float = _reach(probe)
	var deep := _pair_with(PackedVector2Array([AT + Vector2(0.2 * reach, 0)]))
	assert_almost_eq(_share_0(deep), 0.5 - 0.5 * 0.8, 0.001,
			"pressed 0.8 of the reach in, the man ahead holds him that firmly")
	var light := _pair_with(PackedVector2Array([AT + Vector2(0.99 * reach, 0)]))
	assert_almost_eq(_share_0(light), 0.5 - 0.5 * 0.01, 0.001,
			"one that barely touches barely holds him, so no step at the edge of the reach")


func test_two_men_held_alike_split_the_stop_evenly() -> void:
	var probe := _pair_with(PackedVector2Array([AT]))
	var reach: float = _reach(probe)
	var back: Vector2 = AT + Vector2(-0.4 * probe.soldier_body_radius() - 0.2 * reach, 0)
	var u := _pair_with(PackedVector2Array([AT + Vector2(0.2 * reach, 0), back]))
	var cells: Dictionary = SoldierGiveWay.grid(u, 4, reach)
	assert_false(SoldierGiveWay.touching(u, 0, cells, reach).is_empty(), "setup: man 0 is touched")
	assert_false(SoldierGiveWay.touching(u, 1, cells, reach).is_empty(), "setup: man 1 is touched")
	assert_almost_eq(_share_0(u), 0.5, 0.001, "each held as deep, square on the line: half each")
	var free := _pair_with(PackedVector2Array())
	assert_almost_eq(_share_0(free), 0.5, 0.001, "and two free men split it evenly too")


func test_a_body_side_on_to_the_line_barely_holds_him() -> void:
	var probe := _pair_with(PackedVector2Array([AT]))
	var bearing: float = deg_to_rad(89.0)
	var at: Vector2 = AT + Vector2.from_angle(bearing) * 0.2 * _reach(probe)
	var share: float = _share_0(_pair_with(PackedVector2Array([at])))
	assert_almost_eq(share, 0.5 - 0.5 * 0.8 * cos(bearing), 0.001,
			"held only by the component of that body along the line")
	assert_gt(share, 0.49, "so the split stays near half, with no jump")
