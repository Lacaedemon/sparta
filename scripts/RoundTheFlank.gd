class_name RoundTheFlank
extends RefCounted
## How an officer sent round the end of the enemy's line leads his men there (WingsSent sends him). His
## general tells him which hand to go to and what to fall on; the way is his own, by the foes he sees. He
## bears away as he goes forward until his block will clear the last of them, goes on past and turns in.
## The officer of each unit behind his follows in his track, and turns in where he comes level himself.
## Two ways of falling on, each named for where it lands:
## - ONTO_FLANK: he turns in once level with their end. At the Nemea the Spartans bore off to the right as
##   they advanced, reached far past the Athenians and wheeled round on them (Xenophon, Hellenica 4.2.19-21).
## - ONTO_REAR: he goes on until behind it first. At Cannae Hasdrubal's horse came upon the legions from
##   behind while Hannibal's foot held them in front and flank (Polybius 3.115-116, Livy 22.48).
## Should their end come so near the field's edge that he cannot pass, he falls on it where he stands.
## No source read so far says how wide a berth such a wing gave the men it passed: BERTH is the sim's own.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
const BattleRef = preload("res://scripts/Battle.gd")

const DIRECTIVE := "round_the_flank"
const ONTO_FLANK := "flank"
const ONTO_REAR := "rear"

## The least ground he leaves between his block and the foes it passes.
const BERTH := 5.0 * WorldScaleRef.WU_PER_M
## How far the foe may shift before he picks new ground to make for: he aims that much wide of the berth.
const SHIFT := 5.0 * WorldScaleRef.WU_PER_M


## The order `u` acts on this tick under `directive` (WingsSent.directives), by the foes among `all_units`;
## {} to go on as he is.
static func order_for(u: Unit, all_units: Array, directive: Dictionary,
		berth: float = BERTH, shift: float = SHIFT) -> Dictionary:
	var out := Vector2(directive["out_x"], directive["out_y"])
	var ahead := Vector2(directive["ahead_x"], directive["ahead_y"])
	var line: Array = LineOfFoes.of(all_units, u.team, ahead, float(directive["from"]))
	if line.is_empty() or _falling_on(u, ahead):
		return {}
	var field: Rect2 = directive["field"]
	var end: Unit = LineOfFoes.end_of(line, out)
	# His block as it will stand when it passes them, whichever way it faces now.
	var half: Vector2 = u.tier_half_extents()
	var clear: float = LineOfFoes.reach([end], out) + half.x
	var near: float = before(u, line, ahead, berth)
	var most: float = LineOfFoes.furthest_out(u, end, out, ahead, near, field) - shift
	if most < clear:
		return _fall_on(u, end)
	var wide: float = minf(clear + berth, most)
	var at: float = u.position.dot(ahead)
	var behind: float = _behind(u, _led_by(int(directive.get("ward_uid", -1)), all_units, u, ahead), ahead, berth)
	var level: float = end.position.dot(ahead)
	if at > near and u.position.dot(out) < clear and UnitLeader.is_chasing_live_target(u):
		return {}   # too close before their front to be led across it now
	if at < level and u.position.dot(out) < wide:
		# Not wide enough yet: forward only as far as leaves the berth before the nearest of them.
		return _march(u, out * (wide + shift) + ahead * maxf(at, minf(near, behind)), shift)
	var track: Vector2 = out * minf(u.position.dot(out), most + shift)
	var on: float = LineOfFoes.room(track + ahead * at, ahead, field)
	if on <= shift:
		level -= shift   # the field ends close before him: he goes no further round
	elif directive["onto"] == ONTO_REAR:
		level += LineOfFoes.half_along(end, ahead) + half.x   # past his last rank, with room to turn in
	if at >= level:
		return _fall_on(u, end)
	return _march(u, track + ahead * maxf(at, minf(minf(level + 2.0 * shift, at + on), behind)), shift)


static func _fall_on(u: Unit, foe: Unit) -> Dictionary:
	return {} if UnitLeader.is_chasing_live_target(u) and u.target_enemy == foe else UnitLeader._attack_cmd(u, foe)


## How far forward `u` may go before the front of `line` and still leave them the berth.
static func before(u: Unit, line: Array, ahead: Vector2, berth: float = BERTH) -> float:
	return -LineOfFoes.reach(line, -ahead) - u.tier_half_extents().y - berth


static func _behind(u: Unit, lead: Unit, ahead: Vector2, berth: float) -> float:
	return INF if lead == null else lead.position.dot(ahead) - LineOfFoes.half_along(lead, ahead) \
			- u.tier_half_extents().y - berth


## The unit in whose track `u` follows; null, and he goes on alone, once it has turned in, fights, has drawn
## up in square, or is behind him.
static func _led_by(uid: int, all_units: Array, u: Unit, ahead: Vector2) -> Unit:
	for lead: Unit in all_units:
		if lead.uid == uid and lead.state in [Unit.State.IDLE, Unit.State.MOVING] and not lead.in_square() \
				and lead.position.dot(ahead) >= u.position.dot(ahead) - SHIFT and not _falling_on(lead, ahead):
			return lead
	return null


## Whether he has turned in already: he is after a foe less far ahead of him than one may shift meanwhile.
static func _falling_on(u: Unit, ahead: Vector2) -> bool:
	return UnitLeader.is_chasing_live_target(u) \
			and u.position.dot(ahead) >= u.target_enemy.position.dot(ahead) - SHIFT


static func _march(u: Unit, to: Vector2, shift: float) -> Dictionary:
	var cmd: Dictionary = UnitLeader._move_directive_cmd(u, {"x": to.x, "y": to.y}, shift)
	if u.is_cavalry and not cmd.is_empty():
		cmd["gait"] = BattleRef.Gait.JOG   # horse go round at a trot
	return cmd
