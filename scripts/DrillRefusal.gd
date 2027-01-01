class_name DrillRefusal
## Why a unit cannot start a drill on the spot (about-face, quarter-turn, wheel, countermarch) when it is
## ordered one, in the words it answers with. The drills start from a standstill, by men who stand in
## their places: a unit busy with anything else goes on with that. Pure.


## What keeps `u` from a drill, to follow "cannot wheel"; "" when it can drill.
static func why(u: Unit) -> String:
	var busy: String = busy_with(u)
	if busy == "" and (u._reform_holding() or u._sim_soldier_facing.is_empty()):
		return "while forming up"
	return busy


## What `u` is doing instead, whether or not it has its men (MenForADrill); "" when nothing.
static func busy_with(u: Unit) -> String:
	if u.state == Unit.State.FIGHTING:
		return "while fighting"
	if u.is_order_turning() or u.is_wheeling():
		return "while still turning"
	if not u._exelismos.is_empty():
		return "while still countermarching"
	if u.has_move_target:
		return "on the march"
	if u.target_enemy != null:
		return "while going for a foe"
	if u.support_target != null:
		return "while supporting a friend"
	return ""


## The answer to an order for drill `what` ("wheel") that `u` cannot start; "" when it can.
static func words(u: Unit, what: String) -> String:
	var busy: String = why(u)
	return "" if busy == "" else "cannot %s %s" % [what, busy]
