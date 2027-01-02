class_name YourCommand
extends RefCounted
## The player as an officer under his own general (OwnGeneral): he commands one wing or the centre, and the general
## the rest. At Pharsalus Antony had Caesar's left, Publius Sulla the right and Gnaeus Domitius the centre, each
## under Caesar (Caesar, Civil War 3.89).
##
## An order to one of the general's units is a request. He lends the unit when he holds it in reserve, or when it
## is out of the fight and those he keeps still match the foes before them in number. The rule is ours.
## A unit he lends is the player's until the player hands it back.

enum Part { ALL, LEFT, CENTRE, RIGHT }

const LABELS := {
	Part.ALL: "The whole army",
	Part.LEFT: "The left wing",
	Part.CENTRE: "The centre",
	Part.RIGHT: "The right wing",
}
const NAMES := {"all": Part.ALL, "left": Part.LEFT, "centre": Part.CENTRE, "right": Part.RIGHT}

const LEAST_ODDS := 1.0   # estimate: the usual least_odds

var his: Dictionary = {}   # the uids of those the general had from the start
var least_odds: float = LEAST_ODDS   # how many men he keeps to each foe before them, if he is to lend a unit


## Those of `units` in `part` of their line, as its men see left and right. The wings are a third each, to the
## nearest unit, and at least one; a line of two has no centre of its own, so the centre is then its right.
static func of(units: Array, part: int) -> Array:
	if part == Part.ALL or units.size() < 2:
		return units.duplicate()
	var facing := Vector2.ZERO
	for u: Unit in units:
		facing += u.facing
	var right := Vector2(-facing.y, facing.x)
	var line: Array = units.duplicate()
	line.sort_custom(func(a: Unit, b: Unit) -> bool:
		var along: float = right.dot(a.position) - right.dot(b.position)
		return along < 0.0 if along != 0.0 else a.uid < b.uid)
	var n: int = line.size()
	var wing: int = maxi(1, roundi(n / 3.0))
	if part == Part.LEFT:
		return line.slice(0, wing)
	return line.slice(wing, n - wing) if part == Part.CENTRE and n > 2 else line.slice(n - wing)


## Whether the general leads `u`, so that an order to it is a request.
func answers_to_him(u: Unit) -> bool:
	return his.has(u.uid) and u.player_group_id == OwnGeneral.GROUP


## Those of `asked` that take the player's order: his own, and those the general lends him. `reserve` is whom the
## general holds back, `units` the army, `foes` those he knows of. `say` hears his answer, if he was asked.
func granted(asked: Array, units: Array, reserve: Array, foes: Array, say: Callable) -> Array:
	var kept: Array = units.filter(answers_to_him)
	var out: Array = []
	var answer: PackedStringArray = []
	for u: Unit in asked:
		if not answers_to_him(u):
			out.append(u)
			continue
		var rest: Array = kept.filter(func(v: Unit) -> bool: return v != u)
		var why: String = refusal(u, rest, units.filter(func(v: Unit) -> bool: return not kept.has(v)),
				reserve, foes, least_odds)
		if why == "":
			kept = rest
			out.append(u)
		answer.append("lends you %s" % u.unit_name if why == "" else "keeps %s: %s" % [u.unit_name, why])
	if not answer.is_empty():
		say.call("Your general %s" % "; ".join(answer))
	return out


## Why the general will not lend `u`, or "" if he will. `rest` are the units he would be left with, `yours` the
## player's.
static func refusal(u: Unit, rest: Array, yours: Array, reserve: Array, foes: Array,
		men_to_each_foe: float = LEAST_ODDS) -> String:
	if reserve.has(u):
		return ""
	if u.state == Unit.State.FIGHTING or u.is_engaged():
		return "it is fighting"
	var before_him: Array = foes.filter(func(foe: Unit) -> bool:
		return _nearest(foe, rest + [u]) < _nearest(foe, yours))
	return "" if _men(rest) >= men_to_each_foe * _men(before_him) else "he needs it where it stands"


static func _nearest(foe: Unit, units: Array) -> float:
	var near: float = INF
	for u: Unit in units:
		near = minf(near, u.position.distance_squared_to(foe.position))
	return near


static func _men(units: Array) -> int:
	return units.reduce(func(sum: int, u: Unit) -> int: return sum + u.soldiers, 0)
