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
##    licence, and a crowd in flight shoves. Two men who block each other, with no free way to
##    slide along each other, then follow a rule of the road read from their own headings and how
##    far each is from his place (_give_way): one steps back along his own approach.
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
##    The edge of the ground a man may stand on (_fence; UnitTargeting.ground_of: the field, or for
##    a man in flight the field and its margin) holds him the same way: contact never carries a
##    man further off the field than his own step took him.
##
## Contact changes the velocity only of men it touches, and along the line between them. A man
## stops against a comrade, as against the rock (_stop_closing). Two enemies collide (_collide):
## their momentum carries them on together, as their masses say, and the man driven back pushes
## back with his legs; the blow presses on both (_part). The edge of his ground holds off speed
## blows would carry him off it with (_carry_cap, _keep_on_ground), which may take speed off him
## across those lines too. A man touching nobody keeps the velocity his own
## step gave him. (A horse refusing a formed body, or a man pulling up short of an enemy of his own
## accord, is a choice of his, not contact, and is not modelled here.)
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
const WorldScaleRef = preload("res://scripts/WorldScale.gd")
## Default for Unit.pull_up_accel (wu/s^2): how hard a man brakes to pull up short of a body in
## his way. A man pulls up from a walk within about one pace: walking at 2.25 m/s
## (FarTierFormation.DEFAULT_MARCH_SPEED) with a pace of 0.75 m, v^2 / (2 d) = 2.25^2 / 1.5 =
## 3.375 m/s^2. From a sprint (4.5 m/s) that gives 3 m, four paces, which is "a few paces" as it
## should. The body steering's acceleration (Unit.accel, 30 wu/s^2 = 1.5 m/s^2) is how hard a man
## gets going and settles on his place, and would stop a walker only after 34 wu (1.7 m, over two
## paces), so it is not used here.
const PULL_UP_ACCEL: float = 3.375 * WorldScaleRef.WU_PER_M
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
## The roundoff of a position, as a fraction of its distance from the origin: a few units in the
## last place of the 32-bit floats positions are stored in. A step shorter than this is roundoff,
## not a step. A solver epsilon.
const ROUNDOFF: float = 1e-6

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
	## His velocity as his own step left it: contact changes it (resolved in place).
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
	## His way (wu) from where he stood to his own place when he stepped (Unit._sim_to_place):
	## zero for a man with no place to go to.
	var place := PackedVector2Array()
	## The most speed (wu/s^2) he can shed pulling up (Unit.pull_up_accel): INF for a
	## man who can always pull up short.
	var brake := PackedFloat32Array()
	## The file of his own place in his unit's order (Unit._sim_soldier_file): -1 for a man whose
	## unit deals no files.
	var file := PackedInt32Array()
	## Per group: the distance two of its men touch at.
	var group_touch := PackedFloat32Array()
	## Per group: the block rects grown by its men's radius (Array[Rect2]); empty for no rock.
	var group_grown: Array = []
	## Per group: the ground its men may be pushed about on (UnitTargeting.ground_of); a rect with
	## no area for none.
	var group_ground: Array[Rect2] = []
	## Per group: how fast (wu/s^2) its men's own steps shed speed they are not driving at
	## (SoldierBodies.body_brake_accel_for); INF for not given.
	var group_shed := PackedFloat32Array()
	## Per man: where contact may move him (_lay_fence), his ground grown to take in where he began
	## the tick and where his own moves left him, so contact never carries him further off it than
	## he went himself. No area for no bound.
	var fence: Array[Rect2] = []
	var bounds := Rect2()
	## The largest of `radius`.
	var max_radius: float = 0.0
	## Out: the force pressed on each man this tick.
	var compression := PackedFloat32Array()

	## Add one man; returns his index.
	func add(p_start: Vector2, p_pos: Vector2, p_vel: Vector2, p_mass: float, p_radius: float,
			p_strength: float, p_team: int, p_group: int, p_stops: bool, p_holds: bool,
			p_down: bool = false, p_pace: float = INF, p_place: Vector2 = Vector2.ZERO,
			p_brake: float = INF, p_file: int = -1) -> int:
		file.append(p_file)
		pace.append(p_pace)
		brake.append(p_brake)
		place.append(p_place)
		start.append(p_start)
		pos.append(p_pos)
		step.append(p_pos - p_start)
		vel.append(p_vel)
		mass.append(p_mass)
		radius.append(p_radius)
		max_radius = maxf(max_radius, p_radius)
		strength.append(0.0 if p_down else p_strength)
		team.append(p_team)
		group.append(p_group)
		stops.append(1 if p_stops else 0)
		holds.append(1 if p_holds else 0)
		down.append(1 if p_down else 0)
		compression.append(0.0)
		return pos.size() - 1

	## Add a unit's worth of contact rules; returns its group index. `ground` is the ground its men
	## may be pushed about on; a rect with no area leaves them unbounded. `shed`, how fast its men's
	## steps shed speed (group_shed).
	func add_group(touch: float, grown: Array[Rect2], ground: Rect2 = Rect2(),
			shed: float = INF) -> int:
		group_touch.append(touch)
		group_grown.append(grown)
		group_ground.append(ground)
		group_shed.append(shed)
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
		var g: int = c.add_group(same_unit_touch(u), grown, UnitTargeting.ground_of(u),
				SoldierBodies.body_brake_accel_for(u))
		var mass: float = u.combat_profile()["mass"]
		var strength: float = strength_of(u, mass)
		var brake: float = u.pull_up_accel
		var stops: bool = u.state != Unit.State.ROUTING and not u.is_engaged()
		var started: int = u._pos_at_step.size()
		var dealt: bool = u._sim_soldier_file.size() == n
		for i in range(n):
			var p: Vector2 = u._sim_soldier_pos[i]
			var p0: Vector2 = u._pos_at_step[i] if i < started else p   # a man added this tick
			var v: Vector2 = u._sim_body_vel[i] if i < u._sim_body_vel.size() else Vector2.ZERO
			var down: bool = i < u._sim_prone.size() and u._sim_prone[i] > 0.0
			var holds: bool = rock and not PathField.inside_any_rect(p0, drawn)
			var place: Vector2 = u._sim_to_place[i] if u._sim_to_place.size() == n else Vector2.ZERO
			c.add(p0, p, v, mass, r, strength, u.team, g, stops, holds, down, u.walk_speed, place,
					brake, u._sim_soldier_file[i] if dealt else -1)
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
	var widest: float = 0.0   # the widest touching distance of any pair
	var longest: float = 0.0   # the longest move any man makes of his own
	var own := PackedFloat32Array()   # each man's own move: his step, or a sidestep if longer
	own.resize(n)
	for i in range(n):
		widest = maxf(widest, c.radius[i] * 2.0)
		own[i] = c.step[i].length()
		# A man walking under his own steering may instead step aside at his walking pace (_give_way).
		if c.stops[i] == 1 and own[i] > 0.0 and is_finite(c.pace[i]):
			own[i] = maxf(own[i], c.pace[i] * delta)
		longest = maxf(longest, own[i])
	for g in range(c.group_touch.size()):
		widest = maxf(widest, c.group_touch[g])
	# The pairs this tick could bring into touch: nearer than touching plus both their reach, each
	# man's own move and the crowd's mean own move for what contact may move him besides. A man
	# moved further, by contact or the rock, is looked up again below (_meet_shoved), so that
	# allowance only trades pairs walked against men looked up again; it decides nothing.
	var mean_own: float = 0.0
	for i in range(n):
		mean_own += own[i] / n
	var reach := PackedFloat32Array()
	reach.resize(n)
	var span := PackedFloat32Array()   # each man's widest touching distance and twice his reach
	span.resize(n)
	var total: float = 0.0
	for i in range(n):
		reach[i] = own[i] + mean_own
		span[i] = maxf(2.0 * c.radius[i], c.group_touch[c.group[i]]) + 2.0 * reach[i]
		total += span[i]
	# Cells as wide as a man's span on average: a lookup reads a few cells round each man.
	var grid := Grid.new(c.pos, total / n)
	var pairs: PackedInt32Array = _pairs(c, grid, reach, span)
	_stop_short(c, pairs, delta, grid, widest + 2.0 * longest, longest)
	_lay_fence(c)
	var left := PackedFloat32Array()
	left.resize(n)
	for i in range(n):
		left[i] = c.strength[i] * delta
	# Men moved in the last pass: only pairs with one of them in can have come to overlap since.
	var hot := PackedByteArray()
	hot.resize(n)
	hot.fill(1)
	var known := {}
	var moved := PackedFloat32Array()   # how far each man stands from where the grid stood him
	moved.resize(n)
	var checked: int = 0
	var touch_sq := PackedFloat32Array()   # each pair's touching distance, squared
	var passes: int = maxi(1, iterations)   # and one more for each pass that found a new pair
	var it: int = -1
	while it + 1 < passes:
		it += 1
		var heat := PackedByteArray()
		heat.resize(n)
		var count: int = pairs.size() / 2
		_touch_sq(c, pairs, touch_sq)
		# Alternate passes walk the pairs back to front, so a push carried along a file settles in
		# a pass each way rather than one man per pass.
		for m in range(count):
			var q: int = m if it % 2 == 0 else count - 1 - m
			var i: int = pairs[2 * q]
			var j: int = pairs[2 * q + 1]
			if hot[i] == 0 and hot[j] == 0:
				continue
			checked += 1
			if c.pos[i].distance_squared_to(c.pos[j]) < touch_sq[q]:   # the cheap test before the call
				_part(c, i, j, delta, left, heat)
		if it == 0:   # and the men stopping short and giving way moved before this pass
			for i in range(n):
				if c.pos[i] != grid.points[i]:
					heat[i] = 1
		_fence(c, delta, heat)   # before the rock, so the rock's hold is the last word in a pass
		_rock(c, delta, heat)
		if heat.find(1) < 0:
			break   # nothing moved: no pair overlaps any more
		if _meet_shoved(c, grid, pairs, known, heat, reach, moved) \
				and passes < 2 * maxi(1, iterations):
			passes += 1
		hot = heat
	_touch_sq(c, pairs, touch_sq)
	var near_sq: float = (1.0 + 1e-4) * (1.0 + 1e-4)   # touching, give or take roundoff
	# Enemies collide first. A blow one pair takes can set its man closing on another foe, so their
	# passes run until none changes a speed, up to the solver's pass count (a convergence count, as
	# for parting). Then comrades stop against each other, once, as they always have: a man struck
	# from the front with a comrade at his back is stopped by him whichever pair the grid walk found
	# first, and the man who struck him, still coming on, meets him again next tick, a body the
	# heavier for the file behind him.
	var touching := PackedByteArray()
	touching.resize(pairs.size() / 2)
	for q in range(pairs.size() / 2):
		if c.pos[pairs[2 * q]].distance_squared_to(c.pos[pairs[2 * q + 1]]) <= touch_sq[q] * near_sq:
			touching[q] = 1   # the cheap test, before either call
	var walks: int = 2   # the touching test above and the comrades' pass below
	var before: PackedVector2Array = c.vel.duplicate()   # as each man's own step left him
	for _pass in range(maxi(1, iterations)):
		walks += 1
		var changed: bool = false
		for q in range(pairs.size() / 2):
			var i: int = pairs[2 * q]
			var j: int = pairs[2 * q + 1]
			if touching[q] == 1 and c.team[i] != c.team[j] \
					and _collide(c, i, j, left, before, delta):
				changed = true
		if not changed:
			break
	_keep_on_ground(c, before, delta)
	for q in range(pairs.size() / 2):
		var i: int = pairs[2 * q]
		var j: int = pairs[2 * q + 1]
		if touching[q] == 1 and c.team[i] == c.team[j]:
			_stop_closing(c, i, j)
	SimOps.add(SimOps.CONTACT_PAIR, checked + walks * (pairs.size() / 2))


