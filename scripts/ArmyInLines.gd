class_name ArmyInLines
extends RefCounted
## How a general uses an army drawn up in several lines (Unit.line_index), as the acies triplex was
## used: the front line fights, and the lines behind it wait. When the men in the fight lose heart he
## sends in the next line, and after that the one behind it. Livy 8.8 has the hastati fight first, the
## principes take over when they cannot win, and the triarii last of all. Pure functions.


## How many lines `units` are drawn up in.
static func count(units: Array) -> int:
	var lines: Dictionary = {}
	for u: Unit in units:
		lines[u.line_index] = true
	return lines.size()


## The `roster` of one side as {"in": the units of the lines sent in, "back": those of the lines that
## wait}, or {} for an army in one line. `waver` takes the units sent in so far and tells whether they
## have lost heart, so that the next line goes in. The `first` lines from the front go in from the start.
static func sent_in(roster: Array, waver: Callable, first: int = 1) -> Dictionary:
	var by_line: Dictionary = {}
	for u: Unit in roster:
		by_line.get_or_add(u.line_index, []).append(u)
	if by_line.size() < 2:
		return {}
	var order: Array = by_line.keys()
	order.sort()
	var fighting: Array = []
	var back: Array = []
	for i in order.size():
		var line: int = order[i]
		if i < first or back.is_empty() and (LineOfFoes.standing(fighting).is_empty() or waver.call(fighting)):
			fighting.append_array(by_line[line])
		else:
			back.append_array(by_line[line])
	return {"in": fighting, "back": back}
