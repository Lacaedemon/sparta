class_name SoldierTouch
extends RefCounted
## Which men's bodies touch an enemy body this tick: each close-tier man of every unit, whatever
## his unit's state or his place in it, is marked (Unit._sim_touching_foe) when an enemy body
## lies within the two bodies' radii of his, a routed man who only runs counting for no one. Battle
## runs it once a tick before the bodies step, and SoldierPress reads the marks. A unit with no
## enemy body near its own skips the per-man look (SoldierCornered.foes_near). Only the men
## SoldierPress asks about are looked at: each mark is read off the field as filed when first asked
## for (touching).

## A mark in Unit._sim_touching_foe: not yet read, touching a foe body, or not.
const UNREAD: int = 0
const TOUCHING: int = 1
const CLEAR: int = 2

## The men of one frame, by team and cell: team -> {cell key -> PackedInt32Array of man ids}.
static var _cells: Dictionary = {}
static var _pos := PackedVector2Array()
static var _radius := PackedFloat32Array()


## Clear and fill every unit's touching marks for this tick.
static func mark(units: Array) -> void:
	var near: Array[Unit] = []
	var r_max: float = 0.0
	var r_all: float = 0.0   # the largest body on the field, so the broad phase misses no touch
	for o in units:
		var u: Unit = o as Unit
		if u != null:
			r_all = maxf(r_all, u.soldier_body_radius())
	for o in units:
		var u: Unit = o as Unit
		if u == null:
			continue
		u._sim_touching_foe = PackedByteArray()
		u._touch_look = null
		if u.state == Unit.State.DEAD or u.tier == FormationTier.FAR or u._sim_soldier_pos.is_empty():
			continue
		var touch: float = u.soldier_body_radius() + r_all
		if SoldierCornered.foes_near(u, u.position, SoldierCornered._spread(u) + touch).is_empty():
			continue
		u._sim_touching_foe.resize(u._sim_soldier_pos.size())
		near.append(u)
		r_max = maxf(r_max, u.soldier_body_radius())
	if near.is_empty():
		return
	var cell: float = 2.0 * r_max
	_cells = {}
	_pos = PackedVector2Array()
	_radius = PackedFloat32Array()
	var foe_boxes: Array = TouchBoxes.foe_boxes(near, r_max)   # the broad phase
	# File the living men who can touch a foe, by team and cell. A routed man who only runs
	# (SoldierBreakOut.fights) is filed for no one: his body brushing past holds no one in a fight.
	for k in range(near.size()):
		var u: Unit = near[k]
		var by_cell: Dictionary = _cells.get_or_add(u.team, {})
		var r: float = u.soldier_body_radius()
		var hp: PackedFloat32Array = u._sim_soldier_hp
		# TODO(#1996): a man is a runner by what he does, not by his regiment's state (the flight
		# ways are kept only while his regiment routs).
		# A man just routed has chosen no way yet and runs for his refuge (SoldierFlight.way_of).
		var runs: bool = u.state == Unit.State.ROUTING or not u._sim_flight_dir.is_empty()
		var grown: Array[Rect2] = GrownRock.grown_rock(u) \
				if runs and u.cornered == SoldierBreakOut.Mode.CUT else ([] as Array[Rect2])
		for i in range(u._sim_soldier_pos.size()):
			var q: Vector2 = u._sim_soldier_pos[i]
			if (i < hp.size() and hp[i] <= 0.0) or not TouchBoxes.near_any(q, foe_boxes[k]) \
					or (runs and not SoldierBreakOut.fights(u, i, SoldierFlight.way_of(u, i), grown)):
				continue
			var key: int = (floori(q.x / cell) << 32) ^ (floori(q.y / cell) & 0xFFFFFFFF)
			var bucket: Variant = by_cell.get(key)
			if bucket == null:
				by_cell[key] = PackedInt32Array([_pos.size()])
			else:
				by_cell[key].append(_pos.size())
			_pos.append(q)
			_radius.append(r)
	# Each man's mark is read when it is first asked for (touching), off the field as filed here.
	for k in range(near.size()):
		var u: Unit = near[k]
		var look := TouchLook.new()
		for t: int in _cells:
			if t != u.team:
				look.foes.append(_cells[t])
		# Copies: a packed array is shared on assignment, and the men move and bleed after this.
		look.pos = u._sim_soldier_pos.duplicate()
		look.hp = u._sim_soldier_hp.duplicate()
		look.boxes = foe_boxes[k]
		look.field_pos = _pos
		look.field_radius = _radius
		look.radius = u.soldier_body_radius()
		look.cell = cell
		u._touch_look = look


## Whether man `i` of `unit` was marked as touching a foe body: the mark the last mark() set, read
## off the unit's TouchLook the first time it is asked for and kept in Unit._sim_touching_foe
## (UNREAD, TOUCHING, CLEAR).
static func touching(unit: Unit, i: int) -> bool:
	if i >= unit._sim_touching_foe.size():
		return false
	var known: int = unit._sim_touching_foe[i]
	if known == UNREAD:
		known = TOUCHING if unit._touch_look != null and unit._touch_look.touches(i) else CLEAR
		unit._sim_touching_foe[i] = known
	return known == TOUCHING


## Every man's mark, read (touching): 1 for a man touching a foe body, else 0.
static func marks(unit: Unit) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(unit._sim_touching_foe.size())
	for i in range(out.size()):
		out[i] = 1 if touching(unit, i) else 0
	return out
