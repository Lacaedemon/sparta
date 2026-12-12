class_name SoldierPushBack
extends RefCounted
## Body contact between soldiers, run once a soldier tick after every unit's bodies have stepped
## and before each regiment couples to its men (Battle._on_soldier_tick). In order:
##
## 1. A man stops short (_stop_short). He does not walk into a comrade's body: the part of his
##    step that would carry him nearer than touching a comrade, as that comrade stood when the
##    tick began and less what that comrade steps away from him, is not taken, nor the speed that
##    would carry him on into him. He may still go round the man or along with him. Men of a block
##    in the fight and men in flight do not stop short. The rear ranks of a phalanx in the press
##    lean on the men ahead with their bodies (Asclepiodotus, Tactica 5.2: the ranks behind the
##    fifth "bear forward with their bodies"); the game gives every block in the fight that
##    licence, and a crowd in flight shoves.
## 2. Bodies do not overlap (_part). Two bodies nearer than touching are pushed apart until they
##    touch, whatever either man is steering for, by an impulse that acts on both, equal and
##    opposite. A man is pressed by another when the other has come at him this tick (his own step
##    and every shove he took, together) further than he has stepped at the other himself. A
##    pressed man pushes back with his own legs against the overlap still left, up to his own
##    strength for the tick (his mass x Unit.push_back_accel_mult x his body acceleration, times
##    delta). So he gives ground only to a press stronger than his own push, two men merely
##    standing touching press on each other with nothing, and a man driving into another is not
##    pressed by him. Stopping short never switches this off: a man who has stopped still pushes
##    back on a man, or a body, shoved into him.
## 3. Rock holds (_rock). A body pressed into impassable terrain is held on its margin, its drawn
##    edge grown by the body's radius, as SoldierBodies._keep_out_of_terrain holds a man in his
##    own step; a body that began the tick inside the drawn rock is left alone, by the same rule.
##
## Contact changes the velocity only of men it touches, and only the part carrying one into the
## other (_stop_closing): a body stops against a body, as against the rock. A man touching nobody
## keeps the velocity his own step gave him.
## A man lying felled is under the feet of the press, not standing in it: nobody stops short of him
## or is held off him, and he is held off nobody (what trampling does to him is not modelled here).
## Two bodies already overlapping when the tick began (a man getting up under a comrade) step
## apart at no more than walking pace (Unit.walk_speed, the slower man's), not thrown clear at once.
##
## A man's compression is the force pressed on him over the tick: the impulses of every body
## touching him and of the rock, over delta, written to Unit._sim_compression. A press piles up
## from behind: each man passes on what presses him and adds what he drives with, so a file
## driven into a standing man presses on him with more than any one man of it could.
## Deterministic: units are taken in uid order, their men in index order, and the pairs in the
## order a fixed grid walk finds them.

## Default for Unit.push_back_accel_mult: a man pushes back with the strength his legs walk with.
const PUSH_BACK_ACCEL_MULT: float = 1.0
## Passes of the pair and rock corrections per tick: a solver convergence count, not a gameplay
## parameter. One pass settles a pair; a press several men deep passes its push along one man
## per pass.
const ITERATIONS: int = 4
## Passes the rock correction may take to clear a body from rects packed tighter than a body
## (PathField.push_out_of_rects), as the step's own backstop does.
const ROCK_PASSES: int = 4
## Below this distance (wu) two body centres count as coincident, and are parted along a fixed
## direction taken from their indices. A solver epsilon.
const COINCIDENT: float = 1e-6

## The solver's pass count; tests may set it.
static var iterations: int = ITERATIONS


