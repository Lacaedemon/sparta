class_name PushBackAhead
extends RefCounted
## SoldierPushBack's read-ahead: the first comrade in a man's way.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## The first comrade of man `m` of `c` standing in his way: of the comrades whose bodies his own
## body would meet going on along his heading, the nearest, out to where he could pull up (Crowd.brake)
## beyond this tick's step, at his speed or, slower, at his walking pace (Crowd.pace): a man reads
## the way ahead as far as he needs to pull up from a walk, so a man coming at him down his lane is
## seen at the same distance whether he himself has just set off or is walking; -1 if none. He
## reads only the grid cells round the stretch of his heading out to there. `grid` holds every man
## where he stood when it was built, within `longest` (the longest own move of any man) of where he
## began the tick. Notes in `beside[m]` the nearest comrade, out as far, coming the other way (his
## own step against `m`'s heading) down a lane next to his own: not in his way, but within a body's
## width of it, so that closing sideways would take `m` into that comrade's lane
## (PushBackBeside._keep_beside); -1 if none.
static func _ahead(c: Crowd, m: int, delta: float, grid: Grid, longest: float,
		beside: PackedInt32Array) -> int:
	beside[m] = -1
	var v_len: float = c.vel[m].length()
	if v_len <= 0.0:
		return -1
	var u: Vector2 = c.vel[m] / v_len
	var speed: float = maxf(v_len, c.pace[m]) if is_finite(c.pace[m]) else v_len
	var far: float = speed * delta + speed * speed / (2.0 * c.brake[m])
	var p0: Vector2 = c.start[m]
	# The box round every body the tests below could take: none behind him, none past `far` by more
	# than touching, none further beside his way than twice touching; and each as the grid stands
	# it, off where it began the tick by its own move (and a hundredth of a wu for roundoff).
	var t_most: float = PushBackTouch._widest(c, m)
	var end: Vector2 = p0 + u * (far + t_most)
	var band := Vector2(absf(u.y), absf(u.x)) * (2.0 * t_most) + Vector2.ONE * (longest + 0.01)
	var lo: Vector2 = p0.min(end) - band
	var hi: Vector2 = p0.max(end) + band
	# The crowd's and the grid's arrays, read into locals once for the cell walk below.
	var head: PackedInt32Array = grid.head
	var nxt: PackedInt32Array = grid.nxt
	var cx: PackedInt32Array = grid.cx
	var cy: PackedInt32Array = grid.cy
	var mask: int = grid.mask
	var cell: float = grid.cell
	var team: PackedInt32Array = c.team
	var down: PackedByteArray = c.down
	var start: PackedVector2Array = c.start
	var group: PackedInt32Array = c.group
	var radius: PackedFloat32Array = c.radius
	var my_team: int = team[m]
	var my_group: int = group[m]
	var my_touch: float = c.group_touch[my_group]
	var my_r: float = radius[m]
	var best: int = -1
	var best_along: float = INF
	var next_along: float = INF
	for x in range(floori(lo.x / cell), floori(hi.x / cell) + 1):
		for y in range(floori(lo.y / cell), floori(hi.y / cell) + 1):
			var o: int = head[((x * 73856093) ^ (y * 19349663)) & mask]
			while o >= 0:
				if cx[o] != x or cy[o] != y or o == m or team[o] != my_team or down[o] == 1 \
						or (group[o] != my_group and c.passes(m, o)):
					o = nxt[o]
					continue
				var rel: Vector2 = start[o] - p0
				var along: float = rel.dot(u)
				var t: float = my_touch if group[o] == my_group else my_r + radius[o]
				if along > 0.0 and along - t <= far:
					var across: float = absf(rel.cross(u))
					if across < t:   # his body meets that one going on along his heading
						if along < best_along:
							best = o
							best_along = along
					elif across < 2.0 * t and along < next_along and c.step[o].dot(u) < 0.0:
						beside[m] = o
						next_along = along
				o = nxt[o]
	return best
