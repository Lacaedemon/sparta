class_name SoldierTakeUp
extends RefCounted
## Which routed men a horse unit's riders ride down (SoldierPursuitStep), and when each looks round
## for one. A rider rides at a routed man only under an order that sends him after the rout: an
## attack on the routed unit (Order.Type.ATTACK on it), or a standing order to pursue (the CHASE or
## SWEEP_ROUTERS stance). On a march elsewhere, holding, or fighting with no such order, he keeps
## to his order. Whether horse rode a broken enemy down unordered the sources reached do not say,
## so it is a named variant (Unit.horse_pursuit, Mode); both readings are the sim's inference.

## ORDERED: the default; a rider pursues only under an order to. ON_SIGHT: any horse unit not on
## HOLD rides down the routed men its riders see.
enum Mode { ORDERED, ON_SIGHT }


## What _ilarch returns for a troop with no grid to find its leader in.
const NO_ILARCH: int = -1
## Who leads the troop, before look_round has needed to find him.
const UNREAD: int = -2


## What _look returns when a rider sees no runner he may ride at.
const NO_RUNNER := Vector2(INF, INF)


## Each of `unit`'s first `n` riders whose look-round falls on this tick (his reaction time,
## Unit.rout_reaction_ticks, on a battle tick of his own) looks for a routed man he may ride at:
## Unit._sim_chase_dir holds his way, ZERO when he rides at none, and Unit._sim_chase_seen where
## he last saw the man he rode at. Under an attack on a routed unit, a rider who has lost sight
## of every runner is in doubt and follows the troop's leader, who keeps on toward where he last
## saw his man (_in_doubt), while the leader was himself still riding when the last tick ended
## (_led_by); a rider with nobody left to ride at rides back. The arrays are empty while no rider
## rides, and are emptied when the last one stops.
static func look_round(unit: Unit, n: int) -> void:
	if not unit.is_cavalry or unit.state == Unit.State.ROUTING:
		if not unit._sim_chase_dir.is_empty():
			unit._sim_chase_dir = PackedVector2Array()
			unit._sim_chase_seen = PackedVector2Array()
		if unit.state == Unit.State.ROUTING and not unit._sim_riding_back.is_empty():
			unit._sim_riding_back = PackedByteArray()   # foot may be on their way to a rally
		return
	var quarry: int = _quarry_uid(unit)
	var any: bool = _any_routed(unit)
	if quarry < 0 and not any and unit._sim_chase_dir.is_empty():
		return
	var t0: int = Time.get_ticks_usec()   # a rider's looks are routing work (SoldierFlight.work_usec)
	if not unit._sim_chase_dir.is_empty() and unit._sim_chase_dir.size() != n:
		unit._sim_chase_dir.resize(n)
	if not unit._sim_chase_dir.is_empty() and unit._sim_chase_seen.size() != n:
		unit._sim_chase_seen.resize(n)
	var frame: int = Engine.get_physics_frames()
	var period: int = unit.rout_reaction_ticks()
	var riding: bool = false
	var were: PackedVector2Array = unit._sim_chase_dir.duplicate()   # the ways the last tick left
	var ilarch: int = UNREAD   # whom the troop follows, read once a doubt comes up (_led_by)
	for i in range(n):
		if (SoldierFlight.tick + i) % period == 0:
			var spot: Vector2 = NO_RUNNER
			if quarry >= 0 or any:
				spot = _look(unit, i, frame, quarry, any)
			if spot != NO_RUNNER and unit._sim_chase_dir.is_empty():
				unit._sim_chase_dir.resize(n)
				unit._sim_chase_seen.resize(n)
			if not unit._sim_chase_dir.is_empty():
				var way: Vector2 = Vector2.ZERO
				if spot != NO_RUNNER:
					way = _way_to(unit, i, spot)
					unit._sim_chase_seen[i] = spot
				elif quarry >= 0:
					if ilarch == UNREAD:
						ilarch = _led_by(unit, n, were)
					way = _in_doubt(unit, i, ilarch)
				if way == Vector2.ZERO and unit._sim_chase_dir[i] != Vector2.ZERO:
					_rides_back(unit, i, n)
				unit._sim_chase_dir[i] = way
		riding = riding or (not unit._sim_chase_dir.is_empty() \
				and unit._sim_chase_dir[i] != Vector2.ZERO)
	if not riding:
		unit._sim_chase_dir = PackedVector2Array()
		unit._sim_chase_seen = PackedVector2Array()
	SoldierFlight.work_usec += Time.get_ticks_usec() - t0