## The men of every close-tier unit, as flat arrays: what resolve() works on, and what a test
## builds by hand.
class Crowd:
	extends RefCounted
	## Where each man stood when the tick began.
	var start := PackedVector2Array()
	## Where his own step took him: resolved in place.
	var pos := PackedVector2Array()
	## His own step this tick, before contact (pos - start as gathered; after stopping short, the
	## step he took).
	var step := PackedVector2Array()
	## His velocity as his own step left it: contact trims it (resolved in place).
	var vel := PackedVector2Array()
	var mass := PackedFloat32Array()
	var radius := PackedFloat32Array()
	## The most force (mass * wu/s^2) his legs push back with.
	var strength := PackedFloat32Array()
	var team := PackedInt32Array()
	## Which unit he belongs to: an index into group_touch and group_grown.
	var group := PackedInt32Array()
	## 1 when he stops short of his comrades.
	var stops := PackedByteArray()
	## 1 when the rock holds him (he did not begin the tick inside the drawn rock).
	var holds := PackedByteArray()
	## 1 when he lies felled.
	var down := PackedByteArray()
	## The pace (wu/s) he steps out of a body he began the tick inside: his walking speed.
	var pace := PackedFloat32Array()
	## Per group: the distance two of its men touch at.
	var group_touch := PackedFloat32Array()
	## Per group: the block rects grown by its men's radius (Array[Rect2]); empty for no rock.
	var group_grown: Array = []
	var bounds := Rect2()
	## Out: the force pressed on each man this tick.
	var compression := PackedFloat32Array()

	## Add one man; returns his index.
	func add(p_start: Vector2, p_pos: Vector2, p_vel: Vector2, p_mass: float, p_radius: float,
			p_strength: float, p_team: int, p_group: int, p_stops: bool, p_holds: bool,
			p_down: bool = false, p_pace: float = INF) -> int:
		pace.append(p_pace)
		start.append(p_start)
		pos.append(p_pos)
		step.append(p_pos - p_start)
		vel.append(p_vel)
		mass.append(p_mass)
		radius.append(p_radius)
		strength.append(0.0 if p_down else p_strength)
		team.append(p_team)
		group.append(p_group)
		stops.append(1 if p_stops else 0)
		holds.append(1 if p_holds else 0)
		down.append(1 if p_down else 0)
		compression.append(0.0)
		return pos.size() - 1

	## Add a unit's worth of contact rules; returns its group index.
	func add_group(touch: float, grown: Array[Rect2]) -> int:
		group_touch.append(touch)
		group_grown.append(grown)
		return group_touch.size() - 1


## Resolve body contact for every close-tier unit of `units` after their bodies stepped this tick.
static func resolve(units: Array, delta: float) -> void:
	if delta <= 0.0:
		return
	var bodies: Array[Unit] = []
	for o in units:
		var u := o as Unit
		if u != null and u.tier != FormationTier.FAR and not u._sim_soldier_pos.is_empty():
			bodies.append(u)
	if bodies.is_empty():
		return
	bodies.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	var crowd := gather(bodies)
	settle(crowd, delta)
	scatter(bodies, crowd, delta)


## The distance under which two men of `unit` touch: two bodies' width, or the tightest pitch the
## order packs its men to when that is nearer, since close orders (a shield wall, a testudo) pack
## men closer than two bodies.
static func same_unit_touch(unit: Unit) -> float:
	var two: float = unit.soldier_body_radius() * 2.0
	var file_pitch: float = unit.file_pitch_wu()
	var rank_pitch: float = unit.rank_pitch_wu()
	var tight: float = minf(file_pitch, rank_pitch) if rank_pitch > 0.0 else file_pitch
	return minf(two, tight) if tight > 0.0 else two


## The force a man of `unit` pushes back with: his mass, times push_back_accel_mult, times the
## acceleration his legs drive him with.
static func strength_of(unit: Unit, mass: float) -> float:
	return mass * maxf(0.0, unit.push_back_accel_mult) * SoldierBodies.body_brake_accel_for(unit)


## Build the crowd from `bodies` (close-tier units in uid order) after their step.
static func gather(bodies: Array[Unit]) -> Crowd:
	var c := Crowd.new()
	var field: PathField = PathField.active
	var rock: bool = field != null and field.has_block_terrain()
	var drawn: Array[Rect2] = field.block_rects() if rock else ([] as Array[Rect2])
	if rock:
		c.bounds = field.field_bounds()
	for u in bodies:
		var n: int = u._sim_soldier_pos.size()
		var r: float = u.soldier_body_radius()
		var grown: Array[Rect2] = field.grown_block_rects(r) if rock else ([] as Array[Rect2])
		var g: int = c.add_group(same_unit_touch(u), grown)
		var mass: float = u.combat_profile()["mass"]
		var strength: float = strength_of(u, mass)
		var stops: bool = u.state != Unit.State.ROUTING and not u.is_engaged()
		var started: int = u._pos_at_step.size()
		for i in range(n):
			var p: Vector2 = u._sim_soldier_pos[i]
			var p0: Vector2 = u._pos_at_step[i] if i < started else p   # a man added this tick
			var v: Vector2 = u._sim_body_vel[i] if i < u._sim_body_vel.size() else Vector2.ZERO
			var down: bool = i < u._sim_prone.size() and u._sim_prone[i] > 0.0
			var holds: bool = rock and not PathField.inside_any_rect(p0, drawn)
			c.add(p0, p, v, mass, r, strength, u.team, g, stops, holds, down, u.walk_speed)
	return c


