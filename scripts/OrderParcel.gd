class_name OrderParcel
extends RefCounted
## Splits a command (Battle._apply_order_cmd's shape) into what each messenger takes, one parcel per
## unit where each can act on its own word. An order whose units must act together (a relief, a merge,
## a reinforcement, a spread attack) stays one parcel, and is carried out once every man it concerns
## has the word. Every place in it is fixed as the order is given: the general points at the ground
## he sees then, wherever the unit has got to when the word reaches it.

const BattleRef = preload("res://scripts/Battle.gd")

## Settings the player keeps on his own units, and the hand-over to a subcommander: no word goes out.
const UNCARRIED := [BattleRef.ORDER_DELEGATION_ONLY, BattleRef.ORDER_UNIT_SETTINGS_ONLY]


static func is_carried(cmd: Dictionary) -> bool:
	return not UNCARRIED.has(int(cmd["target"]))


## Whether a call or a flag can say it: go in, come away, halt, or do as you were told beforehand. Whom
## to go in at is taken as arranged before, though the player picks him in the moment.
static func can_signal(cmd: Dictionary, target: Unit, team: int, by_uid: Callable) -> bool:
	return [BattleRef.ORDER_DISENGAGE, BattleRef.ORDER_ON_SIGNAL].has(int(cmd["target"])) \
			or _halts(cmd, by_uid) \
			or (target != null and target.team != team)


## Whether `cmd` takes from its units the one thing each has to do, so that they stand.
static func _halts(cmd: Dictionary, by_uid: Callable) -> bool:
	if int(cmd["target"]) != BattleRef.ORDER_CANCEL_ONLY or int(cmd.get("frontage", 0)) != 0:
		return false
	return cmd["units"].all(func(uid) -> bool:
		var u: Unit = by_uid.call(int(uid))
		return u == null or u.orders.size() <= 1)


## The parcels of `cmd`: an Array of {"cmd": Dictionary, "to": Array of uids}, and in a merge or a relief
## "friend", the uid of the unit the others join or relieve. `by_uid` finds a unit. `marks` holds, by
## uid, where each unit of a line on the march is to stand (Battle._marks_as_given); one without a mark keeps its place
## from the middle of them all.
static func split(cmd: Dictionary, by_uid: Callable, marks: Dictionary = {}) -> Array:
	var ordered: Array = []
	for uid in cmd["units"]:
		if by_uid.call(int(uid)) != null:
			ordered.append(by_uid.call(int(uid)))
	if ordered.is_empty():
		return []
	var target_uid: int = int(cmd["target"])
	var target: Unit = by_uid.call(target_uid) if target_uid >= 0 else null
	var support: bool = int(cmd.get("mode", 0)) == BattleRef.OrderMode.SUPPORT
	var with_friend: bool = target != null and target.team == ordered[0].team and not support
	var spread: bool = int(cmd.get("group_attack", 0)) == BattleRef.GroupAttackMode.DISTRIBUTED \
			and target != null and ordered.size() > 1 and not support
	if with_friend or spread:
		var to: Array = ordered.map(func(u: Unit) -> int: return u.uid)
		if with_friend and not to.has(target_uid):
			to.append(target_uid)
		# The host of a reinforcement goes on with what it was doing, so a later order to it is no bar.
		var takes_part: bool = with_friend and int(cmd.get("reinforce", 0)) == 0
		return [{"cmd": cmd.duplicate(true), "to": to, "friend": target_uid if takes_part else -1}]
	var goes_to_ground: bool = target_uid == -1 or target_uid == BattleRef.ORDER_APPEND_WAYPOINT
	var places: Array[Vector2] = []
	for u in ordered:
		places.append(u.position)
	var centre: Vector2 = BattleRef.formation_centroid(places)
	var out: Array = []
	for u in ordered:
		var own: Dictionary = cmd.duplicate(true)
		own["units"] = [u.uid]
		if goes_to_ground:
			var mark: Vector2 = marks.get(u.uid, Vector2(cmd["x"], cmd["y"]) + u.position - centre)
			own["x"] = mark.x
			own["y"] = mark.y
		if target_uid == BattleRef.ORDER_CANCEL_ONLY:
			own["cancels"] = order_name(u, int(cmd.get("frontage", 0)))
		out.append({"cmd": own, "to": [u.uid]})
	return out


## What `u` has at `index` of its orders, for a cancellation to name: it may stand elsewhere in the
## queue, or be done, by the time the word arrives. Empty when it has no such order.
static func order_name(u: Unit, index: int) -> String:
	if index < 0 or index >= u.orders.size():
		return ""
	var order: Order = u.orders[index]
	return "%d %d %s" % [order.type, order.target_uid, order.target_pos]


## Where the order called `named` (order_name's words) stands in `u`'s orders now, looking first where it
## stood when the cancellation was given (`was_at`). -1 when it is done, or there was none.
static func find_order(u: Unit, named: String, was_at: int) -> int:
	if named == "":
		return -1
	if order_name(u, was_at) == named:
		return was_at
	for i in range(u.orders.size()):
		if order_name(u, i) == named:
			return i
	return -1
