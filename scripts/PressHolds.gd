class_name PressHolds
extends RefCounted
## The ways the men of a crowd are held fast this tick (SoldierPressStop): each hold is one man and
## a unit way he cannot go, chained man by man (`first`, `next`).
## native/src/ copies this in C++ (native/README.md): change both together.

## The hold of a man held fast every way (by a foe touching him, of), not one way only.
const ANY_WAY := Vector2.ZERO

## Per man, his latest hold (-1: none).
var first := PackedInt32Array()
## Per hold, the man's hold before it (-1: none).
var next := PackedInt32Array()
## Per hold, the way he cannot go.
var way := PackedVector2Array()


func _init(n: int) -> void:
	first.resize(n)
	first.fill(-1)


## Hold man `i` from going `w`, unless he is held that way already. Returns whether it is new.
func add(i: int, w: Vector2) -> bool:
	var e: int = first[i]
	while e >= 0:
		if way[e] == w:
			return false
		e = next[e]
	next.append(first[i])
	way.append(w)
	first[i] = way.size() - 1
	return true


## One flag per man: whether anything holds him fast.
func flags() -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(first.size())
	for i in range(first.size()):
		out[i] = 1 if first[i] >= 0 else 0
	return out


## Each man of `c` held fast this tick, and each way: by the rock that held him off it, by each edge
## of his ground that held him off it, into the trunk or boulder that held him off it
## (PushBackHold; merely standing on any of them, or off his ground, holds nobody up), and every way (ANY_WAY) by each foe touching him (among the pairs `touching`
## of `pairs`). A fallen man lies under the feet of the press (SoldierPushBack): he is held by
## nothing and holds no foe. A foe holds him every way, not only along the line to the foe, because
## a man's own file matches his standing speed rather than pressing him: held one way only, a man
## standing between his file and the foes leaves the file behind him unheld, so the press on him
## drifts and he bears less load than the files put on it.
## TODO(#2384): a file walking into its standing front man should press him, not match his speed.
## TODO(#2385): a foe can give way, so he should not hold a man fast against pushes from every
## side, nor should that hold carry down the file behind him (SoldierPressStop._against) as it does.
static func of(c: SoldierPushBack.Crowd, pairs: PackedInt32Array,
		touching: PackedInt32Array) -> PressHolds:
	var holds := PressHolds.new(c.pos.size())
	for i in range(c.pos.size()):
		if c.down[i] == 1:
			continue
		var rock: Vector2 = PushBackHold.rock_holds(c, i)
		if rock.x != 0.0:
			holds.add(i, Vector2(rock.x, 0.0))
		if rock.y != 0.0:
			holds.add(i, Vector2(0.0, rock.y))
		var fence: Vector2 = PushBackHold.fence_holds(c, i)
		if fence.x != 0.0:
			holds.add(i, Vector2(fence.x, 0.0))
		if fence.y != 0.0:
			holds.add(i, Vector2(0.0, fence.y))
		for trunk: Vector2 in PushBackHold.trunk_holds(c, i):
			holds.add(i, trunk)
	for q in touching:
		var i: int = pairs[2 * q]
		var j: int = pairs[2 * q + 1]
		if c.team[i] != c.team[j] and c.down[i] == 0 and c.down[j] == 0:
			holds.add(i, ANY_WAY)
			holds.add(j, ANY_WAY)
	return holds