## Write the resolved crowd back onto `bodies`, the units gather() read it from, in the same order.
static func scatter(bodies: Array[Unit], c: Crowd, delta: float) -> void:
	var k: int = 0
	var visible_sq: float = pow(SoldierBodies.REST_SPEED * delta, 2.0)
	var rest_sq: float = SoldierBodies.REST_SPEED * SoldierBodies.REST_SPEED
	for u in bodies:
		var n: int = u._sim_soldier_pos.size()
		var routed: bool = u.state == Unit.State.ROUTING
		var has_vel: bool = u._sim_body_vel.size() == n
		u._sim_compression.resize(n)
		for i in range(n):
			if c.pos[k].distance_squared_to(u._sim_soldier_pos[i]) > visible_sq:
				u._render_dirty = true
			u._sim_soldier_pos[i] = c.pos[k]
			if has_vel:
				if routed and c.vel[k] != u._sim_body_vel[i] \
						and c.vel[k].length_squared() > rest_sq:
					SoldierFlightStep.face_run(u, i, c.vel[k])
				u._sim_body_vel[i] = c.vel[k]
			u._sim_compression[i] = c.compression[k]
			k += 1


## Stop short, part the bodies and hold them off the rock, in place on `c`.
static func settle(c: Crowd, delta: float) -> void:
	var n: int = c.pos.size()
	if n == 0 or delta <= 0.0:
		return
	var reach: float = 0.0
	for i in range(n):
		reach = maxf(reach, c.radius[i] * 2.0 + 2.0 * c.step[i].length())
	for g in range(c.group_touch.size()):
		reach = maxf(reach, c.group_touch[g])
	var longest: float = 0.0
	for i in range(n):
		longest = maxf(longest, c.step[i].length())
	var pairs: PackedInt32Array = _near(c, pairs_within(c.pos, reach), longest)
	_stop_short(c, pairs)
	var left := PackedFloat32Array()
	left.resize(n)
	for i in range(n):
		left[i] = c.strength[i] * delta
	var passes: int = 0
	var count: int = pairs.size() / 2
	for it in range(maxi(1, iterations)):
		passes += 1
		var moved: bool = false
		# Alternate passes walk the pairs back to front, so a push carried along a file settles in
		# a pass each way rather than one man per pass.
		for m in range(count):
			var k: int = 2 * (m if it % 2 == 0 else count - 1 - m)
			if _part(c, pairs[k], pairs[k + 1], delta, left):
				moved = true
		if _rock(c, delta):
			moved = true
		if not moved:
			break   # nothing overlaps any more: a further pass would change nothing
	for k in range(0, pairs.size(), 2):
		_stop_closing(c, pairs[k], pairs[k + 1])
	SimOps.add(SimOps.CONTACT_PAIR, pairs.size() / 2 * (passes + 2))


