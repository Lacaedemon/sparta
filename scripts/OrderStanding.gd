class_name OrderStanding
extends RefCounted
## Which orders still hold when they arrive. An officer keeps to the latest word he has on each
## matter: an older order that took longer to reach him does not undo it. An order about a unit that
## has gone lapses, and the men stay with what they were doing.

const BattleRef = preload("res://scripts/Battle.gd")

var _newest: Dictionary = {}   # "uid matter" -> the latest order to settle that matter


## The matter `cmd` is about, or "" for one no later order can overtake (a cancellation names its own).
static func matter(cmd: Dictionary) -> String:
	if cmd.get("on_signal", false):
		return "on signal"
	match int(cmd["target"]):
		BattleRef.ORDER_FORMATION_ONLY:
			return "formation"
		BattleRef.ORDER_FRONTAGE_ONLY:
			return "frontage"
		BattleRef.ORDER_STANCE_ONLY:
			return "stance" if int(cmd.get("mode", -1)) >= 0 else "rank relief"
		BattleRef.ORDER_SWITCH_WEAPON:
			return "weapon"
		BattleRef.ORDER_CANCEL_ONLY:
			return ""
		BattleRef.ORDER_ON_SIGNAL:
			return "signal"
	return "march"


## Every matter `cmd` settles: a march or an attack sets the stance too, and what was to be done at the
## signal, and a form-up the width. A further leg added to a march settles nothing.
static func settles(cmd: Dictionary) -> Array:
	var about: String = matter(cmd)
	if about == "" or int(cmd["target"]) == BattleRef.ORDER_APPEND_WAYPOINT:
		return []
	var out: Array = [about]
	if int(cmd["target"]) >= -1 and about != "on signal":
		out.append_array(["stance", "on signal"])
		if cmd.has("face") and cmd.has("frontage"):
			out.append("frontage")
	return out


## Whether an order that has arrived (OrderDispatch.carried's shape) is to be carried out. Leaves in it
## only the units it still holds for, and in "keep_stance" those of them with a later word on their
## stance. A merge or a relief needs its friend as well: one that has gone, or has a later order, calls
## it off.
func holds(order: Dictionary, by_uid: Callable) -> bool:
	var cmd: Dictionary = order["cmd"]
	var seq: int = int(order["seq"])
	var friend: int = int(order["friend"])
	cmd["units"] = (cmd["units"] as Array).filter(
			func(uid: int) -> bool: return _alive(by_uid.call(int(uid))))
	if cmd.has("directive"):
		return not cmd["units"].is_empty()
	# The signal was given before the order that waits for it came: the men go at once.
	if cmd.get("on_signal", false) and not cmd["units"].is_empty() and _overtaken(cmd["units"][0], "signal", seq):
		cmd.erase("on_signal")
	var about: String = matter(cmd)
	if friend >= 0 and _overtaken(friend, about, seq):
		return false
	var guards: bool = about == "march" and int(cmd.get("mode", 0)) == BattleRef.OrderMode.SUPPORT
	cmd["units"] = (cmd["units"] as Array).filter(func(uid: int) -> bool:
		return not (_overtaken(uid, about, seq) or (guards and _overtaken(uid, "stance", seq))
				or (about == "signal" and _overtaken(uid, "on signal", seq))))
	if cmd["units"].is_empty() or cmd["units"] == [friend]:
		return false
	order["keep_stance"] = (cmd["units"] as Array).filter(
			func(uid: int) -> bool: return about == "march" and _overtaken(int(uid), "stance", seq))
	cmd["keep_held"] = (cmd["units"] as Array).filter(
			func(uid: int) -> bool: return _overtaken(int(uid), "on signal", seq))
	if cmd.has("face") and _overtaken(int(cmd["units"][0]), "frontage", seq):
		cmd.erase("frontage")   # a form-up goes to one unit
	for uid in cmd["units"] + ([friend] if friend >= 0 else []):
		if _will_do(cmd, by_uid.call(int(uid))):
			for settled in settles(cmd):
				if not _overtaken(int(uid), settled, seq):
					_newest["%d %s" % [uid, settled]] = seq
	return int(cmd["target"]) < 0 or _alive(by_uid.call(int(cmd["target"])))


## Whether `u` has anything to break off from, when that is the order (Unit.disengage): if not, it marches on.
static func _will_do(cmd: Dictionary, u: Unit) -> bool:
	return not [BattleRef.ORDER_DISENGAGE, BattleRef.ORDER_DISENGAGE_SACRIFICE].has(int(cmd["target"])) \
			or (u.state == Unit.State.FIGHTING and u.order_mode != BattleRef.OrderMode.CHASE)


## Whether what `order` says to `uid` about `about` is overtaken already, though it is still on its way.
func lapsed(order: Dictionary, uid: int, about: String) -> bool:
	return _overtaken(uid, about, int(order["seq"])) \
			or _overtaken(uid, matter(order["cmd"]), int(order["seq"]))


func _overtaken(uid: int, about: String, seq: int) -> bool:
	return seq < int(_newest.get("%d %s" % [uid, about], -1))


static func _alive(u: Unit) -> bool:
	return u != null and u.state != Unit.State.DEAD


func to_snapshot_dict() -> Dictionary:
	return _newest.duplicate()


func apply_snapshot_dict(d: Dictionary) -> void:
	_newest = d.duplicate()
