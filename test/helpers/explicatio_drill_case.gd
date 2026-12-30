extends GutTest
## The stage of the live explicatio tests (test_explicatio_drill.gd, test_explicatio_drill_pressed.gd):
## a lone block of Spearmen in drill mode, with a friend or rock beside it where a test wants one, and
## the walk through its drill that reads how its men go. Not a test script (no test_ prefix), so the
## runner never collects it.

const UnseenFriend = preload("res://test/helpers/unseen_friend.gd")
const CoverageLength = preload("res://test/helpers/coverage_length.gd")
const SPAWN := Vector2(500, 300)
const SPEARMEN := 140
## Ticks the friendly block stands pressing the drilling block before it is marched off: 240 at
## the 9 wu close pitch, and the wing walks 4 times as far to reach it at the 36 wu open pitch.
const FRIEND_STANDS := 4 * 240
## How far west of the drilling block a friendly block stands where its wing opens. The friend
## stands in close order (9 wu pitch), as it did, so its men stand body to body and no man of the
## drill can pass between them; only the drilling block stands open. At the 9 wu pitch it stood
## 110 wu off, its outer file just inside the widened wing's: the wing's outer file is 8.5 pitches
## out (18 files), so at the 36 wu open pitch that file stands 3 x 8.5 x 9 wu further out, and
## the friend 110 + 3 x 8.5 x 9 = 339.5 wu off.
const FRIEND_OFF := 110.0 + 3.0 * 8.5 * 9.0

## The block beside the hill: SPEARMEN in ROCK_FILES files at BY_THE_ROCK, standing open.
func _by_the_rock() -> Dictionary:
	var spec: Dictionary = _spearmen([0, 1], BY_THE_ROCK)
	spec["frontage_override"] = ROCK_FILES
	return spec


## A friendly block FRIEND_OFF west of SPAWN in close order (FRIEND_OFF).
func _close_friend() -> Dictionary:
	var spec: Dictionary = _spearmen([0, 1], SPAWN + Vector2(-FRIEND_OFF, 0))
	spec["formation"] = Unit.FORMATION_TIGHT
	return spec


## The block and that friend, whose ground its leaders do not see: the wing's men walk up against him.
func _stage_crowded() -> Array:
	var units: Array = await _stage([_spearmen(), _close_friend()])
	UnseenFriend.hide_in(_battle, units[1])
	await get_tree().physics_frame
	return units


## Where the block widened beside the field's hill stands: its east flank 24 wu short of the hill's
## patch at x 1150, as the block at x 1090 stood at the close pitch (4 files of 9 wu either side of
## the middle file: 1090 + 36 = 1126 = 1150 - 24). In open order the half-width is 4 x 36 = 144 wu,
## so the block stands at 1150 - 24 - 144 = 982. At the close pitch its whole flank lay along the
## hill (the patch spans y 380 to 580): SPEARMEN in ROCK_FILES files, 16 ranks, 15 x 9 = 135 wu
## deep, the front at y 537.5. It stands open, so its 16 ranks run 15 x 36 = 540 wu deep, past the
## hill's end: the front ranks stand by the rock and the rear ranks come up past them. Its front
## rank stands where it stood, so its centre stands 7.5 x 36 wu behind y 537.5, at 267.5.
const BY_THE_ROCK := Vector2(1150.0 - 24.0 - 4.0 * 36.0, 470.0 + 7.5 * 9.0 - 7.5 * 36.0)
## A second hill, off the block's west flank: clear of the files a widening about the middle sends west,
## and in the way of all of them if they went that side. So the block has no ground to widen away from the
## field's hill (OpensAway), widens about its middle, and the hill holds its east files short.
const FAR_HILL := {"rect": Rect2(500, 380, 80, 200), "type": "hill", "kind": "block"}
## The files of the block beside the hill (BY_THE_ROCK), as it stood at the close pitch.
const ROCK_FILES := 9
## Ticks for the drill to play out. In close order (9 wu pitch) the half-file drill ended by tick
## 620 centred and 737 held on a flank, the alternate-rank drill by ticks 389 and 476, under a limit
## of 800. The drill is done in open order (CloseOrderDrill), so the blocks stand in it from spawn:
## its pitch is 36 wu, 4 x 9, and every distance a man walks in the drill (across to his interval,
## up it by ranks) is a whole number of pitches, so at the same walk the limit is 4 x 800 = 3200.
const DRILL_TICKS := 3200
## The terrain drill (BY_THE_ROCK) stays in the drill, the files by the rock having no ground to open
## on: over the walk its front may fall back no more than 2.25 wu, a quarter of a body's
## width, as it was bounded in close order (the fall is a push on the front, not a walk, so it does
## not scale with the pitch), and no two men may come nearer, as they step past each other, than one
## body radius.
const TERRAIN_FELL := 0.25 * 9.0
const TERRAIN_CLOSEST := 0.5 * 9.0
const HALF_FILE := UnitFormation.ExplicatioDrill.HALF_FILE
const ALTERNATE_RANK := UnitFormation.ExplicatioDrill.ALTERNATE_RANK

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _stage(units: Array, hills: Array[Dictionary] = []) -> Array:
	Replay.forced_seed = 1948
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = units
	_battle.terrain = hills + _battle.TERRAIN.filter(   # its hill, and no wood for a man to go round
			func(patch: Dictionary) -> bool: return patch["kind"] == "block")
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var out: Array = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	return out