## Whom the riders in doubt among `unit`'s first `n` follow: the ilarch (_ilarch) while he was
## himself riding when the last tick ended, by the ways the riders then rode (`were`); otherwise
## NO_ILARCH. A leader who has given the chase up leads nobody on: men who rode on at his body as he
## pulled up, pressing into their comrades as a rider on a chase does (PushBackUnits.gather), would
## drive him along before them, and so never find him level with them or behind.
static func _led_by(unit: Unit, n: int, were: PackedVector2Array) -> int:
	var ilarch: int = _ilarch(unit, n)
	if ilarch == NO_ILARCH or ilarch >= were.size() or were[ilarch] == Vector2.ZERO:
		return NO_ILARCH
	return ilarch


## The troop's leader among `unit`'s first `n` riders: the man of its front rank in the middle of
## its files. Asclepiodotus places the squadron-commander (ilarch) alone at the front point of the
## rhomboid and of the wedge (Tactics 7.2, 7.6); the front-centre rule extends this to the square
## or oblong troop, whose front has no point, by taking the man at the middle of its front rank.
## Between two middle files, the one of lower index; within the front rank, the lower index.
## Files and ranks are the dealt ones (Unit._sim_soldier_file, soldier_ranks),
## or, for a troop with none dealt (horse reflows row-major, Unit._effective_file_major_reform),
## each rider's cell of its row-major grid (Unit._sim_soldier_row_slot, or his index where no
## pairing is held). NO_ILARCH when it has no grid.
static func _ilarch(unit: Unit, n: int) -> int:
	var cells: Array[PackedInt32Array] = files_and_ranks(unit, n)
	return NO_ILARCH if cells.is_empty() else front_middle(cells[0], cells[1])


## The file and the rank of each of `unit`'s first `n` men, as _ilarch reads them; empty when the
## unit has no grid.
static func files_and_ranks(unit: Unit, n: int) -> Array[PackedInt32Array]:
	var files := PackedInt32Array()
	var ranks := PackedInt32Array()
	if n <= 0:
		return []
	if unit._sim_soldier_file.size() >= n:
		files = unit._sim_soldier_file.slice(0, n)
		ranks = unit.soldier_ranks(n)
	else:
		var wide: int = unit.formation_files(n)
		if wide <= 0:
			return []
		var paired: bool = unit._sim_soldier_row_slot.size() == n
		files.resize(n)
		ranks.resize(n)
		for i in range(n):
			var cell: int = unit._sim_soldier_row_slot[i] if paired else i
			files[i] = cell % wide
			ranks[i] = cell / wide
	return [files, ranks]


## The man of the front rank nearest the middle file, by each man's file and rank, passing over the
## man `but`; NO_ILARCH with no other man.
static func front_middle(files: PackedInt32Array, ranks: PackedInt32Array, but: int = -1) -> int:
	var lo: int = files[0]
	var hi: int = files[0]
	for file in files:
		lo = mini(lo, file)
		hi = maxi(hi, file)
	var middle: int = (lo + hi) / 2
	var best: int = NO_ILARCH
	for i in range(files.size()):
		if i != but and (best == NO_ILARCH or ranks[i] < ranks[best] or (ranks[i] == ranks[best]
				and absi(files[i] - middle) < absi(files[best] - middle))):
			best = i
	return best


