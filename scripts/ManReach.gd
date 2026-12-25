class_name ManReach
extends RefCounted
## This tick's men, filed unit by unit (FiledMen), and the reads of which of them stand in each
## other's reach: every meeting between two units (meet), and their nearest two men (nearest_pair).

## Farther than rounding can move a man between the prunings below and the exact distance test.
const SLACK: float = 0.1   # tuned in wu

# Each filed unit's men, by the unit's instance id.
static var _filed: Dictionary = {}
# The rock a blow cannot pass (GrownRock.bare_rock) as the men were filed.
static var _rock: Array[Rect2] = []


## File the living men of `near`, and forget an earlier tick's.
static func file(near: Array[Unit]) -> void:
	_filed = {}
	_rock = GrownRock.bare_rock()
	for u in near:
		_filed[u.get_instance_id()] = FiledMen.new(u)


## Mark every man of `a` and `b`, both filed and of different teams, who stands within the longer of
## their two weapons' reach of a man of the other, or touches him (Unit._sim_in_reach), if that man
## is one a foe reads. A pair with either man so read notes each unit on the other (Unit._met), and
## each man's unit the other's as touched when he reads him body to body (Unit._touched). A foe with
## rock between is in no one's reach. Both sides are marked off one measuring of the pair. Only men near the other side's box are read, in order along the longer
## side of the ground the two share, so each is measured against the few abreast of him, and a pair
## with nothing left to mark is passed over. Returns how many men were looked at and pairs measured.
static func meet(a: Unit, b: Unit) -> int:
	var ours: FiledMen = _filed[a.get_instance_id()]
	var theirs: FiledMen = _filed[b.get_instance_id()]
	if ours.living.is_empty() or theirs.living.is_empty():
		return 0
	var touch: float = ours.radius + theirs.radius
	var reach: float = maxf(maxf(ours.reach, theirs.reach), touch)
	var near_us: Rect2 = ours.box.grow(reach + SLACK)
	var near_them: Rect2 = theirs.box.grow(reach + SLACK)
	if not near_us.intersects(theirs.box):
		return 0
	var shared: Vector2 = near_us.intersection(near_them).size
	var axis: int = Vector2.AXIS_X if shared.x >= shared.y else Vector2.AXIS_Y
	var our_men: PackedVector2Array = ours.along(axis, near_them)
	var their_men: PackedVector2Array = theirs.along(axis, near_us)
	var measured: int = ours.living.size() + theirs.living.size()
	var first: int = 0   # the first of theirs not yet left behind along the axis
	var our_marks: PackedByteArray = a._sim_in_reach   # shared, not copied: marked in place
	var their_marks: PackedByteArray = b._sim_in_reach
	var noted: bool = false   # each unit has met and touched the other, so only men are left to mark
	for man in our_men:
		while first < their_men.size() and their_men[first].x < man.x - reach - SLACK:
			first += 1
		var i: int = int(man.y)
		var on_him: int = ours.sets[i]
		for k in range(first, their_men.size()):
			if their_men[k].x > man.x + reach + SLACK:
				break
			var j: int = int(their_men[k].y)
			var on_us: int = theirs.sets[j]
			if noted and our_marks[i] & on_us == on_us and their_marks[j] & on_him == on_him:
				continue
			measured += 1
			var d_sq: float = theirs.at[j].distance_squared_to(ours.at[i])
			if d_sq > reach * reach or GrownRock.rock_between(ours.at[i], theirs.at[j], _rock):
				continue
			our_marks[i] |= on_us
			their_marks[j] |= on_him
			if not noted:
				_note(a, b, on_us, d_sq <= touch * touch)
				_note(b, a, on_him, d_sq <= touch * touch)
				noted = a._touched.has(b.get_instance_id()) and b._touched.has(a.get_instance_id())
	return measured


## Note that a man of `u` stands in reach of a man of `foe` who sets `bit` on him, if he sets one.
static func _note(u: Unit, foe: Unit, bit: int, touching: bool) -> void:
	if bit == 0:
		return
	u._met[foe.get_instance_id()] = true
	foe._met[u.get_instance_id()] = true
	if touching:
		u._touched[foe.get_instance_id()] = true


## Where the nearest two filed men of `u` and `other` stood as the men were filed: [u's man,
## other's man], or empty when either unit had no man filed. Each side's men are taken nearest
## first to the box the other side's men fill, and the search stops once that distance, which no
## pair can beat, reaches the nearest pair found: between two blocks, only the men facing each
## other are measured against each other. Of pairs equally near, the first measured is kept.
static func nearest_pair(u: Unit, other: Unit) -> PackedVector2Array:
	var ours: PackedVector2Array = _read_men(u)
	var theirs: PackedVector2Array = _read_men(other)
	if ours.is_empty() or theirs.is_empty():
		return PackedVector2Array()
	var our_men: Array = _nearest_first(ours, _filed[other.get_instance_id()].read_box)
	var their_men: Array = _nearest_first(theirs, _filed[u.get_instance_id()].read_box)
	var best: float = INF
	var out := PackedVector2Array([ours[0], theirs[0]])
	var pairs: int = 0
	for a: Vector2 in our_men:
		if a.x >= best:
			break
		var i: int = int(a.y)
		for b: Vector2 in their_men:
			if b.x >= best:
				break
			pairs += 1
			var d_sq: float = ours[i].distance_squared_to(theirs[int(b.y)])
			if d_sq < best:
				best = d_sq
				out[0] = ours[i]
				out[1] = theirs[int(b.y)]
	SimOps.add(SimOps.CONTACT_PAIR, pairs + our_men.size() + their_men.size())
	return out


## Where the men of `u` a foe reads were filed, none for a unit not filed this tick.
static func _read_men(u: Unit) -> PackedVector2Array:
	var men: FiledMen = _filed.get(u.get_instance_id())
	var out := PackedVector2Array()
	if men != null:
		for i in men.living:
			if men.sets[i] != 0:
				out.append(men.at[i])
	return out


## Whether a filed man of `u` and one of `other` whom a foe reads stood within `reach` wu of each
## other as the men were filed. Two units whose men's boxes lie further apart than that hold no such
## pair, so none is measured.
static func any_within(u: Unit, other: Unit, reach: float) -> bool:
	var ours: FiledMen = _filed.get(u.get_instance_id())
	var theirs: FiledMen = _filed.get(other.get_instance_id())
	if ours == null or theirs == null or not ours.box.grow(reach).intersects(theirs.box, true):
		return false
	var met: PackedVector2Array = nearest_pair(u, other)
	return not met.is_empty() and met[0].distance_squared_to(met[1]) <= reach * reach


## `men` as (squared distance to `box`, place in `men`), nearest first, ties by place.
static func _nearest_first(men: PackedVector2Array, box: Rect2) -> Array:
	var out: Array = []
	for m in range(men.size()):
		var p: Vector2 = men[m]
		var off := Vector2(maxf(maxf(box.position.x - p.x, 0.0), p.x - box.end.x),
				maxf(maxf(box.position.y - p.y, 0.0), p.y - box.end.y))
		out.append(Vector2(off.length_squared(), m))
	out.sort()
	return out


static func alive(u: Unit, i: int) -> bool:
	return i >= u._sim_soldier_hp.size() or u._sim_soldier_hp[i] > 0.0