## A block of Spearmen standing in open order, where the drill is done (CloseOrderDrill): from
## close order the order would first open the block out, which test_close_order_drill covers.
func _spearmen(facing: Array = [0, 1], at: Vector2 = SPAWN, count: int = SPEARMEN) -> Dictionary:
	return {"team": 0, "type": "Spearmen", "x": at.x, "y": at.y, "count": count,
			"facing": facing, "formation": Unit.FORMATION_LOOSE}


func _run(ticks: int) -> void:
	for _i in range(ticks):
		await get_tree().physics_frame


func _free_battle() -> void:
	_battle.free()
	_battle = null
	await get_tree().physics_frame


## How far ahead along `forward` the block's front-most body stands.
func _front(u: Unit, forward: Vector2) -> float:
	var best: float = -INF
	for p in u._sim_soldier_pos:
		best = maxf(best, p.dot(forward))
	return best


## The block's bodies' extent along `axis`: [least, greatest].
func _extent(u: Unit, axis: Vector2) -> Vector2:
	var lo: float = INF
	var hi: float = -INF
	for p in u._sim_soldier_pos:
		lo = minf(lo, p.dot(axis))
		hi = maxf(hi, p.dot(axis))
	return Vector2(lo, hi)


func _nearest_pair(points: PackedVector2Array) -> float:
	var best: float = INF
	for i in range(points.size()):
		for j in range(i + 1, points.size()):
			best = minf(best, points[i].distance_to(points[j]))
	return best


## Man `i`'s role (UnitFormation.SoldierRole), NONE when the roles do not line up with the men.
func _role(u: Unit, i: int) -> int:
	if i < 0 or i >= u._sim_soldier_role.size() or u._sim_soldier_role.size() != u.soldiers:
		return UnitFormation.SoldierRole.NONE
	return u._sim_soldier_role[i]


func _count_role(u: Unit, role: int) -> int:
	var n: int = 0
	for i in range(u.soldiers):
		if _role(u, i) == role:
			n += 1
	return n


## For each man of `u`, the index of the man directly ahead of him in his own file (rank one
## less), or -1 for the head of a file.
func _man_ahead(u: Unit) -> PackedInt32Array:
	var at: Dictionary = {}
	for i in range(u.soldiers):
		at[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = i
	var out := PackedInt32Array()
	out.resize(u.soldiers)
	for i in range(u.soldiers):
		out[i] = int(at.get(Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i] - 1), -1))
	return out


## Whether man `i` of `u` stands in a file that stays (the front of an old file) in the
## explicatio under way, rather than in an interval.
func _stays(u: Unit, i: int) -> bool:
	return UnitFormation.explicatio_file_stays(u._sim_soldier_file[i], u._explicatio_lane_split)


## The file a man of an interval opened from: the file that stays beside his.
func _partner_file(u: Unit, f: int) -> int:
	return f + 1 if f / 2 < u._explicatio_lane_split else f - 1


## This tick's places of the explicatio under way.
func _places(u: Unit) -> PackedVector2Array:
	u._refresh_explicatio_follow(u.soldiers)
	return u._explicatio_places


## How many of `u`'s men stand more than the reform settle distance off their slots: read the
## tick a drill ends, the men it ended short of their places, the grid laid on every man.
func _short(u: Unit) -> int:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var n: int = 0
	for i in range(u.soldiers):
		if slots[i].distance_to(u._sim_soldier_pos[i]) > Unit.REFORM_SETTLE_EPS:
			n += 1
	return n


