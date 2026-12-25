class_name MissileReach
extends RefCounted
## Whether a block's archers have foes in reach, read off the men: each archer reaches as far as
## his own missile carries from where he stands, wherever the two blocks' centres are. A deep block
## so opens fire while its front men still have ground before them, and does not walk into the foe
## waiting for its centre to come up.

## How many times the two blocks' formed half-diagonals apart, past the reach, two units can stand
## before their men are not looked at: men stray from their files, but not so far.
const STRAY: float = 2.0


## Whether `u` halts and looses at `enemy` from where it stands. A block that is not closing on the
## foe looses as soon as one man reaches. One that is comes on until missile_bearing_share of its
## men reach, or its nearest man stands missile_closing_fraction of the reach from a foe: the men
## behind him would still like to come up, but he is near enough.
static func opens_fire(u: Unit, enemy: Unit) -> bool:
	if not _closes_on(u, enemy):
		return within(u, enemy, u.missile_range)
	if within(u, enemy, u.missile_range * u.missile_closing_fraction):
		return true
	var share: int = maxi(1, ceili(float(u.soldiers) * u.missile_bearing_share))
	return bearing(u, enemy, u.missile_range, share) >= share


## Whether `u` is on its way to `enemy`: sent at a foe or supporting a friend against him, chasing
## as its stance has it, or advancing on a foe it detects (Unit.auto_advance_on_detect). A block told
## to hold or brace never is, nor one standing with no such word, though a man of its already reaches.
static func _closes_on(u: Unit, enemy: Unit) -> bool:
	if u.order_mode == Unit.ORDER_HOLD or u.order_mode == Unit.ORDER_BRACE:
		return false
	var given: Order = u.current_order
	if u.order_mode == Unit.ORDER_CHASE or given != null \
			and given.type in [Order.Type.ATTACK, Order.Type.SUPPORT]:
		return true
	return u.auto_advance_on_detect \
			and u.position.distance_squared_to(enemy.position) < u.detection_range * u.detection_range


## Whether a living man of `u` stands within `reach` of a living man of `other`. Where a side has
## no men to read, the units' centres stand for them.
static func within(u: Unit, other: Unit, reach: float) -> bool:
	return bearing(u, other, reach, 1) > 0


## How many living men of `u` stand within `reach` of a living man of `other`, counted no further
## than `enough`. All of them do where a side has no men to read and the centres are in reach.
static func bearing(u: Unit, other: Unit, reach: float, enough: int) -> int:
	var reach_sq: float = reach * reach
	var apart: float = u.position.distance_to(other.position)
	if u._sim_soldier_pos.is_empty() or other._sim_soldier_pos.is_empty():
		return mini(enough, u.soldiers) if apart <= reach else 0
	if apart > reach + STRAY * (u.tier_half_extents().length() + other.tier_half_extents().length()):
		return 0
	var box: Rect2 = _box(other).grow(reach)
	var found: int = 0
	var last: int = 0   # the foe the last archer reached: his neighbour most likely reaches him too
	for i in range(u._sim_soldier_pos.size()):
		var at: Vector2 = u._sim_soldier_pos[i]
		if not box.has_point(at) or not ManReach.alive(u, i):
			continue
		if ManReach.alive(other, last) \
				and at.distance_squared_to(other._sim_soldier_pos[last]) <= reach_sq:
			found += 1
		else:
			for k in range(other._sim_soldier_pos.size()):
				if at.distance_squared_to(other._sim_soldier_pos[k]) <= reach_sq \
						and ManReach.alive(other, k):
					last = k
					found += 1
					break
		if found >= enough:
			break
	return found


## The box the men of `u` fill.
static func _box(u: Unit) -> Rect2:
	var box := Rect2(u._sim_soldier_pos[0], Vector2.ZERO)
	for p in u._sim_soldier_pos:
		box = box.expand(p)
	return box
