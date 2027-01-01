class_name NewsOfHisFall
extends RefCounted
## The news that a general has fallen, going about among his men, and what it does to each unit that has it.
##
## It is the news that counts, not the death. Ariaeus, on the left at Cunaxa, fled with all he led once he
## learned that Cyrus had fallen (Xenophon, Anabasis 1.9.31). Onasander (The General 33) warns that the men
## lose heart when their general is killed.
##
## The comrades he fell among have it at once. Every unit that has it tells it, by mouth, to each
## neighbour within a shout, men in flight as well as men who stand. It takes an officer telling_s to
## pass it on, and as long again for each shout's length of his front it has to run along. Past a wider gap
## nobody hears it until the two come nearer. Each unit loses heart as it hears (fall_shakes), once for
## each general who falls.

## How near, in men's body radii, a unit stands to the place he fell to have seen it. Touching, and one step.
const BESIDE_HIM := 4.0

## Team -> {"at": where he fell, "since": seconds ago, "told": {uid: [seconds since it heard, its
## block's half extents then]}}.
var falls: Dictionary = {}


## The general of `team` has fallen at `at`.
func begin(team: int, at: Vector2) -> void:
	falls[team] = {"at": at, "since": 0.0, "told": {}}


## Take the news in team `team` on by `delta` seconds through `units`, its whole side. Returns the units
## that have it from now on, already shaken.
func step(team: int, units: Array, rules: Dictionary, delta: float, beside: float = BESIDE_HIM) -> Array:
	if not falls.has(team):
		return []
	var fall: Dictionary = falls[team]
	var told: Dictionary = fall["told"]
	for uid in told:
		told[uid][0] += delta
	var hear: Array = units.filter(func(u: Unit) -> bool:
			return not told.has(u.uid) and _reaches(u, fall, units, rules, beside))
	fall["since"] += delta
	for u: Unit in hear:
		told[u.uid] = [0.0, u._formation_local_half_extents()]
		if u.state != Unit.State.ROUTING:
			u.morale = maxf(0.0, u.morale - float(rules["fall_shakes"]))
	if units.all(func(u: Unit) -> bool: return told.has(u.uid)):
		falls.erase(team)
	return hear


func _reaches(unit: Unit, fall: Dictionary, units: Array, rules: Dictionary, beside: float) -> bool:
	var gap: float = OrderBearer.gap_to(fall["at"], unit)
	if fall["since"] == 0.0:
		return gap <= beside * unit.soldier_body_radius()
	if fall["since"] >= rules["telling_s"] and gap <= rules["shout"]:
		return true
	var half: Vector2 = unit._formation_local_half_extents()
	for teller: Unit in units:
		var heard: Array = fall["told"].get(teller.uid, [-1.0, Vector2.ZERO])
		if heard[0] < rules["telling_s"] * (1.0 + 2.0 * heard[1].x / rules["shout"]):
			continue
		var between: Vector2 = unit.position - teller.position
		if between.length() - FormationTier.support_reach(half, unit.soldier_block_world_angle(), between) \
				- FormationTier.support_reach(heard[1], teller.soldier_block_world_angle(), between) <= rules["shout"]:
			return true
	return false


func to_snapshot_dict() -> Dictionary:
	return falls.duplicate(true)


func apply_snapshot_dict(d: Dictionary) -> void:
	falls = d.duplicate(true)