## The farthest any man of `u` stands from his slot.
func _worst_off_slot(u: Unit) -> float:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var worst: float = 0.0
	for i in range(u.soldiers):
		worst = maxf(worst, slots[i].distance_to(u._sim_soldier_pos[i]))
	return worst


## Walk the drill for up to `ticks` ticks and measure it: the farthest the front stood ahead of
## and behind where it began ("ahead", "behind"); the farthest any leader of a file that stays
## stood off the line the front stood on, either way, while the drill ran ("line"), and the
## farthest any man of the front rank stood off it when the drill ended ("end_line"); the closest
## two men came ("closest"); the farthest any man stood ahead of the man ahead of him in his file
## along the facing ("overtake", negative when every man stayed behind); the most men a body of
## another regiment touched on any tick ("pressed", Unit._explicatio_touched as the advance kept
## it); how many stood short of their places when it ended ("short", _short: more than the reform
## settle distance off the slot the grid then lays for them); the farthest any man's target moved
## when the drill ended, from his place on the last tick read (Unit._explicatio_places as the
## refresh left it) to the slot the grid then lays for him ("jump", -1 if it did not end); the most
## men waiting in their old files on any tick ("waited", Unit._explicatio_waiting) and how many
## still waited on the last tick of the drill ("last_waiting"); and the tick it ended ("ended", -1
## if it did not). Every reading is of what the tick left; nothing here runs the drill's own code.
## `kill_tick` >= 0 kills man `kill_index` on that tick through SoldierMelee.reap.
func _walk(u: Unit, ticks: int, kill_tick: int = -1, kill_index: int = -1) -> Dictionary:
	var forward: Vector2 = u.facing
	var front0: float = _front(u, forward)
	var out := {"ahead": -INF, "behind": INF, "line": 0.0, "end_line": INF, "closest": INF,
			"overtake": -INF, "ended": -1, "pressed": 0, "short": -1, "jump": -1.0, "waited": 0,
			"last_waiting": 0}
	var places := PackedVector2Array()
	for t in range(ticks):
		if t == kill_tick:
			u._sim_soldier_hp[kill_index] = 0.0
			SoldierMelee.reap(u, null)
		if u.explicatio_drill_active():
			places = u._explicatio_places.duplicate()
		await get_tree().physics_frame
		var front: float = _front(u, forward) - front0
		out["ahead"] = maxf(out["ahead"], front)
		out["behind"] = minf(out["behind"], front)
		out["closest"] = minf(out["closest"], _nearest_pair(u._sim_soldier_pos))
		out["pressed"] = maxi(out["pressed"], _touched_count(u._explicatio_touched))
		if u.explicatio_drill_active():
			out["last_waiting"] = u._explicatio_waiting.count(1)
			out["waited"] = maxi(out["waited"], out["last_waiting"])
		var end_line: float = 0.0
		for i in range(u.soldiers):
			if u._sim_soldier_rank[i] != 0:
				continue
			var off: float = absf(u._sim_soldier_pos[i].dot(forward) - front0)
			end_line = maxf(end_line, off)
			if u.explicatio_drill_active() and _stays(u, i):
				out["line"] = maxf(out["line"], off)
		if not u.explicatio_drill_active():
			out["ended"] = t
			out["end_line"] = end_line
			out["short"] = _short(u)
			out["jump"] = _jump(u, places)
			gut.p("ended %d, jump %.4f wu" % [t, out["jump"]])
			break
		var ahead_of: PackedInt32Array = _man_ahead(u)
		for i in range(u.soldiers):
			var j: int = ahead_of[i]
			if j >= 0:
				out["overtake"] = maxf(out["overtake"],
						(u._sim_soldier_pos[i] - u._sim_soldier_pos[j]).dot(forward))
	return out


## The farthest any man of `u`'s target moved as the drill ended: from his place on the last tick
## read (`places`) to the slot the grid lays for him; INF when the two do not line up.
func _jump(u: Unit, places: PackedVector2Array) -> float:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	if places.size() != slots.size():
		return INF
	var worst: float = 0.0
	for i in range(slots.size()):
		worst = maxf(worst, slots[i].distance_to(places[i]))
	return worst


## How many men `touched` shows a body of another regiment touching (ExplicatioTouch.men).
func _touched_count(touched: PackedVector2Array) -> int:
	var n: int = 0
	for d in touched:
		if d != Vector2.ZERO:
			n += 1
	return n
