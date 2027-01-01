class_name SignalOrders
extends RefCounted
## Orders told beforehand, which a unit carries out when its general gives the signal and not before, as
## the Illyrians at Sellasia lay quiet until the king raised a scarlet coat on a spear (Plutarch,
## Philopoemen 6). Battle hands it each such order as it reaches the men, and carries out what it gives
## back; it writes nothing on a unit itself. What the unit is doing meanwhile goes on.

const BattleRef = preload("res://scripts/Battle.gd")

var held: Dictionary = {}   # uid -> the command (Battle._apply_order_cmd's shape) it waits to carry out


## Why an order to a friend (`relieves`: a relief or a reinforcement) is not held, or "" when it is not one.
static func refusal(relieves: bool) -> String:
	return "A relief or a reinforcement goes at once: it cannot wait for the signal" if relieves else ""


## The unit `cmd` names waits with it. A later order takes the place of the one it held.
func hold(cmd: Dictionary) -> void:
	var told: Dictionary = cmd.duplicate(true)
	told.erase("on_signal")
	held[int(cmd["units"][0])] = told


func waits(uid: int) -> bool:
	return held.has(uid)


func forget(uids: Array) -> void:
	for uid in uids:
		held.erase(int(uid))


## The signal is given to `uids`: what those of them who waited now carry out, in the order of `uids`.
func take(uids: Array) -> Array:
	var out: Array = []
	for uid in uids:
		if held.has(int(uid)):
			out.append(held[int(uid)])
			held.erase(int(uid))
	return out


## Drop what can no longer be done. Men who break or are gone forget it. A unit whose mark has gone is
## returned, and its officer says that he waits no more.
func lapse(by_uid: Callable) -> Array:
	var without_mark: Array = []
	for uid: int in held.keys():
		var u: Unit = by_uid.call(uid)
		if u == null or u.state == Unit.State.DEAD or u.state == Unit.State.ROUTING:
			held.erase(uid)
		elif int(held[uid]["target"]) >= 0 and _gone(by_uid.call(int(held[uid]["target"]))):
			held.erase(uid)
			without_mark.append(u)
	return without_mark


## What `uid` does at the signal, in the player's words; "" when it waits for none.
func words(uid: int, by_uid: Callable) -> String:
	if not held.has(uid):
		return ""
	var cmd: Dictionary = held[uid]
	if int(cmd["target"]) < 0:
		return "form up" if cmd.has("face") else "march"
	var mark: Unit = by_uid.call(int(cmd["target"]))
	if mark == null:
		return ""
	return "%s %s" % ["guard" if int(cmd.get("mode", 0)) == BattleRef.OrderMode.SUPPORT else "attack",
			mark.unit_name]


static func _gone(u: Unit) -> bool:
	return u == null or u.state == Unit.State.DEAD
