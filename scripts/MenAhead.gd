class_name MenAhead
## Which side of a block its men have in front of them.
##
## Men turn where they stand to face a foe who comes at their flank or rear, and the block keeps its
## ground: Asclepiodotus's quarter-turn and about-turn (Tactics 10.2-10.4), after which the flank file
## or the rear rank is the line nearest the foe. So the men who fight are read from the side of the
## block nearest the way they face, whichever side was its front when it was drawn up.


## How many quarter turns `u`'s men have made from the front their block was drawn up on, to the
## nearest quarter: 0 its own front, 2 its rear, 1 and -1 its flanks. Halfway counts as the side
## with fewer turns.
static func quarters(u: Unit) -> int:
	var turned: float = wrapf(-u.grid_fold(), -PI, PI)
	var off: float = absf(turned)
	if off <= PI * 0.25 + Unit.QUARTER_REDEAL_BAND:
		return 0
	if off > PI * 0.75 + Unit.QUARTER_REDEAL_BAND:
		return 2
	return 1 if turned > 0.0 else -1


## Whether they have turned off the front their block was drawn up on, by more than a lean.
static func off_their_front(u: Unit) -> bool:
	return absf(wrapf(u.grid_fold(), -PI, PI)) > Unit.QUARTER_REDEAL_BAND


## Whether they face over one of its flanks, so that its files are their ranks.
static func over_a_flank(u: Unit) -> bool:
	return absi(quarters(u)) == 1


## How many men stand in the line they have in front, and how many such lines are in reach of a foe
## who stands before it: ranks deep, or over a flank files deep.
static func in_reach(u: Unit, count: int) -> int:
	var files: int = maxi(1, u.formation_files(count))
	if not over_a_flank(u):
		return mini(count, files * u.engaged_ranks())
	var deep: int = clampi(ceili(u.soldier_reach() / maxf(u.file_pitch_wu(), 0.01)), 1, u.ENGAGED_RANKS_CAP)
	return mini(count, ceili(float(count) / files) * deep)


## `line` (the men in front, `u`'s body indices, sorted) and every man behind them who has a foe
## before him in reach as he faces, `facing`, or on any side of him when it is zero. A block drawn up
## to fight its own way is closed to foes that way; over a flank or the rear its ranks lie open like
## lanes, and foes come in between the men.
static func with_foes_before(u: Unit, count: int, line: PackedInt32Array, facing: Vector2) -> PackedInt32Array:
	look_round(u)
	var r: float = u.soldier_body_radius()
	var reach: float = u.soldier_reach()
	var out := PackedInt32Array()
	var k: int = 0
	for i in range(count):
		if k < line.size() and line[k] == i:
			k += 1
			out.push_back(i)
		elif SoldierEnemyProximity.has_enemy_within(u._sim_soldier_pos[i], u.team, r, reach, facing):
			out.push_back(i)
	return out


## Note where every man on the field stands, for this frame.
static func look_round(u: Unit) -> void:
	var all: Array = u.get_tree().get_nodes_in_group("units")
	all.append_array(u.get_tree().get_nodes_in_group("routers"))
	SoldierEnemyProximity.rebuild(all, Engine.get_physics_frames())