## The way rider `i` of `unit`, under an attack on a routed unit (Order.Type.ATTACK), rides when
## he was riding a runner down and now sees none: in doubt, he follows the troop's leader (`ilarch`,
## _ilarch), riding at the ilarch's body where it stood at the end of the last tick, while it is
## still ahead of him on his way. The horse wheel and keep together because every rider has his eyes
## on the one squadron-commander, as cranes in flight follow their leader (Asclepiodotus, Tactics
## 7.3). The ilarch follows nobody: he keeps to the order, riding on the way he last saw his man
## while the spot he saw him at (Unit._sim_chase_seen) still lies ahead of him. ZERO for a rider
## who was riding at none, once the ilarch or the spot he rides at is level with him or behind him,
## with no ilarch to follow (_led_by), or while the ilarch lies felled (Unit._sim_prone): a man down
## leads nobody, as a felled file leader leads no man of his file (PushBackFollow).
static func _in_doubt(unit: Unit, i: int, ilarch: int) -> Vector2:
	var way: Vector2 = unit._sim_chase_dir[i]
	if way == Vector2.ZERO or ilarch == NO_ILARCH:
		return Vector2.ZERO
	var pos: Vector2 = unit._sim_soldier_pos[i]
	if i == ilarch:
		return way if (unit._sim_chase_seen[i] - pos).dot(way) > 0.0 else Vector2.ZERO
	if ilarch < unit._sim_prone.size() and unit._sim_prone[ilarch] > 0.0:
		return Vector2.ZERO
	var to: Vector2 = unit._sim_soldier_pos[ilarch] - pos
	return to.normalized() if to.dot(way) > 0.0 else Vector2.ZERO


## Rider `i` of `unit`'s first `n` sees no runner left to ride at: he rides back to his place
## (Unit._sim_riding_back), out of the troop's formed riders until he stands in it again
## (SoldierPursuitStep.come_back).
static func _rides_back(unit: Unit, i: int, n: int) -> void:
	if unit._sim_riding_back.size() != n:
		unit._sim_riding_back.resize(n)
	unit._sim_riding_back[i] = SoldierPursuitStep.BACK
	WayHome.sets_off(unit, i)


## Where the man rider `i` rides at stands: the nearest running man he sees (ManPerception's
## routed-only look) at whom no comrade before him rides already (RunnerOfHisOwn), of any unit
## when `any`, else of the unit his order attacks (uid `quarry`), past any nearer runner of another
## unit; NO_RUNNER when he sees none.
static func _look(unit: Unit, i: int, frame: int, quarry: int, any: bool) -> Vector2:
	var seen: Dictionary = SoldierFlight.perceived(unit, i, frame, true, -1 if any else quarry)
	var foe: Unit = seen["nearest_unit"]
	if foe == null:
		return NO_RUNNER
	return RunnerOfHisOwn.pick(unit, i, foe.seen_bodies()[seen["nearest_index"]],
			unit.soldier_body_radius() + foe.soldier_body_radius(), -1 if any else quarry)


## The way rider `i` of `unit` rides at the man he sees at `spot`. Level with him he rides on
## the way he faces, so he is not read as having lost him.
static func _way_to(unit: Unit, i: int, spot: Vector2) -> Vector2:
	var way: Vector2 = spot - unit._sim_soldier_pos[i]
	if way == Vector2.ZERO and i < unit._sim_soldier_facing.size():
		way = unit._sim_soldier_facing[i]
	return way.normalized()


## The uid of the unit `unit`'s order attacks (Order.Type.ATTACK), or -1: read off the order, not
## off the target the unit has taken up, which contact can change.
static func _quarry_uid(unit: Unit) -> int:
	var o: Order = unit.current_order
	return o.target_uid if o != null and o.type == Order.Type.ATTACK else -1


## Whether `unit` rides down any routed man its riders see: a standing order to pursue, or the
## ON_SIGHT variant off HOLD.
static func _any_routed(unit: Unit) -> bool:
	return unit.order_mode == Unit.ORDER_CHASE or unit.order_mode == Unit.ORDER_SWEEP_ROUTERS \
			or (unit.horse_pursuit == Mode.ON_SIGHT and unit.order_mode != Unit.ORDER_HOLD)
