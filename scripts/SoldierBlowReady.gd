class_name SoldierBlowReady
extends RefCounted
## When each man may strike. A blow takes the man who throws it his own weapon's interval to
## recover from (Weapon.attack_interval_s), and he strikes again once his own arm is free and a foe
## stands in his reach (SoldierMelee.resolve_men), whatever the men beside him do. Unit._sim_attack_cd
## holds the seconds each man has still to wait, index-aligned with his body. It is sized on the
## unit's own first tick (tick) or its first blow (threw); before that, every man's arm is free.


## Count `delta` seconds off every man's wait, with an entry for each man: one who has joined since
## the last tick comes with a free arm.
static func tick(unit: Unit, delta: float) -> void:
	var n: int = unit._sim_soldier_pos.size()
	if unit._sim_attack_cd.size() != n:
		unit._sim_attack_cd.resize(n)
	for i in range(n):
		if unit._sim_attack_cd[i] > 0.0:
			unit._sim_attack_cd[i] = maxf(0.0, unit._sim_attack_cd[i] - delta)


## Whether man `i` of `unit` has recovered from his last blow.
static func ready(unit: Unit, i: int) -> bool:
	return i >= unit._sim_attack_cd.size() or unit._sim_attack_cd[i] <= 0.0


## Man `i` of `unit` has thrown a blow: he waits out his interval.
static func threw(unit: Unit, i: int) -> void:
	if i >= unit._sim_attack_cd.size():
		unit._sim_attack_cd.resize(unit._sim_soldier_pos.size())
	unit._sim_attack_cd[i] = interval(unit, i)


## The seconds man `i` of `unit` takes to recover from a blow: his own weapon's interval, or the pin
## down stance's where that is longer.
static func interval(unit: Unit, i: int) -> float:
	var own: float = unit.melee_attack_interval()
	if i < unit._sim_soldier_weapon_id.size():
		var weapon: Weapon = LoadoutRegistry.weapon(unit._sim_soldier_weapon_id[i])
		own = weapon.attack_interval_s if weapon != null else own
	return maxf(Unit.PIN_DOWN_ATTACK_INTERVAL, own) if unit.order_mode == Unit.ORDER_PIN_DOWN \
			else own


## The marks that say which men of `attacker` have a foe near enough to strike, as the units began
## to act (ManContact.mark: a foe within the longer of the two men's reaches), so a man with none is
## not searched for one. Empty, and every man is searched, when they do not answer for `defenders`:
## not filled this frame, a man of `attacker` fallen since, or a defender that was running as they
## were filled (a runner is filed for no one).
static func marks(attacker: Unit, defenders: Array[Unit]) -> PackedByteArray:
	if not attacker.reads_men_this_frame() \
			or attacker._sim_in_reach.size() != attacker._sim_soldier_pos.size():
		return PackedByteArray()
	for d in defenders:
		if not d.reads_men_this_frame() or d._contact_routed:
			return PackedByteArray()
	return attacker._sim_in_reach


## Whether man `i` of `unit` may strike now: he is on his feet, his arm is free and, by `near`
## (marks), a foe may stand in his reach.
static func may_strike(unit: Unit, i: int, near: PackedByteArray) -> bool:
	return ready(unit, i) and (near.is_empty() or near[i] != 0) \
			and not (i < unit._sim_prone.size() and unit._sim_prone[i] > 0.0)
