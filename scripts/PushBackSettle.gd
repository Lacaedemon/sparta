class_name PushBackSettle
extends RefCounted
## SoldierPushBack's tick over a crowd: stop short, part, hold off rock and ground.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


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
	var pairs: PackedInt32Array = PushBackPairs._pairs(c, grid, reach, span)
	PushBackStopShort._stop_short(c, pairs, delta, grid, widest + 2.0 * longest, longest)
	PushBackHold._lay_fence(c)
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
	# The solver's passes, and one more for each pass that found a new pair.
	var passes: int = maxi(1, SoldierPushBack.iterations)
	var it: int = -1
	while it + 1 < passes:
		it += 1
		var heat := PackedByteArray()
		heat.resize(n)
		var count: int = pairs.size() / 2
		PushBackTouch._touch_sq(c, pairs, touch_sq)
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
				PushBackPart._part(c, i, j, delta, left, heat)
		if it == 0:   # and the men stopping short and giving way moved before this pass
			for i in range(n):
				if c.pos[i] != grid.points[i]:
					heat[i] = 1
		# The fence before the rock, so the rock's hold is the last word in a pass.
		PushBackHold._fence(c, delta, heat)
		PushBackHold._rock(c, delta, heat)
		if heat.find(1) < 0:
			break   # nothing moved: no pair overlaps any more
		if PushBackShoved._meet_shoved(c, grid, pairs, known, heat, reach, moved) \
				and passes < 2 * maxi(1, SoldierPushBack.iterations):
			passes += 1
		hot = heat
	var walks: int = PushBackSpeeds._contact_speeds(c, pairs, touch_sq, left, delta)
	PushBackDress._feel(c)
	SimOps.add(SimOps.CONTACT_PAIR, checked + walks * (pairs.size() / 2))