## Of the candidate `pairs` of `c`, those two men whose bodies this tick could bring into touch:
## nearer than their touching distance plus both their steps plus the `longest` step any man of the
## crowd took, since a shove passed along a file carries no further than the step that drove it.
static func _near(c: Crowd, pairs: PackedInt32Array, longest: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for k in range(0, pairs.size(), 2):
		var i: int = pairs[k]
		var j: int = pairs[k + 1]
		var reach: float = touch(c, i, j) + c.step[i].length() + c.step[j].length() + longest
		if c.pos[i].distance_squared_to(c.pos[j]) <= reach * reach:
			out.append(i)
			out.append(j)
	return out


## The distance at which men `i` and `j` of `c` touch.
static func touch(c: Crowd, i: int, j: int) -> float:
	if c.group[i] == c.group[j]:
		return c.group_touch[c.group[i]]
	return c.radius[i] + c.radius[j]


## Every pair of `points` standing within `reach` of each other, flat as [i0, j0, i1, j1, ...]
## with i < j, found through a grid of `reach`-sized cells (each point checks the 3 x 3 cells
## round its own). Deterministic: the order depends only on the points.
static func pairs_within(points: PackedVector2Array, reach: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var n: int = points.size()
	if n < 2 or reach <= 0.0:
		return out
	var size: int = 1
	while size < n * 2:
		size <<= 1
	var mask: int = size - 1
	var head := PackedInt32Array()
	head.resize(size)
	head.fill(-1)
	var nxt := PackedInt32Array()
	nxt.resize(n)
	var cx := PackedInt32Array()
	cx.resize(n)
	var cy := PackedInt32Array()
	cy.resize(n)
	for i in range(n):
		cx[i] = floori(points[i].x / reach)
		cy[i] = floori(points[i].y / reach)
		var h: int = ((cx[i] * 73856093) ^ (cy[i] * 19349663)) & mask
		nxt[i] = head[h]
		head[h] = i
	var reach_sq: float = reach * reach
	var candidates: int = 0
	for i in range(n):
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var x: int = cx[i] + dx
				var y: int = cy[i] + dy
				var j: int = head[((x * 73856093) ^ (y * 19349663)) & mask]
				while j >= 0:
					if j > i and cx[j] == x and cy[j] == y:
						candidates += 1
						if points[i].distance_squared_to(points[j]) < reach_sq:
							out.append(i)
							out.append(j)
					j = nxt[j]
	SimOps.add(SimOps.GRID_INSERT, n)
	SimOps.add(SimOps.GRID_CANDIDATE, candidates)
	return out


## Each man of `c` who stops short gives up the part of his step that would carry him into a
## comrade's body, for every comrade pair in `pairs`. His step is then the step he took: a man
## who stopped short of another is no longer coming on at him, so he pushes back on him (_part).
static func _stop_short(c: Crowd, pairs: PackedInt32Array) -> void:
	for k in range(0, pairs.size(), 2):
		var i: int = pairs[k]
		var j: int = pairs[k + 1]
		if c.team[i] != c.team[j] or c.down[i] == 1 or c.down[j] == 1:
			continue
		_stop(c, i, j)
		_stop(c, j, i)
	for i in range(c.pos.size()):
		c.step[i] = c.pos[i] - c.start[i]


## Man `i` stops short of comrade `j`: of his step toward where `j` stood when the tick began he
## takes no more than the room between their bodies then, plus what `j` steps away from him, and
## he sheds the speed that would carry him on into `j` beyond the speed `j` draws away at.
static func _stop(c: Crowd, i: int, j: int) -> void:
	if c.stops[i] == 0:
		return
	var apart: Vector2 = c.start[i] - c.start[j]
	var d: float = apart.length()
	if d <= COINCIDENT:
		return
	var n: Vector2 = apart / d   # from j toward i
	var room: float = maxf(0.0, d - touch(c, i, j))
	var draw: float = maxf(0.0, -c.step[j].dot(n))
	var approach: float = -(c.pos[i] - c.start[i]).dot(n)
	var excess: float = approach - room - draw
	if excess > 0.0:
		c.pos[i] += n * excess
		var closing: float = -c.vel[i].dot(n) - maxf(0.0, -c.vel[j].dot(n))
		if closing > 0.0:
			c.vel[i] += n * closing


## Part men `i` and `j` of `c` if their bodies overlap. The impulse J parts them by exactly the
## overlap this tick. A man the other presses (see the class doc) pushes back on him with the
## impulse that would undo the overlap left (the other's mass times the parting speed asked), up to
## what his strength has left this tick (`left`); the ground under him takes it, so he is moved by
## J less his push and the other by the rest. J is added, as a force, to both men's compression.
## Returns whether they overlapped.
static func _part(c: Crowd, i: int, j: int, delta: float, left: PackedFloat32Array) -> bool:
	if c.down[i] == 1 or c.down[j] == 1:
		return false
	var gap: Vector2 = c.pos[i] - c.pos[j]
	var reach: float = touch(c, i, j)
	var d_sq: float = gap.length_squared()
	# Bodies that began the tick inside each other step apart at walking pace this tick.
	var began: float = c.start[i].distance_to(c.start[j])
	if began < reach:
		reach = minf(reach, began + minf(c.pace[i], c.pace[j]) * delta)
	if d_sq >= reach * reach:
		return false
	var d: float = sqrt(d_sq)
	var n: Vector2
	if d > COINCIDENT:
		n = gap / d   # from j toward i
	else:
		n = Vector2.RIGHT.rotated(TAU * float((i * 31 + j) % 97) / 97.0)
	var need: float = (reach - d) / delta   # the parting speed this tick asks for
	var mi: float = maxf(c.mass[i], 0.01)
	var mj: float = maxf(c.mass[j], 0.01)
	# A man is pressed by the other when the other has come at him this tick (his own step and
	# every shove so far, together) further than he has stepped at the other of his own accord. He
	# then pushes back on the overlap left this pass, so a shove answered in an earlier pass is not
	# answered twice; two men standing touching press each other with nothing, and a man driving
	# into another is not pressed by him, however far he is shoved back.
	var i_step: float = -c.step[i].dot(n)
	var j_step: float = c.step[j].dot(n)
	var i_came: float = -(c.pos[i] - c.start[i]).dot(n)
	var j_came: float = (c.pos[j] - c.start[j]).dot(n)
	var ri: float = minf(left[i], mj * need) if j_came > maxf(0.0, i_step) else 0.0
	var rj: float = minf(left[j], mi * need) if i_came > maxf(0.0, j_step) else 0.0
	var mu: float = 1.0 / (1.0 / mi + 1.0 / mj)
	var big_j: float = mu * (need + ri / mi + rj / mj)
	if big_j < ri:
		big_j = mj * need + rj   # i holds his ground: j gives all of it
		ri = big_j
	elif big_j < rj:
		big_j = mi * need + ri   # j holds his ground
		rj = big_j
	left[i] -= ri
	left[j] -= rj
	c.pos[i] += n * ((big_j - ri) / mi * delta)
	c.pos[j] -= n * ((big_j - rj) / mj * delta)
	c.compression[i] += big_j / delta
	c.compression[j] += big_j / delta
	return true


## Hold every body of `c` the rock holds on the rock's margin; the rock's reaction is added to
## the man's compression and the speed carrying him into it is dropped. Returns whether the rock
## moved anyone.
static func _rock(c: Crowd, delta: float) -> bool:
	var moved: bool = false
	if c.holds.find(1) < 0:
		return false   # no rock on the field, or nobody it holds
	for i in range(c.pos.size()):
		if c.holds[i] == 0:
			continue
		var grown: Array[Rect2] = c.group_grown[c.group[i]]
		var p: Vector2 = c.pos[i]
		var q: Vector2 = PathField.push_out_of_rects(p, grown, ROCK_PASSES, c.bounds)
		if q == p:
			continue
		var push: float = p.distance_to(q)
		var outward: Vector2 = (q - p) / push
		c.pos[i] = q
		moved = true
		var into: float = c.vel[i].dot(outward)
		if into < 0.0:
			c.vel[i] -= outward * into
		c.compression[i] += c.mass[i] * push / (delta * delta)
	SimOps.add(SimOps.TERRAIN_PROJECT, c.pos.size())
	return moved


## Neither of two touching men `i` and `j` of `c` keeps the speed that carries him into the
## other beyond the speed the other draws away at: it only ever trims his own motion.
static func _stop_closing(c: Crowd, i: int, j: int) -> void:
	if c.down[i] == 1 or c.down[j] == 1:
		return
	var gap: Vector2 = c.pos[i] - c.pos[j]
	var d: float = gap.length()
	if d <= COINCIDENT or d > touch(c, i, j) * (1.0 + 1e-4):
		return
	var n: Vector2 = gap / d   # from j toward i
	var ci: float = -c.vel[i].dot(n) - maxf(0.0, -c.vel[j].dot(n))
	if ci > 0.0:
		c.vel[i] += n * ci
	var cj: float = c.vel[j].dot(n) - maxf(0.0, c.vel[i].dot(n))
	if cj > 0.0:
		c.vel[j] -= n * cj


## The deepest any standing man of `unit` stands inside the touching distance of another standing
## body of `units` (his own unit's included), in wu: 0 when no body overlaps his. For the state
## dump. A man lying felled is under the press, not in it (see the class doc), so he is left out;
## a man getting up under a comrade counts from the tick he stands.
static func deepest_overlap(unit: Unit, units: Array) -> float:
	var deepest: float = 0.0
	var mine: PackedVector2Array = unit._sim_soldier_pos
	if mine.is_empty():
		return 0.0
	var own: float = same_unit_touch(unit)
	var r: float = unit.soldier_body_radius()
	var lo: Vector2 = mine[0]
	var hi: Vector2 = mine[0]
	for p in mine:
		lo = lo.min(p)
		hi = hi.max(p)
	for o in units:
		var u := o as Unit
		if u == null or u.tier == FormationTier.FAR or u._sim_soldier_pos.is_empty():
			continue
		var reach: float = own if u == unit else r + u.soldier_body_radius()
		var box := Rect2(lo, hi - lo).grow(reach)
		for b in range(u._sim_soldier_pos.size()):
			var q: Vector2 = u._sim_soldier_pos[b]
			if not box.has_point(q) or _lies(u, b):
				continue
			for a in range(mine.size()):
				if u == unit and a >= b:
					break
				if _lies(unit, a):
					continue
				var d: float = mine[a].distance_to(q)
				if d < reach:
					deepest = maxf(deepest, reach - d)
	return deepest


## Whether man `i` of `unit` lies felled.
static func _lies(unit: Unit, i: int) -> bool:
	return i < unit._sim_prone.size() and unit._sim_prone[i] > 0.0
