class_name ManContact
extends RefCounted
## Which men stand in a foe's reach as the units begin to act. Each close-tier man of every unit is
## marked (Unit._sim_in_reach) when a living foe man stands within the longer of their two weapons'
## reach of him, centre to centre (Unit.soldier_reach), or their bodies touch: he can strike the foe,
## or the foe him. Rock between the two keeps both out of reach. Every man reads every foe man (ManReach.foes_of), routed or formed, but a routed
## man who only runs marks no one (ManReach.file). Battle runs it once a tick, before the AI and any
## unit acts, on the men where the last tick left them, so no answer hangs on which unit acts first.
## A unit is in contact while one of its men is marked (Unit._refresh_enemy_contact); a routing unit
## cannot rally while a man of a regiment that is not routing stands in reach of one of its men
## (Unit._can_rally). The marks carry the physics frame they were filled on (Unit._in_reach_frame),
## and a reader takes them on that frame only, and not while an order is applied (applying_order):
## otherwise it measures between the regiments (Unit.reads_men_this_frame).

## Set while an order is applied (Battle._apply_order_cmd): no reader takes the marks then
## (Unit.reads_men_this_frame), so an order applied live between two frames, which would read the
## last tick's marks, and its replayed copy at the top of the next tick, which would find this
## tick's not yet filled, both measure between the regiments.
## TODO(#2101): the regiments themselves stand one soldier tick apart between the two runs.
static var applying_order: bool = false

## Bit: a man of a routing regiment stands in his reach.
const ROUTED_IN_REACH: int = 1
## Bit: a man of a regiment that is not routing stands in his reach.
const HELD: int = 2


## Clear and fill every unit's reach marks, and note whether it routs, for this tick.
static func mark(units: Array) -> void:
	var frame: int = Engine.get_physics_frames()
	var near: Array[Unit] = []
	var cell: float = 0.0   # the widest range any pair can reach, so a 3x3 look misses no foe
	for o in units:
		var u: Unit = o as Unit
		if u == null:
			continue
		u._sim_in_reach = PackedByteArray()
		u._contact_routed = u.state == Unit.State.ROUTING
		u._holds_rout = false
		u._met = {}
		u._touched = {}
		u._in_reach_frame = frame
		if u.state != Unit.State.DEAD and u.tier != FormationTier.FAR \
				and not u._sim_soldier_pos.is_empty():
			near.append(u)
			cell = maxf(cell, maxf(u.soldier_reach(), 2.0 * u.soldier_body_radius()))
	if near.is_empty() or cell <= 0.0:
		# No man is filed this tick, so none of an earlier tick's is read (ManReach.nearest_pair).
		ManReach.file([] as Array[Unit], 1.0)
		return
	ManReach.file(near, cell)
	var pairs: int = 0
	for u in near:
		var foes: Array = ManReach.foes_of(u)
		if foes.is_empty():
			continue
		var reach: float = u.soldier_reach()
		var radius: float = u.soldier_body_radius()
		u._sim_in_reach.resize(u._sim_soldier_pos.size())
		for i in range(u._sim_soldier_pos.size()):
			if ManReach.alive(u, i):
				var seen: Vector2i = ManReach.seen(u, u._sim_soldier_pos[i], reach, radius, foes, cell)
				u._sim_in_reach[i] = seen.x
				pairs += seen.y
	SimOps.add(SimOps.CONTACT_PAIR, pairs)
