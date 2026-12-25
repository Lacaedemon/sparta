class_name MarchHeld
## Whether a march is over because the block has come as far as its men can: some of them stand on
## their places at the mark, and the rest have stopped short of theirs. Those keep the block's centre
## off the mark (SoldierBodies.couple), so the centre alone would never read as arrived, and the
## block would push at whoever stands there for good. What stopped a man is not asked: one who pulls
## up short of a comrade (PushBackStopShort) stands at rest with nothing pressing on him, held as
## surely as one jostled where he stands. Read from where each man stood on the last two ticks and
## whether he was pressed on the last.
## No source held here says when such a march is over: this is the sim's own reading.

## How near his place at the mark a man stands on it: as near as a block's centre comes to its mark
## to have arrived there (Unit._think).
const ARRIVED: float = 5.0


## Whether `u`, marching to `mark`, has come as far as its men can: one of them at least stands on
## his place there, one at least is short of his, and every man has stopped
## (ExplicatioSettled.stopped): at rest, or no nearer his place than on the last tick with a body
## pressing him or on his place already, where he only moves with the grid. With every man on his
## place nothing holds the block's centre off the mark, and that ends the march (Unit._think). A
## block halted short of its mark has no man on his place there, so it still makes for it and goes on
## when its way clears. Nor is one whose men have yet to step off arrived (Unit._stepped_off):
## standing still, they say nothing of what holds them.
static func arrived(u: Unit, mark: Vector2) -> bool:
	return _come_up(u, mark, true)


## Whether `u`, marching to `mark`, has come up to it: every man has stopped (ExplicatioSettled.stopped),
## and either it has come as far as its men can (arrived), or its march is over (Unit._think) and all
## of them stand on their places there. Nobody had to step off for that if the mark is where he stood.
static func come_up(u: Unit, mark: Vector2) -> bool:
	return _come_up(u, mark, false)


## The reading behind both: with `one_short`, only a block with a man short of his place.
static func _come_up(u: Unit, mark: Vector2, one_short: bool) -> bool:
	var n: int = u.soldiers
	var seen_at: PackedVector2Array = u._pos_at_step
	if n <= 0 or u._sim_soldier_pos.size() != n or seen_at.size() != n \
			or u._sim_compression.size() != n:
		return false
	var still: float = SoldierBodies.REST_SPEED / float(Engine.physics_ticks_per_second)
	var at_rest := PackedByteArray()
	at_rest.resize(n)
	var moving: bool = false
	for i in range(n):
		at_rest[i] = 1 if u._sim_soldier_pos[i].distance_to(seen_at[i]) <= still else 0
		moving = moving or at_rest[i] == 0
	u._stepped_off = u._stepped_off or moving
	if one_short and not u._stepped_off:
		return false
	var places: PackedVector2Array = u.soldier_world_slots(n)
	if places.size() != n:
		return false
	var held := PackedByteArray()
	held.resize(n)
	var there: bool = false
	var short: bool = false
	for i in range(n):
		places[i] += mark - u.position
		var on: bool = u._sim_soldier_pos[i].distance_to(places[i]) <= ARRIVED
		there = there or on
		short = short or not on
		held[i] = 1 if on or u._sim_compression[i] > 0.0 else 0
	if short and not u._stepped_off or not short and (one_short or u.state != Unit.State.IDLE):
		return false
	return there and not ExplicatioSettled.stopped(u._sim_soldier_pos, places, seen_at, at_rest, held,
			still).has(0)
