class_name PushBackAhead
extends RefCounted
## SoldierPushBack's read-ahead: the first comrade in a man's way.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## The first comrade of each man of `c` standing in his way, in `ahead` (-1 if none): of the comrades
## whose bodies his own body would meet going on along his heading, the nearest, out to where he
## could pull up (Crowd.brake) beyond this tick's step, at his speed or, slower, at his walking pace
## (Crowd.pace): a man reads the way ahead as far as he needs to pull up from a walk, so a man coming
## at him down his lane is seen at the same distance whether he himself has just set off or is
## walking. Read for each man who stops short and can brake, whose first comrade does not dress on
## him (PushBackDress) and is not one he leans on (PushBackLean). He reads only the grid cells round the stretch of his heading out to there.
## `grid` holds every man where he stood when it was built, within `longest` (the longest own move of
## any man) of where he began the tick. Notes in `beside` the nearest comrade, out as far, coming the
## other way (his own step against the man's heading) down a lane next to his own: not in his way, but
## within a body's width of it, so that closing sideways would take him into that comrade's lane
## (PushBackBeside._keep_beside); -1 if none.
## Nobody has braked yet, so the crowd is read in one walk. The man beside his way is read by the
## step he takes this tick, read before anyone brakes, not by his speed as the tick began
## (Crowd.seen), and whom a comrade dresses on (c.dresses) is set this tick too: both are reads of
## what another does in the same tick.
static func _look_ahead(c: Crowd, delta: float, grid: Grid, longest: float,
		ahead: PackedInt32Array, beside: PackedInt32Array) -> void:
	ahead.fill(-1)
	beside.fill(-1)
	# The crowd's and the grid's arrays, read into locals once for the walk below.
	var head: PackedInt32Array = grid.head
	var nxt: PackedInt32Array = grid.nxt
	var col: PackedInt32Array = grid.col
	var cell: float = grid.cell
	var team: PackedInt32Array = c.team
	var down: PackedByteArray = c.down
	var start: PackedVector2Array = c.start
	var step: PackedVector2Array = c.step
	var group: PackedInt32Array = c.group
	var radius: PackedFloat32Array = c.radius
	var vel: PackedVector2Array = c.vel
	var stops: PackedByteArray = c.stops
	var brake: PackedFloat32Array = c.brake
	var pace: PackedFloat32Array = c.pace
	for m in range(start.size()):
		var v_len: float = vel[m].length()
		if v_len <= 0.0 or stops[m] == 0 or down[m] == 1 or not is_finite(brake[m]) \
				or brake[m] <= 0.0:
			continue
		var u: Vector2 = vel[m] / v_len
		var speed: float = maxf(v_len, pace[m]) if is_finite(pace[m]) else v_len
		var far: float = speed * delta + speed * speed / (2.0 * brake[m])
		var p0: Vector2 = start[m]
		var my_team: int = team[m]
		var my_group: int = group[m]
		var my_touch: float = c.group_touch[my_group]
		var my_r: float = radius[m]
		# The box round every body the tests below could take: none behind him, none past `far` by
		# more than touching, none further beside his way than twice touching; and each as the grid
		# stands it, off where it began the tick by its own move (and a hundredth of a wu for
		# roundoff).
		var t_most: float = maxf(my_touch, my_r + c.max_radius)   # PushBackTouch._widest
		var end: Vector2 = p0 + u * (far + t_most)
		var band := Vector2(absf(u.y), absf(u.x)) * (2.0 * t_most) + Vector2.ONE * (longest + 0.01)
		var lo: Vector2 = p0.min(end) - band
		var hi: Vector2 = p0.max(end) + band
		var best: int = -1
		var best_along: float = INF
		var next_along: float = INF
		var y_lo: int = maxi(floori(lo.y / cell) - grid.y0, 0)
		var y_past: int = mini(floori(hi.y / cell) - grid.y0 + 1, grid.rows)
		for x in range(maxi(floori(lo.x / cell) - grid.x0, 0),
				mini(floori(hi.x / cell) - grid.x0 + 1, col.size())):
			if col[x] < 0:
				continue
			for k in range(col[x] + y_lo, col[x] + y_past):
				var o: int = head[k]
				while o >= 0:
					# Where he stands is asked first, since it turns most men away (`m` himself, who is
					# no way along, among them): all these tests must pass, in whatever order.
					var rel: Vector2 = start[o] - p0
					var along: float = rel.dot(u)
					if along > 0.0 and (along < best_along or along < next_along) \
							and team[o] == my_team and down[o] == 0 \
							and (group[o] == my_group or not c.passes(m, o)):
						var t: float = my_touch if group[o] == my_group else my_r + radius[o]
						if along - t <= far:
							var across: float = absf(rel.cross(u))
							if across < t:   # his body meets that one going on along his heading
								if along < best_along:
									best = o
									best_along = along
							elif across < 2.0 * t and along < next_along and step[o].dot(u) < 0.0:
								beside[m] = o
								next_along = along
					o = nxt[o]
		if best >= 0 and c.dresses[best] != m and not PushBackLean.leans(c, m, best):
			ahead[m] = best