## Every pair of `c` (looked up in `grid`) nearer than their touching distance plus both their
## `reach`, flat as [i0, j0, i1, j1, ...], each pair once. `span` is each man's widest touching
## distance plus twice his reach: the pair is no further apart than the larger of their two spans
## (each is at least the sum of half of each), so it is looked up from the man with the larger span
## (from the lower index on a tie), out to his span, and a man of a short span reads few cells.
static func _pairs(c: Crowd, grid: Grid, reach: PackedFloat32Array,
		span: PackedFloat32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	var seen: int = 0
	var cell: float = grid.cell
	# The crowd's and the grid's arrays, read into locals once for the cell walk below.
	var head: PackedInt32Array = grid.head
	var nxt: PackedInt32Array = grid.nxt
	var cx: PackedInt32Array = grid.cx
	var cy: PackedInt32Array = grid.cy
	var mask: int = grid.mask
	var pos: PackedVector2Array = c.pos
	var group: PackedInt32Array = c.group
	var radius: PackedFloat32Array = c.radius
	for i in range(pos.size()):
		var p: Vector2 = pos[i]
		var gi: int = group[i]
		var s: float = span[i]
		var ri: float = radius[i]
		var reach_i: float = reach[i]
		var own_touch: float = c.group_touch[gi]
		for x in range(floori((p.x - s) / cell), floori((p.x + s) / cell) + 1):
			for y in range(floori((p.y - s) / cell), floori((p.y + s) / cell) + 1):
				var j: int = head[((x * 73856093) ^ (y * 19349663)) & mask]
				while j >= 0:
					if cx[j] == x and cy[j] == y and (span[j] < s or (span[j] == s and j > i)):
						seen += 1
						var r: float = (own_touch if group[j] == gi else ri + radius[j]) \
								+ reach_i + reach[j]
						if p.distance_squared_to(pos[j]) <= r * r:
							out.append(mini(i, j))
							out.append(maxi(i, j))
					j = nxt[j]
	SimOps.add(SimOps.GRID_CANDIDATE, seen)
	return out


## Add to `pairs` each pair now overlapping that `pairs` lacks. `pairs` holds every pair nearer,
## where the grid stood them, than touching plus both men's `reach`; so a pair it lacks has a man
## who has since moved further than his own reach, by stopping short, giving way, contact or the
## rock. Each such man is looked up in `grid` around where it stood him, out to his widest touching
## distance (_widest) plus his own move plus the most any man has moved. A pair found is marked in
## `heat`, so the next pass looks at it. Returns whether any was found. `known` holds the pairs as
## keys, filled on first need. `moved` holds how far each man stands from where the grid stood him,
## kept up for the men `heat` marks as moved this pass. Nothing is looked up when nobody moved.
static func _meet_shoved(c: Crowd, grid: Grid, pairs: PackedInt32Array, known: Dictionary,
		heat: PackedByteArray, reach: PackedFloat32Array, moved: PackedFloat32Array) -> bool:
	var n: int = c.pos.size()
	var most: float = 0.0
	var any: bool = false
	for i in range(n):
		if heat[i] == 1:
			moved[i] = c.pos[i].distance_to(grid.points[i])
		most = maxf(most, moved[i])
		any = any or moved[i] > reach[i]
	if not any:
		return false
	var found: bool = false
	for i in range(n):
		if moved[i] <= reach[i]:
			continue
		for j in grid.near(grid.points[i], _widest(c, i) + moved[i] + most):
			if j == i:
				continue
			var t: float = touch(c, i, j)
			if c.pos[i].distance_squared_to(c.pos[j]) >= t * t:
				continue
			if known.is_empty():
				for k in range(0, pairs.size(), 2):
					known[pairs[k] * n + pairs[k + 1]] = true
			var key: int = mini(i, j) * n + maxi(i, j)
			if known.has(key):
				continue
			known[key] = true
			pairs.append(mini(i, j))
			pairs.append(maxi(i, j))
			heat[i] = 1
			heat[j] = 1
			found = true
	return found


## A grid over points, in cells `cell` wide: what settle() finds each man's neighbours in.
## Deterministic: a lookup visits cells in a fixed order and each cell's points in index order.
class Grid:
	extends RefCounted
	var cell: float
	var points: PackedVector2Array
	var mask: int
	var head := PackedInt32Array()
	var nxt := PackedInt32Array()
	var cx := PackedInt32Array()
	var cy := PackedInt32Array()

	func _init(p_points: PackedVector2Array, p_cell: float) -> void:
		points = p_points.duplicate()
		cell = maxf(p_cell, 1e-3)
		var n: int = points.size()
		var size: int = 1
		while size < n * 2:
			size <<= 1
		mask = size - 1
		head.resize(size)
		head.fill(-1)
		nxt.resize(n)
		cx.resize(n)
		cy.resize(n)
		for i in range(n - 1, -1, -1):   # so each cell lists its points in index order
			cx[i] = floori(points[i].x / cell)
			cy[i] = floori(points[i].y / cell)
			var h: int = _hash(cx[i], cy[i])
			nxt[i] = head[h]
			head[h] = i
		SimOps.add(SimOps.GRID_INSERT, n)

	func _hash(x: int, y: int) -> int:
		return ((x * 73856093) ^ (y * 19349663)) & mask

	## The points that stood (when the grid was built) within `within` of `p` along each axis,
	## and maybe a few more.
	func near(p: Vector2, within: float) -> PackedInt32Array:
		return box(p - Vector2(within, within), p + Vector2(within, within))

	## The points that stood (when the grid was built) in the box from `lo` to `hi`, and maybe a
	## few more.
	func box(lo: Vector2, hi: Vector2) -> PackedInt32Array:
		var out := PackedInt32Array()
		var seen: int = 0
		for x in range(floori(lo.x / cell), floori(hi.x / cell) + 1):
			for y in range(floori(lo.y / cell), floori(hi.y / cell) + 1):
				var j: int = head[_hash(x, y)]
				while j >= 0:
					if cx[j] == x and cy[j] == y:
						out.append(j)
						seen += 1
					j = nxt[j]
		SimOps.add(SimOps.GRID_CANDIDATE, seen)
		return out


## Fill `out` with each pair's touching distance squared, one per pair of `pairs`, adding only the
## pairs `out` does not yet hold (pairs are only ever added, at the end).
static func _touch_sq(c: Crowd, pairs: PackedInt32Array, out: PackedFloat32Array) -> void:
	var group: PackedInt32Array = c.group
	var radius: PackedFloat32Array = c.radius
	for q in range(out.size(), pairs.size() / 2):
		var i: int = pairs[2 * q]
		var j: int = pairs[2 * q + 1]
		var t: float = c.group_touch[group[i]] if group[i] == group[j] else radius[i] + radius[j]
		out.append(t * t)


## The distance at which men `i` and `j` of `c` touch.
static func touch(c: Crowd, i: int, j: int) -> float:
	if c.group[i] == c.group[j]:
		return c.group_touch[c.group[i]]
	return c.radius[i] + c.radius[j]


## The widest distance at which man `i` of `c` touches any other: no less than touch(c, i, j) for
## every j.
static func _widest(c: Crowd, i: int) -> float:
	return maxf(c.group_touch[c.group[i]], c.radius[i] + c.max_radius)


## Every pair of `points` standing within `reach` of each other, flat as [i0, j0, i1, j1, ...]
## with i < j, found through a Grid of `reach`-wide cells. Deterministic: the order depends only
## on the points.
static func pairs_within(points: PackedVector2Array, reach: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if points.size() < 2 or reach <= 0.0:
		return out
	var grid := Grid.new(points, reach)
	var reach_sq: float = reach * reach
	for i in range(points.size()):
		for j in grid.near(points[i], reach):
			if j > i and points[i].distance_squared_to(points[j]) < reach_sq:
				out.append(i)
				out.append(j)
	return out


## Each man of `c` who stops short gives up the part of his step that would carry him into a
## comrade's body, for every comrade pair in `pairs`; then two men who block each other give way
## (_give_way). His step is then the step he took: a man who stopped short of another is no
## longer coming on at him, so he pushes back on him (_part).
static func _stop_short(c: Crowd, pairs: PackedInt32Array, delta: float, grid: Grid,
		look: float, longest: float) -> void:
	var want: PackedVector2Array = c.step.duplicate()   # each man's own step, before any stop
	var cut := PackedByteArray()   # [k]: i stopped short of j; [k + 1]: j of i
	cut.resize(pairs.size())
	var ahead := PackedInt32Array()   # the comrade each man found in his way (_ahead), or -1
	ahead.resize(c.pos.size())
	var beside := PackedInt32Array()   # the comrade each man found coming beside his way, or -1
	beside.resize(c.pos.size())
	var rush: PackedInt32Array = _brake_for(c, delta, grid, longest, ahead, beside)
	# Stopping short of one comrade can slide a man along him into another, so the pairs are
	# walked again while any man still had too much of his step; a pass per Gauss-Seidel round.
	for round_count in range(maxi(1, iterations)):
		var fired: bool = false
		for k in range(0, pairs.size(), 2):
			var i: int = pairs[k]
			var j: int = pairs[k + 1]
			if c.team[i] != c.team[j] or c.down[i] == 1 or c.down[j] == 1:
				continue
			# Two men coming at each other get by through the rule of the road (_give_way), not by
			# sliding along each other: a man stopped short of one holds where he began the tick.
			var meeting: bool = _meeting(c, i, j, want)
			if c.stops[i] == 1 and rush[i] != j and c.step[i] != Vector2.ZERO and _stop(c, i, j):
				cut[k] = 1
				fired = true
				if meeting:
					c.pos[i] = c.start[i]
			if c.stops[j] == 1 and rush[j] != i and c.step[j] != Vector2.ZERO \
					and _stop(c, j, i):
				cut[k + 1] = 1
				fired = true
				if meeting:
					c.pos[j] = c.start[j]
		if not fired:
			break
	_halt_wedged(c, pairs, cut, want, rush)
	var near := pairs.duplicate()   # the pairs, then each man and the comrades ahead and beside him
	for m in range(c.pos.size()):
		for o in [ahead[m], beside[m]]:
			if o >= 0:
				near.append(m)
				near.append(o)
	_keep_beside(c, near, want)
	_give_way(c, pairs, cut, want, delta, grid, look, ahead)
	for i in range(c.pos.size()):
		c.step[i] = c.pos[i] - c.start[i]


## Each man of `c` who stops short brakes for the first comrade in his way, as he reads him at his
## speed (_ahead): he can shed no more than his brake (Crowd.brake) of his speed toward that comrade
## in a tick, so he holds that speed to what he can still shed in the room between their bodies, and
## a man coming on faster than that brakes as hard as he can. A man already too fast to pull up in
## that room, even braking hard from this tick (a body cut across his path inside his stopping
## distance), cannot stop short of that comrade: he runs into him, and the bodies are held apart
## as for a shove (_part), the blow pressing on both. `grid` and `longest` are as for _ahead.
## Notes in `ahead` and `beside` (as long as the crowd) the comrade each man found in his way and
## beside it (_ahead), or -1. Returns for each man the comrade he runs into, or -1.
static func _brake_for(c: Crowd, delta: float, grid: Grid, longest: float,
		ahead: PackedInt32Array, beside: PackedInt32Array) -> PackedInt32Array:
	var rush := PackedInt32Array()
	rush.resize(c.pos.size())
	rush.fill(-1)
	ahead.fill(-1)
	beside.fill(-1)
	for m in range(c.pos.size()):
		if c.stops[m] == 0 or c.down[m] == 1 or not is_finite(c.brake[m]) or c.brake[m] <= 0.0:
			continue
		var o: int = _ahead(c, m, delta, grid, longest, beside)
		ahead[m] = o
		if o < 0:
			continue
		var apart: Vector2 = c.start[m] - c.start[o]
		var d: float = apart.length()
		if d <= COINCIDENT:
			continue
		var t: float = touch(c, m, o)
		var n: Vector2 = apart / d   # from o toward m
		var room: float = maxf(0.0, d - t)
		var meet: float = _brake_meet(c, m, o)
		if meet >= 0.0:
			room = meet
			n = (apart + c.vel[m].normalized() * room) / t
		var speed: float = -c.vel[m].dot(n) - maxf(0.0, -c.vel[o].dot(n))   # his speed at o
		if speed <= 0.0:
			continue
		# The most speed he sheds this tick: what his own drive put on this tick, which he takes
		# back (it is no more than his brake), and his brake.
		var shed: float = 2.0 * c.brake[m] * delta
		if speed - shed > _pull_up(c.brake[m], delta, room):
			rush[m] = o
			continue
		# He brakes now for the room he will have left after this tick's step.
		var after: float = maxf(0.0, room - speed * delta)
		var slow: float = clampf(speed - _pull_up(c.brake[m], delta, after), 0.0, shed)
		# Braking sheds his speed along his own line of travel, never turns him aside.
		var v_len: float = c.vel[m].length()
		var into: float = -c.vel[m].dot(n) / v_len
		if slow > 0.0 and into > 0.0:
			var off: Vector2 = c.vel[m] / v_len * minf(slow / into, v_len)
			c.vel[m] -= off
			c.pos[m] -= off * delta
	return rush


## The first comrade of man `m` of `c` standing in his way: of the comrades whose bodies his own
## body would meet going on along his heading, the nearest, out to where he could pull up (Crowd.brake)
## beyond this tick's step, at his speed or, slower, at his walking pace (Crowd.pace): a man reads
## the way ahead as far as he needs to pull up from a walk, so a man coming at him down his lane is
## seen at the same distance whether he himself has just set off or is walking; -1 if none. He
## reads only the grid cells round the stretch of his heading out to there. `grid` holds every man
## where he stood when it was built, within `longest` (the longest own move of any man) of where he
## began the tick. Notes in `beside[m]` the nearest comrade, out as far, coming the other way (his
## own step against `m`'s heading) down a lane next to his own: not in his way, but within a body's
## width of it, so that closing sideways would take `m` into that comrade's lane (_keep_beside); -1
## if none.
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
	var band: float = 2.0 * _widest(c, m) + longest   # a body beside his way, as the grid stands it
	var end: Vector2 = p0 + u * (far + band)
	var lo: Vector2 = p0.min(end) - Vector2(band, band)
	var hi: Vector2 = p0.max(end) + Vector2(band, band)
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
				if cx[o] != x or cy[o] != y or o == m or team[o] != my_team or down[o] == 1:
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


## The most speed a man braking at `brake` can pull up from within `room`, braking a tick (`delta`)
## at a time: the v whose ticks of braking, v - brake delta, v - 2 brake delta, ..., cover the room.
static func _pull_up(brake: float, delta: float, room: float) -> float:
	var half: float = 0.5 * brake * delta
	return half + sqrt(half * half + 2.0 * brake * room)


## A man of `c` who stopped short of two comrades or more (`cut`) is wedged between them when no
## slide along them is open to him: after the rounds of stopping short his step still carries him
## into a comrade he stops short of (one of them, or a third his slide took him into in the last
## round; never one he is rushing into, `rush`, nor a man down), or what is left of it no longer
## takes him any way along his own step `want` (the men stand across his way, ahead to either side
## of him). He then stands where he began the
## tick, which takes him into no one, and sheds his speed. A man passing between two who stand a
## body's width either side of his line is not wedged: sliding along the one is sliding along the
## other, and he goes on between them.
static func _halt_wedged(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		want: PackedVector2Array, rush: PackedInt32Array) -> void:
	var n: int = c.pos.size()
	var stopped := PackedInt32Array()   # how many comrades each man stopped short of
	stopped.resize(n)
	for k in range(0, pairs.size(), 2):
		stopped[pairs[k]] += cut[k]
		stopped[pairs[k + 1]] += cut[k + 1]
	var into := PackedByteArray()   # 1 for a man his step still carries into a comrade
	into.resize(n)
	for k in range(0, pairs.size(), 2):
		for side in range(2):
			var i: int = pairs[k + side]
			var j: int = pairs[k + 1 - side]
			if stopped[i] >= 2 and c.team[i] == c.team[j] and c.down[i] == 0 and c.down[j] == 0 \
					and rush[i] != j and _excess(c, i, j) > _roundoff(c, i):
				into[i] = 1
	for i in range(n):
		if stopped[i] >= 2 and (into[i] == 1 or (c.pos[i] - c.start[i]).dot(want[i]) <= 0.0):
			c.pos[i] = c.start[i]
			c.vel[i] = Vector2.ZERO


## The roundoff in man `i` of `c`'s position (ROUNDOFF).
static func _roundoff(c: Crowd, i: int) -> float:
	return ROUNDOFF * maxf(1.0, c.start[i].length())


## Two comrades of `c` passing each other (their own steps `want` have opposed parts) do not close
## sideways until they are past: until their bodies no longer overlap along the line of their
## travel (their steps' difference), neither takes the part of his step that carries him across
## the other's lane (the line of the other's own step) toward him. A man who stepped aside to let
## the other by so holds his ground beside him, and goes back to his own line once they are clear.
static func _keep_beside(c: Crowd, pairs: PackedInt32Array, want: PackedVector2Array) -> void:
	for k in range(0, pairs.size(), 2):
		var i: int = pairs[k]
		var j: int = pairs[k + 1]
		if c.team[i] != c.team[j] or c.down[i] == 1 or c.down[j] == 1:
			continue
		if want[i].dot(want[j]) >= 0.0:
			continue   # not passing each other
		var travel: Vector2 = want[i] - want[j]
		var t_len: float = travel.length()
		if t_len <= 0.0:
			continue
		travel /= t_len
		if (c.start[j] - c.start[i]).dot(travel) <= -touch(c, i, j):
			continue   # past each other
		for side in range(2):
			var m: int = i if side == 0 else j
			var o: int = j if side == 0 else i
			# The other's lane runs along his own step; m keeps from closing across it toward him.
			var lane: Vector2 = want[o].normalized()
			var off: Vector2 = c.start[o] - c.start[m]
			var toward: Vector2 = off - lane * off.dot(lane)
			var t_off: float = toward.length()
			if t_off <= COINCIDENT:
				continue   # square in his lane: the rule of the road settles it
			toward /= t_off
			var closing: float = (c.pos[m] - c.start[m]).dot(toward)
			if closing > 0.0:
				c.pos[m] -= toward * closing
				c.vel[m] -= toward * maxf(0.0, c.vel[m].dot(toward))


## The rule of the road between two comrades of `c` who both stop short of others (neither is
## shoved along by a fight or a flight). A man under his own steering never walks into a comrade,
## so any passing happens before they touch. A pair is in each other's way when either was stopped
## short of the other (`cut`) and neither has a free way to slide along him (a man stopped short of
## a third comrade as well has none), or when they are coming down each other's lane (_in_lane),
## among the pairs and each man with the comrade he found in his way (`ahead`, _ahead).
## Then the man who must go round is a walker: of a man heading for the other (his own step `want`
## has some part toward him) and one not, the one heading for him steps aside, and a man standing
## at his place (no step of his own) is never in anyone's way, so holds. When both head for each other, the one farther from his own place steps
## aside, and if he has no room on either side, the other does. When neither heads for the other,
## both hold. Stepping aside (_sidestep) is read afresh each tick, so he keeps stepping aside
## until he is out of the other's lane; _keep_beside then stops him closing back in until they
## are past, and he goes on. One exception to going round: a walker stopped short of a man of his
## own file who stands between him and his place waits on him (_keeps_behind), and that man does
## not step aside for him either, so the file keeps its order (#2103).
static func _give_way(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		want: PackedVector2Array, delta: float, grid: Grid, look: float,
		ahead: PackedInt32Array) -> void:
	var n: int = c.pos.size()
	var stopped := PackedInt32Array()   # how many comrades each man stopped short of
	stopped.resize(n)
	for k in range(0, pairs.size(), 2):
		stopped[pairs[k]] += cut[k]
		stopped[pairs[k + 1]] += cut[k + 1]
	var meets := pairs.duplicate()   # the pairs, then each man and the comrade in his way
	for m in range(n):
		if ahead[m] >= 0:
			meets.append(m)
			meets.append(ahead[m])
	var stepped := PackedByteArray()   # a man sidesteps once a tick, for the first man he meets
	stepped.resize(n)
	for k in range(0, meets.size(), 2):
		var i: int = meets[k]
		var j: int = meets[k + 1]
		if stepped[i] == 1 or stepped[j] == 1 or c.team[i] != c.team[j] \
				or c.down[i] == 1 or c.down[j] == 1 or c.stops[i] == 0 or c.stops[j] == 0:
			continue
		# Either man stopped short of the other, and no man who stopped has a free way to slide.
		var blocked: bool = k < pairs.size() and (cut[k] == 1 or cut[k + 1] == 1) \
				and not (cut[k] == 1 and stopped[i] == 1 and _gets_on(c, i, want)) \
				and not (cut[k + 1] == 1 and stopped[j] == 1 and _gets_on(c, j, want))
		if not blocked and not _in_lane(c, i, j, want):
			continue
		var y: int = _yields(c, i, j, want)
		if y < 0:
			continue
		var o: int = j if y == i else i
		if _keeps_behind(c, y, o):
			continue
		if _sidestep(c, grid, look, y, o, want, delta):
			stepped[y] = 1
		elif _heads(c, o, y, want) and _sidestep(c, grid, look, o, y, want, delta):
			stepped[o] = 1


## The way man `i` of `c` is going, as a unit vector: toward his own place, or for a man with no
## place given, along his own step `want[i]`; zero for a man going nowhere.
static func _way(c: Crowd, i: int, want: PackedVector2Array) -> Vector2:
	var w: Vector2 = c.place[i] if c.place[i] != Vector2.ZERO else want[i]
	var w_len: float = w.length()
	return w / w_len if w_len > 0.0 else Vector2.ZERO


## Man `y` of `c` sidesteps out of comrade `o`'s way, at right angles to the line between them,
## at his walking pace (his own step's length for a man with no pace given). He steps away from
## `o`'s line, the line `o` walks along (his own step `want[o]`), on the side of it he stands on,
## so each tick of the encounter reads the same side off where the two stand; for an `o` standing
## still, to the side his own way (_way) leans to from the line to `o`. Square on that line, he
## steps to his right ("keep right": a convention of the game, not a drill rule from the sources;
## hoplite lines drifting right, Thucydides 5.71, are battle, not drill, and do not source it). He
## takes the whole sidestep or none: a side where it would bring him nearer than touching to any
## other man, or into rock, is given up, for the other side only when he stands square (a man off
## to one side never turns back across), and with no side open he holds. Returns whether he moved.
static func _sidestep(c: Crowd, grid: Grid, look: float, y: int, o: int,
		want: PackedVector2Array, delta: float) -> bool:
	var apart: Vector2 = c.start[o] - c.start[y]
	var d: float = apart.length()
	if d <= COINCIDENT:
		return false
	var side: Vector2 = Vector2(-apart.y, apart.x) / d   # his right, facing `o`, in the y-down frame
	var lean: float
	if want[o] != Vector2.ZERO:
		var lane: Vector2 = want[o].normalized()
		var off: Vector2 = c.start[y] - c.start[o]
		lean = side.dot(off - lane * off.dot(lane))   # which side of o's line he stands on
		if absf(lean) <= _roundoff(c, y):
			lean = 0.0
	else:
		lean = side.dot(_way(c, y, want))
	var square: bool = lean == 0.0   # square on the line: either side will do
	if lean < 0.0:
		side = -side
	var length: float = want[y].length()
	var far: float = c.pace[y] * delta if is_finite(c.pace[y]) else length
	if far <= 0.0:
		return false
	# A man whose way leans to one side never turns to the other: that would take him back across.
	for attempt in range(2 if square else 1):
		var s: Vector2 = side if attempt == 0 else -side
		if _side_open(c, grid, look, y, o, s * far):
			c.pos[y] = c.start[y] + s * far
			c.vel[y] = Vector2.ZERO
			return true
	return false


## Whether man `y` of `c` can take the whole sidestep `s` from where he began the tick: it brings
## him no nearer than touching to any man but `o` (looked up in `grid`, out to `look` beyond the
## sidestep), as they stood when the tick began, and not into rock.
static func _side_open(c: Crowd, grid: Grid, look: float, y: int, o: int, s: Vector2) -> bool:
	var q: Vector2 = c.start[y] + s
	if c.holds[y] == 1 and PathField.inside_any_rect(q, c.group_grown[c.group[y]]):
		return false
	for b in grid.near(c.start[y], look + s.length()):
		if b == y or b == o or c.down[b] == 1:
			continue
		var t: float = touch(c, y, b)
		if q.distance_squared_to(c.start[b]) < t * t \
				and q.distance_squared_to(c.start[b]) < c.start[y].distance_squared_to(c.start[b]):
			return false   # it would take him into b's room, nearer than he stood
	return true


## Whether comrades `i` and `j` of `c` are coming down each other's lane: passing each other (their
## own steps `want` have opposed parts), each still ahead of the other along the line of their
## travel (their steps' difference), and nearer across it than touching, but not yet touching:
## once they touch, one was shoved or pressed into the other, and that is pushed back against, not
## passed. Until one has stepped out of the other's lane they are in each other's way, however
## they slide.
static func _in_lane(c: Crowd, i: int, j: int, want: PackedVector2Array) -> bool:
	if want[i].dot(want[j]) >= 0.0:
		return false
	var t: float = touch(c, i, j)
	if c.start[i].distance_squared_to(c.start[j]) <= t * t:
		return false
	var travel: Vector2 = want[i] - want[j]
	var t_len: float = travel.length()
	if t_len <= 0.0:
		return false
	travel /= t_len
	var apart: Vector2 = c.start[j] - c.start[i]
	var along: float = apart.dot(travel)
	if along <= 0.0:
		return false
	return (apart - travel * along).length() < t


## How far man `m` of `c`, going on along his heading (his velocity), goes before his body first
## meets comrade `o`'s, for _brake_for to brake for his speed into `o` there; -1 when he brakes for
## `o` as the two stand. The rest of his speed carries him along o's body, as a man who stops
## short slides along him (_stop), so a man whose way only grazes o's body (passing a man who
## stands a body's width off his line) need shed little or none of it, and a man coming square at
## him all of it. Not when they touch already, when his way clears o's body, or when o comes on
## toward him along his heading: then they are meeting, and he brakes for o as he stands.
static func _brake_meet(c: Crowd, m: int, o: int) -> float:
	var apart: Vector2 = c.start[m] - c.start[o]
	var t: float = touch(c, m, o)
	var u: Vector2 = c.vel[m].normalized()
	var across: float = absf(apart.cross(u))
	if apart.length() <= t or across >= t or c.vel[o].dot(u) < 0.0:
		return -1.0
	return maxf(0.0, -apart.dot(u) - sqrt(t * t - across * across))


## Whether men `i` and `j` of `c` are coming at each other, so that neither slides along the
## other (_stop_short): their own steps `want` run against each other, each steps toward the
## other, and each stands in the other's lane (nearer across his own heading than their bodies'
## touching distance). A man whose own way already clears the other's body is passing him, and
## a man crossing the other's way at right angles walks on past his shoulder: each slides along.
static func _meeting(c: Crowd, i: int, j: int, want: PackedVector2Array) -> bool:
	var apart: Vector2 = c.start[j] - c.start[i]
	var t: float = touch(c, i, j)
	return want[i].dot(want[j]) < 0.0 and want[i].dot(apart) > 0.0 and want[j].dot(apart) < 0.0 \
			and absf(apart.cross(want[i].normalized())) < t \
			and absf(apart.cross(want[j].normalized())) < t


## Whether man `y` of `c`, who would step aside for comrade `o`, keeps behind him instead: the two
## stand in one file of one unit (Crowd.file), and their places lie in the order the two men stand
## (y's place on his own side of o's, read along the line from him to o). A file keeps its order
## (Asclepiodotus, Tactics 2.6, as SoldierKeepingPlan reads it), so a man waits on the man of his
## file between him and his place rather than going round him, whichever way the file walks,
## forward or stepping back. A man out of his order in the file, standing in front of a man whose
## place is before his (a man of an interval coming back down it past the men who stayed, in the
## duplicatio), has to pass him to reach his place, and does, as any two comrades do.
static func _keeps_behind(c: Crowd, y: int, o: int) -> bool:
	if c.group[y] != c.group[o] or c.file[y] < 0 or c.file[y] != c.file[o]:
		return false
	var toward: Vector2 = c.start[o] - c.start[y]
	var places: Vector2 = (c.start[y] + c.place[y]) - (c.start[o] + c.place[o])
	return places.dot(toward) < 0.0


## Whether man `i` of `c` heads for `j`: his own step `want[i]` has some part toward him.
static func _heads(c: Crowd, i: int, j: int, want: PackedVector2Array) -> bool:
	return want[i].dot(c.start[j] - c.start[i]) > 0.0


## Whether man `i` of `c` still takes some of his own step `want[i]` after stopping short.
static func _gets_on(c: Crowd, i: int, want: PackedVector2Array) -> bool:
	return (c.pos[i] - c.start[i]).dot(want[i]) > 0.0


## Which of men `i` and `j` of `c`, in each other's way, steps aside: the one heading for the
## other when only one is (the walker goes round the man who stands), or, both heading for each
## other, the farther from his own place (the higher index when they are exactly as far, so the
## answer never hangs on the order the pair was found in); -1 when neither heads for the other.
static func _yields(c: Crowd, i: int, j: int, want: PackedVector2Array) -> int:
	var i_heads: bool = _heads(c, i, j, want)
	var j_heads: bool = _heads(c, j, i, want)
	if i_heads and j_heads:
		var i_far: float = c.place[i].length_squared()
		var j_far: float = c.place[j].length_squared()
		if i_far != j_far:
			return i if i_far > j_far else j
		return maxi(i, j)
	if i_heads:
		return i
	if j_heads:
		return j
	return -1


## The line from where comrade `j` of `c` stood when the tick began toward where man `i`'s step
## has taken him, as a unit vector: the way _stop holds `i` off `j`. Along the line between where
## the two stood when the step ends on it.
static func _stop_normal(c: Crowd, i: int, j: int) -> Vector2:
	var gap: Vector2 = c.pos[i] - c.start[j]
	var d: float = gap.length()
	if d > COINCIDENT:
		return gap / d
	return (c.start[i] - c.start[j]).normalized()


## How much nearer than _stop allows him man `i`'s step has taken him to where comrade `j` of `c`
## stood when the tick began (none: zero or less). He may end the step no nearer to it than
## touching, or than he stood if he stood nearer, less what `j` steps away from him. Read where
## the step ends, not along the line where they stood: a man passing a body's width beside another
## comes no nearer to him than touching, however long his step.
static func _excess(c: Crowd, i: int, j: int) -> float:
	var d0: float = c.start[i].distance_to(c.start[j])
	if d0 <= COINCIDENT:
		return 0.0
	var n: Vector2 = _stop_normal(c, i, j)   # from j toward i
	var draw: float = maxf(0.0, -c.step[j].dot(n))
	return minf(d0, touch(c, i, j)) - draw - c.pos[i].distance_to(c.start[j])


## Man `i` stops short of comrade `j`: he ends his step no nearer to where `j` stood when the tick
## began than touching (or than he stood, if nearer), plus what `j` steps away from him, and he
## sheds the speed that would carry him on into `j` beyond the speed `j` draws away at. Returns
## whether he stopped short.
static func _stop(c: Crowd, i: int, j: int) -> bool:
	if c.stops[i] == 0:
		return false
	var excess: float = _excess(c, i, j)
	if excess <= _roundoff(c, i):
		return false
	var n: Vector2 = _stop_normal(c, i, j)   # from j toward i
	c.pos[i] += n * excess
	var closing: float = -c.vel[i].dot(n) - maxf(0.0, -c.vel[j].dot(n))
	if closing > 0.0:
		c.vel[i] += n * closing
	return true


## Part men `i` and `j` of `c` if their bodies overlap. The impulse J parts them by exactly the
## overlap this tick. A man the other presses (see the class doc) pushes back on him with the
## impulse that would undo the overlap left (the other's mass times the parting speed asked), up to
## what his strength has left this tick (`left`); the ground under him takes it, so he is moved by
## J less his push and the other by the rest. J is added, as a force, to both men's compression.
## Marks each man it moves in `heat`.
static func _part(c: Crowd, i: int, j: int, delta: float, left: PackedFloat32Array,
		heat: PackedByteArray) -> void:
	if c.down[i] == 1 or c.down[j] == 1:
		return
	var gap: Vector2 = c.pos[i] - c.pos[j]
	var reach: float = touch(c, i, j)
	var d_sq: float = gap.length_squared()
	# Bodies that began the tick inside each other step apart at walking pace this tick.
	var began: float = c.start[i].distance_to(c.start[j])
	if began < reach:
		reach = minf(reach, began + minf(c.pace[i], c.pace[j]) * delta)
	if d_sq >= reach * reach:
		return
	var d: float = sqrt(d_sq)
	if reach - d <= _roundoff(c, i):
		return   # parted already, but for the roundoff of where they stand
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
	if big_j > ri:
		c.pos[i] += n * ((big_j - ri) / mi * delta)
		heat[i] = 1
	if big_j > rj:
		c.pos[j] -= n * ((big_j - rj) / mj * delta)
		heat[j] = 1
	c.compression[i] += big_j / delta
	c.compression[j] += big_j / delta


## Hold every body of `c` the rock holds on the rock's margin; the rock's reaction is added to
## the man's compression and the speed carrying him into it is dropped. Marks each man it moves in
## `heat`. Looks only at the men `heat` marks as moved this pass: the others stand where the step's
## own backstop (SoldierBodies._keep_out_of_terrain) or an earlier pass last held them off.
static func _rock(c: Crowd, delta: float, heat: PackedByteArray) -> void:
	if c.holds.find(1) < 0:
		return   # no rock on the field, or nobody it holds
	for i in range(c.pos.size()):
		if c.holds[i] == 0 or heat[i] == 0:
			continue
		var grown: Array[Rect2] = c.group_grown[c.group[i]]
		var p: Vector2 = c.pos[i]
		var q: Vector2 = PathField.push_out_of_rects(p, grown, ROCK_PASSES, c.bounds)
		if q == p:
			continue
		var push: float = p.distance_to(q)
		var outward: Vector2 = (q - p) / push
		c.pos[i] = q
		heat[i] = 1
		var into: float = c.vel[i].dot(outward)
		if into < 0.0:
			c.vel[i] -= outward * into
		c.compression[i] += c.mass[i] * push / (delta * delta)
	SimOps.add(SimOps.TERRAIN_PROJECT, c.pos.size())


## Lay each man's `fence` once his own moves are done (his step, and any stop, step-back or
## sidestep of _stop_short): his group's ground, grown to take in where he began the tick and where
## he now stands, so the fence never undoes a move of his own.
static func _lay_fence(c: Crowd) -> void:
	c.fence.resize(c.pos.size())
	for i in range(c.pos.size()):
		var g: int = c.group[i]
		var ground: Rect2 = c.group_ground[g] if g < c.group_ground.size() else Rect2()
		c.fence[i] = ground.expand(c.start[i]).expand(c.pos[i]) if ground.has_area() else Rect2()


# TODO(#2087): the hold block repeats _rock's; share it once the parallel branches have landed.
## Hold every body of `c` inside his `fence`, as _rock holds him off the rock: the edge's reaction
## is added to the man's compression and the speed carrying him past it is dropped. Marks each man
## it moves in `heat`, and looks only at the men `heat` marks as moved this pass.
static func _fence(c: Crowd, delta: float, heat: PackedByteArray) -> void:
	for i in range(c.pos.size()):
		var f: Rect2 = c.fence[i]
		if heat[i] == 0 or not f.has_area():
			continue
		var p: Vector2 = c.pos[i]
		var q := Vector2(clampf(p.x, f.position.x, f.end.x), clampf(p.y, f.position.y, f.end.y))
		if q == p:
			continue
		var push: float = p.distance_to(q)
		var outward: Vector2 = (q - p) / push
		c.pos[i] = q
		heat[i] = 1
		var into: float = c.vel[i].dot(outward)
		if into < 0.0:
			c.vel[i] -= outward * into
		c.compression[i] += c.mass[i] * push / (delta * delta)


## Neither of two touching comrades `i` and `j` of `c` keeps the speed that carries him into the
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


## Two touching enemies `i` and `j` of `c` coming together collide: neither is rock to the other.
## Their speeds along the line between them become one, the speed their momentum carries on at
## (each man's mass, Crowd.mass, from SoldierCombat.profile_for: his body and any mount, in kg
## over its 80 kg baseline), so a horseman driving into a footman carries him back and is slowed
## by him as their masses say, not stopped dead. The man driven back then pushes back with his
## own legs, with what his strength has left this tick (`left`, after _part), which slows them
## both, down to his own speed that way (a stand, for a man who was not going that way) and no
## further. Nor is he carried faster than his own speed toward the edge of his ground beyond what
## he can pull up from short of it (_carry_cap): the ground holds the pair there, as the rock
## holds a body. `before` is each man's velocity as his own step left it. The blow's force
## on both is the impulse _part parted their bodies with, already in their compression. Only their
## speeds along the line between them change. The caller has found them touching. Returns whether
## they were closing (and so whether their speeds changed).
static func _collide(c: Crowd, i: int, j: int, left: PackedFloat32Array, before: PackedVector2Array,
		delta: float) -> bool:
	if c.down[i] == 1 or c.down[j] == 1:
		return false
	var gap: Vector2 = c.pos[i] - c.pos[j]
	var d: float = gap.length()
	if d <= COINCIDENT:
		return false
	var n: Vector2 = gap / d   # from j toward i
	var vi: float = c.vel[i].dot(n)
	var vj: float = c.vel[j].dot(n)
	# Closing, beyond the roundoff of speeds a blow has just made equal.
	if vj - vi <= ROUNDOFF * maxf(1.0, maxf(absf(vi), absf(vj))):
		return false
	var mi: float = maxf(c.mass[i], 0.01)
	var mj: float = maxf(c.mass[j], 0.01)
	var together: float = (mi * vi + mj * vj) / (mi + mj)
	# Whoever the pair is carried away from the other: i when they go along n, j against it. His
	# speed that way before this blow (`own`) is not this man's doing: his legs take back only what
	# he is carried faster than that, so a man caught from behind running is never braked by them.
	# His speed is read as his own step left it (`before`), so speed an earlier blow this tick gave
	# him is resisted as any carry is.
	var pressed: int = i if together > 0.0 else j
	var way: Vector2 = n * signf(together)   # the way the pair is carried
	var own: float = maxf(0.0, before[pressed].dot(way))
	var push: float = clampf((absf(together) - own) * (mi + mj), 0.0, left[pressed])
	left[pressed] -= push
	together -= signf(together) * push / (mi + mj)
	# The edge of his ground caps what he is carried at beyond his own speed: a man running for the
	# edge himself runs on.
	together = signf(together) * minf(absf(together), maxf(own, _carry_cap(c, pressed, way, delta)))
	c.vel[i] += n * (together - vi)
	c.vel[j] += n * (together - vj)
	return true


## The fastest man `m` of `c` may be carried along `way` (a unit vector) and still pull up short of
## the edge of his ground (Crowd.group_ground, not his fence, which grows to take in his own moves)
## by his own legs: the speed he can shed within his room to that edge (_pull_up), braking as his
## own steps shed speed (Crowd.group_shed); none for a man already off his ground that way. So a
## blow gives him along its line no speed he cannot shed short of the edge, braking straight
## (_keep_on_ground holds what blows along several lines leave him); a man whose step turns him
## aside sheds less that way and goes on at his own speed, as he would untouched. INF for a man
## with no ground to keep to.
static func _carry_cap(c: Crowd, m: int, way: Vector2, delta: float) -> float:
	var f: Rect2 = c.group_ground[c.group[m]]
	if not f.has_area() or way == Vector2.ZERO:
		return INF
	var p: Vector2 = c.pos[m]
	var room: float = INF   # how far he goes along `way` before he crosses the edge of his ground
	if way.x > 0.0:
		room = minf(room, (f.end.x - p.x) / way.x)
	elif way.x < 0.0:
		room = minf(room, (f.position.x - p.x) / way.x)
	if way.y > 0.0:
		room = minf(room, (f.end.y - p.y) / way.y)
	elif way.y < 0.0:
		room = minf(room, (f.position.y - p.y) / way.y)
	if room < 0.0:
		return 0.0   # off his ground already: no blow carries him further off it
	var shed: float = c.group_shed[c.group[m]]
	if not is_finite(shed):   # not given: his legs, which push with his strength
		shed = c.strength[m] / maxf(c.mass[m], 0.01)
	return _pull_up(shed, delta, room)


## After the blows: the edge of each man of `c`'s ground holds off, axis by axis, the speed toward
## it that blows left him beyond both his own speed that way (`before`, as his own step left him)
## and what he can pull up from within his room to it (_carry_cap along that axis). Each blow's
## cap holds its own line; two blows along different lines can together leave him a speed off his
## ground that neither line's cap sees, the one's carry across the other's line. Only ever takes
## speed off, and never touches a man's own.
static func _keep_on_ground(c: Crowd, before: PackedVector2Array, delta: float) -> void:
	for m in range(c.pos.size()):
		var v: Vector2 = c.vel[m]
		if v == before[m] or not c.group_ground[c.group[m]].has_area():
			continue
		for axis in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
			var off: float = v.dot(axis)
			if off <= 0.0:
				continue
			var most: float = maxf(before[m].dot(axis), _carry_cap(c, m, axis, delta))
			if off > most:
				v -= axis * (off - most)
		c.vel[m] = v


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
